local dreamwork_getUpTime = dreamwork.getUpTime

local dreamwork_engine = dreamwork.engine
local engine_hook = dreamwork_engine.hook
local hook_call = engine_hook.call

local vfs = dreamwork.vfs
local vfs_isFile = vfs.isFile
local vfs_readFile = vfs.readFile
local vfs_watch = vfs.watch
local vfs_unwatch = vfs.unwatch

---@type garrysmod.engine
local glua_engine = dreamwork_engine.requireLibrary( "engine" )

---@type garrysmod.game
local glua_game = dreamwork_engine.requireLibrary( "game" )

---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug
local debug_fempty = debug.fempty

local math = std.math
local math_clamp = math.clamp

local string = std.string
local string_sub = string.sub
local string_indexOf = string.indexOf
local string_contains = string.contains
local string_hasPrefix = string.hasPrefix
local string_trimSpaces = string.trimSpaces

local console = std.console
local console_Command = console.Command
local console_Variable = console.Variable

local uuid = std.uuid
local uuid_unique = uuid.unique

local coroutine_status = std.coroutine.status

local futures = std.futures
local futures_wakeup = futures.wakeup
local futures_running = futures.running
local futures_pending = futures.pending

local setTimeout = std.setTimeout
local clearTimeout = std.clearTimeout

local menu = std.menu
local loading = menu.loading

local Event = std.Event
local Game_get = std.Game.get

local LUA_CLIENT = std.LUA_CLIENT
local LUA_SERVER = std.LUA_SERVER
local LUA_MENU = std.LUA_MENU


--- [SHARED AND MENU]
---
--- The game library.
---
--- ```lua
--- print( game.getTimeScale() ) -- 1
--- ```
---
---@class dreamwork.std.game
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
local game = std.game or {
    DGVoodoo = false,
    DXVK = false,
    ReShade = false
}

std.game = game


--- [SHARED AND MENU]
---
--- Returns the time elapsed since the game was started, in seconds.
---
---@return number uptime The uptime of the game in seconds.
---@nodiscard
game.getUpTime = dreamwork.getUpTime

if LUA_CLIENT or LUA_MENU then

    ---@type garrysmod.render
    local glua_render = dreamwork_engine.requireLibrary( "render" )

    game.PixelShaders1 = (glua_render.SupportsPixelShaders_1_4 or debug_fempty)() == true
    game.PixelShaders2 = (glua_render.SupportsPixelShaders_2_0 or debug_fempty)() == true
    game.VertexShaders = (glua_render.SupportsVertexShaders_2_0 or debug_fempty)() == true

    do

        local directx_version = ((glua_render.GetDXLevel or debug_fempty)() or 80) * 0.1
        game.DirectX = directx_version
        game.HDR = directx_version >= 8

    end

    do

        local executable_prefixes = {
            "/bin/" .. std.SYSTEM_NAME .. "/",
            "/bin/"
        }

        ---@param name string
        ---@return string | nil
        local function find_executable_file( name )
            for i = 1, #executable_prefixes do
                local path = executable_prefixes[ i ] .. name
                if vfs_isFile( path ) then
                    return path
                end
            end
        end

        ---@async
        futures.run( function()
            game.DGVoodoo = find_executable_file( "dgVoodoo.conf" ) ~= nil

            ---@type string
            local d3d9 = ""

            local d3d9_path = find_executable_file( "d3d9.dll" )
            if d3d9_path ~= nil then
                d3d9 = vfs_readFile( d3d9_path )
            end

            game.ReShade = string_contains( d3d9, "reshade" )

            ---@type string | nil
            local dxvk_version

            local is_dxvk = string_contains( d3d9, "10DxvkDeviceEEEEUlPNS" )
            game.DXVK = is_dxvk

            if is_dxvk then
                local marker = "\0DXVK: \0"

                local marker_pos = string_indexOf( d3d9, marker )
                if marker_pos > 0 then
                    local start_pos = marker_pos + #marker
                    local end_pos = string_indexOf( d3d9, "\0", start_pos )
                    if end_pos > 0 then
                        local raw = string_trimSpaces( string_sub( d3d9, start_pos, end_pos - 1 ) )
                        if string_hasPrefix( raw, "v" ) then
                            raw = string_sub( raw, 2 )
                        end

                        -- keep git-describe suffixes from Proton builds (e.g. `2.7.1-509-g…`)
                        dxvk_version = raw
                    end
                end
            end

            game.DXVKVersion = dxvk_version
        end )

    end

end

