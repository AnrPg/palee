defmodule PaleeWeb.Schemas.Media do
  @moduledoc "OpenAPI schemas of uploaded media (ADR-148, ADR-157)."

  alias Palee.Media
  alias OpenApiSpex.Schema

  def upload_request do
    %Schema{
      title: "MediaUploadRequest",
      type: :object,
      required: [:content_type, :byte_size],
      properties: %{
        content_type: %Schema{
          type: :string,
          enum: Media.content_types(),
          description: "Images are re-encoded in the browser (drops EXIF/GPS) before upload."
        },
        byte_size: %Schema{type: :integer, minimum: 1, maximum: Media.max_bytes()}
      }
    }
  end

  def upload do
    %Schema{
      title: "MediaUpload",
      type: :object,
      required: [:media_id, :upload_url, :required_headers, :expires_in, :max_bytes],
      properties: %{
        media_id: %Schema{type: :string, format: :uuid},
        upload_url: %Schema{type: :string},
        required_headers: %Schema{type: :object, additionalProperties: %Schema{type: :string}},
        expires_in: %Schema{type: :integer},
        max_bytes: %Schema{type: :integer}
      }
    }
  end

  def media do
    %Schema{
      title: "Media",
      type: :object,
      required: [:id, :purpose, :status, :content_type, :width, :height, :url],
      properties: %{
        id: %Schema{type: :string, format: :uuid},
        purpose: %Schema{type: :string, enum: Media.purposes()},
        kind: %Schema{type: :string, enum: Palee.Community.post_media_kinds()},
        status: %Schema{
          type: :string,
          enum: Media.statuses(),
          description:
            "Post uploads: pending (not uploaded yet) → processing → ready | rejected (see rejection_reason)"
        },
        content_type: %Schema{type: :string},
        width: %Schema{type: :integer, nullable: true},
        height: %Schema{type: :integer, nullable: true},
        url: %Schema{
          type: :string,
          nullable: true,
          description:
            "Stable for public media; presigned and short-lived for private media. A processed upload: its full rendition."
        },
        alt_text: %Schema{type: :string, nullable: true},
        placeholder: %Schema{
          type: :string,
          nullable: true,
          description: "A tiny blurred WebP data URI to show while the image loads"
        },
        duration_ms: %Schema{type: :integer, nullable: true},
        rejection_reason: %Schema{type: :string, nullable: true},
        thumb_url: %Schema{type: :string, nullable: true},
        feed_url: %Schema{type: :string, nullable: true},
        full_url: %Schema{type: :string, nullable: true},
        video_url: %Schema{type: :string, nullable: true},
        audio_url: %Schema{type: :string, nullable: true},
        file_url: %Schema{type: :string, nullable: true},
        file_name: %Schema{type: :string, nullable: true},
        byte_size: %Schema{type: :integer, nullable: true}
      }
    }
  end

  @doc "ADR-157, ADR-1070: a photo, video, GIF, audio clip or PDF in a post, as its readers get it."
  def post_media do
    %Schema{
      title: "PostMedia",
      type: :object,
      description:
        "Renditions are WebP (thumb ~320, feed ~1080, full ~2048 px on the long side); for a video they are its poster and video_url is an H.264/AAC MP4; a GIF is like a video, a silent MP4 to loop; audio_url is an AAC (M4A) track; file_url opens a PDF under file_name. URLs are short-lived.",
      required: [:id, :kind, :status],
      properties: %{
        id: %Schema{
          type: :string,
          description:
            "The upload's id, or `giphy:<id>` / `klipy:<slug>` for a GIF from GIPHY / KLIPY"
        },
        kind: %Schema{type: :string, enum: Palee.Community.post_media_kinds()},
        status: %Schema{type: :string, enum: Media.statuses() ++ ["missing"]},
        width: %Schema{type: :integer, nullable: true},
        height: %Schema{type: :integer, nullable: true},
        alt_text: %Schema{type: :string, nullable: true},
        placeholder: %Schema{type: :string, nullable: true},
        duration_ms: %Schema{type: :integer, nullable: true},
        thumb_url: %Schema{type: :string, nullable: true},
        feed_url: %Schema{type: :string, nullable: true},
        full_url: %Schema{type: :string, nullable: true},
        video_url: %Schema{type: :string, nullable: true},
        audio_url: %Schema{type: :string, nullable: true},
        file_url: %Schema{
          type: :string,
          nullable: true,
          description: "A PDF: opens it in the browser under file_name"
        },
        file_name: %Schema{type: :string, nullable: true},
        byte_size: %Schema{type: :integer, nullable: true},
        source: %Schema{
          type: :string,
          nullable: true,
          enum: Palee.Community.post_media_providers() ++ [nil],
          description:
            "Set for a GIF from a library (ADR-1070): load it from the provider by external_id"
        },
        external_id: %Schema{type: :string, nullable: true}
      }
    }
  end

  def post_upload_request do
    %Schema{
      title: "PostMediaUploadRequest",
      type: :object,
      required: [:purpose, :content_type, :byte_size],
      properties: %{
        purpose: %Schema{
          type: :string,
          enum: Enum.uniq(Media.post_purposes() ++ Media.message_purposes())
        },
        content_type: %Schema{
          type: :string,
          enum: Enum.uniq(Media.post_content_types() ++ Media.content_types("message_file")),
          description:
            "Photos, videos, GIFs and audio go as picked; the server strips their metadata (EXIF, GPS) and re-encodes them. A PDF is kept as it is; a message file (ADR-1090) is checked to be what it says (PDF, Office, OpenDocument, text)."
        },
        byte_size: %Schema{type: :integer, minimum: 1},
        file_name: %Schema{
          type: :string,
          maxLength: 255,
          description:
            "A file's own name (post_file, message_file); shown and saved as at most 120 characters ending in its type's extension"
        }
      }
    }
  end

  def alt_text_request do
    %Schema{
      title: "MediaAltTextRequest",
      type: :object,
      required: [:alt_text],
      properties: %{
        alt_text: %Schema{type: :string, nullable: true, maxLength: 500}
      }
    }
  end

  def alt_text_suggestion_request do
    %Schema{
      title: "MediaAltTextSuggestionRequest",
      type: :object,
      properties: %{
        locale: %Schema{
          type: :string,
          description: "Language of the suggestion; defaults to yours, then Greek"
        }
      }
    }
  end

  def alt_text_suggestion_response do
    %Schema{
      title: "MediaAltTextSuggestion",
      type: :object,
      required: [:suggestion],
      properties: %{
        suggestion: %Schema{
          type: :string,
          description: "Shown to you only; nothing is saved until you save the alt text"
        }
      }
    }
  end

  def capabilities do
    %Schema{
      title: "PostMediaCapabilities",
      type: :object,
      required: [
        :max_items,
        :kinds,
        :gif_libraries,
        :gif_search,
        :max_photos,
        :max_videos,
        :video,
        :max_video_seconds,
        :photo_content_types,
        :video_content_types,
        :max_photo_bytes,
        :max_video_bytes,
        :max_alt_text,
        :message_kinds
      ],
      properties: %{
        max_items: %Schema{
          type: :integer,
          description: "Most media items in one post, all kinds together"
        },
        kinds: %Schema{
          type: :array,
          description:
            "Each kind a post may carry on this server (ADR-1070), in the order to offer them",
          items: %Schema{
            title: "PostMediaKind",
            type: :object,
            required: [:kind, :purpose, :content_types, :max_bytes, :max_count],
            properties: %{
              kind: %Schema{type: :string, enum: Palee.Community.post_media_kinds()},
              purpose: %Schema{type: :string, enum: Media.post_purposes()},
              content_types: %Schema{type: :array, items: %Schema{type: :string}},
              max_bytes: %Schema{type: :integer},
              max_count: %Schema{type: :integer, description: "Most of this kind in one post"},
              max_seconds: %Schema{
                type: :integer,
                nullable: true,
                description: "Longest clip, for kinds that play"
              }
            }
          }
        },
        message_kinds: %Schema{
          type: :array,
          description:
            "ADR-1090: each upload kind a message may carry (a location is not an upload); at most max_count attachments in all",
          items: %Schema{
            title: "MessageMediaKind",
            type: :object,
            required: [:kind, :purpose, :content_types, :max_bytes, :max_count],
            properties: %{
              kind: %Schema{type: :string, enum: Palee.MessageAttachments.upload_kinds()},
              purpose: %Schema{type: :string, enum: Media.message_purposes()},
              content_types: %Schema{type: :array, items: %Schema{type: :string}},
              max_bytes: %Schema{type: :integer},
              max_count: %Schema{type: :integer},
              max_seconds: %Schema{type: :integer, nullable: true}
            }
          }
        },
        gif_libraries: %Schema{
          type: :array,
          description:
            "The GIF libraries the browser may search (ADR-1075), in the order compose shows them; empty when none. Providers' terms: the browser calls the provider and loads its media itself (never through Palee), shows its attribution and keeps the rating.",
          items: %Schema{
            title: "PostGifLibrary",
            type: :object,
            required: [:id, :provider, :api_key, :rating, :locale],
            properties: %{
              id: %Schema{
                type: :string,
                description: "Stable tab id: giphy, klipy, klipy_gr"
              },
              provider: %Schema{type: :string, enum: Palee.Community.post_media_providers()},
              api_key: %Schema{
                type: :string,
                description: "Public by design; the provider expects it in the browser"
              },
              rating: %Schema{
                type: :string,
                enum: ["g", "pg", "pg-13", "r"],
                description:
                  "MPA-style content rating; the browser maps it to the provider's parameter"
              },
              locale: %Schema{
                type: :string,
                nullable: true,
                description:
                  "Country (ISO 3166-1 alpha-2) whose results to ask for, or null for the reader's own"
              }
            }
          }
        },
        gif_search: %Schema{
          title: "PostGifSearch",
          type: :object,
          nullable: true,
          description:
            "Deprecated (ADR-1075): use gif_libraries. The GIPHY library (ADR-1070), or null. GIPHY's terms: the browser calls GIPHY and loads its media itself (never through Palee), shows «Powered by GIPHY» and keeps the rating.",
          required: [:provider, :api_key, :rating],
          properties: %{
            provider: %Schema{type: :string, enum: Palee.Community.post_media_providers()},
            api_key: %Schema{
              type: :string,
              description: "Public by design; GIPHY expects it in the browser"
            },
            rating: %Schema{type: :string, description: "Content rating to request"}
          }
        },
        max_photos: %Schema{
          type: :integer,
          description: "Deprecated (before ADR-1070): use max_items"
        },
        max_videos: %Schema{
          type: :integer,
          description: "Deprecated (before ADR-1070): use kinds"
        },
        video: %Schema{type: :boolean, description: "Whether this server can take videos"},
        max_video_seconds: %Schema{type: :integer},
        photo_content_types: %Schema{type: :array, items: %Schema{type: :string}},
        video_content_types: %Schema{type: :array, items: %Schema{type: :string}},
        max_photo_bytes: %Schema{type: :integer},
        max_video_bytes: %Schema{type: :integer},
        max_alt_text: %Schema{type: :integer}
      }
    }
  end

  def media_response do
    %Schema{
      title: "MediaResponse",
      type: :object,
      required: [:media],
      properties: %{media: media()}
    }
  end
end
