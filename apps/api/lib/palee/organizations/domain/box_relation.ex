defmodule Palee.Organizations.Domain.BoxRelation do
  @moduledoc """
  ADR-871: how a client trains with a box, read from their client roles.

    * `:member` – «Μέλος box»: comes to the box and books classes (`member`).
    * `:athlete` – «Online αθλητής»: personal programming from a coach, no
      classes (`athlete`).
    * `:both` – «Μέλος box και online αθλητής» (`member` and `athlete`).

  There is no column for it: the client roles are the one truth (ADR-812), and
  every change goes through the role change path. Pure rules; callers pass the
  facts.
  """

  alias Palee.Organizations.Domain.MembershipPolicy

  @type t :: :member | :athlete | :both

  @relations [:member, :athlete, :both]
  @client_roles [:member, :athlete]

  def relations, do: @relations

  @doc "Parses a relation from the API (`\"member\"`, `\"athlete\"`, `\"both\"`)."
  def parse(value) when value in @relations, do: {:ok, value}
  def parse("member"), do: {:ok, :member}
  def parse("athlete"), do: {:ok, :athlete}
  def parse("both"), do: {:ok, :both}
  def parse(_value), do: {:error, :invalid_box_relation}

  @doc "The relation a role set holds, or nil without a client role."
  def of_roles(roles) do
    roles = roles |> List.wrap() |> Enum.map(&MembershipPolicy.parse_role/1)

    case {:member in roles, :athlete in roles} do
      {true, true} -> :both
      {true, false} -> :member
      {false, true} -> :athlete
      {false, false} -> nil
    end
  end

  @doc "The client roles a relation stands for."
  def roles(:member), do: [:member]
  def roles(:athlete), do: [:athlete]
  def roles(:both), do: [:member, :athlete]

  @doc """
  The role set after changing the relation: staff and guest roles stay, the
  client roles become the relation's. A guest who gets a relation stops
  being only a guest (ADR-642), so the guest role goes.
  """
  def apply_to(roles, relation) when relation in @relations do
    kept =
      roles
      |> List.wrap()
      |> Enum.map(&MembershipPolicy.parse_role/1)
      |> Enum.reject(&(&1 in @client_roles or &1 == :guest))

    MembershipPolicy.roles()
    |> Enum.filter(&(&1 in kept or &1 in roles(relation)))
  end

  @doc "Whether the relation books classes (only with `member`)."
  def books_classes?(relation), do: relation in [:member, :both]

  @doc """
  Whether someone with `roles` may hold a class booking: a box member or
  anyone on the staff. An online athlete only (ADR-871, 3A) books nothing; a
  person with no role at all is left to the other checks (guests, trials).
  """
  def may_book?(roles) do
    roles = List.wrap(roles)

    cond do
      MembershipPolicy.staff?(roles) -> true
      of_roles(roles) == :athlete -> false
      true -> true
    end
  end

  @doc """
  Whether someone with `roles` may book an appointment (a PT session or an
  assessment) with the box's coaches (ADR-980): the same people as classes.
  Appointments are met in person, so an «Online αθλητής» only, who trains
  remotely on a personal programme, books none and does not see them.
  """
  def may_book_appointments?(roles), do: may_book?(roles)

  @doc """
  The relation a set of active packages gives, from what each includes:
  `:book_classes` → member, `:personal_programming` → athlete. Nil when the
  packages give neither (or there are none): the last relation then stays.
  """
  def of_packages(grants) do
    grants = Enum.reduce(grants, MapSet.new(), &MapSet.union(&2, MapSet.new(&1)))

    case {MapSet.member?(grants, :member), MapSet.member?(grants, :athlete)} do
      {true, true} -> :both
      {true, false} -> :member
      {false, true} -> :athlete
      {false, false} -> nil
    end
  end

  @doc """
  Whether the active packages already cover a relation the person asks for,
  so it applies at once without asking the staff (ADR-871, 2).
  """
  def covered?(relation, package_relation)
  def covered?(_relation, nil), do: false
  def covered?(relation, :both) when relation in @relations, do: true
  def covered?(relation, relation), do: true
  def covered?(_relation, _package_relation), do: false

  @doc """
  Whether a change from `from` to `to` drops the box member side, so the
  person's future class bookings are cancelled (unless the change waits for
  them, `starts_on`).
  """
  def drops_classes?(from, to), do: books_classes?(from) and not books_classes?(to)

  @doc "Whether a relation needs the box to sell online programming."
  def needs_online?(relation), do: relation in [:athlete, :both]
end