if LUA_CLIENT or LUA_SERVER then

    local game_GetTimeScale = glua_game.GetTimeScale or function() return 1 end
    local host_timescale = console_Variable.get( "host_timescale", "number" )

    --- [SHARED]
    ---
    --- Gets the time scale of the game.
    ---
    ---@return number timescale The current time scale of the game.
    ---@nodiscard
    function game.getTimeScale()
        return host_timescale.value * game_GetTimeScale()
    end

    if LUA_SERVER then
        game.setTimeScale = glua_game.SetTimeScale or debug_fempty
    end

    -- TODO: review this one
    -- game.getAbsoluteFrameTime = glua_engine.AbsoluteFrameTime

    --- [SHARED]
    ---
    --- Called when the game is shutting down.
    ---
    local ShutDown = Event( "game.ShutDown" )
    engine_hook.catch( "ShutDown", "std.game.shutdown", ShutDown, 2 )
    game.ShutDown = ShutDown

end

do

    ---@type fun( level: integer )
    local game_SetSkillLevel = glua_game.SetSkillLevel or debug_fempty

    -- `skill` is a game dll convar, it may be missing outside of the server
    --
    ---@type dreamwork.std.console.Variable<integer> | nil
    local skill_variable

    if console_Variable.exists( "skill" ) then
        skill_variable = console_Variable.get( "skill", "integer" )
    end

    ---@type integer
    local default_difficulty

    if skill_variable ~= nil then
        default_difficulty = skill_variable.value
    elseif glua_game.GetSkillLevel ~= nil then
        default_difficulty = glua_game.GetSkillLevel()
    else
        default_difficulty = 2
    end

    ---@type dreamwork.std.console.Variable<integer>
    local difficulty_variable = console_Variable( {
        name = dreamwork.selectVariableName( "game_difficulty" ),
        description = "The game difficulty: 0 - none, 1 - easy, 2 - normal, 3 - hard, 4 - nightmare. The engine skill level only knows 1-3, so 0 and 4 reach it as 1 and 3.",
        type = "integer",
        default = math_clamp( default_difficulty, 0, 4 ),
        min = 0,
        max = 4,

        -- the engine refuses to change replicated variables without a server
        archive = LUA_MENU,
        replicated = not LUA_MENU,
        hidden = true,
        notify = not LUA_MENU
    } )

    local difficulty_names = {
        [ 0 ] = "none",
        [ 1 ] = "easy",
        [ 2 ] = "normal",
        [ 3 ] = "hard",
        [ 4 ] = "nightmare"
    }

    if LUA_SERVER or LUA_MENU then

        -- change handlers run synchronously and see the old `value`,
        -- so both sides are tracked here to stop the two handlers from bouncing
        local difficulty = difficulty_variable.value

        ---@type integer | nil
        local skill_level

        if skill_variable ~= nil then
            skill_level = skill_variable.value
        end

        ---@param value integer
        local function apply_difficulty( value )
            dreamwork.Logger:debug( "Game difficulty changed to '%s'", difficulty_names[ value ] or "unknown" )
            difficulty = value

            -- the engine pulls the skill level back to `skill` on think, so it never holds 0 or 4
            local level = math_clamp( value, 1, 3 )

            if skill_variable ~= nil and skill_level ~= level then
                skill_level = level
                skill_variable.value = level
            end

            game_SetSkillLevel( level )
        end

        difficulty_variable:attach( function( _, value )
            apply_difficulty( value )
        end )

        if skill_variable ~= nil then
            skill_variable:attach( function( _, value )
                skill_level = value

                -- keep "none" and "nightmare" while `skill` still matches them
                if math_clamp( difficulty, 1, 3 ) ~= value then
                    difficulty_variable.value = value
                end
            end )
        end

        apply_difficulty( difficulty )

        --- [SERVER AND MENU]
        ---
        --- Sets the game difficulty, also updates the `skill` convar and the engine skill level (`0` and `4` reach the engine as `1` and `3`).
        ---
        --- ```lua
        --- game.setDifficulty( 3 ) -- hard
        --- ```
        ---
        ---@param level_value integer The difficulty level, `0` - none, `1` - easy, `2` - normal, `3` - hard, `4` - nightmare, clamped to this range.
        function game.setDifficulty( level_value )
            level_value = math_clamp( level_value, 0, 4 )

            if difficulty_variable.value == level_value then
                apply_difficulty( level_value )
            else
                difficulty_variable.value = level_value
            end
        end

    end

    --- [SHARED AND MENU]
    ---
    --- Returns the game difficulty, replicated from the server to the clients.
    ---
    ---@return integer level_value The difficulty level, `0` - none, `1` - easy, `2` - normal, `3` - hard, `4` - nightmare.
    ---@nodiscard
    function game.getDifficulty()
        return difficulty_variable.value
    end

    --- [SHARED AND MENU]
    ---
    --- Returns the name of the game difficulty.
    ---
    ---@return string name The difficulty name, `"none"`, `"easy"`, `"normal"`, `"hard"` or `"nightmare"`.
    ---@nodiscard
    function game.getDifficultyName()
        return difficulty_names[ difficulty_variable.value ] or "unknown"
    end

