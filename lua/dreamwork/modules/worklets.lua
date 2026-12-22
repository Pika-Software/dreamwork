---@class dreamwork
local dreamwork = dreamwork
local dreamwork_storage = dreamwork.storage
local dreamwork_getUpTime = dreamwork.getUpTime

local vfs = dreamwork.vfs
local vfs_readFile = vfs.readFile
local vfs_writeFile = vfs.writeFile
local vfs_deleteFile = vfs.deleteFile

local dreamwork_cleanup = dreamwork.cleanup
local cleanup_access = dreamwork_cleanup.access
local cleanup_registerCache = dreamwork_cleanup.registerCache

local worklets_storage = dreamwork_storage.worklets
local storage_readRelease, storage_writeRelease = worklets_storage.readRelease, worklets_storage.writeRelease
local storage_read, storage_write, storage_delete = worklets_storage.read, worklets_storage.write, worklets_storage.delete


---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_type = raw.type
local raw_pairs = raw.pairs

-- worklet errors are plain strings thrown with level `0`, so they reach the callers unchanged ( `std.error` wraps them )
local error = raw.error

local table = std.table
local table_sort = table.sort

local math = std.math
local math_min, math_max = math.min, math.max
local math_floor, math_sqrt = math.floor, math.sqrt

local string = std.string
local string_gsub = string.gsub
local string_match = string.match
local string_format = string.format

local futures = std.futures
local futures_run = futures.run

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local http = std.http
local http_request = http.client.request
local github_getReleases = http.github.getReleases

local class = std.class
local class_isInherited = class.isInherited

local web = std.web
local checksum = std.checksum

local pcall = std.pcall
local tostring = std.tostring
local setTimeout = std.setTimeout
local clearTimeout = std.clearTimeout
local setmetatable = std.setmetatable

local CRC32 = checksum.CRC32
local CRC32_digest = CRC32.digest

local Version = std.Version
local Version_validate = Version.validate
local Version_fromString = Version.fromString

local WebAssembly = web.Assembly
local WebAssemblyError = web.AssemblyError

local Queue = std.Queue
local Future = std.Future


--- [SHARED AND MENU]
---
--- WebAssembly worklets: named WASM modules (Steam Audio, texture converters, shader compilers, ...).
---
--- `get` returns a stable handle whose calls run on a pool of module instances: every instance
--- runs one job at a time, the pool grows with the jobs in flight ( `floor( sqrt( jobs ) )`
--- instances, between `min_workers` and `max_workers` ) and closes instances idle for `idle_timeout`.
--- Every instance runs in parallel: a worker thread of gm_wasm, or a page of its own in the browser.
---
--- `open` returns a dedicated instance for stateful modules ( Steam Audio scenes ), owned by the caller,
--- `open( name, { worker = false } )` one in a page of its own. `fetch` returns the module bytes for hosts that instantiate it themselves.
---
--- A build at `data/dreamwork/worklets/<name>.dat` ( or `.wasm` ) replaces the `source` of any worklet.
---
---@class dreamwork.worklets
local worklets = {}
dreamwork.worklets = worklets

---@class dreamwork.worklets.Worker
---@field wasm dreamwork.std.web.Assembly
---@field handle table
---@field generation integer
---@field idle_timer any
---@field timed_out boolean

---@class dreamwork.worklets.State
---@field definition dreamwork.worklets.Definition
---@field generation integer Bumped by `register` and `drop`, instances of older generations retire.
---@field binary string | nil The module bytes of this generation.
---@field preparing dreamwork.std.Future | nil
---@field release string | nil
---@field url string | nil
---@field idle dreamwork.worklets.Worker[] Idle instances, the last one was used most recently.
---@field alive integer Instances of this generation, busy ones included.
---@field busy integer
---@field spawning integer
---@field waiters dreamwork.std.Queue
---@field first_start dreamwork.std.Future | nil The start awaited by `get` calls, which are not jobs and add no demand.
---@field error string | nil
---@field retry_at number | nil
---@field backoff number
---@field fallback_handle table | nil
---@field fallback_loading dreamwork.std.Future | nil
---@field fallback_failed boolean
---@field dedicated table<dreamwork.std.web.Assembly, true>
---@field load_time number | nil
---@field jobs_finished integer
---@field worker_starts integer
---@field facade table

---@type table<string, dreamwork.worklets.State>
local states = {}

