---@meta _

--- [SHARED AND MENU]
---
--- An error raised by the WebAssembly runtime (compile / link / trap / bad export access)
--- or by a request to a closed or collected `WebAssembly` instance.
---
---@class WebAssemblyError : Error
---@field __class WebAssemblyErrorClass
---@field __parent Error
---@field message string | nil The error message reported by the browser.
local __WebAssemblyError = {}

--- [SHARED AND MENU]
---
--- The class used to create new `WebAssemblyError` instances.
---
---@class WebAssemblyErrorClass : WebAssemblyError, ErrorClass
---@field __base WebAssemblyError
---@field __parent ErrorClass
---@overload fun( message: ( string | nil ) ): WebAssemblyError
WebAssemblyError = {}

---@alias WebAssembly.ValueType
---| "i32"
---| "i64" # Arrives in Lua as `BigInteger`; accepts `BigInteger`, integers or decimal strings.
---| "f32"
---| "f64"
---| "v128" # Not callable from JavaScript.
---| "funcref"
---| "externref"

--- [SHARED AND MENU]
---
--- Description of one module export.
---
--- `params` / `results` are present for functions when the module type section could be parsed,
--- never for `Module` functions of an Emscripten glue.
---
---@class WebAssembly.Export
---@field name string The export name.
---@field kind "function" | "memory" | "global" | "table" The export kind.
---@field params WebAssembly.ValueType[] | nil Function parameter types.
---@field results WebAssembly.ValueType[] | nil Function result types.

--- Lua side of an import: a Lua function (fire-and-forget, JS receives `undefined`)
--- a numeric constant returned by the imported function, or a JavaScript expression evaluated in the page (function, `WebAssembly.Memory`, `WebAssembly.Global`, ...).
---
---@alias WebAssembly.Import fun( ...: any ) | string | number

---@alias WebAssembly.Imports table<string, table<string, WebAssembly.Import>>

---@alias WebAssembly.Decoder fun( values: any[] ): any

--- [SHARED AND MENU]
---
--- A WebAssembly module hosted by the native WAMR module or by a Chromium WebClient.
---
--- Both backends dispatch calls asynchronously. Methods marked `@async` must run inside
--- a coroutine (`futures.run`), the `invoke` / `*Future` style methods return a `Future` for plain callbacks.
---
--- Values: `i32` / `f32` / `f64` are Lua numbers, `i64` is a `BigInteger` (integers and
--- decimal strings are accepted as arguments). Multi-value results come back as an array.
---
--- Imported functions can return a fixed numeric value or notify Lua asynchronously.
--- JavaScript import expressions and Emscripten glue require a WebClient.
---
--- Emscripten builds that need their JS glue (Embind, `-sMODULARIZE`, classic or `-sEXPORT_ES6`) load by
--- passing the glue source instead of `imports`; `exports` then also lists the `Module` functions
--- (Embind functions, `_name` wrappers), and `evaluate` reaches anything else, e.g. Embind classes.
---
--- Prefers gmsv_wasm on the server and gmcl_wasm on the client when installed.
--- Garry's Mod's browser provides the client fallback.
--- Its Chromium 86 has no SIMD128, Wasm exceptions or reference types: modules must be built
--- for the MVP feature set (+ sign-ext, non-trapping float-to-int, bulk memory, mutable globals),
--- a compile error names the missing feature.
---
---@class WebAssembly : Object
---@field __class WebAssemblyClass
---@field exports table<string, async fun( ...: any ): ...: any> Async callable proxy: `wasm.exports.add( 2, 3 )` behaves like `wasm:call( "add", 2, 3 )`.
---@field client ( WebClient | nil ) The hosting `WebClient`, or nil for native and closed instances.
local __WebAssembly = {}

---@param key string
---@return any
---@protected
function __WebAssembly:__index(key) end

---@return string
---@protected
function __WebAssembly:__represent() end

---@param binary string The raw `.wasm` module bytes, `""` for a `-sSINGLE_FILE` Emscripten glue.
---@param imports ( WebAssembly.Imports | string )? Import object, `{ env = { log = function( x ) end, now = "() => Date.now()" } }`, or the source of the Emscripten JS glue that builds them.
---@protected
function __WebAssembly:__init(binary, imports) end

---@return boolean is_valid
---@protected
function __WebAssembly.__gc(self) end

function __WebAssembly:__isvalid() end

--- [SHARED AND MENU]
---
--- Returns `true` once the module is compiled and instantiated.
---
---@return boolean is_ready
---@nodiscard
function __WebAssembly:isReady() end

--- [SHARED AND MENU]
---
--- Returns the `Future` resolved once the module is instantiated, failed with a `WebAssemblyError`
--- on compile / link errors.
---
---@return Future<boolean> future
---@nodiscard
function __WebAssembly:getLoadFuture() end