end

do

    local engine_TickCount = glua_engine.TickCount

    if engine_TickCount == nil then
        local tick_count = 0

        function engine_TickCount()
            tick_count = tick_count + 1
            return tick_count + 1
        end
    end

    local window_start = dreamwork_getUpTime()
    local window_ticks = 0

    --- [SHARED AND MENU]
    ---
    --- Called every tick, after `game.tick_count` is updated, the menu imitates a tick every frame.
    ---
    local Tick = Event( "game.Tick" )
    game.Tick = Tick

    -- ticks can run back to back while the engine catches up,
    -- so the rate is measured over a window instead of a single tick
    engine_hook.catch( "Tick", "std.game.tick.capture", function()
        game.tick_count = engine_TickCount()
        window_ticks = window_ticks + 1

        local now = dreamwork_getUpTime()
        local elapsed = now - window_start

        if elapsed >= 0.5 then
            game.tick_time = elapsed / window_ticks
            game.ticks_per_second = window_ticks / elapsed

            window_start, window_ticks = now, 0
        end

        return Tick:call()
    end, 1000 )

    local tick_time = (glua_engine.TickInterval or debug_fempty)() or (1 / 60)

    game.tick_time = tick_time
    game.ticks_per_second = 1 / tick_time
    game.tick_count = engine_TickCount()

end

if LUA_CLIENT or LUA_MENU then

    local glua_FrameNumber = FrameNumber

    if glua_FrameNumber == nil then
        local frame_count = 0

        function glua_FrameNumber()
            frame_count = frame_count + 1
            return frame_count
        end
    end

    local last_call = dreamwork_getUpTime()

    game.frame_time = 1 / 60
    game.frames_per_second = 60
    game.frame_count = glua_FrameNumber()

    engine_hook.catch( LUA_CLIENT and "PreRender" or "DrawOverlay", "std.game.frame.capture", function()
        local elapsed_time = dreamwork_getUpTime()

        local frame_time = elapsed_time - last_call
        last_call = elapsed_time

        game.frame_time = frame_time
        game.frames_per_second = 1 / frame_time
        game.frame_count = glua_FrameNumber()
    end, 1000 )

end

do

    --- [SHARED AND MENU]
    ---
    --- Called when the content of a game is mounted or unmounted, after its `path` is updated in the virtual file system.
    ---
    --- Arguments: `game: dreamwork.std.Game`, `is_mounted: boolean`.
    ---
    local Mount = Event( "game.Mount" )
    game.Mount = Mount

    ---@param game_info dreamwork.engine.mounts.GameInfo
    ---@param is_mounted boolean
    engine_hook.catch( "dreamwork.game.mount", "std.game.mount", function( game_info, is_mounted )
        -- games removed from the engine list are no longer supported
        local game_object = Game_get( game_info.depot )
        if game_object ~= nil then
            return Mount( game_object, is_mounted )
        end
    end )

end

