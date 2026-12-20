---@meta _

---@class garrysmod.HTML
local engine_Panel = {}

---@alias web.Client.Status
---| "closed" # Panel destroyed or never created.
---| "loading" # Document is loading / not ready for JS yet.
---| "ready" # Document ready; `:run` executes immediately.

---@alias web.Client.JSCallback fun( ...: any ): any

--- Per-object JS bridge map for one panel.
--- Sentinel: `bridges[ object ] = true`. Callback: `bridges[ object .. "." .. method ] = fn`.
---
---@class web.Client.JSBridges
---@field [string] web.Client.JSCallback | true

--- [CLIENT AND MENU]
---
--- A headless `HTML` panel for running browser JavaScript, WebSockets and other web
--- APIs from Lua without painting a visible UI.
---
--- JS↔Lua uses the engine `HTML` bridge (`NewObject` / `NewObjectCallback` / `OnCallback`) via `:bind`.
--- Page-driven Lua (`SetAllowLua` / `RUNLUA:`) stays off; use `:bind` instead.
---
--- Create with `web.Client()`, attach handlers, assign `url` or `html` (a new client has no
--- document and stays `"loading"` until then, or until the first `:run`), then `:run` JS /
--- `:bind` Lua bridges. Prefer waiting for `"ready"` (or using the built-in JS queue)
--- before touching the document on Chromium.
---
---@class web.Client : Object
---@field __class web.ClientClass
---@field url ( string | nil ) The current document URL; assigning opens it (`http(s)://`, `asset://`, `about:blank`, ...), resets readiness and drops queued JS.
---@field html ( string | nil ) The current document HTML; assigning replaces the document, resets readiness and drops queued JS. Reads return the assigned source until the next `"load"`, then a snapshot of the parsed DOM (normalized markup) taken right after every `"load"` fires; `nil` after a `url` assignment until that snapshot arrives.
local WebClient = {}

---@param key string
---@return any
---@protected
function WebClient:__index(key) end

---@param key string
---@param value any
---@protected
function WebClient:__newindex(key, value) end

---@return string
---@protected
function WebClient:__represent() end

---@param width integer? Panel width in pixels. Defaults to `0`.
---@param height integer? Panel height in pixels. Defaults to `0`.
---@protected
function WebClient:__init(width, height) end

--- Destroys the panel when the object is collected.
---
---@protected
function WebClient:__gc() end

--- [CLIENT AND MENU]
---
--- Returns the current lifecycle status as a string.
---
---@return web.Client.Status status `"closed"`, `"loading"` or `"ready"`.
---@nodiscard
function WebClient:getStatus() end

--- [CLIENT AND MENU]
---
--- Returns `true` while the underlying HTML panel still exists.
---
---@return boolean is_valid
---@nodiscard
function WebClient:__isvalid() end

--- [CLIENT AND MENU]
---
--- Returns `true` when the document is ready for immediate `:run` calls.
---
---@return boolean is_ready
---@nodiscard
function WebClient:isReady() end

--- [CLIENT AND MENU]
---
--- Returns `true` while a document is loading.
---
---@return boolean is_loading
---@nodiscard
function WebClient:isLoading() end

--- [CLIENT AND MENU]
---
--- Returns `true` after `:close` / panel removal.
---
---@return boolean is_closed
---@nodiscard
function WebClient:isClosed() end

--- [CLIENT AND MENU]
---
--- Executes JavaScript in the panel.
---
--- If the document is not ready yet, the snippet is queued and flushed on the next
--- `"ready"` event (required on Chromium, which does not delay `RunJavascript`).
--- On a client that has no document yet (no `url` / `html` assigned), a blank one is started.
---
---@param js string JavaScript source to run.
function WebClient:run(js) end

--- [CLIENT AND MENU]
---
--- Reloads the current document.
---
---@param ignore_cache boolean? When `true`, bypasses the HTTP cache. Defaults to `false`.
function WebClient:refresh(ignore_cache) end

--- [CLIENT AND MENU]
---
--- Stops the current navigation / load, if any.
---
function WebClient:stop() end

--- [CLIENT AND MENU]
---
--- Exposes a Lua function to JavaScript as `object.method( ... )`.
---
--- `path` is exactly one `object.method` pair of JS identifiers ( `[A-Za-z_$][A-Za-z0-9_$]*` ),
--- the engine has no nested objects: `"a.b.c"` would become a global literally named `"a.b"`.
--- The object is a global created on first use and survives navigation.
---
--- Arguments arriving from JS are strings / numbers / booleans only; serialize
--- structured data on the JS side (e.g. `JSON.stringify`) and parse in Lua.
---
--- Values returned by `callback` are forwarded back to JS asynchronously: pass a trailing JS
--- function, e.g. `lua.add( 2, 3, function( result ) { ... } )`; the direct JS return is `undefined`.
--- Errors are reported and yield nothing.
---
--- ```lua
--- web:bind( "lua.add", function( a, b ) return a + b end )
--- ```
---
---@param path string The JavaScript `"object.method"` path, e.g. `"lua.add"`.
---@param callback fun( ...: any ): any Lua function invoked from JS.
function WebClient:bind(path, callback) end

