defmodule Palee.Notifications.Domain.NotificationPeopleTest do
  use ExUnit.Case, async: true

  alias Palee.Notifications.Domain.NotificationPeople

  @me "00000000-0000-0000-0000-000000000001"
  @maria "00000000-0000-0000-0000-00000000000a"
  @nikos "00000000-0000-0000-0000-00000000000b"
  @eleni "00000000-0000-0000-0000-00000000000c"
  @olga "00000000-0000-0000-0000-00000000000d"

  test "the person a notification is about, by its payload's person key" do
    assert NotificationPeople.ids(%{"follower_id" => @maria}, @me) == [@maria]
    assert NotificationPeople.ids(%{member_user_id: @nikos}, @me) == [@nikos]
    # A booking names the member who booked as user_id.
    assert NotificationPeople.ids(%{"user_id" => @maria, "slot_id" => "s"}, @me) == [@maria]
  end

  test "the recipient is never their own subject, and nobody means no photo" do
    assert NotificationPeople.ids(%{"user_id" => @me}, @me) == []
    assert NotificationPeople.ids(%{"slot_id" => "s", "count" => 3}, @me) == []
    assert NotificationPeople.ids(nil, @me) == []
    # The first person key that is not me wins.
    assert NotificationPeople.ids(%{"author_id" => @me, "user_id" => @nikos}, @me) == [@nikos]
  end

  test "a stack shows up to three different people, newest first" do
    payloads =
      Enum.map([@maria, @maria, @nikos, @eleni, @olga], &%{"user_id" => &1})

    assert NotificationPeople.stack_ids(payloads, @me) == [@maria, @nikos, @eleni]
  end
end
