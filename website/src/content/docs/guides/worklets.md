---
title: "Worklets"
---

A worklet is a named WebAssembly module that DreamWork downloads and runs on a pool of instances. The pool grows with the jobs in flight, runs them in parallel and closes instances that sit idle. Steam Audio (`steamaudio`), the texture converter behind the PNG, JPEG, GIF, WebP and DXT support of `std.source.VTF` (`texconv`), the shader compiler behind `std.gfx.Shader.compile` (`shadercompiler`) and the lightmap baker (`lightcompiler`) are worklets.

`dreamwork.worklets` takes care of the download, the disk cache, the instance pool, replacing broken instances, retries and an optional pure Lua fallback. A worklet only describes where its module comes from and how to turn one instance into a Lua API.

## How it works

```
worklets.get( "name" )                 the stable handle, starts the first instance if none runs
handle.method( ... )                   one job
  ├─ take an instance                  idle one → new one (pool not at its target) → wait in line
  │    new instance:
  │    ├─ fetch the module             data/dreamwork/worklets/<name>.dat → source → disk cache → download (once per generation)
  │    ├─ compile + instantiate        std.web.Assembly using the available backend, within load_timeout
  │    └─ setup( wasm )                builds the instance handle
  ├─ instance_handle.method( ... )     within job_timeout
  └─ give the instance back            a trap, a closed instance or a timeout closes it instead
on a failed start with nothing running: fallback( reason ) serves the jobs, or they fail; the next start waits for the retry
```

- `std.web.Assembly` uses WAMR when the native module loads, one worker thread per instance. Without it, worklet instances run as Web Workers of one shared Chromium page (`options.worker`): a start takes about 15 ms instead of half a second for a page, each module is compiled once, and closing an instance terminates a running job. Both run instances in parallel (measured: two 1 s jobs finish in 1 s on either backend).
- Nothing starts when a worklet is registered. `get` starts the first instance; identical `get` calls made during the start wait for the same start.
- Instances idle for `idle_timeout` close, down to `min_workers`. The next job starts a new one, so there's no restart.

| Phase     | Meaning                                                                    |
| --------- | -------------------------------------------------------------------------- |
| `idle`    | No instance runs and the last start did not fail.                          |
| `loading` | The first instance is starting.                                            |
| `ready`   | Instances or the fallback serve jobs.                                      |
| `failed`  | The last start failed and there's no fallback; the next start waits for `retry_in`. |

The backend is `wasm` (instances), `lua` (the fallback) or `none` (not running).

## Requirements

- **Native backend.** Install `gmsv_wasm` on servers and `gmcl_wasm` on clients. Match the DLL to the game architecture. The server has no browser backend: without `gmsv_wasm` it runs the `fallback`, or the worklet fails.
- **Browser backend.** JavaScript imports and Emscripten glue require WebClient. Clients without native Wasm use Garry’s Mod’s Chromium branch.
- **Built-in Chromium compatibility.** For Garry’s Mod’s Chromium 86, target the WebAssembly MVP plus `sign-ext`, `nontrapping-fptoint`, `bulk-memory` and `mutable-globals`. SIMD128, Wasm exceptions and reference types aren't available. A compile error names the missing feature.
- **Coarse-grained calls.** Each call using the browser backend is a round trip to the page, which takes about one frame (around 50 ms was measured). Design the API as one call per job (convert this image, process this buffer), never one call per sample or pixel.
- **Imports can't return values from Lua.** Lua function imports are asynchronous notifications. Use numeric constants for fixed return values or JavaScript expressions for browser-backed imports.

## Building the module

Every object file and static library has to be built with the same feature set. Prebuilt dependencies often carry SIMD, so rebuild them too. After the build, check that no SIMD instructions are left:

```sh
wasm-objdump -d module.wasm | grep -c v128   # must print 0
```

### C / C++ (Emscripten)

Compile every source with:

```sh
FEATURES="-mcpu=mvp -msign-ext -mnontrapping-fptoint -mbulk-memory -mmutable-globals"
```

Don't use `-fwasm-exceptions` or `-msimd128`; with exceptions off, a C++ `throw` becomes a trap. Link a standalone module:

```sh
em++ -O3 $FEATURES ... \
  -sSTANDALONE_WASM=1 --no-entry \
  -sMIN_CHROME_VERSION=86 \
  -sALLOW_MEMORY_GROWTH=1 \
  -sFILESYSTEM=0 \
  -sEXPORTED_FUNCTIONS=_malloc,_free,... \
  -o module.wasm
```

