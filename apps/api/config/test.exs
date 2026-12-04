import Config

# ADR-190: the mock card provider simulates success and failure in tests.
config :palee, Palee.Infrastructure.Shop.MockPaymentProvider, mode: :simulate

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
#
# The tests connect as a login role that owns the database but is not a
# superuser, as production's migration role does, so a migration or query
# that only a superuser may run fails here and not at the deploy.
# `mix palee.test.migrate` (run by `mix test`) provisions it with the admin
# credentials below, which also serve RLSCase's role setup.
config :palee, :test_database_admin,
  username: System.get_env("DB_ADMIN_USER") || System.get_env("DB_USER", "postgres"),
  password: System.get_env("DB_ADMIN_PASSWORD") || System.get_env("DB_PASSWORD", "postgres")

# PrivilegeGuard: the owner role bypasses RLS here by design (TD-046), so it logs at info.
config :palee, :rls_bypass_expected, true

config :palee, Palee.Repo,
  username: "palee_test_owner",
  password: "palee_test_owner_pw",
  hostname: System.get_env("DB_HOST", "localhost"),
  port: String.to_integer(System.get_env("DB_PORT", "5432")),
  database: System.get_env("DB_NAME", "palee_test#{System.get_env("MIX_TEST_PARTITION")}"),
  pool: Ecto.Adapters.SQL.Sandbox,
  # pool_size: in config/runtime.exs, as it depends on the machine.
  queue_target: 5_000,
  queue_interval: 5_000

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :palee, PaleeWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "9g/uPwNR7BtXjTmOMhZcQ9lYkvib61Pf0vXOwL0l1B+quNOdeELOzmLPtzO0kwTU",
  server: false

# In test we don't send emails
config :palee, Palee.Mailer, adapter: Swoosh.Adapters.Test

# ADR-203: the outbox stores rows and their DeliverEmailJob in the sandbox
# (Oban is not started, so nothing is sent until a test asks).
# `Palee.EmailCase` asserts on what was enqueued and delivers it through
# the Swoosh test adapter; no test trips the budget unless it lowers it.
config :palee, :email_budget, daily_budget: 100_000, hard_cap: 100_000
config :palee, :email_templates_extra, %{sample_notice: Palee.TestSupport.SampleEmail}

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

config :palee, :start_redix, false
config :palee, :start_oban, false
config :palee, :workout_icon_suggester, Palee.FakeWorkoutIconSuggester
config :palee, :scaling_advisor, Palee.FakeScalingAdvisor
config :palee, :speech_transcriber, Palee.FakeSpeechTranscriber
config :palee, :log_draft_parser, Palee.FakeLogDraftParser

# ADR-157: deterministic media adapters; tests tagged :imagemagick / :ffmpeg
# drive the real ones when the tools are installed.
config :palee, :image_processor, Palee.FakeImageProcessor
config :palee, :video_transcoder, Palee.FakeVideoTranscoder
config :palee, :image_describer, Palee.FakeImageDescriber
config :palee, :geocoder, Palee.FakeGeocoder
config :palee, :world_gazetteer_source, Palee.FakeWorldGazetteerSource
config :palee, :map_link_resolver, Palee.FakeMapLinkResolver
config :palee, :start_storage_reconciler, false
config :palee, :rate_limiter, Palee.Infrastructure.Security.MemoryRateLimiter
config :palee, :token_store, Palee.Infrastructure.Security.MemoryTokenStore
config :palee, :token_issuer, Palee.Infrastructure.Auth.GuardianTokenIssuer
config :palee, :token_verifier, Palee.Infrastructure.Auth.GuardianTokenVerifier
config :palee, :password_verifier, Palee.Infrastructure.Auth.Password

# ADR-795: boxes that have not chosen start packages with the first class;
# the tests written before it describe packages that start on payment. The
# ADR-795 tests choose `first_session` themselves.
config :palee, :package_starts_default, "payment"

config :palee, :meilisearch,
  url: System.get_env("MEILI_URL", "http://localhost:7700"),
  api_key: System.get_env("MEILI_MASTER_KEY", "dev-meili-master-key"),
  admin_member_index: System.get_env("MEILI_ADMIN_MEMBER_INDEX", "admin_members"),
  log_failures: false

# ADR-117: tenant export/purge object operations run against an in-memory store.
config :palee, :tenant_object_store, Palee.TestSupport.MemoryObjectStore
# ADR-280 verification: text messages are kept in memory.
config :palee, :sms_sender, Palee.TestSupport.MemorySmsSender
config :palee, :workout_text_analyzer, Palee.Test.FakeWorkoutTextAnalyzer
# ADR-461: exercise-name suggestions straight from Postgres (no Meilisearch in test).
config :palee, :exercise_name_index, Palee.Infrastructure.Search.PostgresExerciseNameIndex

# ADR-155: Wallet platforms are told about changes through recording fakes;
# a box logo is never fetched.
config :palee, :wallet_pass_updaters, %{
  apple: Palee.FakeWalletUpdater,
  google: Palee.FakeWalletUpdater
}

config :palee, :wallet_image_source, Palee.FakeWalletImageSource

