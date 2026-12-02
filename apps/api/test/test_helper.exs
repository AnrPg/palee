# ADR-157, ADR-243: tests that need external tools run where they are installed.
missing_tools =
  [
    imagemagick: System.find_executable("magick") || System.find_executable("convert"),
    ffmpeg: System.find_executable("ffmpeg") && System.find_executable("ffprobe"),
    # ADR-243: myDATA XML is validated against AADE's XSDs.
    xmllint: System.find_executable("xmllint")
  ]
  |> Enum.filter(fn {_tag, path} -> is_nil(path) end)
  |> Enum.map(&elem(&1, 0))

# ADR-452: AADE's development API is called only on request
# (`mix test --only aade_live`, which needs MYDATA_DEV_*), never in a normal
# run: it is slow and rate-limited (HTTP 429).
live_aade = [:aade_live]

# Load every module up front, as a release does (embedded mode). Loaded lazily,
# the first call into each module goes through the single code server, and
# with 16 tests at once in each of CI's four partitions those calls queued
# long enough to time tests out (Gitea run #266: three tests stuck in
# `:code_server.call/1` under `Jason.encode!/2`). About 4 s, once per run.
Application.loaded_applications()
|> Enum.flat_map(fn {app, _description, _vsn} ->
  case :application.get_key(app, :modules) do
    {:ok, modules} -> modules
    :undefined -> []
  end
end)
|> Code.ensure_all_loaded()

# Tests that exercise failure paths (a provider down, a throttled notice) log
# warnings on purpose; keep each test's log and print it only when it fails.
ExUnit.start(exclude: missing_tools ++ live_aade, capture_log: true)
# TD-046: the RLS-enforcing role that ConnCase requests and `:rls_enforced` tests run as.
Palee.RLSCase.ensure_runtime_role!()
Ecto.Adapters.SQL.Sandbox.mode(Palee.Repo, :manual)
Palee.TestSupport.MemoryObjectStore.start()

if Palee.UnscopedQueryDetector.enabled?(), do: Palee.UnscopedQueryDetector.start()
