defmodule Palee.Application.Finance.AddOnRefusal do
  @moduledoc """
  Names the people and packages behind an add-on refusal (ADR-098), so the
  desk reads what went wrong, why and what to do, instead of a bare
  "check the highlighted values".

  The domain refuses with an atom (`:add_on_base_required`: the member holds
  no membership; `:add_on_base_incompatible`: they hold one the add-on does
  not go with). Every caller of the assignment keeps that two-element error;
  only a screen that shows it (`explain/4`, in the controllers) adds the
  details, which the API sends as `params` beside the error code:

    * `member_name` and `package_name`;
    * for `:add_on_base_incompatible`, `held_packages` (the memberships the
      member holds now) and `compatible_packages` (the ones the add-on goes
      with), lists of names.

  Any other result passes through unchanged.
  """

  alias Palee.Application.CheckInActions
  alias Palee.Finance
  alias Palee.Finance.Domain.{EntitlementPlan, PaymentModelPolicy}
  alias Palee.{Identity, Organizations}

  @reasons [:add_on_base_required, :add_on_base_incompatible]

  @doc "The add-on reasons this module explains."
  def reasons, do: @reasons

  @spec explain(term(), map(), String.t() | nil, String.t() | nil) :: term()
  def explain({:error, reason}, context, user_id, package_id) when reason in @reasons do
    {:error, reason, details(reason, context, user_id, package_id)}
  end

  def explain(result, _context, _user_id, _package_id), do: result

  @doc false
  def details(reason, context, user_id, package_id) do
    package =
      if is_binary(package_id) and package_id != "", do: Finance.get_package(context, package_id)

    %{
      "field" => "membership_package_id",
      "member_name" => member_name(user_id),
      "package_name" => package && package.name
    }
    |> put_lists(reason, context, user_id, package)
    |> Map.reject(fn {_key, value} -> value in [nil, ""] end)
  end

  defp put_lists(details, :add_on_base_incompatible, context, user_id, package) do
    details
    |> Map.put("held_packages", held_bases(context, user_id))
    |> Map.put("compatible_packages", compatible_names(context, package))
  end

  defp put_lists(details, _reason, _context, _user_id, _package), do: details

  defp member_name(nil), do: nil

  # The name staff see for a person everywhere else (the display name, else the nickname).
  defp member_name(user_id) do
    [user_id] |> Identity.list_by_ids() |> List.first() |> CheckInActions.display_name()
  end

  # The memberships the add-on could stand on that the member holds today.
  defp held_bases(context, user_id) do
    today = Organizations.local_today(context.organization_id)

    case Finance.get_member_profile(context, user_id) do
      %{package_subscriptions: subscriptions} ->
        subscriptions
        |> Enum.filter(&(&1.status == "active" and running?(&1, today)))
        |> Enum.filter(&PaymentModelPolicy.base?/1)
        |> Enum.map(& &1.package_name)
        |> names()

      _none ->
        []
    end
  end

  defp running?(subscription, today) do
    (is_nil(subscription.starts_on) or Date.compare(subscription.starts_on, today) != :gt) and
      (is_nil(subscription.ends_on) or Date.compare(subscription.ends_on, today) != :lt)
  end

  defp compatible_names(_context, nil), do: []

  defp compatible_names(context, package) do
    case EntitlementPlan.parse(package.params || %{}) do
      {:ok, %{terms: %{compatible_package_ids: ids}}} when is_list(ids) ->
        ids
        |> Enum.map(&Finance.get_package(context, &1))
        |> Enum.map(&(&1 && &1.name))
        |> names()

      _all ->
        []
    end
  end

  defp names(list), do: list |> Enum.reject(&(&1 in [nil, ""])) |> Enum.uniq()
end
