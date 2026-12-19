---@meta gm_wasm


--- [SHARED]
---
--- A value passed to WebAssembly.
---
--- Numbers are converted to the parameter's type (i32 truncates and wraps like JavaScript `ToInt32`,
--- i64 truncates and saturates), decimal strings are i64
--- (unsigned values above `INT64_MAX` wrap like `BigInt.asIntN(64)`), booleans are `1` / `0` and `nil` is `0`.
---
---@alias gm_wasm.Value number | string | boolean | nil

--- [SHARED]
---
--- A value returned from WebAssembly: i64 is a decimal string, every other type is a number.
---
---@alias gm_wasm.Result number | string

--- [SHARED]
---
--- An operation for `wasm.run` and `wasm.submit`, followed by its arguments:
---
--- * `"call", export_index, deadline_ms, ...args` -> `...results`
--- * `"read", memory?, offset, length` -> `data`
--- * `"write", memory?, offset, data` -> nothing
--- * `"size", memory?` -> size in bytes
--- * `"grow", memory?, pages` -> previous size in bytes
--- * `"get", global` -> `value`
--- * `"set", global, value` -> nothing
---
--- `memory` is an exported memory name, `nil` selects the default memory.
---
---@alias gm_wasm.Operation
---| "call" # Calls an exported function.
---| "read" # Reads bytes from a memory.
---| "write" # Writes bytes to a memory.
---| "size" # Returns the size of a memory in bytes.
---| "grow" # Grows a memory by a number of 64 KiB pages.
---| "get" # Reads an exported global.
---| "set" # Writes an exported global.

--- [SHARED]
---
--- The kind of a message returned by `wasm.poll`.
---
---@alias gm_wasm.MessageKind
---| "load" # `"load", id, ok, info_json | error`: a `wasm.load` completed.
---| "reply" # `"reply", id, request, ok, ...values | data | error`: a `wasm.submit` completed.
---| "import" # `"import", id, token, import_index, ...args`: a worker thread called a Lua import, answer it with `wasm.resolve( token, ... )` unless the token is `0`.
---| "output" # `"output", id, fd, text`: WASI stdout (`1`) or stderr (`2`) output.

--- [SHARED]
---
--- Features of the gm_wasm build, returned by `wasm.features`.
---
---@class gm_wasm.Features
---@field mode string The WAMR running mode, `"fast-interp"`.
---@field aot boolean `true` if precompiled `.aot` modules are accepted (`GM_WASM_AOT` builds only).
---@field simd boolean Fixed-width SIMD128 (not on Windows).
---@field wasi boolean WASI preview 1 (sandboxed shim).
---@field tail_calls boolean Tail calls (`return_call`).
---@field exceptions boolean Exception handling.
---@field sync boolean Synchronous calls on the calling thread, always `true`.

--- [SHARED]
---
--- Options of `wasm.load`, passed as JSON.
---
---@class gm_wasm.LoadOptions
---@field allow_aot boolean | nil Accept precompiled `.aot` modules, `false` by default. Only meaningful in a `GM_WASM_AOT` build.
---@field wasi boolean | nil Link the WASI preview 1 shim, `true` by default.
---@field stack_size integer | nil The guest stack size in bytes, 256 KiB by default.

--- [SHARED]
---
--- An export described by the `info_json` of a `"load"` message.
---
---@class gm_wasm.ExportInfo
---@field name string The export name.
---@field kind "function" | "table" | "memory" | "global" The export kind.
---@field params string[] | nil The parameter types of a function, e.g. `"i32"`.
---@field results string[] | nil The result types of a function.

--- [SHARED]
---
--- An import described by the `info_json` of a `"load"` message.
---
---@class gm_wasm.ImportInfo
---@field module string The import module name.
---@field name string The import name.
---@field params string[] The parameter types.
---@field results string[] The result types.

--- [SHARED]
---
--- The `info_json` of a successful `"load"` message.
---
--- Export and import indices are positions in these arrays, starting at `0`.
---
---@class gm_wasm.ModuleInfo
---@field exports gm_wasm.ExportInfo[] The module exports.
---@field imports gm_wasm.ImportInfo[] The module imports.

