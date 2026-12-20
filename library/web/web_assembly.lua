---@meta _

--- [SHARED AND MENU]
---
--- An error raised by the WebAssembly runtime (compile / link / trap / bad export access)
--- or by a request to a closed or collected `web.Assembly` instance.
---
---@class web.AssemblyError : Error
---@field __class web.AssemblyErrorClass
---@field __parent Error
---@field message string | nil The error message reported by the browser.
local WebAssemblyError = {}

--- [SHARED AND MENU]
---
--- The class used to create new `web.AssemblyError` instances.
---
---@class web.AssemblyErrorClass : web.AssemblyError, ErrorClass
---@field __base web.AssemblyError
---@field __parent ErrorClass
---@overload fun( message: ( string | nil ) ): web.AssemblyError
web.AssemblyError = {}

---@alias web.Assembly.ValueType
---| "i32"
---| "i64" # Arrives in Lua as `BigInteger`; accepts `BigInteger`, integers or decimal strings.
---| "f32"
---| "f64"
---| "v128" # Not callable from Lua.
---| "funcref"
---| "externref"

---@alias web.Assembly.Backend
---| "native" # gm_wasm (gmsv_wasm / gmcl_wasm): WAMR, runs on the server and the client.
---| "browser" # Chromium `web.Client`, client and menu only, features depend on the CEF build (`web.Client.features`).

--- [SHARED AND MENU]
---
--- Description of one module export.
---
--- `params` / `results` are present for functions when the signature is known,
--- never for `Module` functions of an Emscripten glue.
---
---@class web.Assembly.Export
---@field name string The export name.
---@field kind "function" | "memory" | "global" | "table" The export kind.
---@field params web.Assembly.ValueType[] | nil Function parameter types.
---@field results web.Assembly.ValueType[] | nil Function result types.
---@field index integer | nil Native backend: the export position used by the driver.

--- Lua side of an import: a Lua function, a numeric constant returned by the imported function,
--- or a JavaScript expression evaluated in the page (browser backend only).
---
--- The native backend calls Lua functions immediately during synchronous calls and from `poll`
--- for calls running on the worker thread; their first result is returned to the guest.
--- The browser backend calls them asynchronously and returns `undefined` to the guest.
---
---@alias web.Assembly.Import fun( ...: any ): any | string | number

---@alias web.Assembly.Imports table<string, table<string, web.Assembly.Import>>

--- [SHARED AND MENU]
---
--- Options of a `web.Assembly` instance.
---
---@class web.Assembly.Options
---@field backend web.Assembly.Backend? Forces a backend, picked automatically by default (native first).
---@field timeout integer? Native: deadline of synchronous calls in milliseconds, 5000 by default (the server freeze watchdog fires at 10 s).
---@field async_timeout integer? Native: deadline of worker-thread calls (`invoke`) in milliseconds, none by default.
---@field aot boolean? Native: accept a precompiled `.aot` module. Only works with a gm_wasm built with `GM_WASM_AOT` (off by default, `web.Assembly.features.native.aot`): AOT code is unverifiable native code and ignores deadlines.
---@field wasi boolean? Native: serve `wasi_snapshot_preview1` imports with the sandboxed shim (no files, no environment), `true` by default.
---@field stack_size integer? Native: Wasm operand stack size in bytes, 256 KiB by default.
---@field output ( fun( text: string, fd: integer ) )? Native: receives WASI stdout (1) / stderr (2), logged by default.
---@field worker boolean? Browser: run in a Web Worker of a page shared by all such instances instead of a page of its own: starts in milliseconds instead of half a second, compiles each module once, `close` terminates a running call. `evaluate` runs in the worker ( no DOM ) and `client` is nil. Native instances ignore it.

---@alias web.Assembly.Decoder fun( ...: any ): any