--- [SHARED AND MENU]
---
--- Waits until the module is instantiated; throws a `WebAssemblyError` if compiling or linking failed.
---
---@return WebAssembly self
---@async
function __WebAssembly:await() end

--- [SHARED AND MENU]
---
--- Returns the module exports, `nil` until ready. Do not modify the returned tables.
---
---@return WebAssembly.Export[] | nil exports
---@nodiscard
function __WebAssembly:getExports() end

--- [SHARED AND MENU]
---
--- Returns the description of the export `name`, `nil` if missing or not ready yet.
---
---@param name string
---@return WebAssembly.Export | nil export
---@nodiscard
function __WebAssembly:getExport(name) end

--- [SHARED AND MENU]
---
--- Calls the exported function `name`, returning a `Future` with its result
--- (`nil`, the single value, or an array for multi-value returns).
---
--- Calls made before the module is ready are queued in the page.
---
---@param name string The export name.
---@param ... any Arguments: numbers, `BigInteger`s (`i64`), strings or booleans.
---@return Future<any> future
function __WebAssembly:invoke(name, ...) end

--- [SHARED AND MENU]
---
--- Calls the exported function `name` and waits for its results.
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
function __WebAssembly:call(name, ...) end

--- [SHARED AND MENU]
---
--- Evaluates JavaScript in the page and returns a `Future` with its JSON-compatible result.
---
--- `code` is an expression or, if it is not one, a function body (`return` the result);
--- `Module` (Emscripten glue only) and `exports` (the raw instance exports) are in scope,
--- promises are awaited.
---
---@param code string The JavaScript code.
---@return Future<any> future
function __WebAssembly:evaluateFuture(code) end

--- [SHARED AND MENU]
---
--- Evaluates JavaScript in the page and waits for its JSON-compatible result.
---
--- ```lua
--- futures.run( function()
---     wasm:evaluate( "globalThis.world = new Module.SteamAudioWorld( Module.defaultWorldConfig() ), 0" )
---     print( wasm:evaluate( "world.addSource( 1, 2, 3 )" ) )
--- end )
--- ```
---
---@param code string The JavaScript code: an expression, or a function body that `return`s; `Module` and `exports` are in scope.
---@return any result
---@async
function __WebAssembly:evaluate(code) end

--- [SHARED AND MENU]
---
--- Reads `length` bytes of linear memory starting at `offset`.
---
---@param offset integer The byte offset.
---@param length integer The number of bytes.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return Future<string> future
---@nodiscard
function __WebAssembly:readFuture(offset, length, memory) end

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
function __WebAssembly:read(offset, length, memory) end

--- [SHARED AND MENU]
---
--- Writes `data` into linear memory at `offset`.
---
---@param offset integer The byte offset.
---@param data string The bytes to write.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return Future<nil> future
function __WebAssembly:writeFuture(offset, data, memory) end

--- [SHARED AND MENU]
---
--- Writes `data` into linear memory at `offset` and waits until it is written.
---
---@param offset integer The byte offset.
---@param data string The bytes to write.
---@param memory string? The memory export name, defaults to the first exported memory.
---@async
function __WebAssembly:write(offset, data, memory) end

--- [SHARED AND MENU]
---
--- Returns the linear memory size in bytes.
---
---@param memory string? The memory export name, defaults to the first exported memory.
---@return integer size
---@nodiscard
---@async
function __WebAssembly:getMemorySize(memory) end

--- [SHARED AND MENU]
---
--- Grows linear memory by `pages` 64 KiB pages, returns the previous size in pages.
---
---@param pages integer The number of pages to add.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return integer previous_pages
---@async
function __WebAssembly:growMemory(pages, memory) end

--- [SHARED AND MENU]
---
--- Returns the value of the exported global `name`.
---
---@param name string The global export name.
---@return number | BigInteger value
---@nodiscard
---@async
function __WebAssembly:getGlobal(name) end

--- [SHARED AND MENU]
---
--- Sets the value of the exported mutable global `name`.
---
---@param name string The global export name.
---@param value number | string | BigInteger The new value, strings are decimal `i64` values.
---@async
function __WebAssembly:setGlobal(name, value) end

--- [SHARED AND MENU]
---
--- Destroys the hosting client, pending requests fail with a `WebAssemblyError`.
---
function __WebAssembly:close() end

--- [SHARED AND MENU]
---
--- The class used to create new `WebAssembly` instances.
---
--- ```lua
--- local wasm = WebAssembly( file.read( "add.wasm" ), {
---     env = {
---         log = function( value ) print( "wasm says", value ) end, -- Lua, fire-and-forget
---         now = "() => Date.now()" -- JavaScript expression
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
---@class WebAssemblyClass : WebAssembly, Class
---@field __base WebAssembly
---@overload fun( binary: string, imports: ( WebAssembly.Imports | string )? ): WebAssembly
WebAssembly = {}