--- [SHARED]
---
--- Native WebAssembly runtime from the [gm_wasm](https://github.com/unknown-gd/gm_wasm) binary module,
--- based on the [WAMR](https://github.com/bytecodealliance/wasm-micro-runtime) fast interpreter, used by `std.web.Assembly`.
---
--- Available after `require( "wasm" )` (`gmsv_wasm` / `gmcl_wasm`). Instances are integer ids,
--- i64 values travel as decimal strings in both directions, other numbers are Lua numbers.
---
--- Synchronous calls (`wasm.call`, `wasm.run`) run on the calling thread under a deadline,
--- `wasm.submit` queues operations on the instance's own worker thread, and results arrive through `wasm.poll`.
---
--- ```lua
--- local id = wasm.load( bytes, '{"env":{"log":"lua"}}', '{"wasi":false}' )
---
--- hook.Add( "Think", "example", function()
---     local kind, instance_id, ok, info = wasm.poll()
---     if kind == "load" and instance_id == id and ok then
---         print( wasm.call( id, 0, 1000, 2, 3 ) ) -- true, 5
---     end
--- end )
--- ```
---
---@class gm_wasm
---@field version 2 The protocol version.
wasm = {}

--- [SHARED]
---
--- Returns the features of this build.
---
---@return gm_wasm.Features features The build features.
function wasm.features() end

--- [SHARED]
---
--- Starts loading a module on a new worker thread, completes through `wasm.poll` with a `"load"` message.
---
--- `imports_json` has the shape `{ "module": { "name": "lua" | <number> } }`: `"lua"` marks a Lua import,
--- served by `wasm.dispatcher` during synchronous calls and by `"import"` messages on the worker thread,
--- a number is a constant result. Imports called while the start function runs can't reach Lua.
---
---@param bytes string The `.wasm` binary.
---@param imports_json string? The import bindings as JSON.
---@param options_json string? The `gm_wasm.LoadOptions` as JSON.
---@return integer id The instance id.
function wasm.load( bytes, imports_json, options_json ) end

--- [SHARED]
---
--- Calls an exported function on the calling thread.
---
--- Returns nothing while the instance is loading or busy with worker operations (see `wasm.busy`),
--- use `wasm.submit` then to keep the order. Calls from a Lua import of the same instance fail as re-entrant.
---
---@param id integer The instance id.
---@param export_index integer The export position in `gm_wasm.ModuleInfo.exports`, starting at `0`.
---@param deadline_ms integer The time limit, the guest is terminated when it runs out.
---@param ... gm_wasm.Value The arguments.
---@return boolean? ok `true` on success, `false` on error, `nil` when busy.
---@return gm_wasm.Result | string ... The results on success, the error message on failure.
function wasm.call( id, export_index, deadline_ms, ... ) end

--- [SHARED]
---
--- Runs an operation on the calling thread, same as `wasm.call` for memory and global operations.
---
--- Memory and global operations are also allowed from a Lua import of the same instance.
---
---@param id integer The instance id.
---@param op gm_wasm.Operation The operation.
---@param ... gm_wasm.Value The operation arguments.
---@return boolean? ok `true` on success, `false` on error, `nil` when busy.
---@return gm_wasm.Result | string ... The results or read data on success, the error message on failure.
function wasm.run( id, op, ... ) end

--- [SHARED]
---
--- Returns `true` while the instance is loading or has queued worker operations,
--- `wasm.call` and `wasm.run` return nothing then.
---
---@param id integer The instance id.
---@return boolean busy `true` if busy.
function wasm.busy( id ) end

--- [SHARED]
---
--- Queues an operation on the instance's worker thread, completes through `wasm.poll` with a `"reply"` message.
---
---@param id integer The instance id.
---@param request integer The caller's request id, returned in the reply.
---@param op gm_wasm.Operation The operation.
---@param ... gm_wasm.Value The operation arguments.
function wasm.submit( id, request, op, ... ) end

--- [SHARED]
---
--- Returns the next message, or nothing when the queue is empty.
---
--- * `"load", id, ok, info_json | error`
--- * `"reply", id, request, ok, ...values | data | error`
--- * `"import", id, token, import_index, ...args`
--- * `"output", id, fd, text`
---
---@return gm_wasm.MessageKind? kind The message kind, `nil` when there are no messages.
---@return any ... The message fields.
function wasm.poll() end

--- [SHARED]
---
--- Answers a blocking `"import"` message, unblocking the worker thread. Unknown tokens are ignored.
---
---@param token integer The token from the `"import"` message.
---@param ok boolean `true` to return `value`, `false` to trap with `value` as the error message.
---@param value gm_wasm.Value | string The result, or the error message.
function wasm.resolve( token, ok, value ) end

--- [SHARED]
---
--- Sets the function serving Lua imports during synchronous calls, replacing the previous one.
---
--- Its first result is the import result, errors trap the guest with the error message.
---
---@param fn fun( id: integer, import_index: integer, ...: gm_wasm.Result ): gm_wasm.Value The dispatcher.
function wasm.dispatcher( fn ) end

--- [SHARED]
---
--- Terminates running guest code and frees the instance. Unknown ids are ignored.
---
---@param id integer The instance id.
function wasm.close( id ) end