--- [SHARED AND MENU]
---
--- A WebAssembly module hosted by the native gm_wasm module (WAMR) or by a Chromium WebClient.
---
--- The native backend (server and client, `gmsv_wasm` / `gmcl_wasm`) runs `call`, `read`, `write`
--- and the global / memory methods synchronously on the calling thread, guarded by a deadline,
--- so they also work outside coroutines. `invoke` and the `*Future` methods run on the worker
--- thread of the instance without blocking the frame: use them for long jobs.
--- It supports SIMD (not on Windows), tail calls, bulk memory, reference types, WASI preview 1
--- (sandboxed shim), see `web.Assembly.features`.
---
--- The browser backend (client and menu) runs every request asynchronously: methods marked
--- `@async` must run inside a coroutine (`futures.run`). Its features depend on the CEF build
--- (`web.Client.features`): the stock Chromium 86 has no SIMD128, Wasm exceptions or reference
--- types, so portable modules are built for the MVP feature set (+ sign-ext, non-trapping
--- float-to-int, bulk memory, mutable globals); GModPatchTool builds are newer. Awesomium has no
--- WebAssembly at all.
---
--- Values: `i32` / `f32` / `f64` are Lua numbers, `i64` is a `BigInteger` (integers and
--- decimal strings are accepted as arguments). Multi-value results come back unpacked.
---
--- Emscripten builds that need their JS glue (Embind, `-sMODULARIZE`, classic or `-sEXPORT_ES6`) load by
--- passing the glue source instead of `imports` (browser backend); `exports` then also lists the `Module`
--- functions, and `evaluate` reaches anything else, e.g. Embind classes.
---
---@class web.Assembly : Object
---@field __class web.AssemblyClass
---@field exports table<string, async fun( ...: any ): ...: any> Callable proxy: `wasm.exports.add( 2, 3 )` behaves like `wasm:call( "add", 2, 3 )`.
---@field client ( web.Client | nil ) The hosting `web.Client`, nil for native, worker ( `options.worker` ) and closed instances.
---@field backend ( web.Assembly.Backend | nil ) The backend hosting the module, nil once closed.
local WebAssembly = {}

---@param key string
---@return any
---@protected
function WebAssembly:__index(key) end

---@return string
---@protected
function WebAssembly:__represent() end

---@param binary string The raw `.wasm` module bytes, `""` for a `-sSINGLE_FILE` Emscripten glue.
---@param imports ( web.Assembly.Imports | string )? Import object, `{ env = { log = function( x ) end, now = "() => Date.now()" } }`, or the source of the Emscripten JS glue that builds them.
---@param options web.Assembly.Options?
---@protected
function WebAssembly:__init(binary, imports, options) end

---@protected
function WebAssembly.__gc(self) end

---@return boolean is_valid
---@protected
function WebAssembly:__isvalid() end

--- [SHARED AND MENU]
---
--- Returns `true` once the module is compiled and instantiated.
---
---@return boolean is_ready
---@nodiscard
function WebAssembly:isReady() end

--- [SHARED AND MENU]
---
--- Returns the `Future` resolved once the module is instantiated, failed with a `web.AssemblyError`
--- on compile / link errors.
---
---@return Future<boolean> future
---@nodiscard
function WebAssembly:getLoadFuture() end

--- [SHARED AND MENU]
---
--- Waits until the module is instantiated; throws a `web.AssemblyError` if compiling or linking failed.
---
---@return web.Assembly self
---@async
function WebAssembly:await() end

--- [SHARED AND MENU]
---
--- Returns the module exports, `nil` until ready. Do not modify the returned tables.
---
---@return web.Assembly.Export[] | nil exports
---@nodiscard
function WebAssembly:getExports() end

--- [SHARED AND MENU]
---
--- Returns the description of the export `name`, `nil` if missing or not ready yet.
---
---@param name string
---@return web.Assembly.Export | nil export
---@nodiscard
function WebAssembly:getExport(name) end

--- [SHARED AND MENU]
---
--- Calls the exported function `name` without blocking: on the worker thread of a native
--- instance, in the page of a browser one. Returns a `Future` with its result
--- (`nil`, the single value, or an array for multi-value returns).
---
--- Calls made before the module is ready start once it is.
---
---@param name string The export name.
---@param ... any Arguments: numbers, `BigInteger`s (`i64`), strings or booleans.
---@return Future<any> future
function WebAssembly:invoke(name, ...) end

--- [SHARED AND MENU]
---
--- Calls the exported function `name` and returns its results.
---
--- Native instances run it right away on the calling thread (deadline: `options.timeout`),
--- waiting first only while loading or while worker-thread calls are queued.
---
--- ```lua
--- futures.run( function()
---     print( wasm:call( "add", 2, 3 ) ) -- 5
--- end )
--- ```
---
---@param name string The export name.
---@param ... any Arguments: numbers, `BigInteger`s (`i64`), strings or booleans.
---@return any ... The results, multi-value returns are unpacked.
---@async
function WebAssembly:call(name, ...) end

--- [SHARED AND MENU]
---
--- Evaluates JavaScript in the page and returns a `Future` with its JSON-compatible result.
--- Browser backend only.
---
--- `code` is an expression or, if it is not one, a function body (`return` the result);
--- `Module` (Emscripten glue only), `exports` (the raw instance exports) and `compiled`
--- (the `WebAssembly.Module`, e.g. to instantiate it again in a Web Worker) are in scope,
--- promises are awaited.
---
---@param code string The JavaScript code.
---@return Future<any> future
function WebAssembly:evaluateFuture(code) end

