defmodule Palee.Organizations.Domain.BoxRelationTest do
  use ExUnit.Case, async: true

  alias Palee.Organizations.Domain.BoxRelation

  describe "of_roles/1" do
    test "reads the relation from the client roles, staff roles aside" do
      assert BoxRelation.of_roles([:member]) == :member
      assert BoxRelation.of_roles(["athlete"]) == :athlete
      assert BoxRelation.of_roles([:coach, :member, :athlete]) == :both
      assert BoxRelation.of_roles([:coach]) == nil
      assert BoxRelation.of_roles([:guest]) == nil
    end
  end

  describe "apply_to/2" do
    test "keeps staff roles and swaps the client roles" do
      assert BoxRelation.apply_to([:coach, :member], :athlete) == [:coach, :athlete]
      assert BoxRelation.apply_to([:athlete], :both) == [:member, :athlete]
    end

    test "a guest given a relation is no longer only a guest" do
      assert BoxRelation.apply_to([:guest], :member) == [:member]
    end
  end

  describe "may_book?/1" do
    test "an online athlete only books no classes" do
      refute BoxRelation.may_book?([:athlete])
      assert BoxRelation.may_book?([:member, :athlete])
      assert BoxRelation.may_book?([:member])
    end

    test "staff and people with no client role are left to the other checks" do
      assert BoxRelation.may_book?([:coach, :athlete])
      assert BoxRelation.may_book?([:guest])
      assert BoxRelation.may_book?([])
    end
  end

  describe "may_book_appointments?/1" do
    test "ADR-980: an online athlete only books no appointments, like classes" do
      refute BoxRelation.may_book_appointments?([:athlete])
      assert BoxRelation.may_book_appointments?([:member, :athlete])
      assert BoxRelation.may_book_appointments?([:member])
      assert BoxRelation.may_book_appointments?([:coach, :athlete])
      assert BoxRelation.may_book_appointments?([])
    end
  end

  describe "of_packages/1" do
    test "classes give a member, online programming an athlete, both together both" do
      assert BoxRelation.of_packages([[:member]]) == :member
      assert BoxRelation.of_packages([[:athlete]]) == :athlete
      assert BoxRelation.of_packages([[:member], [:athlete]]) == :both
      assert BoxRelation.of_packages([[:member, :athlete]]) == :both
    end

    test "no package, or packages that give neither, keep the last relation" do
      assert BoxRelation.of_packages([]) == nil
      assert BoxRelation.of_packages([[]]) == nil
    end
  end

  describe "covered?/2" do
    test "a relation the active packages already give applies at once" do
      assert BoxRelation.covered?(:athlete, :both)
      assert BoxRelation.covered?(:member, :member)
      refute BoxRelation.covered?(:both, :member)
      refute BoxRelation.covered?(:athlete, nil)
    end
  end

  test "drops_classes?/2 only when the member side goes" do
    assert BoxRelation.drops_classes?(:both, :athlete)
    assert BoxRelation.drops_classes?(:member, :athlete)
    refute BoxRelation.drops_classes?(:athlete, :both)
    refute BoxRelation.drops_classes?(:both, :member)
  end

  test "parse/1 takes the API's names only" do
    assert BoxRelation.parse("both") == {:ok, :both}
    assert BoxRelation.parse("owner") == {:error, :invalid_box_relation}
  end
end