Expose a plain `extern "C"` API. A standalone module only imports WASI functions, which you pass as JavaScript stubs (see `steamaudio.lua`):

```lua
imports = {
    env = {
        emscripten_notify_memory_growth = "function(){}"
    },
    wasi_snapshot_preview1 = {
        clock_time_get = "function(){return 0}",
        fd_write = "function(){return 8}",
        fd_read = "function(){return 8}",
        fd_close = "function(){return 8}",
        fd_seek = "function(){return 8}"
    }
}
```

A module that needs its Emscripten JS glue (Embind, `-sMODULARIZE`, `-sEXPORT_ES6`) can still load: pass the glue source as `imports` (a string instead of a table). For a `-sSINGLE_FILE` build, the source returns `""` as the module bytes. `wasm.exports` then also lists the `Module` functions, and `wasm:evaluate` reaches everything else, e.g. Embind classes.

### Rust

`.cargo/config.toml` (from gmod-texgen-wasm). The standard library is rebuilt, so it doesn't bring reference types or multi-value from the prebuilt sysroot; this needs nightly:

```toml
[target.wasm32-unknown-unknown]
rustflags = ["-C", "target-cpu=mvp", "-C", "target-feature=+sign-ext,+nontrapping-fptoint,+bulk-memory,+mutable-globals"]

[unstable]
build-std = ["std", "panic_abort"]
```

Build a `cdylib` and optimise it with the same feature set:

```sh
cargo build --release --target wasm32-unknown-unknown
wasm-opt -O3 --mvp-features --enable-sign-ext --enable-nontrapping-float-to-int \
  --enable-bulk-memory --enable-mutable-globals \
  target/wasm32-unknown-unknown/release/module.wasm -o dist/module.wasm
```

### Publishing

