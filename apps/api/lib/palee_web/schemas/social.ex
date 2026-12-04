defmodule PaleeWeb.Schemas.Social do
  @moduledoc "OpenAPI schemas for the public box page, follows and profile posts (ADR-142)."

  alias PaleeWeb.Schemas.Community
  alias OpenApiSpex.Schema

  @uuid %Schema{type: :string, format: :uuid}
  @datetime %Schema{type: :string, format: :"date-time"}
  @strings %Schema{type: :array, items: %Schema{type: :string}}

  def uuid, do: @uuid
  def datetime, do: @datetime
  def body(schema), do: Community.body(schema)

  # Public box page ------------------------------------------------------------

  def box do
    %Schema{
      title: "PublicBox",
      type: :object,
      properties: %{
        organization_id: @uuid,
        slug: %Schema{type: :string, description: "Canonical slug; redirect when it differs"},
        name: %Schema{type: :string},
        logo_url: %Schema{type: :string, nullable: true},
        primary_color: %Schema{type: :string, nullable: true},
        provider_kind: %Schema{
          type: :string,
          enum: ~w(gym coach),
          description: "ADR-170: a box or an independent coach"
        }
      },
      required: [:organization_id, :slug, :name]
    }
  end

  @member_count %Schema{
    type: :integer,
    minimum: 0,
    nullable: true,
    description:
      "ADR-890: how many clients the business has (box members of a box; every client of an independent coach). Null unless the business chose to show it."
  }

  defp photo do
    %Schema{
      title: "PublicBoxPhoto",
      type: :object,
      properties: %{
        id: @uuid,
        url: %Schema{type: :string},
        width: %Schema{type: :integer, nullable: true},
        height: %Schema{type: :integer, nullable: true}
      },
      required: [:id, :url]
    }
  end

  defp profile do
    %Schema{
      title: "PublicBoxProfile",
      type: :object,
      description: "The published snapshot only; never the draft",
      properties: %{
        about: %Schema{type: :string, nullable: true},
        disciplines: @strings,
        audiences: @strings,
        amenities: @strings,
        services: @strings,
        languages: @strings,
        cover: %Schema{allOf: [photo()], nullable: true},
        photos: %Schema{type: :array, items: photo()},
        coaches: %Schema{type: :array, items: coach()}
      },
      required: [:disciplines, :audiences, :amenities, :services, :languages, :photos, :coaches]
    }
  end

  defp coach do
    %Schema{
      title: "PublicBoxCoach",
      type: :object,
      description: "A coach the owner shows, with what they teach in the coming weeks",
      properties: %{
        id: @uuid,
        nickname: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true},
        bio: %Schema{
          type: :string,
          nullable: true,
          description: "ADR-641: «Λίγα λόγια», only when the coach's account is public"
        },
        class_types: @strings
      },
      required: [:id, :class_types]
    }
  end

  defp location do
    %Schema{
      title: "PublicBoxLocation",
      type: :object,
      properties: %{
        id: @uuid,
        name: %Schema{type: :string},
        address: %Schema{type: :string, nullable: true},
        neighbourhood: %Schema{type: :string, nullable: true},
        city: %Schema{type: :string, nullable: true},
        country_code: %Schema{type: :string, nullable: true},
        latitude: %Schema{type: :number, nullable: true},
        longitude: %Schema{type: :number, nullable: true},
        opening_hours: %Schema{
          type: :array,
          items: %Schema{type: :object, additionalProperties: true},
          nullable: true,
          description: "Weekly spans: weekday (1 = Monday), opens, closes"
        },
        accessibility: %Schema{type: :array, items: %Schema{type: :string}, nullable: true}
      },
      required: [:id, :name]
    }
  end

  def box_response do
    %Schema{
      title: "PublicBoxResponse",
      type: :object,
      properties: %{
        box: box(),
        profile: profile(),
        published_at: %Schema{type: :string, format: :"date-time", nullable: true},
        followers_count: %Schema{
          type: :integer,
          nullable: true,
          description:
            "ADR-1011: null unless the business shows how many people follow it (follows show_member_count until set)"
        },
        member_count: @member_count,
        joining: %Schema{
          type: :object,
          description:
            "Where «Γίνε μέλος» leads for a non-member: packages, else the member join link, else a message",
          properties: %{
            packages: %Schema{
              type: :boolean,
              description: "The box lists packages people can buy or ask for"
            },
            join_link: %Schema{type: :boolean, description: "The member join link is on"}
          },
          required: [:packages, :join_link]
        },
        time_zone: %Schema{
          type: :string,
          description: "ADR-179: the gym's IANA zone; its classes show on this clock"
        },
        locations: %Schema{type: :array, items: location()},
        open_clubs: %Schema{
          type: :array,
          description: "The box's open clubs (ADR-143, board 7 Q6)",
          items: PaleeWeb.Schemas.CommunityGroups.open_club()
        },
        rooms: %Schema{
          type: :array,
          description: "ADR-290: rooms with the photos their staff put on the public page",
          items: %Schema{
            type: :object,
            properties: %{
              id: %Schema{type: :string, format: :uuid},
              name: %Schema{type: :string},
              description: %Schema{type: :string, nullable: true},
              photos: %Schema{
                type: :array,
                items: %Schema{
                  type: :object,
                  properties: %{
                    id: %Schema{type: :string, format: :uuid},
                    url: %Schema{type: :string, nullable: true},
                    width: %Schema{type: :integer, nullable: true},
                    height: %Schema{type: :integer, nullable: true},
                    caption: %Schema{type: :string, nullable: true}
                  },
                  required: [:id]
                }
              }
            },
            required: [:id, :name, :photos]
          }
        }
      },
      required: [:box, :profile, :followers_count, :joining, :locations, :open_clubs, :rooms]
    }
  end

  def schedule_response do
    slot = %Schema{
      title: "PublicBoxClass",
      type: :object,
      properties: %{
        id: @uuid,
        name: %Schema{type: :string},
        scheduled_at: @datetime,
        duration_minutes: %Schema{type: :integer, nullable: true},
        capacity: %Schema{type: :integer, nullable: true},
        spots_remaining: %Schema{type: :integer, nullable: true},
        location_id: %Schema{type: :string, format: :uuid, nullable: true},
        trial_seats: %Schema{
          type: :integer,
          nullable: true,
          description: "Trial seats left (ADR-144); null when the class takes no trials"
        },
        coach: %Schema{allOf: [person_ref()], nullable: true},
        class_type: %Schema{
          type: :object,
          nullable: true,
          properties: %{
            id: @uuid,
            name: %Schema{type: :string},
            levels: %Schema{
              type: :array,
              items: %Schema{type: :string, enum: Palee.Scheduling.class_levels()},
              description: "Levels the class suits; empty means all levels (ADR-490)"
            },
            audiences: @strings
          },
          required: [:audiences, :id, :levels, :name]
        }
      },
      required: [:id, :name, :scheduled_at]
    }

    %Schema{
      title: "PublicBoxScheduleResponse",
      type: :object,
      properties: %{
        box: box(),
        start_at: @datetime,
        end_at: @datetime,
        time_zone: %Schema{
          type: :string,
          description: "ADR-179: the gym's IANA zone; the classes show on this clock"
        },
        trial_offer: PaleeWeb.Schemas.Trials.offer(),
        slots: %Schema{type: :array, items: slot}
      },
      required: [:box, :start_at, :end_at, :time_zone, :slots]
    }
  end

  def posts_response do
    %Schema{
      title: "PublicBoxPostsResponse",
      type: :object,
      properties: %{
        box: box(),
        posts: %Schema{type: :array, items: Community.post()},
        next_cursor: %Schema{type: :string, nullable: true}
      },
      required: [:box, :posts]
    }
  end

  # Follows ---------------------------------------------------------------------

  defp target_type, do: %Schema{type: :string, enum: ~w(user organization club)}

  def status, do: %Schema{type: :string, enum: ~w(none requested active)}

  @doc "ADR-871: «Ανεξάρτητος coach» and «Coach στο <box>» beside a name; null for anyone else."
  def coach_badge do
    %Schema{
      title: "CoachBadge",
      type: :object,
      nullable: true,
      properties: %{
        independent: %Schema{type: :boolean, description: "Owns an independent coach's practice"},
        coach_at: %Schema{
          type: :array,
          items: %Schema{type: :string},
          description: "Names of the published boxes they coach at"
        }
      },
      required: [:coach_at, :independent]
    }
  end

  @doc "ADR-638: where the viewer stands with a box, for «Γίνε μέλος» beside «Ακολούθησε»."
  def join_status,
    do: %Schema{
      type: :string,
      enum: Palee.Organizations.Domain.JoinRequestPolicy.viewer_statuses(),
      description:
        "none: may join; requested: their request waits; member or staff: no «Γίνε μέλος»"
    }

  def follow_request do
    %Schema{
      title: "FollowRequest",
      type: :object,
      properties: %{target_type: target_type(), target_id: @uuid},
      required: [:target_type, :target_id]
    }
  end

  def follow_status_response do
    %Schema{
      title: "FollowStatusResponse",
      type: :object,
      properties: %{status: status()},
      required: [:status]
    }
  end

  defp person_ref do
    %Schema{
      title: "PersonRef",
      type: :object,
      properties: %{
        id: @uuid,
        nickname: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true}
      },
      required: [:id]
    }
  end

  def people_page do
    person = %Schema{
      title: "FollowPerson",
      type: :object,
      properties: %{
        id: @uuid,
        nickname: %Schema{type: :string, nullable: true},
        handle: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true},
        my_status: %Schema{allOf: [status()], description: "Whether you follow them"},
        buddy: %Schema{type: :boolean, description: "ADR-193: you follow each other"},
        coach_badge: coach_badge()
      },
      required: [:id, :my_status, :buddy]
    }

    entry = %Schema{
      title: "FollowEntry",
      type: :object,
      properties: %{
        follow_id: @uuid,
        status: status(),
        since: @datetime,
        person: %Schema{allOf: [person], nullable: true},
        box: %Schema{
          title: "FollowedBox",
          type: :object,
          nullable: true,
          properties:
            box().properties
            |> Map.put(:my_join, join_status())
            |> Map.put(:provider_kind, %Schema{type: :string, enum: ["gym", "coach"]}),
          required: [:organization_id, :slug, :name, :my_join, :provider_kind]
        }
      },
      required: [:follow_id, :status, :since]
    }

    %Schema{
      title: "FollowPage",
      type: :object,
      properties: %{
        entries: %Schema{type: :array, items: entry},
        next_cursor: %Schema{type: :string, nullable: true}
      },
      required: [:entries]
    }
  end

  @doc "ADR-565: «Ανέβαζε αυτόματα κάθε WOD στο Palee»."
  def auto_post do
    %Schema{
      title: "AutoPostSetting",
      type: :object,
      description: "Whether each finished WOD goes up on Palee by itself",
      properties: %{
        enabled: %Schema{
          type: :boolean,
          nullable: true,
          description: "null until the person answers the one-time question"
        }
      },
      required: [:enabled]
    }
  end

  def auto_post_request do
    %Schema{
      title: "AutoPostRequest",
      type: :object,
      properties: %{enabled: %Schema{type: :boolean}},
      required: [:enabled]
    }
  end

  def summary_response do
    %Schema{
      title: "SocialSummary",
      type: :object,
      properties: %{
        posts_count: %Schema{type: :integer},
        media_count: %Schema{
          type: :integer,
          description: "ADR-231: your posts with photos or a video"
        },
        followers_count: %Schema{type: :integer},
        following_count: %Schema{type: :integer},
        requests_count: %Schema{type: :integer},
        booking_sharing: booking_sharing(),
        member_visibility: member_visibility(),
        around_visibility: PaleeWeb.Schemas.Around.around_visibility(),
        auto_post: auto_post(),
        privacy: privacy(),
        follow_groups: follow_groups()
      },
      required: [
        :around_visibility,
        :auto_post,
        :booking_sharing,
        :follow_groups,
        :followers_count,
        :following_count,
        :media_count,
        :member_visibility,
        :posts_count,
        :privacy,
        :requests_count
      ]
    }
  end

  def follow_groups do
    %Schema{
      title: "FollowGroups",
      type: :object,
      description:
        "ADR-193: the person's follows of people in three groups that never overlap: Buddies (both ways), people who follow them only, people they follow only",
      properties: %{
        buddies: %Schema{type: :integer},
        followers_only: %Schema{type: :integer},
        following_only: %Schema{type: :integer}
      },
      required: [:buddies, :followers_only, :following_only]
    }
  end

  def privacy do
    %Schema{
      title: "SocialPrivacy",
      type: :object,
      description:
        "ADR-193: a private account answers follow requests; searchable shows you in people search and (ADR-561) in others' «Ίσως γνωρίζεις»; show_follow_suggestions shows that card on your Αρχική",
      properties: %{
        private_account: %Schema{type: :boolean},
        searchable: %Schema{type: :boolean},
        show_follow_suggestions: %Schema{type: :boolean},
        box_invites: %Schema{
          type: :boolean,
          description:
            "ADR-580: boxes you follow may see you and invite you to become a box member"
        },
        mention_policy: mention_policy()
      },
      required: [
        :box_invites,
        :mention_policy,
        :private_account,
        :searchable,
        :show_follow_suggestions
      ]
    }
  end

  defp profile_tabs do
    %Schema{
      type: :array,
      description: "ADR-554: the profile's tabs in order, «Πολυμέσα · Αναρτήσεις» first",
      items: %Schema{type: :string, enum: ~w(media posts prs badges workouts progress)}
    }
  end

  def profile_card do
    %Schema{
      title: "ProfileCard",
      type: :object,
      description: "ADR-554: «Λίγα λόγια» and the tabs a profile shows",
      properties: %{
        bio: %Schema{type: :string, nullable: true},
        bio_mentions: %{
          PaleeWeb.Schemas.Mentions.mentions()
          | description: "What each @token in «Λίγα λόγια» stands for today (ADR-1040)"
        },
        tabs: profile_tabs(),
        box_id: %{@uuid | nullable: true, description: "Your own choice only; null for others"},
        show_rank: %Schema{type: :boolean, description: "Your own choice only; false for others"}
      },
      required: [:tabs, :show_rank]
    }
  end

  def profile_card_request do
    %Schema{
      title: "ProfileCardRequest",
      type: :object,
      properties: %{
        bio: %Schema{
          type: :string,
          nullable: true,
          maxLength: 900,
          description:
            "«Λίγα λόγια»: at most 150 characters as read; an @mention token counts as 12 (ADR-1040)"
        },
        tabs: %Schema{
          type: :array,
          description: "The optional tabs, in order (the fixed ones are always shown)",
          items: %Schema{type: :string, enum: ~w(prs badges workouts progress)},
          maxItems: 4
        },
        box_id: %{
          @uuid
          | nullable: true,
            description: "A box you are an active member of, or null to show none"
        },
        show_rank: %Schema{type: :boolean, description: "Show your belt or level at that box"}
      }
    }
  end

  defp profile_box do
    %Schema{
      title: "ProfileBox",
      type: :object,
      nullable: true,
      description:
        "ADR-554: the box under «Λίγα λόγια», for the owner and their followers, when shown",
      properties: %{
        slug: %Schema{type: :string},
        name: %Schema{type: :string},
        rank: %Schema{
          title: "ProfileRank",
          type: :object,
          nullable: true,
          properties: %{
            name: %Schema{type: :string},
            color: %Schema{type: :string, nullable: true},
            style: %Schema{type: :string, enum: ~w(belt level)},
            stripes: %Schema{type: :integer}
          },
          required: [:name, :style, :stripes]
        }
      },
      required: [:slug, :name]
    }
  end

  def profile_workouts_response do
    %Schema{
      title: "ProfileWorkoutsResponse",
      type: :object,
      description: "ADR-554: the «Προπονήσεις» tab; locked until you follow them",
      properties: %{
        workouts: %Schema{
          type: :array,
          items: %Schema{
            title: "ProfileWorkout",
            type: :object,
            properties: %{
              id: @uuid,
              title: %Schema{type: :string, nullable: true},
              completed_at: %Schema{type: :string, format: :"date-time"},
              completed_tz: %Schema{type: :string, nullable: true},
              elapsed_ms: %Schema{type: :integer}
            },
            required: [:id, :completed_at, :elapsed_ms]
          }
        },
        locked: %Schema{type: :boolean}
      },
      required: [:workouts, :locked]
    }
  end

  def profile_progress_response do
    %Schema{
      title: "ProfileProgressResponse",
      type: :object,
      description: "ADR-554: the «Πρόοδος» tab; locked until you follow them",
      properties: %{
        progress: %Schema{
          title: "ProfileProgress",
          type: :object,
          nullable: true,
          properties: %{
            total_workouts: %Schema{type: :integer},
            current_streak: %Schema{type: :integer},
            longest_streak: %Schema{type: :integer},
            total_prs: %Schema{type: :integer}
          },
          required: [:total_workouts, :current_streak, :longest_streak, :total_prs]
        },
        locked: %Schema{type: :boolean}
      },
      required: [:progress, :locked]
    }
  end

  def profile_badges_response do
    %Schema{
      title: "ProfileBadgesResponse",
      type: :object,
      description: "ADR-554: the «Διακρίσεις» tab; locked until you follow them",
      properties: %{
        badges: %Schema{
          type: :array,
          items: %Schema{
            title: "ProfileBadge",
            type: :object,
            properties: %{
              id: @uuid,
              badge_key: %Schema{type: :string},
              label: %Schema{type: :string},
              earned_at: %Schema{type: :string, format: :"date-time"}
            },
            required: [:badge_key, :earned_at, :id, :label]
          }
        },
        locked: %Schema{type: :boolean}
      },
      required: [:badges, :locked]
    }
  end

  def privacy_request do
    %Schema{
      title: "SocialPrivacyRequest",
      type: :object,
      properties: %{
        private_account: %Schema{type: :boolean},
        searchable: %Schema{type: :boolean},
        show_follow_suggestions: %Schema{type: :boolean},
        box_invites: %Schema{type: :boolean},
        mention_policy: mention_policy()
      }
    }
  end

  defp mention_policy do
    %Schema{
      type: :string,
      enum: ["everyone", "following", "nobody"],
      description:
        "ADR-1040: «Ποιος μπορεί να με κάνει tag»: everyone, only people you follow, or nobody"
    }
  end

  def people_search_response do
    person = %Schema{
      title: "PeopleSearchPerson",
      type: :object,
      properties: %{
        id: @uuid,
        nickname: %Schema{type: :string, nullable: true},
        handle: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true},
        relation: %Schema{type: :string, enum: ~w(club buddy follow nearby public)},
        my_status: status(),
        buddy: %Schema{type: :boolean},
        coach_badge: coach_badge()
      },
      required: [:buddy, :id, :my_status, :relation]
    }

    %Schema{
      title: "PeopleSearchResponse",
      type: :object,
      properties: %{people: %Schema{type: :array, items: person}},
      required: [:people]
    }
  end

  # ADR-561: «Ίσως γνωρίζεις».
  def follow_suggestions_response do
    named = fn title ->
      %Schema{
        title: title,
        type: :object,
        nullable: true,
        properties: %{id: @uuid, name: %Schema{type: :string, nullable: true}},
        required: [:id]
      }
    end

    reason = %Schema{
      title: "FollowSuggestionReason",
      type: :object,
      description:
        "The one reason shown: follows_you, via_person, mutual, coach, box, club, sport, nearby, popular, newcomer or for_you",
      properties: %{
        kind: follow_suggestion_reason(),
        box: named.("FollowSuggestionBox"),
        club: named.("FollowSuggestionClub"),
        sport: %Schema{type: :string, nullable: true, description: "A shared discipline key"},
        mutual_count: %Schema{type: :integer, minimum: 0},
        mutuals: %Schema{
          type: :array,
          description: "Up to two people the viewer follows who follow this person",
          items: %Schema{
            title: "FollowSuggestionMutual",
            type: :object,
            properties: %{id: @uuid, nickname: %Schema{type: :string, nullable: true}},
            required: [:id]
          }
        }
      },
      required: [:kind, :mutual_count, :mutuals]
    }

    person = %Schema{
      title: "FollowSuggestion",
      type: :object,
      properties: %{
        id: @uuid,
        nickname: %Schema{type: :string, nullable: true},
        handle: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true},
        private: %Schema{type: :boolean, description: "Following sends a request"},
        reason: reason
      },
      required: [:id, :private, :reason]
    }

    %Schema{
      title: "FollowSuggestionsResponse",
      type: :object,
      properties: %{people: %Schema{type: :array, items: person}},
      required: [:people]
    }
  end

  def follow_suggestion_reason,
    do: %Schema{type: :string, enum: Palee.Community.FollowSuggestions.reasons()}

  def follow_suggestion_action do
    %Schema{
      title: "FollowSuggestionAction",
      type: :object,
      properties: %{reason: follow_suggestion_reason()},
      required: [:reason]
    }
  end

  def box_search_response do
    box = %Schema{
      title: "BoxSearchResult",
      type: :object,
      description: "ADR-221: a published, live box or independent coach found by name",
      properties: %{
        organization_id: @uuid,
        slug: %Schema{type: :string},
        name: %Schema{type: :string},
        logo_url: %Schema{type: :string, nullable: true},
        primary_color: %Schema{type: :string, nullable: true},
        provider_kind: %Schema{type: :string, enum: ~w(gym coach)},
        neighbourhood: %Schema{type: :string, nullable: true},
        city: %Schema{type: :string, nullable: true},
        member_count: @member_count,
        my_status: status(),
        my_join: join_status()
      },
      required: [:my_join, :my_status, :name, :organization_id, :provider_kind, :slug]
    }

    %Schema{
      title: "BoxSearchResponse",
      type: :object,
      properties: %{boxes: %Schema{type: :array, items: box}},
      required: [:boxes]
    }
  end

  def booking_sharing do
    %Schema{
      title: "BookingSharing",
      type: :object,
      description:
        "Whether followers see the classes you book, and whether the one-time offer was answered",
      properties: %{enabled: %Schema{type: :boolean}, offered: %Schema{type: :boolean}},
      required: [:enabled, :offered]
    }
  end

  def member_visibility do
    %Schema{
      title: "MemberVisibility",
      type: :object,
      description: "Whether you keep out of your clubs' «Μέλη» lists",
      properties: %{hidden: %Schema{type: :boolean}},
      required: [:hidden]
    }
  end

  def booking_sharing_request do
    %Schema{
      title: "BookingSharingRequest",
      type: :object,
      properties: %{enabled: %Schema{type: :boolean}},
      required: [:enabled]
    }
  end

  def person_response do
    %Schema{
      title: "PersonProfile",
      type: :object,
      properties: %{
        id: @uuid,
        coach_badge: coach_badge(),
        nickname: %Schema{type: :string, nullable: true},
        handle: %Schema{type: :string, nullable: true},
        avatar_url: %Schema{type: :string, nullable: true},
        is_me: %Schema{type: :boolean},
        private: %Schema{type: :boolean, description: "ADR-193: following them is a request"},
        followers_count: %Schema{type: :integer},
        following_count: %Schema{type: :integer},
        follow_groups: follow_groups(),
        my_status: status(),
        follows_me: %Schema{type: :boolean},
        buddy: %Schema{type: :boolean, description: "ADR-193: you follow each other"},
        bio: %Schema{type: :string, nullable: true, description: "ADR-554: «Λίγα λόγια»"},
        bio_mentions: %{
          PaleeWeb.Schemas.Mentions.mentions()
          | description: "What each @token in «Λίγα λόγια» stands for today (ADR-1040)"
        },
        tabs: profile_tabs(),
        box_id: %{@uuid | nullable: true, description: "Your own choice only; null for others"},
        show_rank: %Schema{type: :boolean, description: "Your own choice only; false for others"},
        box: profile_box()
      },
      required: [
        :id,
        :tabs,
        :show_rank,
        :is_me,
        :private,
        :followers_count,
        :following_count,
        :follow_groups,
        :my_status,
        :follows_me,
        :buddy
      ]
    }
  end

  def person_posts_response do
    %Schema{
      title: "PersonPostsResponse",
      type: :object,
      properties: %{
        posts: %Schema{type: :array, items: Community.post()},
        next_cursor: %Schema{type: :string, nullable: true}
      },
      required: [:posts]
    }
  end

  # Profile posts ---------------------------------------------------------------

  def create_profile_post_request do
    %Schema{
      title: "ProfilePostCreateRequest",
      type: :object,
      properties: %{
        audience: %Schema{type: :string, enum: ~w(followers public)},
        body: %Schema{type: :string, maxLength: 5000},
        attachment_type: %Schema{
          type: :string,
          enum: Palee.Community.shareable_attachment_types()
        },
        attachment_id: @uuid,
        media_ids: Community.media_ids(),
        client_operation_id: %Schema{type: :string, maxLength: 120}
      },
      required: [:audience]
    }
  end
end