--- [SHARED AND MENU]
---
--- Evaluates JavaScript in the page and waits for its JSON-compatible result.
--- Browser backend only.
---
--- ```lua
--- futures.run( function()
---     wasm:evaluate( "globalThis.world = new Module.SteamAudioWorld( Module.defaultWorldConfig() ), 0" )
---     print( wasm:evaluate( "world.addSource( 1, 2, 3 )" ) )
--- end )
--- ```
---
---@param code string The JavaScript code: an expression, or a function body that `return`s; `Module`, `exports` and `compiled` are in scope.
---@return any result
---@async
function WebAssembly:evaluate(code) end

--- [SHARED AND MENU]
---
--- Reads `length` bytes of linear memory starting at `offset`.
---
---@param offset integer The byte offset.
---@param length integer The number of bytes.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return Future<string> future
---@nodiscard
function WebAssembly:readFuture(offset, length, memory) end

--- [SHARED AND MENU]
---
--- Reads `length` bytes of linear memory starting at `offset`.
---
---@param offset integer The byte offset.
---@param length integer The number of bytes.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return string data
---@nodiscard
---@async
function WebAssembly:read(offset, length, memory) end

--- [SHARED AND MENU]
---
--- Writes `data` into linear memory at `offset`.
---
---@param offset integer The byte offset.
---@param data string The bytes to write.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return Future<nil> future
function WebAssembly:writeFuture(offset, data, memory) end

--- [SHARED AND MENU]
---
--- Writes `data` into linear memory at `offset`.
---
---@param offset integer The byte offset.
---@param data string The bytes to write.
---@param memory string? The memory export name, defaults to the first exported memory.
---@async
function WebAssembly:write(offset, data, memory) end

--- [SHARED AND MENU]
---
--- Returns the linear memory size in bytes.
---
---@param memory string? The memory export name, defaults to the first exported memory.
---@return integer size
---@nodiscard
---@async
function WebAssembly:getMemorySize(memory) end

--- [SHARED AND MENU]
---
--- Grows linear memory by `pages` 64 KiB pages, returns the previous size in pages.
---
---@param pages integer The number of pages to add.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return integer previous_pages
---@async
function WebAssembly:growMemory(pages, memory) end

--- [SHARED AND MENU]
---
--- Returns the value of the exported global `name`.
---
---@param name string The global export name.
---@return number | BigInteger value
---@nodiscard
---@async
function WebAssembly:getGlobal(name) end

--- [SHARED AND MENU]
---
--- Sets the value of the exported mutable global `name`.
---
---@param name string The global export name.
---@param value number | string | BigInteger The new value, strings are decimal `i64` values.
---@async
function WebAssembly:setGlobal(name, value) end

--- [SHARED AND MENU]
---
--- Destroys the instance: a running native call is terminated, pending requests fail with a `web.AssemblyError`.
---
function WebAssembly:close() end

--- [SHARED AND MENU]
---
--- The class used to create new `web.Assembly` instances.
---
--- ```lua
--- local wasm = web.Assembly( file.read( "add.wasm" ), {
---     env = {
---         log = function( value ) print( "wasm says", value ) end
---     }
--- } )
---
--- futures.run( function()
---     wasm:await()
---     print( wasm.exports.add( 2, 3 ) ) -- 5
---     print( wasm:read( 0, 16 ) )
--- end )
--- ```
---
---@class web.AssemblyClass : web.Assembly, Class
---@field __base web.Assembly
---@field features web.Assembly.Features The features of the native and browser backends.
---@overload fun( binary: string, imports: ( web.Assembly.Imports | string )?, options: web.Assembly.Options? ): web.Assembly
web.Assembly = {}

--- Features of the native backend: the gm_wasm build.
---
---@class web.Assembly.NativeFeatures
---@field mode string The WAMR running mode, `"fast-interp"`.
---@field aot boolean `true` if precompiled `.aot` modules are accepted (`GM_WASM_AOT` builds only).
---@field simd boolean Fixed-width SIMD128.
---@field wasi boolean WASI preview 1 (sandboxed shim).
---@field tail_calls boolean Tail calls (`return_call`).
---@field exceptions boolean Exception handling.
---@field sync boolean Synchronous calls on the calling thread.

--- Features of both backends, `nil` where the backend is unavailable.
---
---@class web.Assembly.Features
---@field native web.Assembly.NativeFeatures | nil The gm_wasm features, `nil` without gm_wasm.
---@field browser web.Client.WebAssemblyFeatures | nil The WebAssembly features of the browser (`web.Client.features.webassembly`), `nil` on the server, without WebAssembly (Awesomium) and until the first rendered frames probed them.
