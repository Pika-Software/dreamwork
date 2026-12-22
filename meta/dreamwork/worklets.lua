---@meta dreamwork.worklets

---@alias dreamwork.worklets.Phase
---| "idle" # no instance is running and the last start did not fail
---| "loading" # the first instance is starting
---| "ready" # instances or the fallback serve jobs
---| "failed" # the last start failed and no fallback exists, the next start waits for `retry_in`

---@alias dreamwork.worklets.Backend
---| "none" # not running
---| "wasm" # WASM instances
---| "lua" # the pure Lua fallback

--- The definition of a worklet, passed to `worklets.register`.
---
---@class dreamwork.worklets.Definition
---@field name string The unique name.
---@field source ( string | dreamwork.worklets.GithubSource | async fun(): string )? The URL of the `.wasm` file, a GitHub release asset, or a function returning its bytes; `nil` accepts only a build in `data/dreamwork/worklets/`.
---@field imports ( dreamwork.std.web.Assembly.Imports | string )? The imports passed to `std.web.Assembly`.
---@field load_timeout number? Seconds an instance may take to compile and instantiate (the download is not counted), `30` by default.
---@field setup ( async fun( wasm: dreamwork.std.web.Assembly ): table )? Builds the handle of one instance: a table of functions called with `.`, each finishing its job before it returns. Required by `get`, `open` returns the `web.Assembly` itself without it.
---@field fallback ( async fun( reason: string ): table )? Builds a pure Lua handle when the WASM module can't start, its functions may run concurrently.
---@field min_workers integer? Instances kept alive while idle, `0` by default.
---@field max_workers integer? The most instances of the pool, `1` by default.
---@field idle_timeout ( number | false )? Seconds before an idle instance above `min_workers` is closed, `30` by default, `false` keeps them.
---@field job_timeout number? Seconds a job may run, the instance is closed and replaced after it; no limit by default.

--- The options of `worklets.open`.
---
---@class dreamwork.worklets.OpenOptions
---@field worker boolean? Browser backend: `false` starts the instance in a page of its own ( DOM, `AudioContext`, AudioWorklets, a main thread not shared with other instances ) instead of a Web Worker of the shared worker page, `true` by default. Native instances ignore it.

--- A WASM module published as a GitHub release asset.
---
---@class dreamwork.worklets.GithubSource
---@field github string The repository, `owner/name`.
---@field asset string The file name of the release asset.
---@field version string? The npm-style range of the release tags, e.g. `^0.4.0`: the highest matching release with the asset wins, tags that aren't versions are skipped. `nil` takes the latest published release with the asset, whatever its tag. Drafts and pre-releases are always skipped.

--- The state of a worklet, returned by `worklets.status`.
---
---@class dreamwork.worklets.Status
---@field name string The name.
---@field phase dreamwork.worklets.Phase The lifecycle phase.
---@field backend dreamwork.worklets.Backend The backend serving the jobs.
---@field error string | nil The reason of the last WASM failure.
---@field retry_in number | nil Seconds before a failed worklet tries to start again.
---@field load_time number | nil Seconds spent by the last instance start.
---@field workers integer Running pool instances.
---@field busy integer Pool instances running a job.
---@field starting integer Pool instances being started.
---@field jobs_queued integer Jobs waiting for an instance.
---@field dedicated integer Live instances returned by `open`.
---@field min_workers integer The `min_workers` of the definition.
---@field max_workers integer The `max_workers` of the definition.
---@field jobs_finished integer Jobs finished by WASM instances, failed ones included.
---@field worker_starts integer Pool instances started.
---@field repository string | nil The GitHub repository of a GitHub source.
---@field release string | nil The release tag resolved for a GitHub source.
---@field url string | nil The URL of the module, `nil` for function sources and local builds.
