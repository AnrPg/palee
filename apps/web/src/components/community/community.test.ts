import { describe, expect, it } from "vitest";

import type { CommunityClub, CommunityPost } from "@/api/community";

import { channelNameKey, clubHref, clubInitials, defaultChannelId, feedHasPosts, postableChannels, staffBoxes, withoutPinned } from "./community";

const channel = (id: string, kind: CommunityClub["channels"][number]["kind"], canPost: boolean) => ({
  id,
  kind,
  name: null,
  write_policy: "members" as const,
  membership: "everyone" as const,
  joined: true,
  can_post: canPost,
  can_leave: false,
});

const club = (id: string, channels: CommunityClub["channels"]): CommunityClub => ({
  id,
  organization_id: `org-${id}`,
  organization_slug: id,
  box_page: false,
  kind: "gym",
  name: `Club ${id}`,
  role: "member",
  notify_level: "all",
  channels,
});

describe("community helpers", () => {
  it("names built-in channels by kind and custom ones by their name", () => {
    expect(channelNameKey({ kind: "wod", name: null })).toBe("channel.wod");
    expect(channelNameKey({ kind: "custom", name: "τρέξιμο" })).toBeNull();
    expect(channelNameKey({ kind: "class_slot", name: null })).toBe("channel.class_slot");
  });

  it("makes club initials", () => {
    expect(clubInitials("Box Κυψέλη")).toBe("BΚ");
    expect(clubInitials("hyrox")).toBe("HY");
  });

  it("lists only channels the member may post in and defaults to #wod", () => {
    const clubs = [club("a", [channel("a1", "announcements", false), channel("a2", "wod", true)])];
    expect(postableChannels(clubs).map((option) => option.channel.id)).toEqual(["a2"]);
    expect(defaultChannelId(clubs)).toBe("a2");
    expect(defaultChannelId(clubs, "missing")).toBeNull();
  });

  it("shows a pinned post once", () => {
    const post = (id: string) => ({ id }) as CommunityPost;
    expect(withoutPinned([post("1"), post("2")], [post("2")]).map((p) => p.id)).toEqual(["1"]);
  });
});

describe("attachments", async () => {
  const { attachmentTypeOf } = await import("./community");
  it("maps shareable journal kinds", () => {
    expect(attachmentTypeOf("execution")).toBe("workout_execution");
    expect(attachmentTypeOf("training_log")).toBe("training_log_entry");
    expect(attachmentTypeOf("pr")).toBe("pr");
    expect(attachmentTypeOf("note")).toBeNull();
  });
});

describe("club page helpers", async () => {
  const { builtInChannel, channelSections, gymClubFor } = await import("./community");

  it("picks the selected gym's club, else the first gym club", () => {
    const clubs = [club("a", []), club("b", [])];
    expect(gymClubFor(clubs, "org-b")?.id).toBe("b");
    expect(gymClubFor(clubs, "org-x")?.id).toBe("a");
    expect(gymClubFor([], "org-a")).toBeNull();
  });

  it("finds a built-in channel by kind", () => {
    const gym = club("a", [channel("a1", "announcements", false), channel("a2", "wod", true)]);
    expect(builtInChannel(gym, "wod")?.id).toBe("a2");
    expect(builtInChannel(gym, "challenges")).toBeNull();
    expect(builtInChannel(null, "wod")).toBeNull();
  });

  it("groups channels with offered class groups first", () => {
    const group = (id: string, name: string, suggested: boolean) => ({ ...channel(id, "class_slot", false), name, suggested });
    const sections = channelSections([
      channel("w", "wod", true),
      group("g1", "CrossFit 07:00", false),
      group("g2", "CrossFit 18:00", true),
      channel("s", "season", false),
    ]);
    expect(sections.box.map((c) => c.id)).toEqual(["w"]);
    expect(sections.classes.map((c) => c.id)).toEqual(["g2", "g1"]);
    expect(sections.other.map((c) => c.id)).toEqual(["s"]);
  });
});