--- [CLIENT AND MENU]
---
--- Removes a function exposed with `:bind`.
---
--- The engine cannot unregister `NewObjectCallback` functions, so the Lua callback is dropped
--- and the JS function is deleted from `window` now and again on every `"ready"` (the engine
--- re-injects it into each new document). The object is deleted too once it has no bound methods.
---
---@param path string The JavaScript `"object.method"` path given to `:bind`.
---@return boolean removed `true` if `path` was bound.
function WebClient:unbind(path) end

--- [CLIENT AND MENU]
---
--- Destroys the panel and fires `"destroy"`. Further methods throw.
---
function WebClient:close() end

--- [CLIENT AND MENU]
---
--- Alias of `web.Client:close`.
---
function WebClient:destroy() end

---@alias web.Client.Event
---| "ready" # DOM is ready; safe to run JS immediately.
---| "load" # Document finished loading (resources may still settle).
---| "begin" # Navigation / load started.
---| "console" # `console.*` from the page.
---| "title" # Document title changed.
---| "url" # Address bar / location changed.
---| "message" # Default bridge: `dreamwork.message( channel, payload )` from JS.
---| "destroy" # Panel was closed or removed.

---@alias web.Client.ReadyHandler fun( client: web.Client, url: string )
---@alias web.Client.LoadHandler fun( client: web.Client, url: string )
---@alias web.Client.BeginHandler fun( client: web.Client, url: string )
---@alias web.Client.ConsoleHandler fun( client: web.Client, msg: ( string | nil ), file_name: ( string | nil ), line_nr: ( number | nil ), severity: ( string | nil ) )
---@alias web.Client.TitleHandler fun( client: web.Client, title: ( string | nil ) )
---@alias web.Client.UrlHandler fun( client: web.Client, url: string )
---@alias web.Client.MessageHandler fun( client: web.Client, channel: ( string | nil ), payload: ( string | nil ) )
---@alias web.Client.DestroyHandler fun( client: web.Client )

--- [CLIENT AND MENU]
---
--- Attaches a handler for the given event.
---
---@param event web.Client.Event
---@param handler function
---
---@overload fun( self: web.Client, event: "ready", handler: web.Client.ReadyHandler )
---@overload fun( self: web.Client, event: "load", handler: web.Client.LoadHandler )
---@overload fun( self: web.Client, event: "begin", handler: web.Client.BeginHandler )
---@overload fun( self: web.Client, event: "console", handler: web.Client.ConsoleHandler )
---@overload fun( self: web.Client, event: "title", handler: web.Client.TitleHandler )
---@overload fun( self: web.Client, event: "url", handler: web.Client.UrlHandler )
---@overload fun( self: web.Client, event: "message", handler: web.Client.MessageHandler )
---@overload fun( self: web.Client, event: "destroy", handler: web.Client.DestroyHandler )
function WebClient:attach(event, handler) end

--- [CLIENT AND MENU]
---
--- Attaches a one-shot handler for the given event.
---
---@param event web.Client.Event
---@param handler function
---
---@overload fun( self: web.Client, event: "ready", handler: web.Client.ReadyHandler )
---@overload fun( self: web.Client, event: "load", handler: web.Client.LoadHandler )
---@overload fun( self: web.Client, event: "begin", handler: web.Client.BeginHandler )
---@overload fun( self: web.Client, event: "console", handler: web.Client.ConsoleHandler )
---@overload fun( self: web.Client, event: "title", handler: web.Client.TitleHandler )
---@overload fun( self: web.Client, event: "url", handler: web.Client.UrlHandler )
---@overload fun( self: web.Client, event: "message", handler: web.Client.MessageHandler )
---@overload fun( self: web.Client, event: "destroy", handler: web.Client.DestroyHandler )
function WebClient:once(event, handler) end

--- [CLIENT AND MENU]
---
--- Detaches a previously attached handler from the given event.
---
---@param event web.Client.Event
---@param handler function
---
---@overload fun( self: web.Client, event: "ready", handler: web.Client.ReadyHandler )
---@overload fun( self: web.Client, event: "load", handler: web.Client.LoadHandler )
---@overload fun( self: web.Client, event: "begin", handler: web.Client.BeginHandler )
---@overload fun( self: web.Client, event: "console", handler: web.Client.ConsoleHandler )
---@overload fun( self: web.Client, event: "title", handler: web.Client.TitleHandler )
---@overload fun( self: web.Client, event: "url", handler: web.Client.UrlHandler )
---@overload fun( self: web.Client, event: "message", handler: web.Client.MessageHandler )
---@overload fun( self: web.Client, event: "destroy", handler: web.Client.DestroyHandler )
function WebClient:detach(event, handler) end