--- Seconds an instance may take to compile and instantiate, the download is not counted.
local DEFAULT_LOAD_TIMEOUT = 30

--- Seconds before an idle instance is closed.
local DEFAULT_IDLE_TIMEOUT = 30

--- The pool limits of a definition without `min_workers` / `max_workers`.
local DEFAULT_MIN_WORKERS = 0
local DEFAULT_MAX_WORKERS = 1

--- Seconds before the first retry of a failed start, doubled by every failure up to `MAX_BACKOFF`.
local MIN_BACKOFF = 30
local MAX_BACKOFF = 300

--- The directory of the downloaded modules, `<name>.dat` files registered in `dreamwork.cleanup`.
local CACHE_DIRECTORY = "/garrysmod/data/dreamwork/cache/worklets/"

--- The directory of local builds.
local LOCAL_DIRECTORY = "/garrysmod/data/dreamwork/worklets/"

--- The reason of a failed start that left no error message.
local START_FAILED = "the worklet failed to start"

---@type dreamwork.std.web.Assembly.Options
local WORKER_OPTIONS = { worker = true }

--- `open( name, { worker = false } )`: a browser instance in a page of its own.
---@type dreamwork.std.web.Assembly.Options
local PAGE_OPTIONS = { worker = false }

--- The result of a waiter served by the fallback.
local FALLBACK = {}

--- Returns the worklet name usable as a file name.
---
---@param name string
---@return string
local function file_name( name )
    return (string_gsub( name, "[^%w%-_%.]", "_" ))
end

---@param name string
---@return string
local function cache_path( name )
    return CACHE_DIRECTORY .. file_name( name ) .. ".dat"
end

--- Forgets the stored module of the worklet.
---
---@param name string
local function cache_drop( name )
    storage_delete( name )
    pcall( vfs_deleteFile, cache_path( name ), true )
end

--- Returns the stored module of the worklet if it was downloaded from `url`, a missing, empty or damaged one is dropped.
---
---@param name string
---@param url string
---@return string | nil binary
---@async
local function cache_read( name, url )
    local record = storage_read( name )
    if record == nil or record.url ~= url then
        return nil
    end

    local file_path = cache_path( name )

    local success, binary = pcall( vfs_readFile, file_path )
    if success and #binary ~= 0 and CRC32_digest( binary ) == record.checksum then
        cleanup_access( file_path )
        return binary
    end

    cache_drop( name )
    return nil
end

--- Stores the module of the worklet downloaded from `url`, empty modules are not stored.
---
---@param name string
---@param url string
---@param binary string
---@async
local function cache_write( name, url, binary )
    -- the record goes first, so a module interrupted while written is never used
    storage_delete( name )

    if #binary == 0 then
        return
    end

    local file_path = cache_path( name )

    -- registered before the write, so a file left by a failed write still expires
    cleanup_registerCache( file_path )

    local success, message = pcall( vfs_writeFile, file_path, binary )
    if not success then
        dreamwork.Logger:warn( "Failed to store the module of the worklet '%s': %s", name, message )
        return
    end

    storage_write( name, url, CRC32_digest( binary ) )
end

--- Returns the download URL of the asset in the release, `nil` without it.
---
---@param release dreamwork.std.http.github.Release
---@param asset_name string
---@return string | nil url
local function find_asset( release, asset_name )
    local assets = release.assets

    for index = 1, #assets, 1 do
        local asset = assets[ index ]
        if asset.name == asset_name then
            return asset.browser_download_url
        end
    end
end

--- Picks the release of a GitHub source: the highest tag matching `range`, or the latest published one without it.
---
---@param releases dreamwork.std.http.github.Release[]
---@param range string | nil
---@param asset_name string
---@return string | nil url
---@return string | nil tag
local function pick_release( releases, range, asset_name )
    ---@type string | nil
    local best_date

    ---@type dreamwork.std.Version | nil
    local best_version

    ---@type string | nil
    local best_url

    ---@type string | nil
    local best_tag

    for index = 1, #releases, 1 do
        local release = releases[ index ]

        if not (release.draft or release.prerelease) then
            local tag = release.tag_name

            if range == nil then
                -- ISO 8601, ordered as text
                local date = release.published_at or release.created_at
                if date ~= nil and (best_date == nil or best_date < date) then
                    local url = find_asset( release, asset_name )
                    if url ~= nil then
                        best_date, best_url, best_tag = date, url, tag
                    end
                end
            elseif Version_validate( tag ) then
                local version = Version_fromString( tag )
                if version:match( range ) and (best_version == nil or best_version < version) then
                    local url = find_asset( release, asset_name )
                    if url ~= nil then
                        best_version, best_url, best_tag = version, url, tag
                    end
                end
            end
        end
    end

    return best_url, best_tag
