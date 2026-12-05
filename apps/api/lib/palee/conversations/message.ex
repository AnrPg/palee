defmodule Palee.Conversations.Message do
  @moduledoc "One immutable message of a person conversation (ADR-193 §3)."

  use Ecto.Schema
  import Ecto.Changeset

  alias Palee.Conversations.Domain.ConversationPolicy

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "person_messages" do
    field :conversation_id, :binary_id
    field :user_a_id, :binary_id
    field :user_b_id, :binary_id
    field :author_id, :binary_id
    field :body, :string
    field :client_operation_id, :binary_id
    # ADR-1090: uploads and a location (a snapshot), their state, and the
    # names search finds. The database generates `search_text` from both.
    field :attachments, {:array, :map}, default: []
    field :attachments_status, :string, default: "ready"
    field :attachments_text, :string, default: ""
    field :search_text, :string, writable: :never, load_in_query: false

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @required ~w(conversation_id user_a_id user_b_id author_id)a
  @attachment_fields ~w(attachments attachments_status attachments_text)a

  def changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, [:client_operation_id, :body | @required ++ @attachment_fields],
      empty_values: [nil]
    )
    |> validate_required(@required)
    |> validate_body()
    |> validate_length(:body, max: ConversationPolicy.body_max())
    |> unique_constraint([:author_id, :client_operation_id],
      name: :person_messages_client_operation_index
    )
  end

  @doc "ADR-1090: the only change a message ever takes, its attachments."
  def attachments_changeset(message, attrs) do
    message
    |> cast(attrs, @attachment_fields)
    |> validate_inclusion(:attachments_status, ~w(ready processing failed))
  end

  # Text, or attachments, or both (ADR-1090).
  defp validate_body(changeset) do
    body = get_field(changeset, :body) || ""

    if body == "" and get_field(changeset, :attachments) in [nil, []],
      do: add_error(changeset, :body, "can't be blank"),
      else: put_change(changeset, :body, body)
  end
end