Publish the module as a GitHub release asset with a SemVer tag (`v0.1.0` or `0.1.0`). DreamWork picks the highest matching release itself, see [Sources](#sources).

## Registering a worklet

Worklets are framework modules: one file per worklet in `lua/dreamwork/modules/worklets/`, registered when the file loads. Add the file to `loader.lua` after `worklets/init.lua`. Worklets run on the server, the client and in the menu:

```lua
dreamwork_load( "modules/worklets/mymodule.lua" )
```

A complete definition:

```lua
---@class dreamwork
local dreamwork = dreamwork

--- [SHARED AND MENU]
---
--- What the module does, and where it comes from.
---
dreamwork.worklets.register( {
    name = "mymodule",

    source = {
        github = "owner/mymodule-wasm",
        asset = "mymodule.wasm"
    },

    imports = {
        env = {
            now = "function(){return Date.now()}"
        }
    },

    -- compile + instantiate only, the download is not counted
    load_timeout = 30,

    -- the pool: up to 4 instances, none kept while idle, closed after 30 s without a job
    max_workers = 4,
    min_workers = 0,
    idle_timeout = 30,
    -- a job that runs longer closes its instance
    job_timeout = 60,

    setup = function( wasm )
        return {
            add = function( a, b )
                return wasm:call( "add", a, b )
            end
        }
    end,

    fallback = function( reason )
        return {
            add = function( a, b )
                return a + b
            end
        }
    end
} )
```

| Field          | Required | Description                                                                                                      |
| -------------- | -------- | ---------------------------------------------------------------------------------------------------------------- |
| `name`         | yes      | The unique name, used by `worklets.get` and the console commands.                                                |
| `source`       | no       | Where the module comes from: a GitHub release, a URL or a function, see [Sources](#sources). Without it, only a local build is used. |
| `imports`      | no       | The imports of `std.web.Assembly`: a table of JavaScript expressions or Lua functions, or the Emscripten glue source. |
| `load_timeout` | no       | Seconds an instance may take to compile and instantiate, `30` by default. The download is not counted.            |
| `setup`        | no       | `async fun( wasm ): handle`, builds the handle of one instance. Required by `get`; `open` returns the `std.web.Assembly` without it. |
| `fallback`     | no       | `async fun( reason ): handle`, builds a pure Lua handle when the module can't start.                             |
| `max_workers`  | no       | The most instances of the pool, `1` by default.                                                                  |
| `min_workers`  | no       | Instances kept while idle, `0` by default.                                                                       |
| `idle_timeout` | no       | Seconds before an idle instance above `min_workers` closes, `30` by default; `false` keeps them.                 |
| `job_timeout`  | no       | Seconds a job may run; the instance is closed and replaced after it. No limit by default.                        |

Registering the same name again replaces the definition: running jobs finish on their instances, which close afterwards, and the next jobs start instances of the new definition. The handle from `get` stays valid.

## Sources

### GitHub release (recommended)

```lua
source = { github = "owner/repo", asset = "module.wasm" }
```

- **Which release.** DreamWork lists the repository's releases through `std.http.github`, which uses the GitHub token and the rate limit. It takes the latest published release that has the asset, whatever its tag. Drafts and pre-releases are skipped. The newest 100 releases are searched first, older ones only when none of those match.
- **When GitHub can't be reached.** The resolved release is remembered, so a start without access to the GitHub API uses the last one.
- **Download once.** The download URL contains the tag, so each release is downloaded only once.
- **Pinning a range.** With `version = "^0.2.0"` it takes the highest release whose tag matches the npm-style range, tags that aren't versions are skipped. Without it every new release reaches players as soon as it's published, so keep the exports your `setup` calls compatible.

### URL

```lua
source = "https://example.com/mymodule-v1.2.0.wasm"
```

The module is stored on disk and used again for as long as the URL stays the same; there is no request at all while it does. Use a URL that changes with every build. A `.../releases/latest/download/...` URL would keep the first download forever.

### Function

```lua
source = function()
    return my_download()
end
```

An async function that returns the module bytes. It runs once per generation (the bytes stay in memory while instances come and go); the worklet doesn't store them on disk, caching across sessions is up to the function.

### Local build

A file at `data/dreamwork/worklets/<name>.dat` (or `.wasm`) replaces the `source` of any worklet: drop a build there and run `worklets drop <name>`. `.wasm` can't be written with `file.Write` (the DATA whitelist), so `.dat` holds the same bytes. `lightcompiler` has no release yet and only loads such a build.

### Disk cache

URL and GitHub modules are kept in `data/dreamwork/cache/worklets/<name>.dat`. The URL and a CRC-32 of the module are recorded in `dreamwork.storage`.

- **Re-downloaded:** an empty, damaged or missing file is downloaded again.
- **Dropped on load failure:** a module that fails to compile or doesn't load within `load_timeout` is deleted from memory and disk, so the next start downloads it fresh. An error in `setup` doesn't delete it.
- **Expiry:** the files are registered in `dreamwork.cleanup` and kept for `dreamwork_cache_lifetime` days (14 by default) since their last use.

## The handle: `setup`

`setup` runs once per instance with the instantiated `std.web.Assembly`, and returns the handle of that instance: a table of functions called with `.`. The handle of `worklets.get` forwards each call to a free instance's handle. Use it to hide the raw exports behind a Lua API.

- **One job per instance at a time.** The pool never runs two calls on one instance concurrently, so a module with a single output buffer needs no lock.
- **Finish the job before returning.** The instance goes back to the pool when the function returns: await `wasm:invoke( ... )`, don't return its future.
- **Errors.** A `web.AssemblyError` (a trap, a closed instance) closes the instance and a new one serves the next job. Other errors (`error( "mymodule: bad input", 0 )`) keep it.

The `std.web.Assembly` methods available in `setup` (all async, they must run inside a coroutine):

| Method                                  | Use                                                                    |
| --------------------------------------- | ---------------------------------------------------------------------- |
| `wasm.exports.name( ... )`              | Calls an export, the same as `wasm:call( "name", ... )`.               |
| `wasm:call( name, ... )`                | Calls an export and returns its results (multi-value is unpacked).     |
| `wasm:read( offset, length, memory? )`  | Reads linear memory.                                                   |
| `wasm:write( offset, data, memory? )`   | Writes linear memory.                                                  |
| `wasm:invoke( name, ... )`              | Calls an export on the worker thread (native) and returns a future: use it for long jobs. |
| `wasm:evaluate( code )`                 | Runs JavaScript in the page (in the Web Worker for worklet instances: no DOM), with `exports`, `compiled` (the `WebAssembly.Module`) and `Module` (glue) in scope; returns its JSON-compatible result. |
| `wasm:getGlobal( name )` / `setGlobal`  | Reads or writes an exported global.                                     |

Value types: `i32`, `f32` and `f64` are Lua numbers. `i64` comes back as a `BigInteger`, and integers or decimal strings are accepted as arguments.

### One round trip per job

A call that needs `alloc`, `write`, `convert`, `read` and `free` costs five round trips. Instead, install a small JavaScript function once in `setup` and call it with `evaluate`, so each job is one round trip. `texconv.lua` works this way:

```lua
local GLUE = [==[
(function (x) {
  return function (input) {
    // decode the argument, call the exports, encode the result: one bridge round trip
    var bytes = Uint8Array.from(atob(input), function (c) { return c.charCodeAt(0); });
    var ptr = x.my_alloc(bytes.length) >>> 0;
    new Uint8Array(x.memory.buffer).set(bytes, ptr);   // view taken after alloc, growth detaches old views
    var status = x.my_process(ptr, bytes.length);
    x.my_free(ptr, bytes.length);
    return { ok: status === 0, size: bytes.length };
  };
})(exports)
]==]

setup = function( wasm )
    -- `, 0` keeps the result JSON-compatible
    wasm:evaluate( "globalThis.mymodule = " .. GLUE .. ", 0" )

    return {
        process = function( data )
            local result = wasm:evaluate( "mymodule(" .. std.json.encode( std.codec.base64.encode( data ) ) .. ")" )
            if not result.ok then
                error( "mymodule: processing failed", 0 )
            end

            return result.size
        end
    }
end
```

- **Keep the glue simple JavaScript.** Chromium 86 runs it in a Web Worker for worklets (no `document` or `window`), so avoid syntax newer than what Chromium 86 supports.
- **Take memory views after allocating.** A memory growth detaches the old views.
- **Raise errors with level `0` and name the worklet yourself** (`"mymodule: ..."`, like `texconv`). The message then reaches the caller unchanged.

An error inside `setup` fails the start the same way a broken module does: the fallback is used if there is one.

## The instance pool

The pool size follows the jobs in flight (running and waiting): `floor( sqrt( jobs ) )` instances, at least one, between `min_workers` and `max_workers`. 1 job runs on 1 instance, 4–8 jobs on 2, 9–15 on 3, 16–24 on 4. A short burst doesn't start an instance per job, since every start costs an instantiation (and on the client, a Web Worker).

- **Memory.** Every instance has its own linear memory (and on the client, a Web Worker). Keep `max_workers` low for modules with big heaps (`lightcompiler` holds a scene copy per instance).
- **Failures.** A failed start while other instances run is logged, and further starts wait for the retry. With nothing running, the waiting jobs go to the fallback or fail. The retry waits 30 s, doubled by every failure up to 5 min; `worklets drop` skips it.
- **Stateful modules.** A pool instance serves any job, so state between calls (a Steam Audio scene) needs a dedicated instance: `worklets.open`.

## The pure Lua fallback

`fallback( reason )` runs when the module can't start, for whatever reason:
- no Chromium;
- download, compile or `setup` error;
- `load_timeout`.

It returns a handle with the same shape as the one from `setup`, and the worklet reports the `lua` backend. If the fallback raises too, the worklet fails with both reasons.

- Implement what Lua can do in reasonable time, and raise a clear error for the rest, naming `reason`. `texconv.lua` decodes and encodes VTF in Lua, and refuses PNG, JPEG, GIF and WebP:

  ```lua
  local function unsupported( what )
      error( "texconv: " .. what .. " needs WebAssembly, which failed to start: " .. reason, 0 )
  end
  ```

- Leave out `fallback` when there's no reasonable Lua version (`steamaudio`). `worklets.get` and `worklets.open` then raise the start error.

## Using a worklet

`worklets.get` is async, so call it from a coroutine:

```lua
local std = dreamwork.std
local worklets = dreamwork.worklets

std.futures.run( function()
    local mymodule = worklets.get( "mymodule" )
    print( mymodule.add( 2, 3 ) )
end )
```

| Function                          | Description                                                                                                   |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| `worklets.get( name )`            | Returns the stable handle, starting the first instance if none runs. A failed worklet raises its error until the retry. Needs `setup`. |
| `worklets.open( name )`           | Starts a dedicated instance for stateful modules, returns its handle and the `std.web.Assembly`. Not shared, not idle-closed: close it with `wasm:close()`. |
| `worklets.drop( name )`           | Closes idle instances now and busy ones after their job, forgets the module bytes and the failure. Dedicated instances are not touched. |
| `worklets.status( name )`         | Phase, backend, error, retry, pool numbers (workers, busy, starting, dedicated, jobs_queued, jobs_finished, worker_starts), load time, and the repository, release and URL. |
| `worklets.list()`                 | The registered names, in alphabetical order.                                                                  |
| `worklets.getDefinition( name )`  | The registered definition.                                                                                    |

Keep the handle of `get` as long as you like, e.g. in a local at load time: it survives idle closes, `register` and `drop`.

A stateful module on a dedicated instance:

```lua
std.futures.run( function()
    local _, wasm = worklets.open( "steamaudio" )
    local world = wasm:call( "sa_create", 48000, 1024, 8, 1, 1 )
    -- ... the scene lives in this instance
    wasm:close()
end )
```

To try a local build, put it at `data/dreamwork/worklets/mymodule.dat` and run `worklets drop mymodule` (see [Local build](#local-build)).

## Console commands

On the server `dreamwork_sci worklets`, on the client `dreamwork_cci worklets`, in the menu `dreamwork_mci worklets`:

| Command                    | Description                                                                 |
| -------------------------- | --------------------------------------------------------------------------- |
| `worklets status [name]`   | The state of every worklet, or of one: phase, backend, workers, jobs, release, load time, error, retry. |
| `worklets drop <name>`     | Closes the instances and forgets the module (e.g. after a new local build); a failed worklet starts again on its next use. |

There are no start or stop commands: worklets start instances on use and close idle ones themselves.

## Testing

The in-game tests are in `dw-tests/gmod/worklets/` and run with `gmod/run.py` (server), `--client` or `--menu`. Unit tests don't need a real module: a function source returning a tiny hand-written module is enough:

```lua
-- (module (func (export "add") (param i32 i32) (result i32) local.get 0 local.get 1 i32.add))
local ADD_WASM = string.char(
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
    0x01, 0x07, 0x01, 0x60, 0x02, 0x7f, 0x7f, 0x01, 0x7f,
    0x03, 0x02, 0x01, 0x00,
    0x07, 0x07, 0x01, 0x03, 0x61, 0x64, 0x64, 0x00, 0x00,
    0x0a, 0x09, 0x01, 0x07, 0x00, 0x20, 0x00, 0x20, 0x01, 0x6a, 0x0b
)

worklets.register( {
    name = "test_add",
    source = function() return ADD_WASM end,
    setup = function( wasm ) return { add = function( a, b ) return wasm:call( "add", a, b ) end } end
} )

assert( worklets.get( "test_add" ).add( 2, 3 ) == 5 )
```

- **Pool tests.** `gmod/worklets/api.lua` uses `pool.wat` (`add`, `spin`, `trap`) for scaling, idle close, trap and timeout replacement, generations and dedicated instances; run it on the server (native) and with `--client` (browser). `gmod/worklets/browser_workers.lua` (`--client --loaded`) checks the real worklets run in Web Workers, and `gmod/wasm/contract.lua` runs the `std.web.Assembly` contract in pages and in workers.

- **Unique names per run.** The registry survives reloads of the module, so give test worklets unique names.
- **URL and cache tests** use `gmod/worklets/etag_server.py`. It serves padded `add` modules and can be told to fail, so downloads, the disk cache and the offline start can be checked.

## Checklist

- [ ] Built for Chromium 86: MVP + `sign-ext`, `nontrapping-fptoint`, `bulk-memory`, `mutable-globals`. `wasm-objdump -d | grep -c v128` prints `0`.
- [ ] Published as a release asset, or under a URL that changes with every build.
- [ ] New releases keep the exports `setup` calls, or `version` pins a range (SemVer tags).
- [ ] Imports that return values are JavaScript expressions, not Lua functions.
- [ ] `setup` exposes one call per job, not per item.
- [ ] `fallback` provided if Lua can do the job, with clear errors for what it can't.
- [ ] File in `lua/dreamwork/modules/worklets/`, loaded in `loader.lua` after `worklets/init.lua`.
- [ ] `max_workers` / `job_timeout` chosen for the job size and the per-instance memory.
- [ ] Checked with `worklets status` / `drop` on the server, the client and in the menu.
