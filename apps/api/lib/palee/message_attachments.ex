defmodule Palee.MessageAttachments do
  @moduledoc """
  ADR-1090: what messages carry besides text (photos, videos, GIFs, files,
  a location) and how messages are searched. Shared by person
  conversations (`Palee.Conversations`) and box threads (`Palee.Messaging`);
  pure rules only, the stores keep the rows.
  """

  alias Palee.MessageAttachments.Domain.{AttachmentPolicy, SearchText}

  defdelegate max_items(), to: AttachmentPolicy
  defdelegate upload_kinds(), to: AttachmentPolicy
  defdelegate location_modes(), to: AttachmentPolicy
  defdelegate live_minutes(), to: AttachmentPolicy
  defdelegate compose(kinds, locations), to: AttachmentPolicy
  defdelegate body(body, has_attachments?, max), to: AttachmentPolicy
  defdelegate location(params, now), to: AttachmentPolicy
  defdelegate live?(entry, now), to: AttachmentPolicy
  defdelegate live_entry(entries), to: AttachmentPolicy
  defdelegate move(entry, params, now), to: AttachmentPolicy
  defdelegate stop(entry, now), to: AttachmentPolicy
  defdelegate put_live(entries, live), to: AttachmentPolicy
  defdelegate status(entries), to: AttachmentPolicy
  defdelegate searchable_text(entries), to: AttachmentPolicy
  defdelegate upload_ids(entries), to: AttachmentPolicy

  defdelegate fold(text), to: SearchText
  defdelegate fold_table(), to: SearchText
  defdelegate normalize_query(query), to: SearchText
  defdelegate like_pattern(query), to: SearchText
  defdelegate snippet(text, query), to: SearchText
end