# ADR-277: tests start with no Web Push keys; a test that needs them turns
# auto keys on or gives server keys.
config :palee, :web_push_auto_keys, false

# ADR-171: native push goes to recording fakes; tests switch providers on.
config :palee, :native_push_senders, %{
  fcm: Palee.FakeNativePushSender.Fcm,
  apns: Palee.FakeNativePushSender.Apns
}

# ADR-161: Garmin is faked; tests turn it on and script its answers.
config :palee, :garmin_client, Palee.FakeGarminClient

# ADR-242: a fixed test key for the fiscal journal (never used outside tests).
config :palee, Palee.Infrastructure.Fiscal.Ed25519JournalSigner,
  signing_key: "test-1:" <> Base.encode64(:binary.copy(<<7>>, 32))

# ADR-246: the sandbox payment provider and stubbed provider HTTP in tests.
config :palee, :payments_sandbox, true

config :palee, :stripe_connect, %{
  "test" => %{client_id: "ca_test_platform", secret_key: "sk_test_platform"}
}

config :palee, :payments_http, req_options: [plug: {Req.Test, Palee.PaymentsHttp}]
# ADR-348: stubbed messaging providers.
config :palee, :channels_http, req_options: [plug: {Req.Test, Palee.ChannelsHttp}]

# ADR-368: the box's own SMTP provider never leaves the test process.
config :palee, :channel_email_transport, Palee.Infrastructure.Channels.SandboxEmailTransport

# ADR-378..381: open platform and doors: sandboxes on, provider HTTP stubbed.
config :palee, :open_platform_sandbox, true
config :palee, :webhook_http, req_options: [plug: {Req.Test, Palee.WebhookHttp}]
config :palee, :audience_http, req_options: [plug: {Req.Test, Palee.AudienceHttp}]
config :palee, :door_http, req_options: [plug: {Req.Test, Palee.DoorHttp}]
config :palee, :api_key_env, "test"
# ADR-250/251/266: fiskaly calls go to a test plug.
config :palee, :fiscal_http, req_options: [plug: {Req.Test, Palee.FiscalHttp}]
# ADR-273: myDATA (saving a test or production connection checks it) too.
config :palee, :mydata, req_options: [plug: {Req.Test, Palee.FiscalHttp}, retry: false]

# ADR-352..354: sandbox DNS, TLS, leads and conversions in tests.
config :palee, :box_site_lead_intake, Palee.Infrastructure.BoxSite.SandboxLeadIntake
config :palee, :box_site_dns, Palee.Infrastructure.BoxSite.SandboxDomainDns
config :palee, :box_site_tls_probe, Palee.Infrastructure.BoxSite.SandboxTlsProbe
config :palee, :box_site_ingress, Palee.Infrastructure.BoxSite.SandboxSiteIngress
config :palee, :box_site_conversions_api, Palee.Infrastructure.BoxSite.SandboxConversionsApi
# ADR-387: no Places API calls in tests.
config :palee, :google_places, Palee.Infrastructure.ReviewAsks.SandboxPlaces
config :palee, :box_site_http, req_options: [plug: {Req.Test, Palee.BoxSiteHttp}]
config :palee, :google_places_api, req_options: [plug: {Req.Test, Palee.GooglePlacesHttp}]

# ADR-364: the status page probes with the sandbox; LiveProbe tests plug Req.Test.
config :palee, :status_probe, Palee.Infrastructure.Status.SandboxProbe
config :palee, :status_http, req_options: [plug: {Req.Test, Palee.StatusHttp}]

# ADR-366: no model calls for status page translations outside production.
config :palee, :status_translator, Palee.Infrastructure.Status.SandboxTranslator
# ADR-376: barcode lookups never leave the test run; the Open Food Facts
# adapter's own tests use a Req.Test plug.
config :palee, :food_database, Palee.Infrastructure.Nutrition.SandboxFoodDatabase
config :palee, :open_food_facts, req_options: [plug: {Req.Test, Palee.OpenFoodFacts}]

config :palee, :usda_food_data_central,
  api_key: "test-usda-key",
  req_options: [plug: {Req.Test, Palee.UsdaFoodDataCentral}]

config :palee, :open_food_facts_contributions,
  user_id: "palee-test",
  password: "test-password",
  uuid_salt: "test-salt",
  req_options: [plug: {Req.Test, Palee.OpenFoodFactsWrite}]

config :palee, :food_label_reader, Palee.FakeFoodLabelReader

# ADR-520: no model calls for website translations outside production.
config :palee,
       :content_machine_translator,
       Palee.Infrastructure.ContentTranslations.SandboxMachineTranslator

# ADR-560: tests refresh the reference catalog copy explicitly.
config :palee, :reference_catalog_poll_ms, nil
config :palee, :reference_catalog_sync_search, false

# ADR-860: the undo engine tests add an area of their own at runtime.
config :palee, :undo_test_areas, true

# Cheap password hashing in tests. argon2_elixir's defaults (64 MiB, three
# passes, four threads) took about 24 ms of several cores per hash, and the
# fixtures hash a password for every user they create: the suite was CPU-bound
# on it. Verification reads the cost from the hash, so nothing else changes.
config :argon2_elixir, t_cost: 1, m_cost: 8
