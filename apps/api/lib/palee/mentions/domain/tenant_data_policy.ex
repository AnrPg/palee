defmodule Palee.Mentions.Domain.TenantDataPolicy do
  @moduledoc """
  @mentions tenant data retention and purge policy (ADR-117, ADR-1040).

  The mentions in a box's texts (club posts and comments, events, group
  chats, staff notes) go with the box; a person's own texts' mentions are
  personal and never part of a box's data.
  """

  alias Palee.TenantData.Domain.RetentionReview

  @policy RetentionReview.normalize!(%{
            context: "mentions",
            purge_order: 14,
            disposition: :purge,
            basis:
              "Who was tagged in a box's posts, comments, events, chats and staff notes is social and operational data with no retention obligation; it goes with the texts it is in.",
            tables: [%{table: "mentions"}]
          })

  def policy, do: @policy
end
