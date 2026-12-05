defmodule Palee.Community.Domain.PostMediaRefTest do
  @moduledoc "ADR-1070: a post's media item is an upload or a GIF from a library."

  use ExUnit.Case, async: true

  alias Palee.Community.Domain.PostMediaRef

  test "an upload is its UUID, a GIPHY GIF is giphy:<id>" do
    id = Ecto.UUID.generate()
    assert {:ok, {:upload, ^id}} = PostMediaRef.parse(id)
    assert {:ok, {:upload, ^id}} = PostMediaRef.parse(String.upcase(id))

    assert {:ok, {:external, "giphy", "3o7TKSjRrfIPjeiVyM"}} =
             PostMediaRef.parse("giphy:3o7TKSjRrfIPjeiVyM")

    assert PostMediaRef.encode({:external, "giphy", "abc"}) == "giphy:abc"
    assert PostMediaRef.encode({:upload, id}) == id
  end

  test "a KLIPY GIF is klipy:<slug>" do
    assert {:ok, {:external, "klipy", "hello-hi-662"}} = PostMediaRef.parse("klipy:hello-hi-662")
    assert {:ok, {:external, "klipy", "a_b-1"}} = PostMediaRef.parse("klipy:a_b-1")
    assert PostMediaRef.kind({:external, "klipy", "x"}) == "gif"

    for value <- ["klipy:", "klipy:-lead", "klipy:a/b", "klipy:" <> String.duplicate("a", 129)] do
      assert {:error, :invalid_media} = PostMediaRef.parse(value)
    end
  end

  test "anything else is refused" do
    for value <- [
          "giphy:",
          "giphy:a/b",
          "giphy:" <> String.duplicate("a", 65),
          "tenor:abc",
          "abc",
          "",
          nil,
          1
        ] do
      assert {:error, :invalid_media} = PostMediaRef.parse(value)
    end
  end

  test "a GIPHY GIF is a ready gif with no stored object" do
    ref = {:external, "giphy", "abc"}
    assert PostMediaRef.kind(ref) == "gif"

    assert %{
             "id" => "giphy:abc",
             "kind" => "gif",
             "status" => "ready",
             "source" => "giphy",
             "external_id" => "abc"
           } =
             entry = PostMediaRef.entry(ref)

    assert PostMediaRef.external_entry?(entry)
    refute PostMediaRef.external_entry?(%{"id" => Ecto.UUID.generate(), "kind" => "image"})
    assert PostMediaRef.providers() == ["giphy", "klipy"]
  end
end