end

--- Fetches releases of a repository, network failures are returned like API failures.
---
---@param owner string
---@param repo string
---@param max_pages integer | nil
---@return boolean success
---@return dreamwork.std.http.github.Release[] | string releases
---@async
local function fetch_releases( owner, repo, max_pages )
    local called, success, releases = pcall( github_getReleases, owner, repo, max_pages )
    if called then
        return success, releases
    end

    return false, tostring( success )
end

--- Resolves the download URL of a GitHub release asset.
---
--- The newest page of releases is searched first, the older ones only if it has no matching release.
--- The resolved release is stored, so a start without access to the GitHub API uses the last one.
---
---@param source dreamwork.worklets.GithubSource
---@return string url
---@return string release
---@async
local function resolve_github( source )
    local repository, asset_name, range = source.github, source.asset, source.version
    local owner, repo = string_match( repository, "^([^/]+)/([^/]+)$" )

    local success, releases = fetch_releases( owner, repo, 1 )

    ---@type string | nil
    local url

    ---@type string | nil
    local tag

    if success then
        ---@cast releases dreamwork.std.http.github.Release[]
        url, tag = pick_release( releases, range, asset_name )

        if url == nil then
            success, releases = fetch_releases( owner, repo, nil )

            if success then
                ---@cast releases dreamwork.std.http.github.Release[]
                url, tag = pick_release( releases, range, asset_name )
            end
        end
    end

    if not success then
        ---@cast releases string

        local stored = storage_readRelease( repository, asset_name, range )
        if stored == nil then
            error( releases, 0 )
        end

        return stored.url, stored.tag
    end

    if url == nil then
        local wanted = range == nil and "" or string_format( " matching '%s'", range )
        error( string_format( "no release of '%s'%s has the asset '%s'", repository, wanted, asset_name ), 0 )
    end

    ---@cast tag string

    storage_writeRelease( repository, asset_name, range, url, tag )
    return url, tag
end

--- Returns a local build of the worklet from `data/dreamwork/worklets/`, `nil` without one.
---
---@param name string
---@return string | nil binary
---@async
local function read_local( name )
    local path = LOCAL_DIRECTORY .. file_name( name )

    local success, binary = pcall( vfs_readFile, path .. ".dat" )
    if not success or binary == "" then
        success, binary = pcall( vfs_readFile, path .. ".wasm" )
    end

    if success and binary ~= "" then
        return binary
    end
end

--- Returns the bytes of the module, with the URL and the GitHub release it came from.
---
--- URL modules are stored by the worklet name and used again while the URL stays the same,
--- release asset URLs contain the tag, so a resolved release is downloaded once.
---
---@param definition dreamwork.worklets.Definition
---@return string binary
---@return string | nil url
---@return string | nil release
---@async
local function fetch_binary( definition )
    local name = definition.name

    local binary = read_local( name )
    if binary ~= nil then
        return binary
    end

    local source = definition.source
    if source == nil then
        error( string_format( "no module at %s%s.dat or .wasm", LOCAL_DIRECTORY, name ), 0 )
    elseif raw_type( source ) == "function" then
        return source()
    end

    ---@type string
    local url

    ---@type string | nil
    local release

    if raw_type( source ) == "table" then
        ---@cast source dreamwork.worklets.GithubSource
        url, release = resolve_github( source )
    else
        ---@cast source string
        url = source
    end

    local stored = cache_read( name, url )
    if stored ~= nil then
        return stored, url, release
    end

    local response = http_request( {
        method = "GET",
        url = url,
        timeout = 120
    } ):await()

    if response.status ~= 200 then
        error( string_format( "HTTP %d while downloading '%s'", response.status, url ), 0 )
    end

    binary = response.body
    cache_write( name, url, binary )

    return binary, url, release
end

