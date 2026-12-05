defmodule PaleeWeb.MessageAttachmentsControllerTest do
  @moduledoc """
  ADR-1090: files, photos and locations in messages, live location and
  search, in person conversations and in box threads.
  """

  use PaleeWeb.ConnCase, async: false

  import Palee.TestFixtures

  alias Palee.{Organizations, Repo}
  alias Palee.MessageAttachments.Domain.SearchText
  alias Palee.TestSupport.MemoryObjectStore

  setup %{conn: conn} do
    MemoryObjectStore.start()

    start_supervised!(
      {Oban, Keyword.put(Application.fetch_env!(:palee, Oban), :testing, :manual)}
    )

    %{as: fn user -> put_bearer_token(conn, user) end, ana: user_fixture(), bo: user_fixture()}
  end

  defp send_json(conn, method, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp upload!(ctx, user, purpose, content_type, body, file_name) do
    ctx
    |> upload(user, purpose, content_type, body, file_name)
    |> json_response(200)
    |> Map.fetch!("media")
  end

  defp upload(ctx, user, purpose, content_type, body, file_name) do
    %{"media_id" => id, "upload_url" => url} =
      ctx.as.(user)
      |> send_json(:post, "/api/me/media/uploads", %{
        purpose: purpose,
        content_type: content_type,
        byte_size: byte_size(body),
        file_name: file_name
      })
      |> json_response(200)

    [_, bucket, key] = Regex.run(~r{/upload/(media_\w+)/([^?]+)}, url)
    :ok = MemoryObjectStore.put_object(String.to_existing_atom(bucket), key, body, content_type)

    ctx.as.(user) |> post("/api/me/media/#{id}/complete")
  end

  defp docx do
    {:ok, {_name, zip}} =
      :zip.create(
        ~c"a.docx",
        [{~c"[Content_Types].xml", "<Types/>"}, {~c"word/document.xml", "<w/>"}],
        [:memory]
      )

    zip
  end

  defp conversation!(ctx) do
    ctx.as.(ctx.ana)
    |> send_json(:post, "/api/me/conversations", %{person_id: ctx.bo.id})
    |> json_response(200)
    |> get_in(["conversation", "id"])
  end

  defp say(ctx, user, id, body) do
    ctx.as.(user) |> send_json(:post, "/api/me/conversations/#{id}/messages", body)
  end

  test "the database folds text exactly like the app" do
    sample = "ΆΝΝΑ Ϊϋΐς Crème Brûlée ÑÇ ПРИВЕТ Ёлка ЇІЄҐ wod_21%"
    %{rows: [[folded]]} = Repo.query!("SELECT palee_search_fold($1)", [sample])
    assert folded == SearchText.fold(sample)
  end

  describe "person conversations" do
    test "a file, a photo-less location and text-less messages", ctx do
      id = conversation!(ctx)

      file =
        upload!(
          ctx,
          ctx.ana,
          "message_file",
          "text/csv",
          "name;kg\nΆννα;60\n",
          "Βάρη Ιανουάριος.csv"
        )

      assert %{"status" => "ready", "content_type" => "text/csv"} = file

      message =
        say(ctx, ctx.ana, id, %{
          media_ids: [file["id"]],
          location: %{mode: "pinned", lat: 37.86, lng: 23.75, label: "Box Γλυφάδα"}
        })
        |> json_response(201)
        |> Map.fetch!("message")

      assert message["body"] == ""
      assert message["attachments_status"] == "ready"

      assert [
               %{"kind" => "file", "file_name" => "Βάρη Ιανουάριος.csv", "file_url" => url},
               %{"kind" => "location", "mode" => "pinned", "label" => "Box Γλυφάδα"}
             ] = message["attachments"]

      assert is_binary(url)

      # The other person sees the same attachments.
      [seen] =
        ctx.as.(ctx.bo)
        |> get("/api/me/conversations/#{id}/messages")
        |> json_response(200)
        |> Map.fetch!("messages")

      assert length(seen["attachments"]) == 2

      # Nothing at all is still refused; a stranger's upload is too.
      assert %{"code" => "message_body_required"} =
               say(ctx, ctx.ana, id, %{body: " "}) |> json_response(422)

      other = upload!(ctx, ctx.bo, "message_file", "text/plain", "hello", "a.txt")
      assert say(ctx, ctx.ana, id, %{media_ids: [other["id"]]}) |> json_response(422)

      # An upload goes into one message only.
      assert say(ctx, ctx.ana, id, %{media_ids: [file["id"]]}) |> json_response(422)
    end

    test "Office files pass, other archives and markup do not", ctx do
      id = conversation!(ctx)

      docx_type = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
      doc = upload!(ctx, ctx.ana, "message_file", docx_type, docx(), "Πρόγραμμα.docx")
      assert %{"status" => "ready", "content_type" => ^docx_type} = doc
      assert say(ctx, ctx.ana, id, %{media_ids: [doc["id"]]}) |> json_response(201)

      {:ok, {_name, apk}} =
        :zip.create(~c"a.zip", [{~c"AndroidManifest.xml", "<m/>"}, {~c"classes.dex", "x"}], [
          :memory
        ])

      assert %{"code" => "invalid_media_type"} =
               ctx
               |> upload(ctx.ana, "message_file", docx_type, apk, "a.docx")
               |> json_response(422)

      assert %{"code" => "invalid_media_type"} =
               ctx
               |> upload(ctx.ana, "message_file", "text/plain", "<html><script>", "a.txt")
               |> json_response(422)
    end

    test "a live location moves, then stops; only its author moves it", ctx do
      id = conversation!(ctx)

      message =
        say(ctx, ctx.ana, id, %{location: %{mode: "live", lat: 37.9, lng: 23.7, live_minutes: 15}})
        |> json_response(201)
        |> Map.fetch!("message")

      [%{"live_until" => until}] = message["attachments"]
      assert is_binary(until)
      path = "/api/me/conversations/#{id}/messages/#{message["id"]}/location"

      moved =
        ctx.as.(ctx.ana)
        |> send_json(:put, path, %{lat: 38.0, lng: 23.8, accuracy_m: 9})
        |> json_response(200)

      assert [%{"lat" => 38.0, "lng" => 23.8, "accuracy_m" => 9}] =
               moved["message"]["attachments"]

      assert ctx.as.(ctx.bo) |> send_json(:put, path, %{lat: 1, lng: 1}) |> json_response(404)
      assert ctx.as.(ctx.bo) |> delete(path) |> json_response(404)

      stopped = ctx.as.(ctx.ana) |> delete(path) |> json_response(200)
      [%{"live_until" => ended}] = stopped["message"]["attachments"]
      assert ended < until

      assert %{"code" => "live_location_ended"} =
               ctx.as.(ctx.ana) |> send_json(:put, path, %{lat: 1, lng: 1}) |> json_response(409)

      assert say(ctx, ctx.ana, id, %{location: %{mode: "live", lat: 1, lng: 1, live_minutes: 30}})
             |> json_response(422)
    end

    test "search finds text inside words and file names, newest first, and jumps there", ctx do
      id = conversation!(ctx)
      first = say(ctx, ctx.ana, id, %{body: "Πάμε για Deadlift αύριο;"}) |> json_response(201)
      file = upload!(ctx, ctx.ana, "message_file", "text/plain", "notes", "deadlifts plan.txt")
      say(ctx, ctx.ana, id, %{body: "δες εδώ", media_ids: [file["id"]]}) |> json_response(201)
      for n <- 1..20, do: say(ctx, ctx.ana, id, %{body: "μήνυμα #{n}"}) |> json_response(201)
      say(ctx, ctx.ana, id, %{body: "ΑΎΡΙΟ στις 7, ΔΕΑΔ? όχι: DEADLIFT"}) |> json_response(201)

      page =
        ctx.as.(ctx.bo) |> get("/api/me/conversations/#{id}/search?q=adlif") |> json_response(200)

      assert page["query"] == "adlif"
      assert [newest, by_file, oldest] = page["results"]

      assert [
               %{"text" => "ΑΎΡΙΟ στις 7, ΔΕΑΔ? όχι: DE"},
               %{"text" => "ADLIF", "match" => true} | _
             ] = newest["snippet"]

      assert %{"field" => "attachment", "attachment_kind" => "file"} = by_file
      assert oldest["message_id"] == first["message"]["id"]
      refute oldest["mine"]

      # Accents and case do not matter.
      assert [_] =
               ctx.as.(ctx.bo)
               |> get("/api/me/conversations/#{id}/search?q=αυριο;")
               |> json_response(200)
               |> Map.fetch!("results")

      assert [] =
               ctx.as.(ctx.bo)
               |> get("/api/me/conversations/#{id}/search?q=%25%25")
               |> json_response(200)
               |> Map.fetch!("results")

      assert %{"code" => "search_query_too_short"} =
               ctx.as.(ctx.bo)
               |> get("/api/me/conversations/#{id}/search?q=a")
               |> json_response(422)

      # Around the oldest hit: it and the 15 newer ones, nothing older.
      around =
        ctx.as.(ctx.bo)
        |> get("/api/me/conversations/#{id}/messages?around=#{oldest["message_id"]}")
        |> json_response(200)

      assert List.last(around["messages"])["id"] == oldest["message_id"]
      assert length(around["messages"]) == 16
      assert around["next_cursor"] == nil
      assert is_binary(around["newer_cursor"])

      newer =
        ctx.as.(ctx.bo)
        |> get(
          "/api/me/conversations/#{id}/messages?after=#{URI.encode_www_form(around["newer_cursor"])}"
        )
        |> json_response(200)

      assert length(newer["messages"]) == 7
      assert newer["newer_cursor"] == nil
      assert hd(newer["messages"])["body"] =~ "DEADLIFT"

      # Across all conversations, with the conversations of the results.
      all =
        ctx.as.(ctx.bo) |> get("/api/me/conversations/search?q=deadlift") |> json_response(200)

      assert length(all["results"]) == 3
      assert [%{"id" => ^id}] = all["conversations"]

      # Someone outside the conversation finds nothing.
      stranger = user_fixture()

      assert ctx.as.(stranger)
             |> get("/api/me/conversations/#{id}/search?q=dead")
             |> json_response(404)

      assert [] =
               ctx.as.(stranger)
               |> get("/api/me/conversations/search?q=dead")
               |> json_response(200)
               |> Map.fetch!("results")
    end
  end

  describe "box threads" do
    setup ctx do
      admin = admin_fixture()

      {:ok, organization} =
        Organizations.create_organization(%{
          name: "Attach Gym #{System.unique_integer([:positive])}"
        })

      for {user, role} <- [{admin, :owner}, {ctx.ana, :athlete}] do
        {:ok, _} =
          Organizations.add_membership(%{
            organization_id: organization.id,
            user_id: user.id,
            role: role,
            status: :active,
            joined_at: DateTime.utc_now()
          })
      end

      base = "/api/org/#{organization.slug}/me/threads"

      thread =
        ctx.as.(admin)
        |> post(base, %{context_type: "direct", participant_id: ctx.ana.id})
        |> json_response(200)
        |> Map.fetch!("thread")

      %{admin: admin, path: "#{base}/#{thread["id"]}"}
    end

    test "files, locations, search, live location and paging around a message", ctx do
      file =
        upload!(
          ctx,
          ctx.ana,
          "message_file",
          "application/pdf",
          "%PDF-1.7\n%%EOF",
          "Ιατρική βεβαίωση.pdf"
        )

      sent =
        ctx.as.(ctx.ana)
        |> send_json(:post, "#{ctx.path}/messages", %{
          media_ids: [file["id"]],
          location: %{mode: "live", lat: 37.9, lng: 23.7, live_minutes: 60}
        })
        |> json_response(201)
        |> Map.fetch!("message")

      assert sent["body"] == ""

      assert [%{"kind" => "file", "file_name" => "Ιατρική βεβαίωση.pdf"}, %{"kind" => "location"}] =
               sent["attachments"]

      for n <- 1..20 do
        ctx.as.(ctx.admin)
        |> send_json(:post, "#{ctx.path}/messages", %{body: "γραμμή #{n}"})
        |> json_response(201)
      end

      %{"results" => [hit]} =
        ctx.as.(ctx.admin) |> get("#{ctx.path}/search?q=βεβαιωση") |> json_response(200)

      assert %{"field" => "attachment", "message_id" => message_id, "mine" => false} = hit
      assert message_id == sent["id"]

      %{"messages" => around} =
        ctx.as.(ctx.admin)
        |> get("#{ctx.path}/messages?around_id=#{message_id}")
        |> json_response(200)

      assert length(around) == 16
      assert Enum.any?(around, &(&1["id"] == message_id))

      location = "#{ctx.path}/messages/#{message_id}/location"

      assert ctx.as.(ctx.admin)
             |> send_json(:put, location, %{lat: 1, lng: 1})
             |> json_response(404)

      moved =
        ctx.as.(ctx.ana)
        |> send_json(:put, location, %{lat: 38.1, lng: 23.9})
        |> json_response(200)

      assert [_, %{"lat" => 38.1}] = moved["message"]["attachments"]
      assert ctx.as.(ctx.ana) |> delete(location) |> json_response(200)
    end
  end
end