describe("open clubs and member groups (ADR-143)", async () => {
  const { channelSections, initialComposeTarget } = await import("./community");

  it("lists #γενικά with the club's own channels and leaves member groups and squads to their cards", () => {
    const sections = channelSections([
      channel("a", "announcements", false),
      channel("g", "general", true),
      { ...channel("m", "member_group", true), name: "Τρέξιμο" },
      { ...channel("q", "pt_squad", true), name: "Hyrox squad" },
      channel("s", "season", false),
    ]);
    expect(sections.box.map((c) => c.id)).toEqual(["a", "g"]);
    expect(sections.other.map((c) => c.id)).toEqual(["s"]);
  });

  it("names #γενικά by its kind", () => {
    expect(channelNameKey({ kind: "general", name: null })).toBe("channel.general");
  });

  it("opens compose on the channel being read when the member may post there", () => {
    const clubs = [club("a", [channel("w", "wod", true), { ...channel("m", "member_group", true), name: "Τρέξιμο" }])];
    expect(initialComposeTarget(clubs, null, "a", "m")).toEqual({ kind: "channel", channelId: "m", public: false });
    expect(initialComposeTarget(clubs, null, "a", "nope")).toEqual({ kind: "channel", channelId: "w", public: false });
  });

  it("posts to «Φίλοι» by default when no club is in view (ADR-1000)", () => {
    const clubs = [club("a", [channel("w", "wod", true)])];
    expect(initialComposeTarget(clubs, null)).toEqual({ kind: "profile", audience: "followers" });
    expect(initialComposeTarget(clubs, { kind: "channel", channelId: "w", public: false })).toEqual({
      kind: "channel",
      channelId: "w",
      public: false,
    });
  });
});

describe("feedHasPosts", () => {
  const post = { id: "p1" } as CommunityPost;
  const page = (posts: CommunityPost[], pinned: CommunityPost[] = []) => ({ posts, pinned, next_cursor: null });

  it("is false while loading and for an empty feed", () => {
    expect(feedHasPosts(undefined)).toBe(false);
    expect(feedHasPosts({ pages: [page([])] })).toBe(false);
    expect(feedHasPosts({ pages: [{} as ReturnType<typeof page>] })).toBe(false);
  });

  it("is true with a post or a pinned post", () => {
    expect(feedHasPosts({ pages: [page([post])] })).toBe(true);
    expect(feedHasPosts({ pages: [page([], [post])] })).toBe(true);
  });
});

describe("audienceReach («Πού θα φανεί»)", async () => {
  const { audienceReach } = await import("./community");
  const shown = (places: { key: string; shown: boolean }[]) => places.filter((p) => p.shown).map((p) => p.key);

  it("keeps a club channel post to the club, off the profile and Γύρω μου", () => {
    const places = audienceReach({ kind: "channel", channelId: "c1", public: false }, true);
    expect(shown(places)).toEqual(["whereClubFeed", "whereChannel"]);
  });

  it("puts a box-public post on the box page and its followers' feed", () => {
    expect(shown(audienceReach({ kind: "channel", channelId: "c1", public: true }, false))).toEqual([
      "whereClubFeed",
      "whereBoxPage",
      "whereBoxFollowersFeed",
      "whereAroundPublished",
    ]);
  });

  it("shows a followers post only to followers", () => {
    expect(shown(audienceReach({ kind: "profile", audience: "followers" }, true))).toEqual([
      "whereFollowersFeed",
      "whereProfileFollowers",
    ]);
  });

  it("puts a public post in Γύρω μου only with «Φαίνομαι στο Γύρω μου»", () => {
    const target = { kind: "profile", audience: "public" } as const;
    expect(shown(audienceReach(target, false))).toEqual(["whereProfileEveryone", "whereFollowersFeed"]);
    expect(shown(audienceReach(target, true))).toContain("whereAround");
  });
});

describe("staffBoxes (ADR-583 Ε3 B)", () => {
  it("lists each box whose gym club the person runs as staff, once", () => {
    const club = (kind: string, role: string | null, slug: string | null, name = "Club") => ({
      kind,
      role,
      organization_slug: slug,
      organization_name: slug ? `Box ${slug}` : null,
      name,
    });
    expect(
      staffBoxes([
        club("gym", "staff", "milos-method"),
        club("open", "staff", "milos-method"),
        club("gym", "member", "argo"),
        club("gym", "staff", "milos-method"),
        club("gym", "staff", null),
      ]),
    ).toEqual([{ slug: "milos-method", name: "Box milos-method" }]);
  });
});

describe("clubHref (ADR-590)", () => {
  it("opens a box's club in its published box page, else the club page", () => {
    expect(clubHref({ id: "c1", kind: "gym", organization_slug: "milos-method", box_page: true })).toBe("/b/milos-method");
    expect(clubHref({ id: "c1", kind: "gym", organization_slug: "milos-method", box_page: false })).toBe("/clubs/c1");
    expect(clubHref({ id: "o1", kind: "open", organization_slug: "milos-method", box_page: true })).toBe("/clubs/o1");
  });
});