--- Returns the bytes of the module, fetched once per generation, concurrent callers share the fetch.
---
---@param state dreamwork.worklets.State
---@return string binary
---@async
local function prepare( state )
    local binary = state.binary
    if binary ~= nil then
        return binary
    end

    local preparing = state.preparing
    if preparing ~= nil then
        return preparing:await()
    end

    local generation = state.generation

    preparing = Future()
    state.preparing = preparing

    local success, result, url, release = pcall( fetch_binary, state.definition )

    -- a fetch outlived by `register` or `drop` leaves the new generation alone
    if state.generation == generation then
        state.preparing = nil

        if success then
            state.binary, state.url, state.release = result, url, release
        end
    end

    if success then
        preparing:setResult( result )
        return result
    end

    result = tostring( result )
    preparing:setError( result )

    error( result, 0 )
end

--- Compiles and instantiates the WASM module, within the load timeout.
---
---@param wasm dreamwork.std.web.Assembly
---@param load_timeout number
---@async
local function load_wasm( wasm, load_timeout )
    local load = wasm:getLoadFuture()

    if load:isPending() then
        -- settled by the load or the timeout, whichever comes first, the load future itself is left alone
        local deadline = Future()

        load:attach( function()
            if deadline:isPending() then
                deadline:setResult( true )
            end
        end )

        local timeout_id = setTimeout( function()
            if deadline:isPending() then
                deadline:setError( string_format( "the module did not load in %g s", load_timeout ) )
            end
        end, load_timeout )

        local success, reason = pcall( deadline.await, deadline )
        clearTimeout( timeout_id )

        if not success then
            error( reason, 0 )
        end
    end

    wasm:await()
end

--- Closes an instance, ignoring errors of an instance that is already broken.
---
---@param wasm dreamwork.std.web.Assembly
local function close_wasm( wasm )
    pcall( wasm.close, wasm )
end

--- Starts one instance and builds its handle, closes the instance if anything fails.
---
--- A module that does not load is dropped from memory and from the disk cache, so the next start fetches it again.
---
---@param state dreamwork.worklets.State
---@param page boolean? `true` starts a browser instance in a page of its own instead of a Web Worker of the shared page.
---@return dreamwork.std.web.Assembly wasm
---@return table handle
---@return number load_time Seconds spent by the start, the download is not counted.
---@async
local function start_instance( state, page )
    local definition = state.definition
    local generation = state.generation
    local binary = prepare( state )
    local started = dreamwork_getUpTime()

    -- without gm_wasm every instance is a Web Worker of one shared page, not a page of its own
    local wasm = WebAssembly( binary, definition.imports, page and PAGE_OPTIONS or WORKER_OPTIONS )

    local success, reason = pcall( load_wasm, wasm, definition.load_timeout or DEFAULT_LOAD_TIMEOUT )
    if not success then
        close_wasm( wasm )

        if state.generation == generation then
            state.binary = nil

            if state.url ~= nil then
                cache_drop( definition.name )
            end
        end

        error( reason, 0 )
    end

    local handle = wasm
    local setup = definition.setup

    if setup ~= nil then
        success, handle = pcall( setup, wasm )
        if not success then
            close_wasm( wasm )
            error( handle, 0 )
        end
    end

    return wasm, handle, dreamwork_getUpTime() - started
end

--- Stops the idle timer of a worker that leaves the idle list.
---
---@param worker dreamwork.worklets.Worker
local function stop_idle_timer( worker )
    local timer = worker.idle_timer
    if timer ~= nil then
        worker.idle_timer = nil
        clearTimeout( timer )
    end
end

--- Closes the instance of a worker.
---
---@param worker dreamwork.worklets.Worker
local function close_worker( worker )
    stop_idle_timer( worker )
    close_wasm( worker.wasm )
end

--- Returns `true` while a failed start waits for its retry.
---
---@param state dreamwork.worklets.State
---@return boolean
local function in_backoff( state )
    local retry_at = state.retry_at
    return retry_at ~= nil and dreamwork_getUpTime() < retry_at
end

--- Forgets the last start failure, the next one waits `MIN_BACKOFF` again.
---
---@param state dreamwork.worklets.State
local function reset_backoff( state )
    state.error, state.retry_at, state.backoff = nil, nil, MIN_BACKOFF
end

--- Records a failed start: further starts wait for the retry.
---
--- Failures that don't reach a caller ( other instances run, or the fallback serves the jobs ) are logged.
---
---@param state dreamwork.worklets.State
---@param reason string
---@param reported boolean `true` if the caller gets the error.
local function start_failed( state, reason, reported )
    local backoff = state.backoff
    state.error = reason
    state.retry_at = dreamwork_getUpTime() + backoff
    state.backoff = math_min( backoff * 2, MAX_BACKOFF )

    if not reported then
        dreamwork.Logger:warn( "Worklet '%s' failed to start: %s", state.definition.name, reason )
    end
