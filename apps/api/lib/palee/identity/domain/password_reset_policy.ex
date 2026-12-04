defmodule Palee.Identity.Domain.PasswordResetPolicy do
  @moduledoc """
  ADR-187: the rules of a password reset request. Pure.

  A request is handled by one person at a time: the first handler to open
  it claims it. A claim left idle for 30 minutes lapses. ADR-1030: any
  handler can take a request over at once, with an explicit take-over. An issued reset link works once, for 24
  hours; after that the request shows as expired until a handler sends a
  new link or dismisses it.

  ADR-206: a login whose email is verified gets its reset link emailed
  automatically (one hour, single use). One login gets at most one such
  email every 10 minutes and five a day; one client (by the HMAC of its IP)
  files at most three handler requests a day.
  """

  @claim_idle_minutes 30
  @link_ttl_hours 24
  @email_link_ttl_seconds 3600
  @email_min_interval_seconds 600
  @emails_per_day 5
  @handler_requests_per_requester_per_day 3
  @day_seconds 86_400

  def claim_idle_minutes, do: @claim_idle_minutes
  def link_ttl_hours, do: @link_ttl_hours

  def link_expires_at(now), do: DateTime.add(now, @link_ttl_hours * 3600, :second)

  @doc "How long an emailed reset link works (handler-issued links keep 24 hours)."
  def email_link_ttl_seconds, do: @email_link_ttl_seconds

  @doc "Since when a day of past reset emails and handler requests counts."
  def window_start(now), do: DateTime.add(now, -@day_seconds, :second)

  @doc """
  Whether the login may get one more reset email, given when its earlier
  ones (queued or sent, not failed) were inserted.
  """
  def email_allowed?(sent_at, now) when is_list(sent_at) do
    recent = Enum.filter(sent_at, &(DateTime.diff(now, &1, :second) < @day_seconds))

    length(recent) < @emails_per_day and
      Enum.all?(recent, &(DateTime.diff(now, &1, :second) >= @email_min_interval_seconds))
  end

  @doc "Whether one client may file another handler request today."
  def handler_request_allowed?(filed_today) when is_integer(filed_today),
    do: filed_today < @handler_requests_per_requester_per_day

  @doc "Whether the request's link was issued and has lapsed."
  def expired?(%{status: "link_issued", link_expires_at: %DateTime{} = expires_at}, now),
    do: DateTime.compare(expires_at, now) != :gt

  def expired?(_request, _now), do: false

  @doc "Whether a claim still holds (someone opened it within the idle window)."
  def claim_active?(%{claimed_by_user_id: nil}, _now), do: false
  def claim_active?(%{claimed_at: nil}, _now), do: false

  def claim_active?(%{claimed_at: claimed_at}, now),
    do: DateTime.diff(now, claimed_at, :second) < @claim_idle_minutes * 60

  @doc "ADR-1030: whether the request was completed, rejected or dismissed."
  def closed?(%{closed_at: %DateTime{}}), do: true
  def closed?(_request), do: false

  @doc """
  The state a viewer sees: `:open`, `:mine` (they hold the claim),
  `:taken` (someone else holds it), `:link_sent`, `:expired` or, ADR-1030,
  `:closed` (completed, rejected or dismissed; only the log opens it).
  """
  def state(request, viewer_id, now) do
    cond do
      closed?(request) -> :closed
      expired?(request, now) -> :expired
      request.status == "link_issued" -> :link_sent
      claim_active?(request, now) and request.claimed_by_user_id == viewer_id -> :mine
      claim_active?(request, now) -> :taken
      true -> :open
    end
  end

  @doc """
  ADR-1030: whether someone other than `viewer_id` holds the request: an
  active claim, or a link they sent that has not expired.
  """
  def held_by_other?(request, viewer_id, now) do
    holder = request.claimed_by_user_id

    not closed?(request) and not is_nil(holder) and holder != viewer_id and
      not expired?(request, now) and
      (claim_active?(request, now) or request.status == "link_issued")
  end

  @doc """
  Whether `viewer_id` may claim the request now, or act on it (issue a
  link, reject, dismiss). ADR-1030: a request someone else holds is never
  taken by opening it, for the vendor too: they take it over explicitly.
  """
  def can_claim?(request, viewer_id, now),
    do: not closed?(request) and not held_by_other?(request, viewer_id, now)

  @doc """
  ADR-1030: any handler may take over a request someone else holds, at
  once: no idle window, no waiting for the link to expire.
  """
  def can_take_over?(request, viewer_id, now), do: held_by_other?(request, viewer_id, now)

  @doc """
  ADR-1030: the changes of a take-over. The new handler holds the claim
  from now; a link already out keeps working until they send a new one,
  which cancels it.
  """
  def take_over_changes(request, viewer_id, now) do
    %{
      claimed_by_user_id: viewer_id,
      claimed_at: now,
      taken_over_from_user_id: request.claimed_by_user_id,
      taken_over_at: now
    }
  end

  @doc """
  ADR-1030: the changes of issuing a link. A second link replaces the
  first (only the newest hash is stored), and remembers whose it replaced.
  """
  def issue_changes(request, viewer_id, hash, now) do
    %{
      status: "link_issued",
      claimed_by_user_id: viewer_id,
      claimed_at: now,
      link_token_hash: hash,
      link_expires_at: link_expires_at(now),
      link_issued_by_user_id: viewer_id,
      link_issued_at: now,
      link_issue_count: (request.link_issue_count || 0) + 1,
      previous_link_issued_by_user_id: request.link_issued_by_user_id,
      taken_over_from_user_id: nil,
      taken_over_at: nil
    }
  end

  @doc "ADR-1030: the changes that close a request; its link stops working."
  def close_changes(outcome, closer_id, now)
      when outcome in [:completed, :rejected, :dismissed] do
    %{
      closed_at: now,
      closed_outcome: Atom.to_string(outcome),
      closed_by_user_id: closer_id,
      link_token_hash: nil
    }
  end

  @doc """
  ADR-1030: a closed request can be opened again unless the password was
  reset: rejected and dismissed ones go back to new, unclaimed.
  """
  def can_reopen_closed?(%{closed_outcome: outcome}) when outcome in ["rejected", "dismissed"],
    do: true

  def can_reopen_closed?(_request), do: false

  def reopen_changes do
    %{
      closed_at: nil,
      closed_outcome: nil,
      closed_by_user_id: nil,
      status: "open",
      claimed_by_user_id: nil,
      claimed_at: nil,
      link_token_hash: nil,
      link_expires_at: nil,
      taken_over_from_user_id: nil,
      taken_over_at: nil
    }
  end

  @doc """
  ADR-1030: what the holder has done so far, for the others' notice:

  - `:taken_over`: took it over from someone and has not sent a link since;
  - `:link_regenerated`: sent a link that replaced an earlier one;
  - `:link_sent`: sent the first link;
  - `:opened`: opened it and holds it, no link yet;
  - `nil`: nobody holds it.
  """
  def handling_stage(request, now) do
    cond do
      closed?(request) or is_nil(request.claimed_by_user_id) -> nil
      not is_nil(request.taken_over_at) -> :taken_over
      request.status == "link_issued" and (request.link_issue_count || 0) > 1 -> :link_regenerated
      request.status == "link_issued" -> :link_sent
      claim_active?(request, now) -> :opened
      true -> nil
    end
  end

  @doc "A url-safe one-time token and the hash stored in its place."
  def new_token do
    token = 32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
    {token, hash_token(token)}
  end

  def hash_token(token) when is_binary(token), do: :crypto.hash(:sha256, token)
end
