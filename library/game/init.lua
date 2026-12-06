---@meta _

--- [SHARED AND MENU]
---
--- The game library.
---
--- ```lua
--- print( game.getTimeScale() ) -- 1
--- ```
---
---@class game
---@field frame_time number The time it takes to run one frame in seconds.
---@field frames_per_second number The number of frames per second.
---@field tick_time number The measured time between ticks in seconds, averaged over half a second, the menu imitates a tick every frame.
---@field ticks_per_second number The measured number of ticks per second, averaged over half a second, the menu imitates a tick every frame.
---@field tick_count integer The id of the last processed tick, the menu counts imitated ticks.
---@field frame_count integer The number of the current frame, updated every frame, matches `FrameNumber` where it exists.
---@field PixelShaders1 boolean `true` if the current settings and the system allow the usage of pixel shaders 1.4, `false` otherwise.
---@field PixelShaders2 boolean `true` if the current settings and the system allow the usage of pixel shaders 2.0, `false` otherwise.
---@field VertexShaders boolean `true` if the current settings and the system allow the usage of vertex shaders 1.1, `false` otherwise.
---@field DirectX number The supported DirectX level, 8 for DX8, 9 for DX9, 10 for DX10, 11 for DX11.
---@field HDR boolean `true` if the current settings and the system allow the usage of HDR, `false` otherwise.
---@field DGVoodoo boolean `true` if `dgVoodoo.conf` is present next to the game executable.
---@field DXVK boolean `true` if the loaded `d3d9.dll` is a DXVK wrapper.
---@field ReShade boolean `true` if the loaded `d3d9.dll` embeds ReShade.
---@field DXVKVersion string | nil The DXVK version string from `d3d9.dll` (e.g. `"3.2"` or `"2.7.1-509-g1676dcaf342a9b1"`), `nil` if DXVK is not present or the version marker is missing.
game = {}

--- [SHARED AND MENU]
---
--- Returns the time elapsed since the game was started, in seconds.
---
---@return number uptime The uptime of the game in seconds.
---@nodiscard
function game.getUpTime() end

--- [SHARED]
---
--- Gets the time scale of the game.
---
---@return number timescale The current time scale of the game.
---@nodiscard
function game.getTimeScale() end

--- [SHARED]
---
--- Called when the game is shutting down.
---
---@type Event
game.ShutDown = nil

--- [SERVER AND MENU]
---
--- Sets the game difficulty, also updates the `skill` convar and the engine skill level (`0` and `4` reach the engine as `1` and `3`).
---
--- ```lua
--- game.setDifficulty( 3 ) -- hard
--- ```
---
---@param level_value integer The difficulty level, `0` - none, `1` - easy, `2` - normal, `3` - hard, `4` - nightmare, clamped to this range.
function game.setDifficulty(level_value) end

--- [SHARED AND MENU]
---
--- Returns the game difficulty, replicated from the server to the clients.
---
---@return integer level_value The difficulty level, `0` - none, `1` - easy, `2` - normal, `3` - hard, `4` - nightmare.
---@nodiscard
function game.getDifficulty() end

--- [SHARED AND MENU]
---
--- Returns the name of the game difficulty.
---
---@return string name The difficulty name, `"none"`, `"easy"`, `"normal"`, `"hard"` or `"nightmare"`.
---@nodiscard
function game.getDifficultyName() end

--- [SHARED AND MENU]
---
--- Called every tick, after `game.tick_count` is updated, the menu imitates a tick every frame.
---
---@type Event
game.Tick = nil

game.frames_per_second = 60

--- [SHARED AND MENU]
---
--- Called when the content of a game is mounted or unmounted, after its `path` is updated in the virtual file system.
---
--- Arguments: `game: Game`, `is_mounted: boolean`.
---
---@type Event
game.Mount = nil

---@return boolean bool
---@nodiscard
function game.isConnecting() end

--- [CLIENT AND MENU]
---
--- Checks if the client is connected to the server.
---
--- > **NOTE**: It always returns `true` on the client.
---
---@return boolean bool The `true` if connected, `false` if not.
---@nodiscard
function game.isConnected() end

--- [CLIENT AND MENU]
---
--- Checks if the client has connected to the server (looks at the loading screen).
---
--- > **NOTE**: It always returns `false` on the client.
---
---@return boolean bool The `true` if connecting, `false` if not.
---@nodiscard
function game.isConnecting() end

--- [CLIENT AND MENU]
---
--- Connects to the specified server.
---
--- Calls the `dreamwork.game.connect` engine hook, a handler can refuse the request,
--- if nobody does, `modules/engine/events.lua` connects, on the client the player is asked to confirm it.
---
--- ```lua
--- game.connect( "127.0.0.1:27015" )
--- game.connect( "p2p:76561197960287930" )
--- game.connect( ipv4.parse( "127.0.0.1" ), 27015 )
--- ```
---
---@param address string | integer The address ( `ip:port`, `host:port`, `p2p:<steamid64>` ) or the IPv4 address as an unsigned 32-bit integer.
---@param port integer? The UDP port for an integer `address`, `27015` by default.
---@return boolean success `true` if the connection was started, `false` if a handler refused it.
function game.connect(address, port) end

--- [CLIENT AND MENU]
---
--- Disconnects the client from the server.
---
--- Calls the `dreamwork.game.disconnect` engine hook, a handler can refuse the request,
--- if nobody does, `modules/engine/events.lua` disconnects.
---
---@return boolean success `true` if the disconnect was started, `false` if a handler refused it.
function game.disconnect() end

--- [CLIENT AND MENU]
---
--- Joins the server the game is playing on again.
---
--- Calls the `dreamwork.game.reconnect` engine hook, a handler can refuse the request,
--- if nobody does, `modules/engine/events.lua` reconnects: in the menu it connects to the last known
--- server address ( `p2p:` ones included ), on the client it runs `retry`.
---
---@return boolean success `true` if the reconnect was started, `false` if a handler refused it or the menu does not know the server address.
function game.reconnect() end

--- [CLIENT AND MENU]
---
--- Takes a JPEG screenshot via the `jpeg` console command and saves it to `/garrysmod/screenshots/` under a unique UUID file name.
---
--- Waits until the engine writes the file, it takes a few frames after the command.
---
--- Screenshots are taken one by one, the engine keeps only the last `jpeg` command of a frame.
---
--- > **NOTE**: On the client it fails while the main menu is open, because the screenshot would capture the menu instead of the game.
---
---@param quality integer? The JPEG quality, from `1` to `100`. Defaults to `90`.
---@return boolean success `true` if the screenshot was taken, `false` if the main menu is open or the file did not appear in time.
---@return string path_or_error The path of the screenshot file on success, or the error message on failure.
---@async
function game.screenshot(quality) end