end

local scale_pool

--- Closes an idle worker above `min_workers`.
---
---@param state dreamwork.worklets.State
---@param worker dreamwork.worklets.Worker
local function expire_worker( state, worker )
    worker.idle_timer = nil

    if state.alive <= (state.definition.min_workers or DEFAULT_MIN_WORKERS) then
        return
    end

    local idle = state.idle
    local count = #idle

    for index = 1, count, 1 do
        if idle[ index ] == worker then
            -- keeps the order: the most recently used worker stays on top
            for shifted = index, count - 1, 1 do
                idle[ shifted ] = idle[ shifted + 1 ]
            end

            idle[ count ] = nil

            state.alive = state.alive - 1
            close_worker( worker )
            return
        end
    end
end

--- Hands a free worker to the first waiting job, or parks it as idle.
---
---@param state dreamwork.worklets.State
---@param worker dreamwork.worklets.Worker
local function hand_over( state, worker )
    local waiter = state.waiters:pop()
    if waiter ~= nil then
        state.busy = state.busy + 1
        waiter:setResult( worker )
        return
    end

    local idle = state.idle
    idle[ #idle + 1 ] = worker

    local idle_timeout = state.definition.idle_timeout
    if idle_timeout == nil then
        idle_timeout = DEFAULT_IDLE_TIMEOUT
    end

    if idle_timeout ~= false then
        worker.idle_timer = setTimeout( function()
            expire_worker( state, worker )
        end, idle_timeout )
    end
end

--- Answers every waiting job after the last start failed with nothing else running.
---
---@param state dreamwork.worklets.State
local function fail_waiters( state )
    -- answered waiters resume at once and may queue new jobs ( even of a new generation ): those wait in a new queue
    local waiters = state.waiters
    state.waiters = Queue()

    local has_fallback = state.definition.fallback ~= nil
    local reason = state.error or START_FAILED

    ::next_waiter::

    local waiter = waiters:pop()
    if waiter ~= nil then
        if has_fallback then
            waiter:setResult( FALLBACK )
        else
            waiter:setError( reason )
        end

        goto next_waiter
    end
end

--- Starts a pool instance in its own coroutine.
---
---@param state dreamwork.worklets.State
local function spawn( state )
    state.spawning = state.spawning + 1

    futures_run( function()
        local generation = state.generation
        local success, wasm, handle, load_time = pcall( start_instance, state )

        if state.generation ~= generation then
            -- `register` or `drop` came while starting: the new generation does not count this start
            if success then
                close_wasm( wasm )
            end

            return
        end

        state.spawning = state.spawning - 1

        if success then
            ---@cast wasm dreamwork.std.web.Assembly
            ---@cast handle table

            state.alive = state.alive + 1
            state.load_time = load_time
            state.worker_starts = state.worker_starts + 1
            state.fallback_handle, state.fallback_failed = nil, false

            reset_backoff( state )

            hand_over( state, {
                wasm = wasm,
                handle = handle,
                generation = generation,
                timed_out = false
            } )
        else
            -- the waiting jobs get the error only when nothing else can serve them and there's no fallback
            local reported = state.alive + state.spawning == 0 and state.definition.fallback == nil and not state.waiters:isEmpty()
            start_failed( state, tostring( wasm ), reported )
        end

        scale_pool( state )
    end )
end

--- Starts instances for the jobs in flight, answers waiting jobs when nothing can serve them.
---
--- Called after every change of demand or capacity: a waiting job, a released, closed or started instance.
---
---@param state dreamwork.worklets.State
function scale_pool( state )
    ::demand_scaler::

    local waiters = state.waiters
    if waiters:isEmpty() then
        return
    end

    local capacity = state.alive + state.spawning

    if in_backoff( state ) then
        if capacity == 0 then
            fail_waiters( state )
        end

        return
    end

    local definition = state.definition
    local demand = state.busy + #waiters
    local target = math_min( math_max( math_floor( math_sqrt( demand ) ), definition.min_workers or DEFAULT_MIN_WORKERS, 1 ), definition.max_workers or DEFAULT_MAX_WORKERS )

    if capacity < target then
        spawn( state )
        goto demand_scaler
    end
end

--- Builds the fallback handle once per failure, concurrent callers share it.
---
---@param state dreamwork.worklets.State
---@return table handle
---@async
local function get_fallback( state )
    local handle = state.fallback_handle
    if handle ~= nil then
        return handle
    end

    local loading = state.fallback_loading
    if loading ~= nil then
        return loading:await()
    end

    local reason = state.error or START_FAILED

    local fallback = state.definition.fallback
    if fallback == nil then
        error( reason, 0 )
    end

    loading = Future()
    state.fallback_loading = loading

    local success, result = pcall( fallback, reason )
    state.fallback_loading = nil

    if not success then
        local message = reason .. "; the fallback failed too: " .. tostring( result )
        state.error, state.fallback_failed = message, true
        loading:setError( message )
        error( message, 0 )
    end

    state.fallback_handle, state.fallback_failed = result, false
    loading:setResult( result )

    return result
end

--- Takes an instance for a job, waiting for a free or new one.
---
--- Idle instances that broke while idle ( a crashed page ) are closed and replaced.
--- Returns `nil` and the fallback handle when the WASM module can't start.
---
---@param state dreamwork.worklets.State
---@return dreamwork.worklets.Worker | nil worker
---@return table | nil fallback
---@async
local function acquire( state )
    local idle = state.idle

    ::idle_picker::

    local count = #idle
    if count ~= 0 then
        local worker = idle[ count ]
        idle[ count ] = nil
        stop_idle_timer( worker )

        if worker.wasm.backend == nil then
            state.alive = state.alive - 1
            close_worker( worker )
            goto idle_picker
        end

        state.busy = state.busy + 1
        return worker, nil
    end

    if state.alive + state.spawning == 0 and in_backoff( state ) then
        return nil, get_fallback( state )
    end

    local waiter = Future()
    state.waiters:push( waiter )
    scale_pool( state )

    local worker = waiter:await()
    if worker == FALLBACK then
        return nil, get_fallback( state )
    end

    return worker, nil
end

--- Returns a worker after a job: keeps it, or closes it if it broke, timed out or belongs to an older generation.
---
---@param state dreamwork.worklets.State
---@param worker dreamwork.worklets.Worker
---@param success boolean
---@param reason any
local function release( state, worker, success, reason )
    if worker.generation ~= state.generation then
        close_worker( worker )
        scale_pool( state )
        return
    end

    state.busy = state.busy - 1

    if worker.timed_out or (not success and (class_isInherited( reason, WebAssemblyError --[[@as dreamwork.std.Class]] ) or worker.wasm.backend == nil)) then
        state.alive = state.alive - 1
        close_worker( worker )
    else
        hand_over( state, worker )
    end

    scale_pool( state )
end

--- Finishes a job: releases the worker and returns the results or raises the error.
---
---@param state dreamwork.worklets.State
---@param worker dreamwork.worklets.Worker
---@param timer any
---@param success boolean
---@param ... any
---@return any ...
local function finish( state, worker, timer, success, ... )
    if timer ~= nil then
        clearTimeout( timer )
    end

    state.jobs_finished = state.jobs_finished + 1
    release( state, worker, success, (...) )

    if success then
        return ...
    end

    if worker.timed_out then
        error( string_format( "worklet '%s': the job did not finish in %g s", state.definition.name, state.definition.job_timeout ), 0 )
    end

    error( (...), 0 )
end

--- Runs `handle[ method ]( ... )` on a pool instance, or on the fallback.
---
---@param state dreamwork.worklets.State
---@param method string
---@param ... any
---@return any ...
---@async
local function run_job( state, method, ... )
    local worker, fallback = acquire( state )

    ---@type table
    local handle

    if worker == nil then
        ---@cast fallback table
        handle = fallback
    else
        handle = worker.handle
    end

    local fn = handle[ method ]
    if fn == nil then
        if worker ~= nil then
            release( state, worker, true )
        end

        error( string_format( "worklet '%s' has no function '%s'", state.definition.name, method ), 2 )
    end

    if worker == nil then
        return fn( ... )
    end

    local timer

    local job_timeout = state.definition.job_timeout
    if job_timeout ~= nil then
        timer = setTimeout( function()
            worker.timed_out = true
            close_wasm( worker.wasm )
        end, job_timeout )
    end

    return finish( state, worker, timer, pcall( fn, ... ) )
end

--- Retires the instances and the module bytes of the worklet: idle instances close now, busy ones after their job.
---
---@param state dreamwork.worklets.State
local function new_generation( state )
    state.generation = state.generation + 1

    local idle = state.idle
    for index = #idle, 1, -1 do
        close_worker( idle[ index ] )
        idle[ index ] = nil
    end

    -- busy workers of the old generation are closed by `release`, without touching these counters
    state.alive, state.busy, state.spawning = 0, 0, 0
    state.binary, state.preparing, state.release, state.url = nil, nil, nil, nil
    state.fallback_handle, state.fallback_loading, state.fallback_failed = nil, nil, false
    reset_backoff( state )

    -- jobs waiting for the old generation get instances of the new one
    scale_pool( state )
end

--- [SHARED AND MENU]
---
--- Registers the worklet, or replaces the definition of an existing one:
--- running jobs finish on the old instances, the next jobs start instances of the new definition.
---
---@param definition dreamwork.worklets.Definition The definition.
function worklets.register( definition )
    local name = definition.name

    local state = states[ name ]
    if state ~= nil then
        state.definition = definition
        new_generation( state )
        return
    end

    ---@type table<dreamwork.std.web.Assembly, true>
    local dedicated = {}
    gc_setTableRules( dedicated, true, false )

    state = {
        definition = definition,
        generation = 1,
        idle = {},
        alive = 0,
        busy = 0,
        spawning = 0,
        waiters = Queue(),
        backoff = MIN_BACKOFF,
        fallback_failed = false,
        dedicated = dedicated,
        jobs_finished = 0,
        worker_starts = 0,

        -- the stable handle of `get`: every function runs on a pool instance
        facade = setmetatable( {}, {
            __index = function( self, method )
                local fn = function( ... )
                    ---@cast state dreamwork.worklets.State
                    return run_job( state, method, ... )
                end

                self[ method ] = fn
                return fn
            end
        } )
    }

    ---@cast state dreamwork.worklets.State

    states[ name ] = state
end

---@param name string
---@param level integer
---@return dreamwork.worklets.State
local function find_state( name, level )
    local state = states[ name ]
    if state == nil then
        error( "unknown worklet '" .. name .. "'", level + 1 )
    end

    return state
end

--- [SHARED AND MENU]
---
--- Returns the handle of the worklet: its functions run on the instance pool,
--- or on the Lua fallback when the WASM module can't start.
---
--- Starts the first instance if none is running, so a module that can't start raises here
--- ( after a failure, until the retry, without a new attempt ).
--- Calls made during that start wait for it, without asking for more instances.
--- The handle stays valid across instance restarts, `register` and `drop`.
---
---@param name string The name.
---@return table handle The handle, the same table for every call.
---@async
function worklets.get( name )
    local state = find_state( name, 2 )

    if state.alive == 0 then
        local first_start = state.first_start
        if first_start ~= nil then
            first_start:await()
            return state.facade
        end

        first_start = Future()
        state.first_start = first_start

        local success, worker = pcall( acquire, state )

        if state.first_start == first_start then
            state.first_start = nil
        end

        if not success then
            local reason = tostring( worker )
            first_start:setError( reason )
            error( reason, 0 )
        end

        if worker ~= nil then
            release( state, worker, true )
        end

        first_start:setResult( true )
    end

    return state.facade
end

--- [SHARED AND MENU]
---
--- Starts a dedicated instance of the worklet, for modules that keep state between calls.
---
--- The instance is not shared, not idle-closed and not replaced: close it with `wasm:close()` when done.
---
--- Without gm_wasm the instance is a Web Worker of the shared worker page by default.
--- `options.worker = false` gives it a page of its own instead, for `evaluate` code that needs the DOM
--- ( an `AudioContext`, AudioWorklets ) or must not share the page's main thread with other instances.
---
---@param name string The name.
---@param options dreamwork.worklets.OpenOptions?
---@return table handle The handle built by `setup` or the fallback, the `web.Assembly` instance without `setup`.
---@return dreamwork.std.web.Assembly | nil wasm The instance, `nil` if the fallback serves the handle.
---@async
function worklets.open( name, options )
    local state = find_state( name, 2 )
    local page = options ~= nil and options.worker == false

    -- running pool instances prove the module works, so only a worklet with none waits for the retry
    if state.alive == 0 and in_backoff( state ) then
        return get_fallback( state ), nil
    end

    local generation = state.generation
    local success, wasm, handle, load_time = pcall( start_instance, state, page )

    if success then
        ---@cast wasm dreamwork.std.web.Assembly
        state.dedicated[ wasm ] = true

        if state.generation == generation then
            state.load_time = load_time
        end

        return handle, wasm
    end

    local no_fallback = state.definition.fallback == nil
    local reason = tostring( wasm )

    if state.generation == generation then
        start_failed( state, reason, no_fallback )
    end

    if no_fallback then
        error( reason, 0 )
    end

    return get_fallback( state ), nil
end

--- [SHARED AND MENU]
---
--- Returns the module bytes of the worklet, for hosts that instantiate it themselves
--- ( e.g. a page that compiles it once and starts it in several Web Workers or AudioWorklets ).
---
--- Uses the same source as the instances: a local build in `data/dreamwork/worklets/`, the disk cache,
--- the resolved GitHub release or URL. Fetched once per generation and shared with the instances.
---
---@param name string The name.
---@return string binary The `.wasm` bytes.
---@async
function worklets.fetch( name )
    return prepare( find_state( name, 2 ) )
end

--- [SHARED AND MENU]
---
--- Forgets the instances and the module bytes of the worklet, a failed one gets a new attempt on its next use.
---
--- Idle instances close now, busy ones after their job; instances from `open` are not touched.
---
---@param name string The name.
function worklets.drop( name )
    new_generation( find_state( name, 2 ) )
end

--- [SHARED AND MENU]
---
--- Returns the names of the registered worklets in alphabetical order.
---
---@return string[] names
---@nodiscard
function worklets.list()
    ---@type string[]
    local names = {}
    local name_count = 0

    for name in raw_pairs( states ) do
        name_count = name_count + 1
        names[ name_count ] = name
    end

    table_sort( names )
    return names
end

--- [SHARED AND MENU]
---
--- Returns the registered definition of the worklet, `nil` if it isn't registered.
---
--- Copy it and `register` the copy to change a worklet, e.g. its `source`.
---
---@param name string The name.
---@return dreamwork.worklets.Definition | nil definition
---@nodiscard
function worklets.getDefinition( name )
    local state = states[ name ]
    if state ~= nil then
        return state.definition
    end
end

--- [SHARED AND MENU]
---
--- Returns the status of the worklet, `nil` if it isn't registered.
---
---@param name string The name.
---@return dreamwork.worklets.Status | nil status
---@nodiscard
function worklets.status( name )
    local state = states[ name ]
    if state == nil then
        return nil
    end

    local definition = state.definition
    local source = definition.source

    local dedicated = 0

    for wasm in raw_pairs( state.dedicated ) do
        if wasm.backend ~= nil then
            dedicated = dedicated + 1
        end
    end

    ---@cast source dreamwork.worklets.GithubSource

    local spawning = state.spawning
    local alive = state.alive
    local error_str = state.error

    ---@type dreamwork.worklets.Phase
    local phase = "idle"

    ---@type dreamwork.worklets.Backend
    local backend = "none"


    if alive ~= 0 or dedicated ~= 0 then
        phase, backend = "ready", "wasm"
    elseif state.fallback_handle ~= nil then
        phase, backend = "ready", "lua"
    elseif spawning ~= 0 then
        phase = "loading"
    elseif error_str ~= nil then
        -- a failed worklet with a working fallback serves its jobs with it
        if definition.fallback ~= nil and not state.fallback_failed then
            phase, backend = "ready", "lua"
        else
            phase = "failed"
        end
    end

    local status = {
        name = definition.name,
        phase = phase,
        backend = backend,
        error = error_str,
        load_time = state.load_time,
        workers = alive,
        busy = state.busy,
        starting = spawning,
        jobs_queued = #state.waiters,
        dedicated = dedicated,
        min_workers = definition.min_workers or DEFAULT_MIN_WORKERS,
        max_workers = definition.max_workers or DEFAULT_MAX_WORKERS,
        jobs_finished = state.jobs_finished,
        worker_starts = state.worker_starts,
        release = state.release,
        url = state.url
    }

    local retry_at = state.retry_at
    if retry_at ~= nil then
        status.retry_in = math_max( retry_at - dreamwork_getUpTime(), 0 )
    end

    if raw_type( source ) == "table" then
        status.repository = source.github
    end

    return status
end

-- dreamwork.load( "modules/worklets/steamaudio.lua" )
-- dreamwork.load( "modules/worklets/lightcompiler.lua" )
