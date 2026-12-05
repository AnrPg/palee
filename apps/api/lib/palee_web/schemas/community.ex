defmodule PaleeWeb.Schemas.Community do
  @moduledoc "OpenAPI schemas for clubs, channels and posts (ADR-138)."

  alias OpenApiSpex.{MediaType, RequestBody, Schema}

  @uuid %Schema{type: :string, format: :uuid}
  @datetime %Schema{type: :string, format: :"date-time"}

  def uuid, do: @uuid

  def body(schema),
    do: %RequestBody{required: true, content: %{"application/json" => %MediaType{schema: schema}}}

  def channel do
    %Schema{
      title: "CommunityChannel",
      type: :object,
      properties: %{
        id: @uuid,
        kind: %Schema{
          type: :string,
          enum:
            ~w(announcements wod challenges class_slot season custom member_group general pt_squad)
        },
        name: %Schema{type: :string, nullable: true, description: "Null for built-in channels"},
        description: %Schema{type: :string, nullable: true},
        status: %Schema{
          type: :string,
          enum: ~w(pending active declined),
          description: "A member group waits for staff while pending"
        },
        join_policy: %Schema{type: :string, enum: ~w(open request), nullable: true},
        created_by_id: %Schema{type: :string, format: :uuid, nullable: true},
        admin: %Schema{type: :boolean, description: "You are an admin of this member group"},
        requested: %Schema{type: :boolean, description: "You asked to join this member group"},
        can_moderate: %Schema{type: :boolean},
        can_pin: %Schema{type: :boolean},
        write_policy: %Schema{
          type: :string,
          enum: ~w(staff members participants system_and_members)
        },
        membership: %Schema{type: :string, enum: ~w(everyone opt_in invite)},
        joined: %Schema{type: :boolean, description: "Its posts reach your feed"},
        participant: %Schema{type: :boolean, description: "You are a member of this channel"},
        suggested: %Schema{
          type: :boolean,
          description: "Offered to you (you often book its class) and not joined yet"
        },
        context_type: %Schema{type: :string, nullable: true},
        can_post: %Schema{type: :boolean},
        can_leave: %Schema{type: :boolean, description: "You may join or leave it yourself"}
      },
      required: [:id, :kind, :write_policy, :membership, :joined, :can_post, :can_leave]
    }
  end

  def club do
    %Schema{
      title: "CommunityClub",
      type: :object,
      properties: %{
        id: @uuid,
        organization_id: @uuid,
        organization_slug: %Schema{
          type: :string,
          nullable: true,
          description: "Null for an open club of a gym you can't see"
        },
        organization_name: %Schema{type: :string, nullable: true},
        box_page: %Schema{
          type: :boolean,
          description:
            "ADR-590: a box's club whose box page /b/<slug> is published; the club opens there (tab «Club»)"
        },
        kind: %Schema{type: :string, enum: ~w(gym open member_group pt_squad season)},
        name: %Schema{type: :string},
        description: %Schema{type: :string, nullable: true},
        join_policy: %Schema{type: :string},
        logo_url: %Schema{type: :string, nullable: true},
        primary_color: %Schema{type: :string, nullable: true},
        role: %Schema{type: :string, enum: ~w(member staff)},
        notify_level: %Schema{type: :string, enum: notify_levels()},
        guest_mentions: %Schema{
          type: :boolean,
          description: "ADR-1040: people outside the club may be tagged in its posts"
        },
        channels: %Schema{type: :array, items: channel()}
      },
      required: [
        :id,
        :organization_id,
        :organization_slug,
        :box_page,
        :kind,
        :name,
        :role,
        :notify_level,
        :channels
      ]
    }
  end

  def clubs_response do
    %Schema{
      title: "CommunityClubsResponse",
      type: :object,
      properties: %{clubs: %Schema{type: :array, items: club()}},
      required: [:clubs]
    }
  end

  def notify_request do
    %Schema{
      title: "CommunityNotifyLevelRequest",
      type: :object,
      properties: %{notify_level: %Schema{type: :string, enum: notify_levels()}},
      required: [:notify_level]
    }
  end

  def notify_response do
    %Schema{
      title: "CommunityNotifyLevelResponse",
      type: :object,
      properties: %{club_id: @uuid, notify_level: %Schema{type: :string, enum: notify_levels()}},
      required: [:club_id, :notify_level]
    }
  end

  def guest_mentions_request do
    %Schema{
      title: "CommunityGuestMentionsRequest",
      type: :object,
      properties: %{guest_mentions: %Schema{type: :boolean}},
      required: [:guest_mentions]
    }
  end

  def guest_mentions_response do
    %Schema{
      title: "CommunityGuestMentionsResponse",
      type: :object,
      properties: %{club_id: @uuid, guest_mentions: %Schema{type: :boolean}},
      required: [:club_id, :guest_mentions]
    }
  end

  def channel_membership_response do
    %Schema{
      title: "CommunityChannelMembershipResponse",
      type: :object,
      properties: %{channel_id: @uuid, joined: %Schema{type: :boolean}},
      required: [:channel_id, :joined]
    }
  end

  def datetime, do: @datetime

  def attachment_types, do: Palee.Community.attachment_types()

  def post do
    %Schema{
      title: "CommunityPost",
      type: :object,
      description:
        "A club post (origin club: club and channel set; channel null on a box's public post seen from outside the club) or a profile post (origin profile: no club)",
      properties: %{
        id: @uuid,
        origin: %Schema{type: :string, enum: ~w(club profile)},
        audience: %Schema{type: :string, enum: ~w(club_channel followers public)},
        club: %Schema{
          type: :object,
          nullable: true,
          properties: %{
            id: @uuid,
            kind: %Schema{type: :string},
            name: %Schema{type: :string},
            organization_slug: %Schema{type: :string, nullable: true},
            logo_url: %Schema{type: :string, nullable: true},
            primary_color: %Schema{type: :string, nullable: true}
          },
          required: [:id, :name]
        },
        channel: %Schema{
          type: :object,
          nullable: true,
          properties: %{
            id: @uuid,
            kind: %Schema{type: :string, nullable: true},
            name: %Schema{type: :string, nullable: true}
          },
          required: [:id]
        },
        author: author(),
        body: %Schema{type: :string, nullable: true},
        attachment_type: %Schema{type: :string, enum: attachment_types(), nullable: true},
        attachment_id: %Schema{type: :string, format: :uuid, nullable: true},
        attachment: %Schema{
          type: :object,
          nullable: true,
          additionalProperties: true,
          description:
            "What the attached journal entry showed when it was shared: title, workout_type, scale_level_slug, occurred_at, duration_seconds, section_scores; for a PR title, score, unit, occurred_on"
        },
        event: %{
          PaleeWeb.Schemas.CommunityEvents.event()
          | title: "CommunityPostEvent",
            nullable: true,
            description:
              "The event as you see it now, when the post is an event card (attachment_type event)"
        },
        product: PaleeWeb.Schemas.Shop.product_card(),
        media: %Schema{
          type: :array,
          items: PaleeWeb.Schemas.Media.post_media(),
          description:
            "Up to twenty photos, videos and GIFs in any mix, in order (ADR-157, ADR-1070)"
        },
        media_status: %Schema{
          type: :string,
          enum: Palee.Community.post_media_statuses(),
          description:
            "ready for everyone; otherwise only the author (and moderators) get the post: processing («επεξεργάζεται») or failed"
        },
        mentions: %{
          PaleeWeb.Schemas.Mentions.mentions()
          | description:
              "What each @token in the body stands for today (ADR-1040); empty without tokens"
        },
        pinned: %Schema{type: :boolean},
        hidden: %Schema{type: :boolean},
        kudos_count: %Schema{type: :integer},
        comment_count: %Schema{type: :integer},
        kudos_by_me: %Schema{type: :boolean},
        can_delete: %Schema{type: :boolean},
        can_moderate: %Schema{type: :boolean},
        can_pin: %Schema{type: :boolean},
        can_report: %Schema{type: :boolean},
        inserted_at: @datetime
      },
      required: [
        :id,
        :origin,
        :audience,
        :club,
        :channel,
        :author,
        :media,
        :media_status,
        :pinned,
        :hidden,
        :kudos_count,
        :comment_count,
        :kudos_by_me,
        :can_delete,
        :can_moderate,
        :can_pin,
        :inserted_at
      ]
    }
  end

  def author do
    %Schema{
      title: "CommunityAuthor",
      type: :object,
      properties: %{
        id: %Schema{
          type: :string,
          format: :uuid,
          description: "The nil UUID for an `anonymous` author"
        },
        nickname: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true},
        coach_badge: PaleeWeb.Schemas.Social.coach_badge(),
        anonymous: %Schema{
          type: :boolean,
          description:
            "ADR-1040: a private account seen by a guest of the post; show «Μέλος του club»"
        }
      },
      required: [:id]
    }
  end

  def feed_response do
    %Schema{
      title: "CommunityFeedPage",
      type: :object,
      properties: %{
        pinned: %Schema{type: :array, items: post()},
        posts: %Schema{type: :array, items: post()},
        next_cursor: %Schema{type: :string, nullable: true}
      },
      required: [:pinned, :posts]
    }
  end

  def post_response do
    %Schema{
      title: "CommunityPostResponse",
      type: :object,
      properties: %{post: post()},
      required: [:post]
    }
  end

  @doc "ADR-1040: one post, and for a guest of it the club's card."
  def post_show_response do
    %Schema{
      title: "CommunityPostShowResponse",
      type: :object,
      properties: %{
        post: post(),
        guest: %Schema{
          type: :boolean,
          description:
            "You read it because you were tagged in it, from outside the club (30 days)"
        },
        club: %Schema{
          type: :object,
          nullable: true,
          description: "For a guest: what the club already shows publicly",
          required: [:id, :kind, :name],
          properties: %{
            id: @uuid,
            kind: %Schema{type: :string},
            name: %Schema{type: :string},
            description: %Schema{type: :string, nullable: true},
            join_policy: %Schema{type: :string, nullable: true},
            box: %Schema{
              type: :object,
              nullable: true,
              required: [:organization_id, :slug, :name],
              properties: %{
                organization_id: @uuid,
                slug: %Schema{type: :string},
                name: %Schema{type: :string},
                logo_url: %Schema{type: :string, nullable: true},
                provider_kind: %Schema{type: :string, nullable: true}
              }
            }
          }
        }
      },
      required: [:post, :guest, :club]
    }
  end

  def create_post_request do
    %Schema{
      title: "CommunityPostCreateRequest",
      type: :object,
      properties: %{
        channel_id: @uuid,
        audience: %Schema{
          type: :string,
          enum: ~w(club_channel public),
          description:
            "public (staff only) also shows the post on the box page and to its followers"
        },
        body: %Schema{type: :string, maxLength: 5000},
        attachment_type: %Schema{
          type: :string,
          enum: Palee.Community.shareable_attachment_types()
        },
        attachment_id: @uuid,
        media_ids: media_ids(),
        client_operation_id: %Schema{type: :string, maxLength: 120}
      },
      required: [:channel_id]
    }
  end

  @doc "ADR-157: the uploads a new post carries, in order."
  def media_ids do
    %Schema{
      type: :array,
      maxItems: Palee.Community.max_post_media(),
      items: %Schema{
        type: :string,
        pattern:
          ~S"^([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}|giphy:[A-Za-z0-9]{1,64}|klipy:[A-Za-z0-9][A-Za-z0-9_-]{0,127})$",
        description:
          "An upload's id, or a GIF from a library capabilities offer (gif_libraries): giphy:<id> or klipy:<slug>"
      },
      description:
        "Your uploads (POST /api/me/media/uploads), in order: up to twenty photos, videos and GIFs in any mix. They may still be processing."
    }
  end

  def flag_request(name) do
    %Schema{
      title: "CommunityPost#{Macro.camelize(Atom.to_string(name))}Request",
      type: :object,
      properties: %{name => %Schema{type: :boolean}},
      required: [name]
    }
  end

  def comment do
    %Schema{
      title: "CommunityComment",
      type: :object,
      properties: %{
        id: @uuid,
        post_id: @uuid,
        author: author(),
        body: %Schema{type: :string},
        mentions: PaleeWeb.Schemas.Mentions.mentions(),
        inserted_at: @datetime,
        hidden: %Schema{type: :boolean},
        can_delete: %Schema{type: :boolean},
        can_moderate: %Schema{type: :boolean},
        can_report: %Schema{type: :boolean}
      },
      required: [:id, :post_id, :author, :body, :inserted_at, :can_delete]
    }
  end

  def comments_response do
    %Schema{
      title: "CommunityCommentsResponse",
      type: :object,
      properties: %{comments: %Schema{type: :array, items: comment()}},
      required: [:comments]
    }
  end

  def comment_response do
    %Schema{
      title: "CommunityCommentResponse",
      type: :object,
      properties: %{comment: comment()},
      required: [:comment]
    }
  end

  def comment_request do
    %Schema{
      title: "CommunityCommentRequest",
      type: :object,
      properties: %{body: %Schema{type: :string, minLength: 1, maxLength: 2000}},
      required: [:body]
    }
  end

  defp notify_levels, do: Palee.Community.notify_level_options()

  def wod_today_response do
    entry = %Schema{
      title: "WodLeaderboardEntry",
      type: :object,
      properties: %{
        rank: %Schema{
          type: :integer,
          nullable: true,
          description: "Null on a member's own variant (ADR-785), listed after the ranks"
        },
        variant: %Schema{
          type: :boolean,
          description: "ADR-785: the member did their own «Παραλλαγή» of this WOD"
        },
        user_id: @uuid,
        nickname: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true},
        scale_level_slug: %Schema{type: :string, nullable: true},
        value: %Schema{type: :string, nullable: true},
        unit: %Schema{type: :string, nullable: true},
        me: %Schema{type: :boolean},
        part_of_time: %Schema{
          type: :object,
          nullable: true,
          description:
            "ADR-549: the result ran only part of its clock (stopped early or a shorter clock): ran and planned ms",
          properties: %{ran_ms: %Schema{type: :integer}, planned_ms: %Schema{type: :integer}},
          required: [:ran_ms, :planned_ms]
        },
        opted_in: %Schema{
          type: :boolean,
          description: "False only on your own row before you opt in to leaderboards"
        }
      },
      required: [:rank, :user_id, :me, :opted_in]
    }

    # ADR-746: one WOD of the day; the card is the first, `more` the rest.
    wod = %{
      workout: %Schema{
        type: :object,
        nullable: true,
        properties: %{
          id: @uuid,
          title: %Schema{type: :string},
          type: %Schema{type: :string, nullable: true}
        },
        required: [:id, :title]
      },
      classes: %Schema{
        type: :array,
        items: %Schema{
          type: :object,
          properties: %{id: @uuid, scheduled_at: @datetime},
          required: [:id, :scheduled_at]
        }
      },
      score: %Schema{
        type: :object,
        nullable: true,
        properties: %{
          id: %Schema{type: :string},
          name: %Schema{type: :string, nullable: true},
          score_type: %Schema{type: :string},
          unit: %Schema{type: :string, nullable: true}
        },
        required: [:id, :score_type]
      },
      leaderboard: %Schema{type: :array, items: entry},
      logged_by_me: %Schema{type: :boolean}
    }

    %Schema{
      title: "WodTodayCard",
      type: :object,
      properties:
        Map.merge(wod, %{
          date: %Schema{type: :string, format: :date},
          channel_id: %Schema{type: :string, format: :uuid, nullable: true},
          more: %Schema{
            type: :array,
            description: "ADR-746: the day's other class WODs, each its own card.",
            items: %Schema{
              type: :object,
              properties: wod,
              required: [:classes, :leaderboard, :logged_by_me]
            }
          }
        }),
      required: [:date, :classes, :leaderboard, :logged_by_me]
    }
  end
end
