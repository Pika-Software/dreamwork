---@meta gm_mcp

--- [SERVER AND MENU]
---
--- Queued command dequeued by `mcp.pollCommand`.
---
--- Produced by the native bridge after an MCP tool request arrives on the realm
--- listen port (`127.0.0.1:17905` server / `:17906` menu / `:17907` client;
--- override with `GM_MCP_HOST` / `GM_MCP_PORT` / `GM_MCP_MENU_PORT` /
--- `GM_MCP_CLIENT_PORT`). When `GM_MCP_TOKEN` is set, every TCP JSON request must
--- include a matching `"token"` field.
---
---@class gm_mcp.Command
---@field tool "exec_lua_code" | "gmod_players" | "gmod_entities" | "screenshot" | "gmod_status" | string The MCP tool / bridge action that produced the command. The MCP tool is `gmod_screenshot`; the queued `tool` value is `"screenshot"`.
---@field state "server" | "client" | "menu" | string Execution side. Screenshots are always `"client"`; listing tools are `"server"`. `"menu"` execs run only on a menu-realm bridge.
---@field code string Lua source for `exec_lua_code`, or a placeholder token for other tools (`"players"`, `"entities"`, `"screenshot"`).
---@field target string | nil Client nick, SteamID or SteamID64. Required for client `exec_lua_code` and `screenshot`.
---@field classFilter string | nil Optional case-insensitive substring for `gmod_entities`.
---@field customCheck string | nil Optional Lua body for `gmod_entities`; the entity is available as `entity`, return `true` to include it.
---@field limit number | nil Max entities for `gmod_entities` (`1`–`200`, default `100`).
---@field requestId string | nil Correlation id for `respondLua` / `respondScreenshot` when the MCP client waits for a result.
---@field returnResult boolean `true` when the MCP client waits for a Lua / JSON result.

--- [SERVER AND MENU]
---
--- Connection status snapshot from `mcp.getStatus`.
---
---@class gm_mcp.Status
---@field connected boolean `true` when Garry's Mod is advertised as ready.
---@field message string Human-readable status shown to the MCP client.
---@field realm "server" | "menu" | "client" Lua realm detected for this bridge binary.

--- [SERVER AND MENU]
---
--- Native MCP bridge from [unknown-gd/gm_mcp](https://github.com/unknown-gd/gm_mcp).
---
--- Available after `require( "mcp" )` (`gmsv_mcp_*` / `gmcl_mcp_*`). Registers the
--- library only — listening starts when the host calls `mcp.start()`, which binds
--- the realm port so menu and server can stay active together on a listen server.
--- Queues tool commands for Lua and blocks TCP handlers until `respondLua` /
--- `respondScreenshot` complete (or time out).
---
--- ```lua
--- require( "mcp" )
---
--- if not mcp.start() then return end -- optional host, port overrides
---
--- mcp.setStatus( true, "Garry's Mod is connected." )
---
--- timer.Create( "mcp_poll", 0.1, 0, function()
---     local command = mcp.pollCommand()
---     if command == nil then return end
---     -- run the tool, then:
---     -- mcp.respondLua( command.requestId, true, json )
---     -- mcp.respondScreenshot( command.requestId, true, jpeg_bytes )
--- end )
--- ```
---
--- Limits enforced by the bridge: Lua code / `customCheck` ≤ `60 KiB`, screenshot ≤ `1 MiB`, entity `limit` ≤ `200`, target / `classFilter` ≤ `256` bytes. Screenshot and Lua-result waits time out after `10` seconds.
---
--- [View documents](https://github.com/unknown-gd/gm_mcp)
---
---@class gm_mcp
mcp = {}

--- [SERVER AND MENU]
---
--- Publishes the connection status answered by the MCP `gmod_status` tool / `{"action":"status"}` probe.
---
---@param connected boolean `true` when Garry's Mod is ready to handle tool commands.
---@param message string Human-readable status shown to the MCP client.
function mcp.setStatus( connected, message ) end

--- [SERVER AND MENU]
---
--- Returns the last status published with `mcp.setStatus`, plus the detected realm.
---
---@return gm_mcp.Status status
---@nodiscard
function mcp.getStatus() end

--- [SERVER AND MENU]
---
--- Binds the localhost TCP listener for this binary's realm.
---
--- Defaults: host from `GM_MCP_HOST` (`127.0.0.1`), port from the realm env
--- (`GM_MCP_PORT` / `GM_MCP_MENU_PORT` / `GM_MCP_CLIENT_PORT`, else `17905` /
--- `17906` / `17907`). Idempotent when already listening. Does not run from
--- `require( "mcp" )` — the host must call this.
---
---@param host string | nil Bind host override.
---@param port integer | nil Bind port override (`1`–`65535`).
---@return boolean ok `true` if listening (or already was).
function mcp.start( host, port ) end

--- [SERVER AND MENU]
---
--- Stops the localhost listener, clears the command queue and fails any pending screenshot / Lua-result waiters.
---
--- Also runs automatically from the module's `gmod13_close` destructor.
---
function mcp.stop() end

--- [SERVER AND MENU]
---
--- Returns whether the localhost TCP bridge listener is running.
---
---@return boolean running
---@nodiscard
function mcp.isRunning() end

--- [SERVER AND MENU]
---
--- Returns the bind endpoint from the last successful `mcp.start`, or the realm / env defaults when not listening.
---
---@return string host
---@return integer port
---@nodiscard
function mcp.getEndpoint() end

--- [SERVER AND MENU]
---
--- Pops the next queued tool command, or returns `nil` when the queue is empty.
---
--- Poll regularly (e.g. every `0.1` s). `requestId` is set when the bridge is waiting for `respondLua` or `respondScreenshot`.
---
---@return gm_mcp.Command | nil command The next command, or `nil`.
---@nodiscard
function mcp.pollCommand() end

--- [SERVER AND MENU]
---
--- Completes a pending Lua / JSON tool result waited on by the bridge.
---
--- When `ok` is `true`, `payload` must be the JSON string produced by the addon (typically `{"value":...}`). When `ok` is `false`, `payload` is the error message string.
---
---@param requestId string The `requestId` from `pollCommand`.
---@param ok boolean `true` if the tool succeeded.
---@param payload string Encoded success JSON, or an error message when `ok` is `false`.
function mcp.respondLua( requestId, ok, payload ) end

--- [SERVER AND MENU]
---
--- Fails a waiting Lua exec with a console / runtime error (not a normal `respondLua` path).
---
--- - `mcp.respondError( message )` — fail the active polled exec, if any.
--- - `mcp.respondError( requestId, message )` — fail that specific pending exec.
---
--- Returns `true` if a waiting MCP request was notified. Prefer this from `OnLuaError` /
--- `OnClientLuaError` hooks instead of `respondLua( id, false, ... )`.
---
---@param requestIdOrMessage string Request id when failing a specific wait, or the error message when failing the active wait.
---@param message string | nil Error message when the first argument is a request id.
---@return boolean delivered
function mcp.respondError( requestIdOrMessage, message ) end

--- [SERVER AND MENU]
---
--- Completes a pending screenshot waited on by the bridge.
---
--- When `ok` is `true`, `payload` must be the raw JPEG bytes (empty or over `1 MiB` is rejected by the bridge). When `ok` is `false`, `payload` is the error message string.
---
---@param requestId string The `requestId` from `pollCommand`.
---@param ok boolean `true` if the capture succeeded.
---@param payload string JPEG binary string, or an error message when `ok` is `false`.
function mcp.respondScreenshot( requestId, ok, payload ) end
