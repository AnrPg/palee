defmodule Palee.MessageAttachments.Domain.AttachmentPolicyTest do
  use ExUnit.Case, async: true

  alias Palee.MessageAttachments.Domain.AttachmentPolicy, as: Policy

  @now ~U[2026-12-05 18:00:00Z]

  test "compose/2 takes up to 10 known pieces" do
    assert :ok = Policy.compose(["image", "video", "gif", "file"], 1)
    assert :ok = Policy.compose(List.duplicate("image", 10), 0)
    assert {:error, :too_many_attachments} = Policy.compose(List.duplicate("image", 10), 1)
    assert {:error, :invalid_attachments} = Policy.compose(["audio"], 0)
    assert {:error, :invalid_attachments} = Policy.compose(["image"], 2)
  end

  test "body/3 may be empty only with attachments" do
    assert {:ok, ""} = Policy.body(nil, true, 10)
    assert {:ok, ""} = Policy.body("  ", true, 10)
    assert {:ok, "hi"} = Policy.body(" hi ", false, 10)
    assert {:error, :invalid_body} = Policy.body("  ", false, 10)
    assert {:error, :body_too_long} = Policy.body("12345678901", true, 10)
  end

  describe "location/2" do
    test "a current position or a pinned point, with a clean label" do
      assert {:ok, entry} =
               Policy.location(
                 %{
                   "mode" => "pinned",
                   "lat" => 37.9838,
                   "lng" => "23.7275",
                   "label" => " CrossFit​  Αθήνα ",
                   "accuracy_m" => 12.4
                 },
                 @now
               )

      assert %{
               "kind" => "location",
               "mode" => "pinned",
               "lat" => 37.9838,
               "lng" => 23.7275,
               "accuracy_m" => 12,
               "live_until" => nil
             } = entry

      assert entry["label"] == "CrossFit Αθήνα"
    end

    test "a live location for 15 minutes, an hour or 8 hours" do
      for minutes <- [15, 60, 480] do
        assert {:ok, %{"live_until" => until}} =
                 Policy.location(
                   %{"mode" => "live", "lat" => 1, "lng" => 2, "live_minutes" => minutes},
                   @now
                 )

        assert until == DateTime.to_iso8601(DateTime.add(@now, minutes * 60, :second))
      end

      assert {:error, :invalid_message_location} =
               Policy.location(
                 %{"mode" => "live", "lat" => 1, "lng" => 2, "live_minutes" => 30},
                 @now
               )

      assert {:error, :invalid_message_location} =
               Policy.location(%{"mode" => "live", "lat" => 1, "lng" => 2}, @now)
    end

    test "refuses what is off the map" do
      for params <- [
            %{"mode" => "current", "lat" => 91, "lng" => 0},
            %{"mode" => "current", "lat" => 0, "lng" => -181},
            %{"mode" => "current", "lat" => "x", "lng" => 0},
            %{"mode" => "here", "lat" => 0, "lng" => 0},
            %{"mode" => "current", "lat" => 0, "lng" => 0, "label" => String.duplicate("a", 121)}
          ] do
        assert {:error, :invalid_message_location} = Policy.location(params, @now)
      end
    end
  end

  describe "live locations" do
    setup do
      {:ok, live} =
        Policy.location(%{"mode" => "live", "lat" => 1, "lng" => 2, "live_minutes" => 15}, @now)

      %{live: live}
    end

    test "move/3 takes the newest fix while it is shared", %{live: live} do
      later = DateTime.add(@now, 60, :second)

      assert {:ok, %{"lat" => 1.5, "lng" => 2.5}} =
               Policy.move(live, %{"lat" => 1.5, "lng" => 2.5}, later)

      ended = DateTime.add(@now, 16 * 60, :second)

      assert {:error, :live_location_ended} =
               Policy.move(live, %{"lat" => 1.5, "lng" => 2.5}, ended)

      assert {:error, :invalid_message_location} =
               Policy.move(live, %{"lat" => 100, "lng" => 2}, later)
    end

    test "stop/2 ends it now and twice is fine", %{live: live} do
      later = DateTime.add(@now, 60, :second)
      stopped = Policy.stop(live, later)
      refute Policy.live?(stopped, later)
      assert Policy.stop(stopped, DateTime.add(later, 1, :second)) == stopped
    end

    test "live_entry/1 and put_live/2", %{live: live} do
      entries = [%{"kind" => "image", "id" => "a"}, live]
      assert Policy.live_entry(entries) == live
      moved = %{live | "lat" => 9.0}
      assert [_, ^moved] = Policy.put_live(entries, moved)
    end
  end

  test "status/1 follows the uploads" do
    assert Policy.status([]) == "ready"
    assert Policy.status([%{"status" => "ready"}, %{"kind" => "location"}]) == "ready"
    assert Policy.status([%{"status" => "processing"}, %{"status" => "rejected"}]) == "processing"
    assert Policy.status([%{"status" => "ready"}, %{"status" => "missing"}]) == "failed"
  end

  test "searchable_text/1 holds file and place names" do
    entries = [
      %{"kind" => "file", "file_name" => "Πρόγραμμα.pdf"},
      %{"kind" => "image", "file_name" => "IMG_1.jpg"},
      %{"kind" => "location", "label" => "Box Γλυφάδα"}
    ]

    assert Policy.searchable_text(entries) == "Πρόγραμμα.pdf Box Γλυφάδα"
  end

  test "upload_ids/1 keeps the order of uploads only" do
    assert Policy.upload_ids([
             %{"kind" => "file", "id" => "b"},
             %{"kind" => "location"},
             %{"kind" => "image", "id" => "a"}
           ]) ==
             ["b", "a"]
  end
end
