defmodule Palee.Application.Mentions do
  @moduledoc """
  @mentions across every field that takes them (ADR-1040).

  A field's write path calls, around its own write:

    1. `prepare/5` before writing: parses the text's tokens, checks them
       against what is already stored for the text and against the rules
       (blocks, «Ποιος μπορεί να με κάνει tag», the Palee team's limits, who
       may write `@all`). A refusal stops the write with its error code.
    2. `commit/3` after the text is saved: stores the new mentions, drops the
       ones the author took out, and tells the people the new ones reach.

  `present/3` gives readers what each token stands for (current name,
  handle, avatar, where it links, whether its person removed it), so the
  text always shows today's name. `plain_text/1` turns tokens into readable
  `@Name` for pushes, emails, exports and AI prompts. `untag/3` is
  «Αφαίρεση tag». `suggest/3` is the list under the caret.

  Group tags (`@all`, `@coaches`, `@staff`, `@class`) and box tags reach the
  people the field's own module names through `opts[:expand]`; every
  recipient still passes the same rules as a person tagged by name.
  """

  require Logger

  alias Palee.Application.{BoxSearch, PeopleSearch}
  alias Palee.{Community, Identity, Mentions, Notifications, Organizations, Scheduling}

  @excerpt_length 120
  @suggest_limit 8
  @box_suggest_limit 4
  # A box's tag reaches whoever answers for it: owners, admins, front desk.
  # An independent coach's business is its coach, its owner.
  @box_receivers [:owner, :admin, :front_desk]

  @type context :: %{required(:user_id) => Ecto.UUID.t(), optional(atom()) => term()}
  @type plan :: %{
          kind: String.t(),
          author_id: Ecto.UUID.t(),
          organization_id: Ecto.UUID.t() | nil,
          tokens: [map()],
          added: [map()],
          dropped: [map()],
          text: String.t() | nil,
          all_quiet?: boolean(),
          opts: keyword()
        }

  @doc """
  Checks the tokens of `text` for a text of `kind` (`source_id` nil while it
  is new). Options:

    * `:organization_id` – the box the text belongs to (a tenant kind);
    * `:may_all?` – whether the author may write `@all` here;
    * `:may_class?` – `fn class_id -> boolean end`, whether the author may
      write `@class` for that class (see `class_rule/2`);
    * `:expand` – `fn token -> [user_id] end` for group and box tags;
    * `:informed?` – `fn user_id -> boolean end`, who may hear of a tag at all
      (a staff note tells staff only);
    * `:known_organizations` – box/coach ids that may be tagged;
    * `:insiders` – `fn -> [user_id] end` when only these people may be
      tagged (a club that turned off tags to people outside it);
    * `:place`, `:url` – what the notification says and opens.
  """
  @spec prepare(context(), String.t(), Ecto.UUID.t() | nil, String.t() | nil, keyword()) ::
          {:ok, plan()} | {:error, atom()}
  def prepare(%{user_id: author_id} = context, kind, source_id, text, opts \\ []) do
    tokens = Mentions.parse(text)
    stored = if source_id, do: stored(context, kind, source_id), else: []
    {added, dropped} = Mentions.diff(tokens, stored)
    limits = Mentions.limits()
    {all_today, last_all_at} = all_history(author_id, added)

    facts = %{
      source_kind: kind,
      author_id: author_id,
      limit: limits.max_per_text,
      admitting: admitting(author_id, added),
      known: known(added, opts),
      may_all?: Keyword.get(opts, :may_all?, false),
      classes: classes(added, opts),
      all_today: all_today,
      all_daily_limit: limits.all_daily_limit
    }

    with :ok <- Mentions.check(tokens, added, facts),
         :ok <- check_insiders(added, author_id, Keyword.get(opts, :insiders)) do
      {:ok,
       %{
         kind: kind,
         author_id: author_id,
         organization_id: Keyword.get(opts, :organization_id),
         tokens: tokens,
         added: added,
         dropped: dropped,
         text: text,
         all_quiet?: not Mentions.push_for_all?(last_all_at, DateTime.utc_now()),
         opts: opts
       }}
    end
  end

  @doc "Stores the plan's changes for the saved text `source_id` and notifies."
  @spec commit(context(), plan(), Ecto.UUID.t()) :: :ok
  def commit(context, %{added: [], dropped: []}, _source_id) when is_map(context), do: :ok

  def commit(context, plan, source_id) do
    _ = Mentions.delete_ids(context, Enum.map(plan.dropped, & &1.id))

    inserted =
      Enum.flat_map(plan.added, fn token ->
        case Mentions.insert(context, row(plan, token, source_id)) do
          {:ok, mention} ->
            [{token, mention}]

          {:error, reason} ->
            Logger.warning("mention not stored kind=#{plan.kind} reason=#{inspect(reason)}")
            []
        end
      end)

    notify(plan, source_id, inserted)
  end

  @doc "`prepare/5` and `commit/3` for a text already saved (one call)."
  def record(context, kind, source_id, text, opts \\ []) do
    with {:ok, plan} <- prepare(context, kind, source_id, text, opts) do
      commit(context, plan, source_id)
    end
  end

  @doc "A deleted text takes its mentions and their notifications with it."
  def forget(context, kind, source_id) do
    case Mentions.delete_for_source(context, kind, source_id) do
      rows when is_list(rows) ->
        rows
        |> Enum.filter(&(&1.target_kind == "user" and is_binary(&1.target_id)))
        |> Enum.each(
          &Notifications.delete_by_dedupe_key(&1.target_id, dedupe_key(kind, source_id))
        )

      _error ->
        :ok
    end

    :ok
  end

  @doc """
  «Αφαίρεση tag»: the tagged person takes their tag off a text. The name
  stays as plain text, the notification goes, and so does any access the tag
  gave (ADR-1040 §2.4).
  """
  @spec untag(context(), String.t(), Ecto.UUID.t()) :: :ok | {:error, :not_found}
  def untag(%{user_id: user_id}, kind, source_id) do
    with true <- Mentions.valid_source?(kind),
         {:ok, source_id} <- Ecto.UUID.cast(source_id),
         [_ | _] = ids <- Mentions.mine_in_source(user_id, kind, source_id) do
      Enum.each(ids, &Mentions.untag(user_id, &1))
      Notifications.delete_by_dedupe_key(user_id, dedupe_key(kind, source_id))
    else
      _missing -> {:error, :not_found}
    end
  end

  @doc "ADR-1040 §2.6: the Palee team's limits in force."
  @spec limits() :: map()
  def limits, do: Mentions.limits()

  @doc "ADR-1040 §2.6: the Palee team changes the limits (from /platform, no release)."
  @spec put_limits(map(), Ecto.UUID.t()) :: {:ok, map()} | {:error, Ecto.Changeset.t()}
  def put_limits(attrs, by_id) do
    attrs =
      attrs
      |> Map.take([:max_per_text, :all_daily_limit, :hourly_notifications])
      |> Map.put(:updated_by_id, by_id)

    with {:ok, _setting} <- Mentions.put_limits(Map.merge(Mentions.limits(), attrs)),
         do: {:ok, Mentions.limits()}
  end

  @doc "ADR-1040 §2.4: the person's active tags in club posts and comments since `since`."
  @spec guest_tags(Ecto.UUID.t(), DateTime.t()) :: [map()]
  def guest_tags(user_id, since) do
    case Mentions.tags_of_since(user_id, ["club_post", "club_comment"], since) do
      rows when is_list(rows) -> rows
      _error -> []
    end
  end

  @doc """
  What each token of these texts stands for, for a reader: `%{source_id =>
  [mention]}` with `token`, `kind`, `id`, `name`, `handle`, `avatar_url`,
  `href` and `removed`. `items` are `%{id:, body:}` (or the field named by
  `:field`).
  """
  @spec present(String.t(), [map()], keyword()) :: %{Ecto.UUID.t() => [map()]}
  def present(kind, items, opts \\ []) do
    field = Keyword.get(opts, :field, :body)
    by_item = Map.new(items, &{&1.id, Mentions.parse(Map.get(&1, field))})
    all_tokens = by_item |> Map.values() |> List.flatten()

    if all_tokens == [] do
      Map.new(by_item, fn {id, _tokens} -> {id, []} end)
    else
      people = people(all_tokens)
      boxes = public_boxes(for %{kind: :organization, id: id} <- all_tokens, uniq: true, do: id)
      people = people |> Map.merge(boxes) |> Map.merge(classes_of(items, by_item))
      removed = removed(kind, Map.keys(by_item))

      Map.new(by_item, fn {id, tokens} ->
        gone = Map.get(removed, id, MapSet.new())
        {id, Enum.map(tokens, &describe(&1, people, MapSet.member?(gone, &1.token)))}
      end)
    end
  end

  @doc "Readable text: each token as `@Name` (today's name)."
  @spec plain_text(String.t() | nil) :: String.t() | nil
  def plain_text(nil), do: nil

  def plain_text(text) do
    tokens = Mentions.parse(text)

    if tokens == [] do
      text
    else
      people = people(tokens)

      names =
        Map.new(tokens, fn token ->
          {token.token, Map.get(people, token.id, %{}) |> Map.get(:nickname)}
        end)

      Mentions.plain_text(text, names)
    end
  end

  @doc """
  The list under the caret: people matching `query` who admit a tag from the
  person, boxes and coaches with a public page, plus the group tags the field
  accepts. An empty query offers Buddies first. Options: `:kind` (the field),
  `:may_all?` (the field lets the person write `@all`; `prepare/5` checks it
  again) and `:organization_slug` (the box, for `@class`: the classes of the
  next day and a half the person may speak to).
  """
  @spec suggest(context(), String.t() | nil, keyword()) :: {:ok, map()}
  def suggest(%{user_id: user_id} = context, query, opts \\ []) do
    query = String.trim(query || "")
    kind = Keyword.get(opts, :kind)

    people =
      if String.length(query) >= 2 do
        {:ok, %{people: found}} = PeopleSearch.call(context, query)
        found
      else
        buddies(context, user_id)
      end

    allowed = user_id |> Mentions.admitting(Enum.map(people, & &1.id)) |> MapSet.new()

    {:ok,
     %{
       people:
         people
         |> Enum.filter(&MapSet.member?(allowed, &1.id))
         |> Enum.take(@suggest_limit)
         |> Enum.map(&Map.put(&1, :token, Mentions.format_token(:user, &1.id))),
       organizations: suggest_boxes(kind, query),
       specials: specials(kind, query, opts),
       classes: suggest_classes(user_id, kind, query, opts)
     }}
  end

  # -- internals ---------------------------------------------------------------

  defp stored(context, kind, source_id) do
    case Mentions.list_for_source(context, kind, source_id) do
      rows when is_list(rows) -> rows
      _error -> []
    end
  end

  defp all_history(author_id, added) do
    if Enum.any?(added, &(&1.special == "all")) do
      case Mentions.all_written_since(author_id, DateTime.add(DateTime.utc_now(), -86_400)) do
        {count, latest} -> {count, latest}
        _error -> {0, nil}
      end
    else
      {0, nil}
    end
  end

  defp check_insiders(_added, _author_id, nil), do: :ok

  defp check_insiders(added, author_id, insiders) do
    case for(%{kind: :user, id: id} <- added, id != author_id, do: id) do
      [] ->
        :ok

      ids ->
        inside = MapSet.new(insiders.())

        if Enum.all?(ids, &MapSet.member?(inside, &1)),
          do: :ok,
          else: {:error, :mention_not_allowed}
    end
  end

  defp classes(added, opts) do
    may_class? = Keyword.get(opts, :may_class?, fn _class_id -> false end)

    for %{special: "class", class_id: class_id} <- added,
        is_binary(class_id) and may_class?.(class_id),
        into: MapSet.new(),
        do: class_id
  end

  defp admitting(author_id, tokens) do
    ids = for %{kind: :user, id: id} <- tokens, do: id

    case ids do
      [] -> MapSet.new()
      ids -> author_id |> Mentions.admitting(ids) |> List.wrap() |> MapSet.new()
    end
  end

  defp known(tokens, opts) do
    user_ids = for %{kind: :user, id: id} <- tokens, do: id

    people =
      case user_ids do
        [] -> []
        ids -> ids |> Identity.list_by_ids() |> Enum.reject(&Identity.demo_user?/1)
      end

    org_ids = for %{kind: :organization, id: id} <- tokens, uniq: true, do: id

    organizations =
      opts
      |> Keyword.get(:known_organizations, [])
      |> Enum.concat(org_ids |> public_boxes() |> Map.keys())
      |> MapSet.new()

    people
    |> MapSet.new(& &1.id)
    |> MapSet.union(organizations)
  end

  defp row(plan, token, source_id) do
    %{
      source_kind: plan.kind,
      source_id: source_id,
      organization_id: if(Mentions.tenant_source?(plan.kind), do: plan.organization_id),
      author_id: plan.author_id,
      token: token.token,
      target_kind: Atom.to_string(token.kind),
      target_id: token.id,
      special: token.special,
      class_id: token.class_id
    }
  end

  # Who hears about the new tags: the person tagged, or everyone a group or
  # box tag stands for, once each, if they admit the author and may be told.
  defp notify(plan, source_id, inserted) do
    case Mentions.notify_mode(plan.kind) do
      :none ->
        :ok

      mode ->
        expand = Keyword.get(plan.opts, :expand, fn _token -> [] end)
        informed? = Keyword.get(plan.opts, :informed?, fn _user_id -> true end)

        reached =
          inserted
          |> Enum.flat_map(fn {token, _mention} -> reach(token, expand) end)
          |> Enum.uniq_by(&elem(&1, 0))
          |> Enum.reject(fn {user_id, _token} -> user_id == plan.author_id end)

        allowed =
          plan.author_id
          |> Mentions.admitting(Enum.map(reached, &elem(&1, 0)))
          |> List.wrap()
          |> MapSet.new()

        reached
        |> Enum.filter(fn {user_id, _token} -> MapSet.member?(allowed, user_id) end)
        |> Enum.filter(fn {user_id, _token} -> informed?.(user_id) end)
        |> Enum.each(fn {user_id, token} -> dispatch(plan, source_id, mode, user_id, token) end)
    end
  end

  defp reach(%{kind: :user, id: id} = token, _expand), do: [{id, token}]

  defp reach(%{kind: :organization, id: id} = token, _expand),
    do: id |> box_receivers() |> Enum.map(&{&1, token})

  defp reach(token, expand), do: token |> expand.() |> Enum.map(&{&1, token})

  defp dispatch(plan, source_id, mode, user_id, token) do
    limits = Mentions.limits()
    hour_ago = DateTime.add(DateTime.utc_now(), -3600)

    burst? =
      Mentions.over_hourly_limit?(
        Notifications.count_of_type_since(user_id, :mentioned, hour_ago),
        limits.hourly_notifications
      )

    author = Identity.find_by_id(plan.author_id)

    payload = %{
      user_id: user_id,
      author_id: plan.author_id,
      person_nickname: author && author.nickname,
      source_kind: plan.kind,
      source_id: source_id,
      place: Keyword.get(plan.opts, :place),
      box_name: box_name(token, plan.opts),
      excerpt: if(mode == :full, do: excerpt(plan.text)),
      organization_id: plan.organization_id,
      silent: token.special == "all" and plan.all_quiet?,
      dedupe_key:
        if(burst?,
          do: "mentioned:burst:#{Calendar.strftime(DateTime.utc_now(), "%Y%m%d%H")}",
          else: dedupe_key(plan.kind, source_id)
        ),
      url: Keyword.get(plan.opts, :url) || "/"
    }

    Notifications.dispatch_event(:mentioned, payload)
  end

  defp box_name(%{kind: :organization, id: id}, opts) do
    Keyword.get(opts, :box_name) ||
      id |> List.wrap() |> public_boxes() |> Map.get(id, %{}) |> Map.get(:name)
  end

  defp box_name(_token, _opts), do: nil

  defp box_receivers(organization_id) do
    organization_id
    |> Organizations.member_roles_by_user()
    |> Enum.filter(fn {_user_id, facts} -> Enum.any?(facts.roles, &(&1 in @box_receivers)) end)
    |> Enum.map(fn {user_id, _facts} -> user_id end)
  end

  # Published, live boxes and independent coaches among `ids`, by id.
  defp public_boxes([]), do: %{}

  defp public_boxes(ids),
    do: ids |> Organizations.public_boxes() |> Map.new(&{&1.organization_id, &1})

  @doc """
  The `expand` for a box's texts: `@coaches` its coaches, `@staff` its staff
  (front desk included), `@class` the people holding a place in that class,
  and `@all` whatever `all` returns (the club's members, the people going,
  the chat's people).
  """
  @spec group_expander(Ecto.UUID.t() | nil, (-> [Ecto.UUID.t()])) :: (map() -> [Ecto.UUID.t()])
  def group_expander(organization_id, all \\ fn -> [] end) do
    fn
      %{special: "all"} ->
        all.()

      %{special: "coaches"} when is_binary(organization_id) ->
        people_with(organization_id, [:coach])

      %{special: "staff"} when is_binary(organization_id) ->
        people_with(organization_id, Organizations.staff_and_admin_roles())

      %{special: "class", class_id: class_id} when is_binary(organization_id) ->
        case Scheduling.class_booked_user_ids(%{organization_id: organization_id}, class_id) do
          ids when is_list(ids) -> ids
          _error -> []
        end

      _token ->
        []
    end
  end

  @doc """
  Who may write `@class` in a box: someone holding a place in that class, or
  the box's staff for any of its classes.
  """
  @spec class_rule(Ecto.UUID.t() | nil, Ecto.UUID.t()) :: (Ecto.UUID.t() -> boolean())
  def class_rule(organization_id, author_id) when is_binary(organization_id) do
    fn class_id ->
      scope = %{organization_id: organization_id}

      case Scheduling.class_booked_user_ids(scope, class_id) do
        ids when is_list(ids) and ids != [] ->
          author_id in ids or staff?(organization_id, author_id)

        _none ->
          staff?(organization_id, author_id) and Scheduling.get_slot(scope, class_id) != nil
      end
    end
  end

  def class_rule(_organization_id, _author_id), do: fn _class_id -> false end

  defp staff?(organization_id, user_id) do
    organization_id |> people_with(Organizations.staff_and_admin_roles()) |> Enum.member?(user_id)
  end

  defp people_with(organization_id, roles) do
    organization_id
    |> Organizations.member_roles_by_user()
    |> Enum.filter(fn {_user_id, facts} -> Enum.any?(facts.roles, &(&1 in roles)) end)
    |> Enum.map(fn {user_id, _facts} -> user_id end)
  end

  defp excerpt(nil), do: nil

  defp excerpt(text) do
    plain = text |> plain_text() |> String.replace(~r/\s+/u, " ") |> String.trim()

    if String.length(plain) > @excerpt_length,
      do: String.slice(plain, 0, @excerpt_length - 1) <> "…",
      else: plain
  end

  defp dedupe_key(kind, source_id), do: "mentioned:#{kind}:#{source_id}"

  defp people(tokens) do
    ids = for %{kind: :user, id: id} <- tokens, uniq: true, do: id

    case ids do
      [] -> %{}
      ids -> ids |> Identity.list_by_ids() |> Map.new(&{&1.id, &1})
    end
  end

  defp removed(kind, ids) do
    case Mentions.removed_tokens(kind, ids) do
      %{} = removed -> removed
      _error -> %{}
    end
  end

  defp describe(%{kind: :user, id: id} = token, people, removed?) do
    person = Map.get(people, id)

    %{
      token: token.token,
      kind: "user",
      id: id,
      name: person && person.nickname,
      handle: person && Map.get(person, :handle),
      avatar_url: person && Map.get(person, :avatar_url),
      href: if(person && not removed?, do: "/people/#{id}"),
      removed: removed?
    }
  end

  defp describe(%{kind: :organization, id: id} = token, known, removed?) do
    box = Map.get(known, id)

    %{
      token: token.token,
      kind: "organization",
      id: id,
      name: box && box.name,
      handle: box && box.slug,
      avatar_url: box && box.logo_url,
      href: if(box && not removed?, do: "/b/#{box.slug}"),
      removed: removed?
    }
  end

  defp describe(%{kind: :special} = token, known, removed?) do
    class = token.class_id && Map.get(known, token.class_id)

    %{
      token: token.token,
      kind: "special",
      id: token.class_id,
      name: token.special,
      starts_at: class && class.scheduled_at,
      local_time: class && Map.get(class, :local_time),
      class_name: class && Map.get(class, :name),
      handle: nil,
      avatar_url: nil,
      href: nil,
      removed: removed?
    }
  end

  # `@class` tokens show their class's time: the classes, by id, of the
  # boxes the texts belong to.
  defp classes_of(items, by_item) do
    items
    |> Enum.flat_map(fn item ->
      organization_id = Map.get(item, :organization_id)

      for %{special: "class", class_id: class_id} <- Map.get(by_item, item.id, []),
          is_binary(organization_id),
          do: {organization_id, class_id}
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.flat_map(fn {organization_id, ids} ->
      zone = Organizations.organization_timezone(organization_id)

      %{organization_id: organization_id}
      |> Scheduling.list_slots_by_ids(Enum.uniq(ids))
      |> List.wrap()
      |> Enum.map(&Map.put(&1, :local_time, local_time(&1.scheduled_at, zone)))
    end)
    |> Map.new(&{&1.id, &1})
  end

  defp buddies(context, user_id) do
    ids = context |> Community.buddy_ids(user_id) |> Enum.take(@suggest_limit)

    ids
    |> Identity.list_by_ids()
    |> Enum.map(fn person ->
      %{
        id: person.id,
        nickname: person.nickname,
        handle: Map.get(person, :handle),
        avatar_url: Map.get(person, :avatar_url),
        relation: "buddy",
        buddy: true
      }
    end)
  end

  # Boxes and coaches go wherever people are tagged, except a staff note,
  # which only speaks to people of the box.
  defp suggest_boxes(kind, query) when kind != "staff_note" do
    if String.length(query) >= 2 do
      query
      |> BoxSearch.terms()
      |> Organizations.search_public_boxes(@box_suggest_limit)
      |> Enum.map(fn box ->
        %{
          id: box.organization_id,
          name: box.name,
          handle: box.slug,
          avatar_url: box.logo_url,
          provider_kind: box.provider_kind && to_string(box.provider_kind),
          token: Mentions.format_token(:organization, box.organization_id)
        }
      end)
    else
      []
    end
  end

  defp suggest_boxes(_kind, _query), do: []

  @class_window_back -3 * 3600
  @class_window_ahead 36 * 3600

  defp suggest_classes(user_id, kind, query, opts) do
    slug = Keyword.get(opts, :organization_slug)

    with true <- is_binary(slug) and is_binary(kind),
         true <- kind in Mentions.source_kinds() and "class" in Mentions.specials_for(kind),
         true <- String.starts_with?("class", String.downcase(query)) or query == "",
         [account] <- Identity.list_by_ids([user_id]),
         {:ok, %{organization_id: organization_id} = context} <-
           Organizations.resolve_tenant_context(account, slug) do
      now = DateTime.utc_now()
      zone = Organizations.organization_timezone(organization_id)
      from = DateTime.add(now, @class_window_back)
      to = DateTime.add(now, @class_window_ahead)

      slots =
        if staff?(organization_id, user_id),
          do:
            context
            |> Scheduling.coach_classes(from, to)
            |> Enum.map(&%{id: &1.class_id, name: &1.name, scheduled_at: &1.scheduled_at}),
          else: Scheduling.list_member_slots(context, user_id, from, to)

      slots
      |> List.wrap()
      |> Enum.sort_by(& &1.scheduled_at, DateTime)
      |> Enum.map(fn slot ->
        %{
          class_id: slot.id,
          name: Map.get(slot, :name),
          scheduled_at: slot.scheduled_at,
          local_date: slot.scheduled_at |> in_zone(zone) |> DateTime.to_date(),
          local_time: local_time(slot.scheduled_at, zone),
          token: Mentions.format_token(:class, slot.id)
        }
      end)
    else
      _no -> []
    end
  end

  # A class's start as the box's clock shows it (ADR-176), e.g. "18:00".
  defp local_time(%DateTime{} = at, zone),
    do: at |> in_zone(zone) |> Calendar.strftime("%H:%M")

  defp in_zone(at, zone) do
    case DateTime.shift_zone(at, zone || "Etc/UTC") do
      {:ok, local} -> local
      _error -> at
    end
  end

  defp specials(nil, _query, _opts), do: []

  defp specials(kind, query, opts) do
    may_all? = Keyword.get(opts, :may_all?, false)
    query = String.downcase(query)

    kind
    |> Mentions.specials_for()
    |> Enum.reject(&(&1 == "all" and not may_all?))
    |> Enum.reject(&(&1 == "class"))
    |> Enum.filter(&String.starts_with?(&1, query))
    |> Enum.map(&%{special: &1, token: Mentions.format_token(:special, &1)})
  end
end