--- [CLIENT AND MENU]
---
--- Removes every handler for `event`, or every handler of every event when omitted.
---
---@param event web.Client.Event?
function WebClient:clear(event) end

--- [CLIENT AND MENU]
---
--- Waits until the given event fires, then resumes with that event's arguments.
---
--- `"ready"` returns immediately on a ready client and `"destroy"` on a closed one.
--- Awaiting any other event throws if the client is closed, or gets closed while waiting.
---
---@param event web.Client.Event
---@return any ...
---@async
---
---@overload fun( self: web.Client, event: "ready" ): web.Client, string
---@overload fun( self: web.Client, event: "load" ): web.Client, string
---@overload fun( self: web.Client, event: "begin" ): web.Client, string
---@overload fun( self: web.Client, event: "console" ): web.Client, ( string | nil ), ( string | nil ), ( number | nil ), ( string | nil )
---@overload fun( self: web.Client, event: "title" ): web.Client, ( string | nil )
---@overload fun( self: web.Client, event: "url" ): web.Client, string
---@overload fun( self: web.Client, event: "message" ): web.Client, ( string | nil ), ( string | nil )
---@overload fun( self: web.Client, event: "destroy" ): web.Client
function WebClient:await(event) end

--- [CLIENT AND MENU]
---
--- The class used to create new `web.Client` instances.
---
--- Client / menu only. Prefer attaching handlers before navigation settles, or rely on
--- the JS queue inside `:run`.
---
--- ```lua
--- local web = web.Client()
---
--- web:attach( "ready", function( client )
---     client:run( "dreamwork.message('ping', 'hello')" )
--- end )
---
--- web:attach( "message", function( client, channel, payload )
---     print( channel, payload )
--- end )
---
--- web.html = "<html><body>hello</body></html>" -- or `web.url = "https://example.com"`
--- web:run( "console.log('queued until ready')" )
---
--- web:attach( "load", function( client )
---     print( client.url ) -- `client.html` gets the parsed DOM snapshot shortly after this
--- end )
--- ```
---
---@class web.ClientClass : web.Client, Class
---@field __base web.Client
---@field features web.Client.Features | nil The browser engine and its WebAssembly features (Awesomium, stock CEF or GModPatchTool CEF), probed in a hidden client on the first rendered frame; `nil` until then, or if the probe failed.
---@overload fun( width: integer?, height: integer? ): web.Client
web.Client = {}

---@alias web.Client.Engine
---| "chromium" # CEF: the stock Chromium 86 build (2020) or a newer GModPatchTool build (`patched`).
---| "awesomium" # Awesomium (WebKit, 2013): deprecated, no WebAssembly.

--- WebAssembly features of a browser engine, `true` if the engine validates (or supports) them.
---
--- The names match `web.Assembly.features.native` where both backends have the feature.
---
---@class web.Client.WebAssemblyFeatures
---@field sign_ext boolean Sign-extension operators.
---@field saturating_float_to_int boolean Non-trapping float-to-int conversions.
---@field mutable_globals boolean Import / export of mutable globals.
---@field multi_value boolean Multiple results and block parameters.
---@field bulk_memory boolean Bulk memory operations (`memory.copy`, `memory.fill`, ...).
---@field reference_types boolean `externref`, `funcref` values and multiple tables.
---@field simd boolean Fixed-width SIMD128.
---@field relaxed_simd boolean Relaxed SIMD.
---@field exceptions boolean Legacy exception handling (`try` / `catch`, what `-fwasm-exceptions` emits).
---@field exnref boolean Exception handling with `exnref` (`try_table`).
---@field tail_calls boolean Tail calls (`return_call`).
---@field threads boolean Shared memory and atomics, `SharedArrayBuffer` included.
---@field extended_const boolean Extended constant expressions.
---@field memory64 boolean 64-bit memory indexes.
---@field gc boolean Garbage collected structs and arrays.
---@field bigint boolean JavaScript `BigInt` ↔ `i64` integration.
---@field jspi boolean JavaScript Promise Integration (`WebAssembly.Suspending`).

--- The browser engine behind `web.Client` and what it supports.
---
---@class web.Client.Features
---@field engine web.Client.Engine The browser engine.
---@field version integer | nil The Chromium major version, `nil` on Awesomium.
---@field patched boolean `true` if the CEF build comes from GModPatchTool (solsticegamestudios), detected by its H.264 support.
---@field user_agent string The `navigator.userAgent` string.
---@field webassembly web.Client.WebAssemblyFeatures | nil The WebAssembly features, `nil` if the engine has no WebAssembly.