if LUA_CLIENT or LUA_MENU then

    if LUA_MENU then

        game.isConnected = IsInGame

        ---@return boolean bool
        ---@nodiscard
        function game.isConnecting() return loading.active end

    else

        --- [CLIENT AND MENU]
        ---
        --- Checks if the client is connected to the server.
        ---
        --- > **NOTE**: It always returns `true` on the client.
        ---
        ---@return boolean bool The `true` if connected, `false` if not.
        ---@nodiscard
        function game.isConnected() return true end

        --- [CLIENT AND MENU]
        ---
        --- Checks if the client has connected to the server (looks at the loading screen).
        ---
        --- > **NOTE**: It always returns `false` on the client.
        ---
        ---@return boolean bool The `true` if connecting, `false` if not.
        ---@nodiscard
        function game.isConnecting() return false end

    end

    local engine_parseAddress = dreamwork_engine.parseAddress
    local ipv4_toString = std.ipv4.toString
    local string_format = string.format
    local raw_type = std.raw.type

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
    --- game.connect( std.ipv4.parse( "127.0.0.1" ), 27015 )
    --- ```
    ---
    ---@param address string | integer The address ( `ip:port`, `host:port`, `p2p:<steamid64>` ) or the IPv4 address as an unsigned 32-bit integer.
    ---@param port integer? The UDP port for an integer `address`, `27015` by default.
    ---@return boolean success `true` if the connection was started, `false` if a handler refused it.
    function game.connect( address, port )
        if raw_type( address ) == "string" then
            ---@cast address string
            local ipv4_address, parsed_port = engine_parseAddress( address )
            return hook_call( "dreamwork.game.connect", ipv4_address, parsed_port, address ) ~= false
        end

        ---@cast address integer
        port = port or 27015

        return hook_call( "dreamwork.game.connect", address, port, string_format( "%s:%d", ipv4_toString( address ), port ) ) ~= false
    end

    --- [CLIENT AND MENU]
    ---
    --- Disconnects the client from the server.
    ---
    --- Calls the `dreamwork.game.disconnect` engine hook, a handler can refuse the request,
    --- if nobody does, `modules/engine/events.lua` disconnects.
    ---
    ---@return boolean success `true` if the disconnect was started, `false` if a handler refused it.
    function game.disconnect()
        return hook_call( "dreamwork.game.disconnect" ) ~= false
    end

    --- [CLIENT AND MENU]
    ---
    --- Joins the server the game is playing on again.
    ---
    --- Calls the `dreamwork.game.reconnect` engine hook, a handler can refuse the request,
    --- if nobody does, `modules/engine/events.lua` reconnects: in the menu it connects to the last known
    --- server address ( `p2p:` ones included ), on the client it runs `retry`.
    ---
    ---@return boolean success `true` if the reconnect was started, `false` if a handler refused it or the menu does not know the server address.
    function game.reconnect()
        return hook_call( "dreamwork.game.reconnect" ) ~= false
    end

    local SCREENSHOT_DIRECTORY = "/garrysmod/screenshots/"

    --- Seconds `game.screenshot` waits for the engine to write the file.
    local SCREENSHOT_TIMEOUT = 5

    --- The coroutines waiting in `game.screenshot` for their files.
    ---
    ---@type table<string, thread>
    local screenshot_threads = {}

    --- The timeouts of the waiting `game.screenshot` calls.
    ---
    ---@type table<string, integer>
    local screenshot_timeouts = {}

    --- `true` while a screenshot is taken, the engine keeps only the last `jpeg` command of a frame.
    ---
    ---@type boolean
    local screenshot_busy = false

    --- The coroutines waiting in `game.screenshot` for their turn.
    ---
    ---@type thread[]
    local screenshot_queue = {}

    ---@type integer
    local screenshot_queue_start, screenshot_queue_end = 1, 0

    --- Gives the turn to the next coroutine in the queue, cancelled coroutines are skipped.
    local function screenshot_next()
        while screenshot_queue_start <= screenshot_queue_end do
            local co = screenshot_queue[ screenshot_queue_start ]
            screenshot_queue[ screenshot_queue_start ] = nil
            screenshot_queue_start = screenshot_queue_start + 1

            if coroutine_status( co ) == "suspended" then
                futures_wakeup( co )
                return
            end
        end

        screenshot_queue_start, screenshot_queue_end = 1, 0
        screenshot_busy = false
    end

    --- Stops waiting for the screenshot file, wakes up the coroutine waiting for it and gives the turn to the next one.
    ---
    ---@param file_path string
    ---@param is_written boolean
    local function screenshot_finish( file_path, is_written )
        local co = screenshot_threads[ file_path ]
        if co == nil then return end

        screenshot_threads[ file_path ] = nil
        vfs_unwatch( file_path )

        if is_written then
            clearTimeout( screenshot_timeouts[ file_path ] )
        end

        screenshot_timeouts[ file_path ] = nil

        -- a cancelled coroutine is dead already, resuming it does nothing
        futures_wakeup( co, is_written )

        screenshot_next()
    end

    engine_hook.catch( "dreamwork.vfs.created", "std.game.screenshot", function( vfs_path, is_directory )
        if not is_directory then
            screenshot_finish( vfs_path, true )
        end
    end )

    ---@param uuid_str string
    ---@return boolean
    local function is_free( uuid_str )
        return not vfs_isFile( SCREENSHOT_DIRECTORY .. uuid_str .. ".jpg" )
    end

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
    function game.screenshot( quality )
        if LUA_CLIENT and menu.visible then
            return false, "The menu is open, can't take a screenshot."
        end

        local co = futures_running()
        if co == nil then
            error( "`game.screenshot` cannot be called outside async context.", 2 )
        end

        ---@cast co thread

        if screenshot_busy then
            screenshot_queue_end = screenshot_queue_end + 1
            screenshot_queue[ screenshot_queue_end ] = co

            -- the turn is passed on with `screenshot_busy` still set
            futures_pending()
        else
            screenshot_busy = true
        end

        local file_name = uuid_unique( is_free )
        local file_path = SCREENSHOT_DIRECTORY .. file_name .. ".jpg"

        -- the engine writes the file outside of `vfs`, the watch reports it once it is written
        screenshot_threads[ file_path ] = co
        vfs_watch( file_path )

        screenshot_timeouts[ file_path ] = setTimeout( screenshot_finish, SCREENSHOT_TIMEOUT, file_path, false )

        console_Command.run( "jpeg", file_name, quality or 90 )

        if futures_pending() then
            return true, file_path
        end

        return false, "The screenshot file was not written in time."
    end

end
