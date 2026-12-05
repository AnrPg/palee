# Architecture Decision Records

ADRs document significant architectural decisions for this project.
Every non-trivial decision, especially decisions that constrain future work,
must have an ADR. See `template.md` for the format.

| ADR | Title | Status |
|---|---|---|
| ADR-001 | Project scaffold and monorepo structure | Accepted |
| ADR-002 | Authentication strategy | Accepted |
| ADR-003 | Auth refresh rotation and identity persistence adapters | Accepted |
| ADR-004 | Phase 0 and 1 production hardening | Accepted |
| ADR-005 | Workout materialization and admin-managed scale levels | Accepted |
| ADR-006 | Workout draft canvas authoring flow | Accepted |
| ADR-007 | Scheduling booking approval and timeout flow | Accepted |
| ADR-008 | Assigned workouts athlete delivery | Accepted |
| ADR-009 | Workout execution mode | Accepted |
| ADR-010 | Notification delivery and Web Push | Accepted |
| ADR-011 | Gamification landing read model | Accepted |
| ADR-012 | Execution score snapshots and authoring audit timestamps | Accepted |
| ADR-013 | Phase 8 UX improvements and production fixes | Accepted |
| ADR-014 | User-scoped realtime sync for landing and assigned workouts | Accepted |
| ADR-015 | Phase 8 finance, analytics, wellbeing, and feedback foundations | Accepted |
| ADR-016 | Finance credit ledger and entitlements | Accepted |
| ADR-017 | Finance invoices, renewals, and entitlements | Accepted |
| ADR-018 | Finance and Coaching read model hardening | Accepted |
| ADR-019 | Finance refunds and allocation reversals | Accepted |
| ADR-020 | Referral reward and coaching refresh hardening | Accepted |
| ADR-021 | Finance net accounting projections | Accepted |
| ADR-022 | Phase 8 lifecycle policy contract hardening | Accepted |
| ADR-023 | Dynamic gamification help copy | Accepted |
| ADR-024 | is_team_workout field and realtime sync infrastructure fix | Accepted |
| ADR-025 | Admin search, communication, attendance, and calendar export foundations | Accepted |
| ADR-026 | Financial member drill-down contract | Accepted |
| ADR-027 | Coaching athlete drill-down contract | Accepted |
| ADR-028 | Admin drill-down cross-surface alignment | Accepted |
| ADR-029 | Execution, booking, and challenge integrity | Accepted |
| ADR-030 | Athlete assignment and command integrity | Accepted |
| ADR-031 | Authenticated cache, workout revisions, and role transitions | Accepted |
| ADR-032 | Side effect, attendance, search, and notification lifecycle hardening | Accepted |
| ADR-033 | Global UI theme palette | Accepted |
| ADR-034 | Finance invoice reference format | Accepted |
| ADR-035 | Admin information architecture and user profiles | Accepted |
| ADR-036 | Health check SSL exemption | Accepted |
| ADR-037 | Configurable class type lifecycle | Accepted |
| ADR-038 | Transient page heroes and per-device push choice | Accepted |
| ADR-039 | Embedded workout authoring | Accepted |
| ADR-040 | Package entitlements and allowance ledger | Accepted |
| ADR-041 | Package retirement reconciliation | Accepted |
| ADR-042 | Security, integrity, and offline reconciliation | Accepted |
| ADR-043 | Compile-time hexagonal boundary enforcement | Accepted |
| ADR-044 | Verifiable delivery, observability, and web quality gates | Accepted |
| ADR-045 | Hybrid localization and RTL foundation | Accepted |
| ADR-046 | Workout hard deletion across dependent contexts (historical renumbering) | Superseded in part by ADR-029 |
| ADR-047 | Frontend catalog and RTL migration | Accepted |
| ADR-048 | Semantic localization at system boundaries | Accepted |
| ADR-049 | Admin-managed browser push configuration | Accepted |
| ADR-050 | Structured training log modification patches | Accepted |
| ADR-051 | Separate notifications and messages presentation | Accepted |
| ADR-052 | Structured PR results and supporting metrics | Accepted |
| ADR-053 | Display usernames and device push controls | Accepted |
| ADR-054 | Code-gated admin registration | Superseded by ADR-057 for tenant onboarding |
| ADR-055 | Organization tenancy and membership-scoped identity | Accepted |
| ADR-056 | Shared-schema tenant isolation with PostgreSQL RLS | Accepted |
| ADR-057 | Opaque one-time tenant invitations | Accepted |
| ADR-058 | Tenant resolution and request context | Accepted |
| ADR-059 | Tenant propagation beyond PostgreSQL | Accepted |
| ADR-060 | Staged legacy-tenant backfill and enforcement rollout | Accepted |
| ADR-061 | Semantic notifications and canonical deep links | Accepted |
| ADR-062 | Entitlement guidance and notification consolidation | Accepted |
| ADR-063 | Browser-safe avatar editing and dossier navigation | Accepted |
| ADR-064 | Shared collapsible home history | Accepted |
| ADR-065 | Private document export and system sharing | Accepted |
| ADR-066 | Home controls and avatar editor hardening | Accepted |
| ADR-067 | Durable offline command delivery | Accepted |
| ADR-068 | Structured workout set composition | Accepted |
| ADR-069 | Canonical workout DSL and assisted authoring | Accepted |
| ADR-070 | Rich canonical workout authoring metadata | Accepted |
| ADR-071 | Library organization and scoped programming | Accepted |
| ADR-072 | Document export rendering hardening | Accepted |
| ADR-073 | Recurring class series and receipt mode | Accepted |
| ADR-074 | Admin finance and user profile usability | Accepted |
| ADR-075 | Workout presentation and inline admin editing | Accepted |
| ADR-076 | Package-associated receipts | Accepted |
| ADR-077 | Free-text exercises and continuous DSL completion | Accepted |
| ADR-078 | Free-text workout authoring | Accepted |
| ADR-079 | Workout delete removes recurring class series | Accepted |
| ADR-080 | Workoutless recurring class series | Accepted |
| ADR-081 | Subtle finance payment rollback | Accepted |
| ADR-082 | Free-text execution modification notes | Accepted |
| ADR-083 | Platform provisioning and tenant lifecycle | Accepted |
| ADR-084 | Finance correction and soft-delete policy | Accepted |
| ADR-085 | Tenant-scoped coaching projections | Accepted |
| ADR-086 | Palee product shell and tenant branding | Accepted |
| ADR-087 | Platform owner tenant entry and permanent organization deletion | Accepted |
| ADR-088 | Platform tenant access management | Accepted |
| ADR-089 | Rename platform owner to vendor | Accepted |
| ADR-090 | Cross-layer quality gates and booking timeouts | Accepted |
| ADR-091 | Runtime tenant context must fail closed | Accepted |
| ADR-092 | Initial tenant admin invitation | Accepted |
| ADR-093 | Tenant delete purges eligible client accounts | Accepted |
| ADR-094 | Temporary clean slate production purge | Accepted |
| ADR-095 | Align account role with membership | Accepted |
| ADR-096 | Package types and entitlement catalog v2 | Accepted |
| ADR-097 | Package Phase B: booking rules, perks and facility | Accepted |
| ADR-098 | Package Phase C: new services and payment models | Accepted |
| ADR-099 | Role sets and capability authorization | Accepted |
| ADR-100 | Coach client scope and head coaches | Accepted |
| ADR-101 | Private coach notes and their access log | Accepted |
| ADR-102 | Front desk, accountant and janitor roles; housekeeping log | Accepted |
| ADR-103 | Role-aware navigation on today's UI | Accepted |
| ADR-104 | Gym inventory: machines and consumables | Accepted |
| ADR-105 | AI-assisted free-text workout authoring | Accepted |
| ADR-106 | Client invitations and public join link | Accepted |
| ADR-107 | First-run onboarding checklist and tours | Accepted |
| ADR-108 | Static page headers and client-side users directory | Accepted |
| ADR-109 | Structured-first workouts and workout assistant hardening | Accepted |
| ADR-110 | Canonical section format schemas and structure-first parsing | Accepted |
| ADR-111 | Reasoning-first workout assistant | Accepted |
| ADR-112 | Subscription expiry reminders and grace slack | Accepted |
| ADR-113 | Training log on profiles | Accepted |
| ADR-114 | Tenant-scoped admin fanout replaces global admin lookups | Accepted |
| ADR-115 | Dialyzer baseline paid down to zero | Accepted |
| ADR-116 | Observability dashboards and alerting | Accepted |
| ADR-117 | Reviewed tenant export and purge | Accepted |
| ADR-118 | Standalone training-log entries | Accepted |
| ADR-119 | Controller tests run under the RLS-enforcing runtime role | Accepted |
| ADR-120 | Offline outbox failure controls and command adapters | Accepted |
| ADR-121 | Tenant logo upload | Accepted |
| ADR-122 | Organization name and slug editing | Accepted |
| ADR-123 | Comprehensive analytics instrumentation | Accepted |
| ADR-124 | Injury-aware workout safety warnings | Accepted |
| ADR-125 | Personalized member programming | Accepted |
| ADR-126 | Refund receipts, provider reconciliation and accounting exports | Accepted |
| ADR-127 | Web dependency security refresh and patched OpenAPI generator chain | Accepted |
| ADR-128 | Tenant-owned scale levels | Accepted |
| ADR-129 | PR visibility for gym coaches and explicit sharing grants | Accepted |
| ADR-130 | Injury warnings on the ready screen, scaled variations and drop-off facts | Accepted |
| ADR-131 | Background and system paths under RLS | Accepted |
| ADR-132 | Coach PR dossier, legacy PR provenance backfill and grantee lookup | Accepted |
| ADR-133 | Atomic organization provisioning and tenant-scoped workout reads | Accepted |
| ADR-134 | BEAM literal area root cause and deterministic OpenAPI export | Accepted |
| ADR-135 | One staff dashboard for every role | Accepted |
| ADR-136 | Self-organising workout library and workout icons | Accepted |
| ADR-137 | Member app shell, four tabs and route moves | Accepted |
| ADR-138 | Community context: clubs, channels and posts | Accepted |
| ADR-139 | Journal visibility ladder, notes and check-ins | Accepted (§8 check-ins superseded by ADR-140) |
| ADR-140 | Journal text ontology: notes, comments, instructions, messages | Accepted |
| ADR-141 | Places, location pins and geocoding | Accepted |
| ADR-142 | The gym's public profile, drafts and canonical tags | Accepted |
| ADR-143 | Open clubs, member groups and moderation | Accepted |
| ADR-144 | Trials (and later events) | Accepted |
| ADR-148 | Media uploads | Accepted |
| ADR-151 | Filters and saved filters | Accepted |
| ADR-152 | AI usage metering per call, operation and gym | Accepted |
| ADR-153 | Club events, attendees and guest passes | Accepted |
| ADR-154 | Γύρω μου: nearby discovery, home areas and saved-filter alerts | Accepted |
| ADR-155 | QR check-in, the printed poster, static member codes and Wallet | Accepted |
| ADR-156 | Member referrals («Φέρε φίλο») | Accepted |
| ADR-157 | Photos and video in posts | Accepted |
| ADR-158 | Body snapshots, private photos and coach access | Accepted |
| ADR-159 | Wellness (water, sleep, meals) and cravings | Accepted |
| ADR-160 | Buddy για στήριξη and the coach's weekly wellness summary | Accepted |
| ADR-161 | Garmin: OAuth, push ingest, matching and the devices row | Accepted |
| ADR-162 | One journal across providers and the Box ▾ provider switch | Accepted |
| ADR-163 | WOD goals, «τι ένιωσες» feedback and the anatomy taxonomy | Accepted |
| ADR-164 | Anatomy atlas, coverage weighting and the gym's exercises per muscle | Accepted |
| ADR-165 | Muscle coverage, the qualities radar and training load in Πρόοδος | Accepted |
| ADR-166 | Insights in Πρόοδος: rules, nightly job, sufficiency and dismissal | Accepted |
| ADR-167 | Seasons: fixed-length programmes a gym sells | Accepted |
| ADR-168 | PT squads | Accepted |
| ADR-169 | Partners: training partners within a club, matches, «Κλείστε μαζί» and blocking | Accepted (club scope, club deck, staff moderation and the gym's switch superseded by ADR-280; blocking kept) |
| ADR-170 | Solo-coach tier, platform plans and the coach-centred Box | Accepted |
| ADR-171 | Native wrapper: Capacitor store apps, app links and native push | Accepted |
| ADR-172 | Phone health data: Apple Health and Health Connect | Accepted |
| ADR-173 | Widgets, the arrival reminder (geofence) and NFC door tags | Accepted |
| ADR-174 | AI scaling suggestions with mandatory coach approval | Accepted |
| ADR-175 | Voice logging: record, transcribe, parsed draft, confirm to save | Accepted |
| ADR-176 | Classes without a WOD (drafts, missing-WOD alerts) and the gym's time zone | Accepted |
| ADR-177 | One dialog shell, one popover primitive and a z-index scale | Accepted |
| ADR-179 | One canonical clock (UTC), the organiser's zone and the viewer's "your time" | Accepted |
| ADR-180 | Workouts in text sections, the WOD-assistant switch and per-section scoring | Accepted |
| ADR-181 | Tabbed WOD editor and in-place, colour-coded assistant suggestions | Accepted |
| ADR-182 | Themed dropdowns and date and time pickers instead of native controls | Accepted |
| ADR-183 | The member first-run and account interests | Accepted |
| ADR-184 | Business accounts: demo mode, the go-live gate and activation by the Palee team | Accepted |
| ADR-185 | Event organisers («Διοργάνωση ως»), co-hosting and the organiser console | Accepted |
| ADR-186 | Branch-scoped staff and the branch manager | Accepted |
| ADR-187 | Logins with up to three profiles, @handle + display name, and mail-free password recovery | Accepted |
| ADR-188 | Worldwide area and address search: GeoNames towns, our own Photon, the public Photon | Accepted |
| ADR-190 | E-shop: catalog, inventory, orders and revenue lineage | Accepted |
| ADR-191 | Partner perks: redemption methods, an open policy model and versioned terms | Accepted |
| ADR-192 | Shop analytics, revenue by stream and revenue lineage reporting | Accepted |
| ADR-193 | In-app walkthroughs: one guide engine over real screens | Accepted |
| ADR-195 | One red error notice everywhere, and a language picker on the signed-out pages | Accepted |
| ADR-196 | One inbox, the fixed Εγώ list, and a home for every sharing choice | Accepted |
| ADR-197 | One filter pattern on every list; feed types, Around level, partner disciplines and distance | Accepted (partner distance in open clubs superseded by ADR-280) |
| ADR-198 | Box › «Πελάτες μου»: the coach's home in the member app | Accepted |
| ADR-199 | Notification preferences per category and channel, checked at the bell and push chokepoints | Accepted |
| ADR-200 | Series edits, pause / cancel / delete reach this class, all upcoming classes or a date range, every nth; duplicate a class | Accepted |
| ADR-201 | WOD variation for several people at once: each programmed as if alone, results per person | Accepted |
| ADR-202 | Spaces: floor plans, unavailability, class spaces, cleaning schedule and machine placement | Accepted |
| ADR-203 | Transactional email outbox: templates, single-use link tokens, budgets, suppression | Accepted |
| ADR-204 | An existing profile accepts an owner or staff invitation; an email with an account is told to use its password or sign in | Accepted |
| ADR-205 | Verified email gates: company seats by email domain, business activation links emailed to a verified address | Accepted |
| ADR-206 | Password reset by email to a verified address (1 h link, peek then consume with the password change), handlers as fallback | Accepted |
| ADR-207 | Email change confirmed by a link to the new address, revert link to the old one, 7-day lock | Accepted |
| ADR-208 | Security notices by email, new-sign-in alert and the "sign out everywhere" link | Accepted |
| ADR-209 | Client and staff invitations sent by email: delivery status, resend, bulk caps, inbox binding | Accepted |
| ADR-210 | Owner invitation email on the outbox; share links by email | Accepted |
| ADR-211 | Sign-up that does not reveal accounts; self-service deletion with password, emailed link and a 7-day undo | Accepted |
| ADR-212 | Email deliverability: Brevo webhook, suppression state, one-click unsubscribe, budget and key-expiry alarms, retention | Accepted |
| ADR-213 | Email verification at sign-up: emailed link, resend, banner, `email_verified` | Accepted |
| ADR-214 | Form errors live in the form, on the field, in plain words; class starts never proposed in the past | Accepted |
| ADR-215 | Client data freshness by kind, and one shared realtime connection | Accepted |
| ADR-216 | One join link per client role: box-member link and athlete link (with a secret key), each on or off | Accepted |
| ADR-217 | People are shown by their roles in the business, never `users.role`; only clients have a finance profile | Accepted |
| ADR-218 | Web Push keys belong to the platform console, not to a gym's settings (moves ADR-049's editor) | Accepted (key editor superseded by ADR-277) |
| ADR-219 | Role hierarchy enforced downwards (vendor › owner › admin › staff › clients); self-added roles below one's top role | Accepted |
| ADR-221 | Find a box or coach by name; publishing the public page is a setup step | Accepted |
| ADR-222 | Record money received at the desk; the billing setup picks the receipt, paid invoice or invoice it settles | Accepted |
| ADR-223 | A new WOD written in context comes back to its form and is assigned to it; programming copies keep how they were written | Accepted |
| ADR-224 | A workout's `body` has its own shape per way of writing (free text, text sections, structured) | Accepted |
| ADR-225 | A WOD is assigned to a person (athlete or member) only when their package includes online programming or personal training | Accepted |
| ADR-226 | Class booking rules explained; approval wait may have no limit; late-cancellation cutoff in minutes (hours + minutes input) | Accepted |
| ADR-229 | The weekly workout goal is personal (the person, their coach, full-scope staff set it); the box sets only streak shields and their renewal | Accepted |
| ADR-230 | Day WODs: one WOD for a whole day, inherited by its classes (all or chosen class types), overridable per class | Accepted |
| ADR-231 | The profile's «Πολυμέσα» grid: photos and videos from posts, same visibility as posts | Accepted |
| ADR-232 | Staff book or move a member into a class: one transaction, no late charge, server-listed choices | Accepted |
| ADR-240 | Fiscal context, business legal identity and country profiles (GR, CY, DE, AT, CH, LI, LU, FR, BE, MC, GB, US) | Accepted |
| ADR-241 | Immutable fiscal documents, gapless series, VAT by rate group, credit notes only | Accepted |
| ADR-242 | Inalterable fiscal journal: hash chain, Ed25519 signatures, period closings, audit archive | Accepted |
| ADR-243 | Reporting fiscal documents to myDATA: outbox, sandbox and AADE gateways, document mapping | Accepted |
| ADR-244 | Tax categories on packages, products and variants; stable sale lines for `Fiscal.issue`; US sales tax port with a manual rate table | Accepted |
| ADR-245 | Country document templates (PDF/HTML, Swiss QR-bill, myDATA mentions) and accounting exports (DATEV, Xero, QuickBooks, Sage, bexio, CSV, JSON) | Accepted |
| ADR-246 | Online payments through the business's own provider account (Viva, Stripe, sandbox), webhooks as hints | Accepted |
| ADR-247 | Saved cards, recurring charges within the payer's consent, autopay and dunning | Accepted |
| ADR-248 | Selling packages and shop orders online, booking after payment, 14-day withdrawal | Accepted |
| ADR-249 | Tap to Pay at the desk through the Viva.com Terminal app: signed app-to-app request, result confirmed with Viva, `card_terminal` money with its document | Accepted |
| ADR-250 | Peppol e-invoicing: UBL 2.1 / BIS Billing 3.0, outbox with uncertain never resent, access point port (sandbox, fiskaly E-INVOICE since 2026-10-29; Storecove retired) | Accepted |
| ADR-251 | Till security devices: cloud TSE (DE), RKSV (AT) and SIGN FR (FR, ADR-266) through fiskaly, signatures on a side table, outages recorded; invoices paid at the till signed too (update 2026-10-29) | Accepted |
| ADR-252 | Documents and simple electronic signatures (evidence, PDF certificate), health certificates, booking gate | Accepted |
| ADR-253 | Box screen: TV paired with a code, display token, today's classes/WODs/leaderboards, automatic focus and staff override; the class's coach pins their own class (update 2026-10-29) | Accepted |
| ADR-254 | Importing clients from a CSV file: Imports context, dry run, idempotent apply, held profiles, undo | Accepted |
| ADR-255 | Setup recipes per box type and the settings catalog («Προχωρημένα») | Accepted |
| ADR-256 | Store apps: physical services paid through the box's provider in the in-app browser, digital-only packages and Plan (Palee) not sold in the apps, /pay/return app link | Accepted |
| ADR-260 | What members pay online (per-purpose switches), failed saved-card charges: member and staff notices, Εκκρεμότητες tab | Accepted |
| ADR-261 | One-button connection of the business's Stripe (Connect OAuth) or Viva (ISV) account; platform credentials, signed state, disconnect | Accepted |
| ADR-262 | Every recorded payment (desk or online) issues its fiscal receipt once the fiscal identity is complete; part payments split per tax group; idempotent per payment | Accepted |
| ADR-263 | Member payment screens: buy a subscription package, pay an invoice, saved cards and autopay, withdrawal, /pay/return with the sandbox page, the box's sales page; API adds provider, services, autopay at checkout, dated visits without withdrawal | Accepted |
| ADR-264 | Tap to Pay for walk-ins' free sales (memberless Finance stream sale with its receipt, idempotent per intent); tips (staff's, not revenue) and card surcharges (revenue on the sale's receipt) Viva confirms on top of the amount | Accepted |
| ADR-265 | Credit note reason (immutable, hashed, printed, UBL note) and refund to the card that issues the note; «Αποστολή με email» of a document PDF through the outbox (attachments); «Συμπλήρωση από το ΑΦΜ» from AADE RgWsPublic2 with the business's own encrypted credentials | Accepted |
| ADR-266 | French till receipts signed through fiskaly SIGN FR next to Palee's own journal (ADR-241/242); fiskaly must confirm certification coverage in writing; Monaco not covered | Accepted |
| ADR-267 | Draft `/privacy` and `/terms` pages (12 locales, sub-processors from the code); minimum age 16 as an explicit confirmation enforced in the API (no date of birth); «Λήψη των δεδομένων μου»: one ZIP of the person's own data across contexts, built by a job in the person's own sessions, short-lived links, email notice, one a day | Accepted |
| ADR-270 | Structured WOD plan: flow, set structure and add-ons (presets as shortcuts), values stored as typed in `workout_sections.plan` | Accepted |
| ADR-271 | «Πωλείται online»: connecting a payment provider puts active paid packages on sale once and tells the owner; the owner's per-package choice is stamped and never overridden; `online_visibility` on staff package rows from one rule module (`PackageSale`) shared with the public Σελίδα πακέτων | Accepted |
| ADR-272 | «Είσπραξη» step by step with Tap to Pay on the staff phone (mockup pilot-gaps 2 A); the terminal result names its fiscal document and availability its reason; box role `guest` («Επισκέπτης», lowest client tier, granted at the desk through a definer function, no member-app access); tip owner written once (who started it, the sole front desk person, or the front desk role); walk-in receipt as a signed QR link; walk-in renamed «Πελάτης χωρίς λογαριασμό» | Accepted |
| ADR-273 | Fiscal «Συνδέσεις» in Στοιχεία τιμολόγησης: «Δοκιμή σύνδεσης» behind every fiscal port (on save, on demand, about every 3 months, sooner after failures), stable error codes instead of provider text, owner notified when a connection becomes invalid; per-box `managed_by` lets the Palee team fill a box's connections from the vendor console, audited without secrets | Accepted |
| ADR-274 | Member status from subscription charges: every priced subscription period is charged (assignment + hourly run), `status_shown` folds money into the status staff see, values staff set by hand are kept with who/when/from/to in `finance_value_overrides` (status overrides lapse when the automatic value changes), «Οφειλές» in «Εκκρεμότητες» | Accepted |
| ADR-275 | Workout types: one fixed list grouped in families (martial arts and dance included), the gym chooses which its editors offer; stats, badges and colours read the family | Accepted |
| ADR-276 | Unsaved edits on staff forms: draft with undo/redo, save bar, ask before leaving a tab | Accepted |
| ADR-277 | The server makes and keeps the Web Push keys (encrypted); the platform console shows status, contact and «new keys» only | Accepted |
| ADR-280 | Public Partners («Συναθλητές»): one deck for all of Palee in Feed › Γύρω μου; account-level rows; verification once per account through an active membership or two sponsors plus a Palee check (SMS code, selfie with a code seen by a person, no face recognition, deleted within 7 days); 18+; Palee-level report queue; deterministic «Κλείστε μαζί» suggestions; SMS port with a Brevo adapter | Accepted |
| ADR-282 | Anyone writes to a box; the box answers from one shared inbox worked out from roles at read time, «Προπόνηση» and «Φέρε τον coach» bring in coaches, newcomers limited and blockable, notify all until someone answers | Accepted |
| ADR-285 | «Κίνητρο» replaced by «Επίπεδο XP» (derived from stats), «Βελτίωση δύναμης» (PR 1RM trend) and «Επόμενο ορόσημο» on Πρόοδος | Accepted |
| ADR-286 | Injuries a member records reach their boxes per injury («Να το δει το box μου», on by default); coaches reach own clients only on every injury action; staff profile shows admin_only reports; every staff read logged in injury_access_log | Accepted |
| ADR-290 | Floor plans grow: the room of a class coloured on the plan from the class details (gym switch, per-floor when >1 floor), room photos (each off the public page until 🌐), a visual cleaning checklist answered point by point (note required when not cleaned, front desk told), up to 10 photos per machine log line, machine pins on the plan under the log | Accepted |
| ADR-291 | A box without online payments: packages shown with «Το θέλω» and desk instructions; a request waits 14 days as «Περιμένει πληρωμή» (own table, grants nothing) in «Εκκρεμότητες», where «Είσπραξη» assigns and records it via ADR-222; queue names link to the account; shop orders get QR + pickup code with a saved PNG pass and no disabled online option | Accepted |
| ADR-300 | Operation registry: one spec per use case generates REST, MCP and LLM tools; previewable commands, problem details, idempotency keys, ETags (v4) | Proposed |
| ADR-301 | AI agents as delegated principals: rights intersected on every call, durable runs, Rule-of-Two policy, approvals, one LLM provider port, multi-agent via delegation (v4) | Proposed |
| ADR-340 | Card surcharge on online and desk card payments, per box, only where the law of the box's country allows it (EEA/UK non-consumer cards, US/CA credit cards with caps, none elsewhere); quoted before paying, recorded as revenue on the receipt | Accepted |
| ADR-341 | Coach pay and commissions: own context with rules (per class, attendee, session, % of sales), periods, statements, approval and CSV export; reads Scheduling, Appointments and Finance through a port; never a fiscal document | Accepted |

| ADR-342 | Purchase and booking rules per package (who may buy, purchases per person, prerequisites, bookings per day/week/open) enforced by the API at purchase and booking | Accepted |
| ADR-344 | Leads («Ενδιαφερόμενοι»): one fixed pipeline per box (new, trial, offer, converted, lost with reason), owner, tasks, history kept after conversion (automatic on membership activation), CSV import, idempotent intake ports for the box site and prospects | Accepted |
| ADR-345 | Public lead intake: published boxes only, rate limit + honeypot + timing + link rules (spam answered like an enquiry), required contact consent with text version, separate marketing consent, lost leads purged after two years | Accepted |
| ADR-346 | Automations from six ready recipes (welcome, trial follow-up, missed classes, renewal, birthday, win-back), off by default; outbox with SKIP LOCKED, quiet hours in the box's zone, opt-out, consent; channel port with in-app and email now, SMS (Brevo, W3) later | Accepted |

| ADR-347 | Members at risk («Σε κίνδυνο»): nightly rule-based 0–100 score with reasons and points, levels, suggested action, staff list with «Επικοινώνησα» and snooze; entering high starts the win-back recipe | Accepted |
| ADR-348 | SMS (Viber, WhatsApp later) from the box through one `MessagingChannel` port: sandbox and Brevo SMS adapters (ANR's choice), an idempotent outbox with row-locked claims, retries and receipts, one tokened webhook URL per box, E.164 numbers; provider comparison with prices | Accepted |
| ADR-349 | Palee's Brevo account by default (the box's own key under «Προχωρημένα»), estimated and charged cost per message, monthly budget cap per box, quiet hours on the box's clock (21:00–09:00), SMS parts | Accepted |

| ADR-350 | Consent per contact, channel and purpose (Ενημερώσεις / Προσφορές), never assumed; STOP replies stop every channel; message wording per key and language (box overrides, WhatsApp approved templates) | Accepted |
| ADR-351 | `SendThroughChannel`: the narrow API automations, staff and system notices use; `AutomationSmsChannel` for W2's automations | Accepted |
| ADR-352 | Box website: section keys filled from the box's own data (no page builder), optional public timetable, `/api/public/sites/:slug`, custom domains with DNS TXT proof and CNAME, TLS by the existing ingress (ops list + Caddy ask endpoint) | Accepted |
| ADR-353 | Website forms (trial, contact) through an outbox to the `LeadIntake` port W2 implements; idempotent on submission id; personal fields cleared after delivery | Accepted |
| ADR-354 | Box tags (Meta Pixel, GA4, GTM) load only after consent; equal accept/reject; 6-month choice; insert-only pseudonymous consent log; optional Meta Conversions API with hashed data and an encrypted token | Accepted |
| ADR-355 | Google review asks at an attendance milestone for every eligible member alike; never gated by a score or rewarded; opt-out; staff see counts only | Accepted |

| ADR-356 | WOD leaderboard filters (division, age group, scale, branch, window, buddies) and a percentile per score (≥ 5 results); division and birth year on the per-box opt-in; comparison only for those who opted in | Accepted |
| ADR-357 | Content-addressed WOD snapshots on assignment, run completion and logged score; day tags Χωρίς WOD / Μερικά με WOD / Όλα με WOD in day-workouts | Accepted |
| ADR-358 | Explainable fitness profile v1: benchmark PRs → points per domain with reasons, overall from ≥ 2 domains, «Τι να δουλέψεις», own data only | Accepted |
| ADR-359 | Visit badges on class lists and check-in; calendar feed with stable UIDs, SEQUENCE, CANCELLED seats and a per-booking invite; staff notes the front desk reads | Accepted |

| ADR-364 | Public status page (CP-G4): per-minute probes of app, search, files, email, payments and fiscal; incidents and maintenance from the platform console; public cacheable data API with 90-day uptime; double opt-in status emails; documented option to host it outside the cluster | Accepted |
| ADR-365 | The box downloads all its data at any time (CP-G5): owners get one ZIP of CSV files built from every context's ADR-117 export in their own RLS session, without members' personal tables or secrets, one a day, kept 7 days | Accepted |
| ADR-366 | Status incidents in any language: Gemini translation port with an editable English preview marked as automatic (published untranslated when it fails), stored source language and English copy, publisher shown in the console; public page at status.palee.app and /status, platform console, in-app strip for affected people only | Accepted |
| ADR-367 | The box's data export carries its photos and PDFs in ZIP parts of bounded size next to the CSV ZIP, and one email to the owner when it is ready; card in Settings › Business between ownership transfer and closing | Accepted |

| ADR-368 | A box's own email provider over SMTP (advanced; Palee sends by default): encrypted password never returned or exported, «Δοκιμή σύνδεσης», box-origin templates go through it when checked, platform mail always through Palee, fallback on a refused password, DNS guide data, no private hosts | Accepted |
| ADR-369 | Palee's margin on Palee-managed messages: platform setting in basis points per channel (vendor console), box price = provider cost + margin rounded up and frozen per message, budget cap on the box price, monthly charge read model for billing; no margin on the box's own account | Accepted |
| ADR-370 | Programme marketplace: boxes and coaches sell programmes built from their own structured WODs; publishing freezes the WODs as hidden copies into immutable versions; `box` or `marketplace` listing (cross-business catalogue through a SECURITY DEFINER projection); preview days; one review per purchase, hidden with a reason, never deleted by the seller | Accepted |
| ADR-371 | Buying a programme: checkout on the seller's own provider (purpose `programme`), Finance stream sale `other` / `programme_purchase` with its fiscal document, the purchase as the grant (WODs scheduled from the buyer's start date), withdrawal within 14 days less the part provided plus the seller's refund rule, staff refunds, web only (ADR-256) | Accepted |
| ADR-372 | Reserved for the prospect assistant on the box's public page (CP-C8): moved to v4 with the shared LLM port (ADR-360..363), number kept unused | Moved to v4 |
| ADR-373 | Reserved for prospect leads and hand-off from the assistant (CP-C8): moved to v4, number kept unused | Moved to v4 |
| ADR-374 | Race your past self: idempotent split marks per segment/round (section ordinals align copies of a benchmark), the previous attempt by workout identity, a pace line live and in results; progress saves leave marks (amended 2026-11-03) | Accepted |
| ADR-375 | Watch companion: the watch talks only to the phone; contract v1 (watch plan, commands over existing idempotent calls, numbered heart-rate batches, pairing with 426 upgrade); offline queueing; native targets pending; offered only when a WOD is opened with a connected watch, class WODs after check-in, box members asked 5 times then auto, free athletes always asked (amended 2026-11-03) | Accepted |
| ADR-376 | Barcode in meals: GS1 check, Open Food Facts behind a port with a cache/outbox (ODbL attribution), no energy stored, a suggested hand portion, macros only with a coach's macros and not hidden, own foods as the manual fallback | Accepted |
| ADR-377 | Belts and levels: ladders per discipline (a workout type), ranks with stripes, requirements and a suggested scale level, coach-decided promotions and withdrawals, PDF diplomas (with the box logo and the coach's signature, 2026-11-03 amendment) | Accepted |
| ADR-378 | Public API v1 at `/api/public/v1`, generated from the first operations of the ADR-300 registry; per-box API keys (hashed, scoped, rotated with 24 h overlap) acting for their maker with rights recomputed per call; Idempotency-Key, preview, problem details, 120 req/min per key; OpenAPI 3.1 document | Accepted |
| ADR-379 | Signed webhooks: thin events from domain events, outbox with leases, `Palee-Signature` HMAC with timestamp, 9 attempts over ~3 days, delivery log and replay, SSRF guard; REST hooks and the Zapier/Make mapping and submission list | Accepted |
| ADR-380 | Mailchimp/Brevo list sync: only members who said yes (own consent, off by default), email + first name, unsubscribe never delete, hash-only memory, unsubscribed on account deletion | Accepted |
| ADR-381 | Doors: DoorController port with sandbox, Shelly and Kisi adapters; opening with the check-in proof of presence; entry rules (staff, active member, hours, booked window or open gym); fail-secure when offline; 180-day access log | Accepted |
| ADR-382 | Coach pay additions: fixed pay prorated by days, % of own clients' or all subscriptions, groups per rule, payments by hand and non-taxable reimbursements with notes, overtime (hours above a weekly threshold) and allowances catalogue, gross/net per line with separate subtotals, internal pay statement PDF, profile and Finance summary | Accepted |
| ADR-383 | Money UI placement: card surcharge 3-step guide in Settings › Πληρωμές, surcharge line in member checkout, «Τι κάρτα έδωσε;» at «Κάρτα στο POS», «Αμοιβές coaches» tab in Finance (rules, periods, overtime and allowances), pay in the staff profile, «Οι αμοιβές μου» at /admin/my-pay; package rules under «Προχωρημένα» in the wizard; `booking.weekly_limit` removed | Accepted |
| ADR-384 | Leads and members at risk: every staff action is logged with who and when (`retention_risk_actions` for «Επικοινώνησα» and «Αργότερα», leads already in `lead_events`); member detail answers `{member, actions}`; the staff screens show both logs | Accepted |
| ADR-385 | SMS screens: usage by source and state, «Ενημέρωση συμμετεχόντων» of a class (app first, SMS for those without a push device, priced before sending), a per-event SMS switch and the organiser's event SMS summary | Accepted |
| ADR-386 | In-app reviews of a box: stars and optional text by people who checked in, one each, first names only, the box replies but never deletes, apart from Google's; review asks no longer need a Place ID and show once (no reminders) | Accepted |
| ADR-387 | The box's Google listing from the Places API with Palee's server key: find by name (Place ID fallback), daily snapshot of the rating and the number of reviews (review texts no longer read, stored or shown until a legal check, amendment 2026-11-03), behind a port with a sandbox | Accepted |
| ADR-388 | Box website v3.1: «Events» and «WOD της ημέρας» sections, the box's language plus English (/en, EN texts), «Στείλε τις οδηγίες» for the own domain with a status link, website requests notify the lead's owner or the staff of «Ενδιαφερόμενοι» | Accepted |
| ADR-389 | v3.1 training floor screens (leaderboard chips and percentile, day tags, fitness profile, «Νέοι σήμερα», calendar offer, note audience, technique video) and `GET /me/executions/:id/workout-snapshot` (and training-log entries): the WOD as performed and whether it changed | Accepted |
| ADR-390 | SMS without invented defaults: the box types its monthly cap before SMS go on (none, nothing is sent), quiet hours start on (21:00–09:00 on the recipient's clock, amended 2026-11-03) and hold only offers, service messages always go; marketing SMS end with a short signed unsubscribe link (`/u/:token`) instead of «reply STOP» | Accepted |
| ADR-392 | Booking email with the calendar invite: one outbox email when a seat is confirmed, its class moves or the seat or class is cancelled, `.ics` attached (`METHOD:REQUEST`/`CANCEL`, the feed's UID, growing SEQUENCE), times on the gym's clock, one switch «Email κράτησης με ημερολόγιο» (`bookings`/`email`, on by default); supersedes ADR-359's «push only» | Accepted |
| ADR-393 | Only the people who logged a WOD hear that staff changed it: notification `logged_workout_changed` (category `coach`) once per save, about their latest run or score whose snapshot now differs, never the editor, linking to the Journal entry with «Το WOD άλλαξε από τότε» | Accepted |
| ADR-394 | A Palee-wide board for benchmark WODs: the coach tags a WOD from a 33-benchmark list (23 anchored + 10 leaderboard-only), scope chip «Όλο το Palee», separate consent (`share` / `see_only`), cross-box read only through two narrow SECURITY DEFINER functions | Accepted |
| ADR-395 | «Επίπεδο φυσικής κατάστασης» v2: lifts as a multiple of body weight when entered, age percentages per 5-year band from 35 (coach-set, off until filled), change since the period start next to each domain, display «Όλα / Μόνο πρόοδος / Τίποτα» with a stricter per-box coach override («Το όρισε ο coach σου») | Accepted |
| ADR-396 | A box's own SMS vendor besides Brevo: Twilio, Vonage, Infobip, Yuboto, Apifon adapters behind the MessagingChannel port (own account only), each vendor's fields (`VendorRules`), secrets encrypted incl. Vonage's signature secret (`webhook_secret`), signed receipts where offered (Twilio, Vonage), GET webhook for Yuboto, ADR-390 rules unchanged; vendor picker and guides under «Προχωρημένα» | Accepted |
| ADR-397 | «Αναφορά» on box reviews by members or by the box, decided only by the Palee team (keep, hide, remove) in a cross-box queue; a report changes nothing until then, so a box can never hide a review; fixed reasons, rate limits, statement of reasons to the author and outcome to the reporter (DSA Art. 16, 17), restore from the decided list, moderation address in the website footer, removed texts purged after 6 months, daily summary to the Palee team, audit trail, GDPR export and deletion | Accepted |
| ADR-398 | Own-domain certificates: the API creates one Ingress per verified custom host in its own namespace (service account, server-side apply, outbox with retries, hourly sweep of orphans), cert-manager issues the certificate through a namespaced HTTP-01 Issuer, and the domain card shows the certificate's state with a plain reason | Accepted |
| ADR-400 | Rank templates as a researched catalogue (75 ladders, `source` federation or palee, gettext domain `rank_templates`, Greek complete, other languages for names), new workout kinds (artistic and rhythmic gymnastics, trampoline and tumbling, acrobatics, parkour, judo, karate, taekwondo, kung fu, Krav Maga, ballet, contemporary, Latin and street dance, skateboarding), skills ticked one by one per member (`rank_skill_checks`) | Accepted |
| ADR-421 | More free food sources for «Σάρωση barcode»: a chain behind the FoodDatabase port (own foods and cache first, then Open Food Facts, USDA FoodData Central with a free key, licensed product lists as the Greek source), per-source timeouts in a total budget, one source and credit per cached row; barcodes nobody had counted per country for the platform console; «Φωτογραφία ετικέτας» prefills «Δικό μου τρόφιμο» from label photos (platform vision call, photos never stored, stays private); addendum: «Μοιράσου το», an explicit opt-in that puts a barcoded own food (data only) in the public cache as `palee_members` (never over a public source, first share wins, audited) and queues it for Open Food Facts' write API | Accepted |
| ADR-460 | Deleting and hiding notifications: trash and closed eye on each bell card (hover/focus overlay, swipe reveal on touch), soft delete `deleted_at` excluded from every read path, «Αναίρεση» restore within 60 s, bulk delete by ids or filter from Ρυθμίσεις | Accepted |
| ADR-463 | Staff say once whether they also train with Palee: after the first-run photo, staff (any staff role) answer «Θα προπονείσαι κι εσύ με το Palee;»; «Όχι» finishes the first run; `users.trains_with_palee` (NULL = not asked, reads as true) via `PUT /api/me/trains-with-palee` and `/auth/me`; switch in Εγώ › Ρυθμίσεις; `false` hides athlete-only prompts through one web helper `usesAppAsAthlete` | Accepted |
| ADR-461 | Exercise names are free text with fuzzy suggestions in three groups (your own, your box's WODs, Palee), typo-, Greek- and abbreviation-tolerant; the WOD editors' ExerciseCatalog stays the one source (search-only aliases, Greek synonyms) and grows only by the Palee team approving typed names as entries or aliases (candidates, audit trail); Meilisearch index with a pg_trgm Postgres fallback; names remembered off the save path (Oban) | Accepted |
| ADR-462 | Staff analytics: one `AnalyticsFilter` (from/to gym-local dates with previous-period values, class, package, tenure and opt-in age/gender dimensions incl. unknown, k-anonymity under 5), dimension snapshot columns on events and attendance, a metric registry with reversible per-metric resets for owners/admins (`reset_analytics`, audited) and members (scope member, never affecting box views), and «Κατανομή γεγονότων» grouped by category | Accepted |
| ADR-450 | A profile deleted while it owes a box: the box keeps name, email and SMS number (`finance_debtor_contacts`) until the debt is paid, shows them on «Οφειλές», emails the reminder to the kept address | Accepted |
| ADR-451 | «Καταγραφή προπόνησης» sources follow role and package: Τμήμα for box members whose package covers classes (or a booked class to log), assigned WODs for online programming / personal training (or an assignment to log), the library by the self-selected-execution rule (staff, a member with the library, an athlete only by explicit grant) and only with a published WOD, Ελεύθερη always; `available_sources` in the API, enforced on create | Accepted |
| ADR-452 | myDATA: claimed documents go in one InvoicesDoc with a claim heartbeat before every call; after a lost answer (or AADE's "already sent") the document is looked up by its keys in RequestTransmittedDocs and its MARK taken; staff hear about refused or failed documents (notice once a day, «Θέλει προσοχή»); the cron fans out one run per box; live test against AADE's development API when test keys are set | Accepted |
| ADR-490 | Class type «Επίπεδο» becomes a multi-select (`class_types.levels`: beginner, intermediate, advanced; empty = all levels, which matches every level filter in Πρόγραμμα, box page, Γύρω μου and Partners; legacy `all_levels` ignored); «Εκδήλωση» moves under «Προχωρημένα» with a badge on the card; every advanced option gets a hover/focus tooltip and a press-to-open info box (`ExplainedSetting`) | Accepted |
| ADR-500 | Reminder schedule for a subscription not renewed: X days before (existing), on the end day and the day after (two box switches, on by default), then every `payment_reminder_interval_days` until renewal or leaving; members who owe get the payment reminder instead | Accepted |
| ADR-510 | Pay items are «Κάθε περίοδο» (automatic: overtime from classes; allowances added to everyone with the roles, per pay period/month/week/day, removable per person per period) or «Μία φορά» (one person, one open period: overtime hours × rate with a reason, a saved allowance or «Άλλο ποσό»); manual lines group apart; forms filtered by the person's roles; nested switches fold into an Ink dropdown | Accepted |
| ADR-520 | Every text of the box website is translatable into any of the app's languages: generic `ContentTranslations` context keyed by subject/field/locale with source hashes (missing / stale / machine / ok), languages chosen and shown separately, «Μεταφράσεις» side by side with filters, «Ένα-ένα» and machine fill that never overwrites a person; replaces ADR-388's `about_en` and FAQ `_en` fields | Accepted |
| ADR-540 | A bought programme is a sequence of days: a training day not done by its date is «Έμεινε πίσω»; «Κάν' τη σήμερα» moves it to today and the later days not done or skipped by the same amount (assigned workouts and deliveries with them, `ends_on` follows, capped at the programme's length past the planned end), «Παράλειψη» lets it go; refunds keep the planned period | Accepted |
| ADR-541 | A programme's cover photo: `programme_cover` public media, edited in the browser (16:9 crop, 90° rotation, zoom, brightness), the rendered cover, its original and the edit kept so editing starts from the original; `cover_url` everywhere, removing it brings back the theme strip | Accepted |
| ADR-542 | Equipment keys beside the canonical exercise catalogue (unknown stays unknown, never `none`); a programme's «κύριος εξοπλισμός» (by sessions, at most 5) and «περίπου ανά προπόνηση» (only when every WOD has a duration) derived from its WODs and frozen with each version; the author adds or removes keys; the public page outlines each locked day (workout type, minutes) and names the coach | Accepted |
| ADR-543 | «Προγράμματα» on the box website: on by default and shown only when the box sells a programme (like events), the first three cards and the total | Accepted |
| ADR-544 | The programme editor: `readiness` («Λείπουν N πράγματα», blocking or advisory, empty weeks by number) on every staff payload; copying weeks stays a client operation on `draft_days` | Accepted |
| ADR-545 | One language button «flag + code ▾» (`ui/LanguageMenu`), two presses: top right of «Εγώ», the signed-out pages and every box website bar; rows flag · ISO code · own-script name; one flag per language (EN 🇬🇧, AR 🇸🇦, PT 🇵🇹) as SVGs, not emoji | Accepted |
| ADR-551 | Workouts only while access is open: one rule `EntitlementPolicy.access_open/1` (blocked or inactive close it; no finance, grace or a package bought ahead keep it) behind `AuthorizeWodAccess`; /my-workouts and workout reads 403, the schedule drops WODs (`wod_locked`), today items drop the programme and WOD; staff never gated | Accepted |
| ADR-552 | «Γίνε μέλος box» is the main action of every box page for non-members (Spark, full width; follow becomes outlined); `joining: {packages, join_link}` on the public page decides where it leads: packages, else the member join link, else a request staff accept («Ζήτα να γίνεις μέλος»), never a dead end; buying a listed package admits the buyer even with the link off | Accepted |
| ADR-555 | Guests see the landing on `/`, `/login`, `/register` (`GuestLanding`): phones get seven stories (pause button, hold to pause), tablets and up one dark first screen with the animated phone and a Spark «See more»; the form (`AuthPanel`) opens in a bottom sheet or a blue end drawer; the tagline (never translated) also on the loading screen, the first sign-up step and the end of «Εγώ» | Accepted |
| ADR-565 | «Μοιράσου» after a WOD, a new PR, a Journal workout or a finished challenge: a Story/square share card (score, exercises and loads, box, leaderboard place, palee.app, tagline, optional photo) through the device's share sheet, «Και στο Palee» on by default; auto-post of finished WODs asked once (`auto_post_workouts`, null until asked) with «Αναίρεση» | Accepted |
| ADR-560 | The exercise catalog, muscle taxonomy, fitness qualities and each exercise's muscles by role (primary, secondary, stabilizer) and qualities are reference tables (composite FK keeps targets on groups and heads); each pod keeps one indexed copy in `:persistent_term`, reloaded when a trigger-bumped revision moves (30 s poll); the vendor console approves entries with targets and edits targets, audited | Accepted |
| ADR-570 | Free-text editor: inline exercise suggestions at the caret (Palee, box, mine; ghost completion; Tab always, Enter after ↑/↓, Esc) and a mandatory yes/no dialog on publish for every fuzzy match; decisions are `exerciseLink` marks in the document, the box remembers «Ναι», edited goals only grow | Accepted |
| ADR-571 | Text-section timer: «Χωρίς χρόνο» is every section's default (a missing timer publishes as it); the timer row shows the coach's three most used timers (then the gym's, then AMRAP 12 / EMOM 10 / For Time 12), «Χωρίς χρόνο» and a Deep format dropdown with its chevron (`GET /admin/workouts/frequent-timers`) | Accepted |
| ADR-638 | «Γίνε μέλος» (Spark) beside every «Ακολούθησε» of a box or coach (box search, Συνδέσεις › Box, door scan); API `my_join` / `join` = none, requested, member or staff from one batched read; the button opens `/b/<slug>?join=1`, which continues the ADR-552 join flow | Accepted |
| ADR-641 | Box page «Coaches»: whole names wrapped; signed in → `/people/<id>`, visitors → sheet with the bio of public accounts (`palee_public_bios`); «Ιστοσελίδα» link under the box name to its own domain or `/b/<slug>?site=1` (website even when signed in) | Accepted |
| ADR-642 | A box member when the purchase is real: «Συνέχεια» lets a newcomer in as a marked guest; «Το θέλω» or a package makes them a member; a request closed with no package makes them a guest again; buyers who never bought are carried over | Accepted |
| ADR-650 | WOD formats in the text editors' suggestion list (canonical list from the structured flows and presets, coach's most used first) and the timer set from the text: green «από το κείμενο» chip, a change by hand wins, several formats → first + «βρέθηκαν N», confirmation row on publish, per text section | Accepted |
| ADR-660 | Remove a package completely: red «Αφαίρεση πακέτου…» in the Πλάνο popover; gives nothing from today; untouched unpaid invoice cancelled or kept owed by staff choice (only `manage_billing`, front desk keeps the debt), partly paid rest stays owed; 60 s «Αναίρεση» toast, then bookings cancelled and bell + push with the optional shared reason | Accepted |
| ADR-681 | Free packages on the package page: the package's switch «Φαίνεται στη Σελίδα πακέτων» (listed until turned off), «Το θέλω» for everyone, staff «Ενεργοποίηση» with nothing collected or owed, person notified (`package_request_activated`), «Δωρεάν» tag in place of the price; ADR-553 audience still applies | Accepted |
| ADR-784 | A member's money from their profile: one shared «Οικονομικά» component on the profile tab and the ledger side panel; one dated, tinted list of movements with filters; «Πληρωμή» per open charge with «Εξόφληση όλου»; «+ Χρέωση για κάτι νέο»; header payment only while owed and off the tab; staff line on the social profile without amounts; links open `?tab=finance` | Accepted |
| ADR-795 | When a package starts: the box chooses the first completed class or WOD (default) or the payment; a package that changed while it waited is reviewed by the member («Το κατάλαβα», important / serious / warning, first period at the paid price); per-package «Έναρξη ισχύος» removed; «Ενεργοποίηση πακέτου» without a made-up payment (later / paid now / free); «Έλαβες πραγματικά τα χρήματα;» with «Να μην εμφανιστεί ξανά σήμερα» per account; always-asked confirmations for forgiving, free packages, class cancellation, staff roles and exports | Accepted |
| ADR-797 | «Εκκαθάριση συναλλαγών»: one search for name, email or document number, «Φίλτρα» (customer, from–to with quick chips, package incl. inactive, kind), rows with customer, package and status in words, keyset pages with «Περισσότερες», details in a side panel (member link, lines, linked records) with the cleanup last and closed until asked | Accepted |
| ADR-805 | A member's own WOD from the profile («Ξεχωριστή προπόνηση») without online programming: nothing more on a day with a booked class, otherwise one class visit from the package (strict coverage), otherwise online programming / PT as before, else 403 `member_wod_not_covered`; profile `programming.class_visits` opens the mode | Accepted |
| ADR-812 | Every role of a client in the finance ledger («Ρόλοι», chips), changed there one person at a time with a preview and undo (bookings cancelled, package kept); the finance type follows the roles on every change (one source of truth) | Accepted |
| ADR-830 | «Τι παραστατικό εκδίδει το box»: receipts, invoices, both (receipt by default, invoice to a buyer with billing details, receipt once at the desk) or none from Palee; buyers' billing details (member, corporate client), invoices-only needs them before payment, «Μετατροπή σε τιμολόγιο» (credit note + invoice), corporate invoices as legal invoices | Accepted |
| ADR-786 | One payment for several open charges: «+ Πληρωμή» with 2+ open charges lists them, staff tick and set an amount per charge, total adds up; one document per charge, oldest due first, every share checked before money is recorded, replay-safe per share | Accepted |
| ADR-831 | Shop orders issue their receipt or invoice (ADR-830 rules) on every way they are paid, refunds credit it, number linked on the order and its Finance invoice, hourly retry, invoices-only check, desk «Παραστατικό» in the Ταμείο and at pickup | Accepted |
| ADR-880 | For Kilos («Για κιλά»): the For Time clock scored by the load lifted (kg, more is better), in the timer picker, text formats, the structured editor (seventh flow), runners, scores and leaderboards; "counts up" became a property of flows and timers instead of a name check | Accepted |
| ADR-980 | Appointments (PT sessions, assessments) are for in-person clients: an «Online αθλητής» only is offered and books none (422 `online_athlete_books_no_appointments`) and never sees the tile/tab; «Κράτηση» confirms first; no open slot leads to «Στείλε μήνυμα στον coach» (box chat, topic training, prefilled) | Accepted |
| ADR-990 | Club sizes follow the member-count setting: `palee_open_club_member_counts/1` answers only for businesses with `show_member_count` on (null otherwise), staff count their own open clubs in tenant scope, `palee_member_count_shown_ids/1` gates every club «Μέλη» count | Accepted |
| ADR-995 | «Δεν περιλαμβάνεται στο πακέτο» only for package 403 codes (other 403s show their own message) and the card names the service plus the package options to ask for; `/landing` and own WOD snapshots open to athlete-only clients | Accepted |
| ADR-997 | A check passes when any role the person holds passes it: server checks read the membership role set (request a workout, coach drill-down, calendar feed, assignment audience with programming→class-visit fallback, execution source); web AuthGuard, Feed WOD banner and workout-run fallbacks follow every held client role | Accepted |
| ADR-998 | One rule for giving a person a WOD on every path (`AuthorizeWodDelivery`): new assignment, people added on edit (now charged a class visit or touchpoint too), library «Ανάθεση σε αθλητές», profile calendar; assignee picker, coaching aggregates, drill-down, training history, self-selection and class placement read the role set | Accepted |
| ADR-1040 | @mentions: ids in the text (`@[u:…]`, `@[o:…]`, `@all` `@coaches` `@staff` `@class`) with today's names beside it, in posts, comments, events, group chats, staff notes, bios and Journal notes; blocks and «Ποιος μπορεί να με κάνει tag»; box/coach tags tell owners, admins, front desk; 30-day guest view of a closed club's post with a per-club switch; «Με αναφέρουν» filter; limits from /platform | Accepted |
| ADR-1050 | The Feed's one bar «Φίλοι · Box · Palee · Γύρω μου»; Journal card answers, faces and starters per question; questions by the hour; «Πήγες;» before «Πώς πήγε;» without a check-in; «last WOD» push only after a recent workout | Accepted |
| ADR-1070 | Posts mix photos, videos, GIFs (uploaded → silent looping MP4, or GIPHY by reference), audio (AAC, recorded in the app) and PDFs, up to twenty items; clips up to ten minutes, videos up to 2 GB; capabilities by kind | Accepted |
| ADR-1075 | GIF search from several libraries: GIPHY, KLIPY and «Ελληνικά» (KLIPY for Greece) as tabs, each searched and loaded by the browser, kept as `<provider>:<id>`; one PG-13 rating mapped per provider | Accepted |
| ADR-1090 | Messages (person conversations and box/coach threads) carry photos, videos, GIFs, safe files (PDF, Office, OpenDocument, text, CSV ≤ 25 MB) and a location (current, a pinned point, or live for 15′/1 h/8 h); search anywhere inside a word (fold + pg_trgm), per conversation and across all; older messages load as you scroll | Accepted |
