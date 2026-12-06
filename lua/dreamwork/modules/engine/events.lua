local dreamwork_engine = dreamwork.engine
local dreamwork_Logger = dreamwork.Logger
local detour = dreamwork.detour

local engine_timer = dreamwork_engine.timer
local engine_hook = dreamwork_engine.hook
local hook_call = engine_hook.call

---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug
local debug_fempty = debug.fempty

local math = std.math
local math_floor = math.floor

local time = std.time

local menu = std.menu

local console = std.console
local console_Command = console.Command
local Command_run = console_Command.run

local LUA_SERVER = std.LUA_SERVER
local LUA_CLIENT = std.LUA_CLIENT
local LUA_MENU = std.LUA_MENU


---@type garrysmod.engine
local glua_engine = dreamwork_engine.requireLibrary( "engine" )

---@type holylib
local holylib = dreamwork_engine.requireLibrary( "HolyLib" )

do

    ---@class dreamwork.std
    ---@field SYSTEM_COUNTRY string The country code of the operating system. (ISO 3166-1 alpha-2)
    ---@field SYSTEM_HAS_BATTERY boolean `true` if the operating system has a battery, `false` if not.
    ---@field SYSTEM_BATTERY_LEVEL integer The battery level, from `0` to `100`.

    ---@type garrysmod.system
    local glua_system         = dreamwork_engine.requireLibrary( "system" )
    local system_BatteryPower = glua_system.BatteryPower

    std.SYSTEM_COUNTRY        = string.lower( (glua_system.GetCountry or debug_fempty)() or "eu" )

    std.SYSTEM_HAS_BATTERY    = false
    std.SYSTEM_BATTERY_LEVEL  = 100

    if system_BatteryPower ~= nil then

        ---@type number
        local previous_value

        engine_timer.create( "modules.engine.events.battery", 1.5, 0, function()
            local value = system_BatteryPower() or 255
            if previous_value == value then return end

            previous_value = value

            if value == 255 then
                std.SYSTEM_HAS_BATTERY = false
                std.SYSTEM_BATTERY_LEVEL = 100
                return
            end

            if value == 0 then
                std.SYSTEM_HAS_BATTERY = true
                std.SYSTEM_BATTERY_LEVEL = 0
                return
            end

            std.SYSTEM_HAS_BATTERY = true
            std.SYSTEM_BATTERY_LEVEL = math_floor( value / 100 )
        end, true )

    end

end

engine_hook.catch( "OnLuaError", "modules.engine.events.error", function( error_message, realm, stack, source )
    hook_call( "dreamwork.error.occurred", error_message, realm, stack, source, nil )
end, 1000 )

if LUA_SERVER then

    engine_hook.catch( "OnClientLuaError", "modules.engine.events.error", function( error_message, client, stack, source )
        hook_call( "dreamwork.error.occurred", error_message, "client", stack, source, client )
    end, 1000 )

end

if LUA_CLIENT or LUA_MENU then

    local engine_parseAddress = dreamwork_engine.parseAddress

    ---@type fun( address: string )
    local engine_connect

    ---@type garrysmod.permissions
    local glua_permissions = dreamwork_engine.requireLibrary( "permissions" )

    if LUA_MENU then
        ---@diagnostic disable-next-line: cast-local-type
        engine_connect = detour.shadow( JoinServer ) or detour.shadow( glua_permissions.Connect )
    else
        ---@diagnostic disable-next-line: cast-local-type
        engine_connect = detour.shadow( glua_permissions.AskToConnect )
    end

    if engine_connect == nil then
        function engine_connect( address )
            Command_run( "connect", address )
        end
    end

    -- logs first, then anyone can refuse ( return `false` ), the action runs last at -1000

    ---@param address string
    engine_hook.catch( "dreamwork.game.connect", "modules.engine.events.game", function( _, _, address )
        dreamwork_Logger:debug( "Game: connect to '%s' requested.", address )
    end, 1000 )

    engine_hook.catch( "dreamwork.game.disconnect", "modules.engine.events.game", function()
        dreamwork_Logger:debug( "Game: disconnect requested." )
    end, 1000 )

    engine_hook.catch( "dreamwork.game.reconnect", "modules.engine.events.game", function()
        dreamwork_Logger:debug( "Game: reconnect requested." )
    end, 1000 )

    --- The address of the last connect nobody refused, or the one the game reports it is connected to.
    ---
    ---@type string | nil
    local server_address

    ---@param address string
    ---@return boolean success
    engine_hook.catch( "dreamwork.game.connect", "modules.engine.events.game.connect", function( _, _, address )
        server_address = address
        engine_connect( address )
        return true
    end, -1000 )

    --- Sends the connect requests of the game's own interface through the hook, the original function is `engine_connect`.
    ---
    --- Any address is passed on, `ip:port` ones are parsed for the handlers.
    ---
    ---@param address string The address, `ip:port`, `host:port`, `p2p:<steamid64>` or `loopback`.
    local function connect_requested( address )
        local ipv4_address, port = engine_parseAddress( address )
        hook_call( "dreamwork.game.connect", ipv4_address, port, address )
    end

    if LUA_MENU then

        local engine_CurrentServerAddress = glua_engine.CurrentServerAddress
        local menu_run = menu.run

        detour.replace( connect_requested, nil, "JoinServer" )

        ---@return boolean success
        engine_hook.catch( "dreamwork.game.disconnect", "modules.engine.events.game.disconnect", function()
            menu_run( "Disconnect" )
            return true
        end, -1000 )

        ---@param address string
        engine_hook.catch( "dreamwork.server.address", "modules.engine.events.game.address", function( _, _, address )
            server_address = address
        end )

        ---@return boolean success
        engine_hook.catch( "dreamwork.game.reconnect", "modules.engine.events.game.reconnect", function()
            local address = server_address

            -- nothing was caught yet, the engine knows where the game is connected to
            if address == nil and engine_CurrentServerAddress ~= nil then
                address = engine_CurrentServerAddress()
                if address == "" then
                    address = nil
                end
            end

            if address == nil then
                dreamwork_Logger:warn( "Game: reconnect is not possible, the server address is unknown." )
                return false
            end

            engine_connect( address )
            return true
        end, -1000 )

    else

        if glua_permissions.AskToConnect ~= nil then
            detour.replace( connect_requested, glua_permissions, "AskToConnect" )
        end

        ---@return boolean success
        engine_hook.catch( "dreamwork.game.disconnect", "modules.engine.events.game.disconnect", function()
            Command_run( "disconnect" )
            return true
        end, -1000 )

        ---@return boolean success
        engine_hook.catch( "dreamwork.game.reconnect", "modules.engine.events.game.reconnect", function()
            Command_run( "retry" )
            return true
        end, -1000 )

    end

end

if LUA_SERVER or LUA_CLIENT then

    -- ids below 8 are reserved
    local EVENT_RECONNECT = 8

    local events_network = std.Network( "dreamwork.events", LUA_CLIENT )

    if LUA_CLIENT then

        --- The events the server can ask the client for.
        ---
        ---@type table<integer, fun()>
        local remote_events = {
            [ EVENT_RECONNECT ] = function()
                hook_call( "dreamwork.game.reconnect" )
            end
        }

        ---@param reader dreamwork.std.BinaryReader
        events_network:attach( function( _, reader )
            local event_id = reader:readUInt( 8 )

            local fn = remote_events[ event_id ]
            if fn == nil then
                dreamwork_Logger:warn( "Events network: unknown event %d ignored.", event_id )
                return
            end

            fn()
        end )

    else

        local BinaryWriter = std.BinaryWriter

        local client_toEntity = dreamwork_engine.client.toEntity
        local holylib_Reconnect = holylib.Reconnect

        ---@param event_id integer 0-255
        ---@param target dreamwork.std.Client
        local function send_remote_event( event_id, target )
            local writer = BinaryWriter()
            writer:writeUInt( event_id, 8 )

            events_network:send( writer:compile(), target )
        end

        engine_hook.catch( "dreamwork.game.reconnect", "modules.engine.events.game", function( client )
            dreamwork_Logger:debug( "Game: reconnect of %s requested.", client )
        end, 1000 )

        --- HolyLib reconnects a client with a player entity on its own,
        --- the others are asked over the network, which waits for them to be initialized.
        ---
        ---@param client dreamwork.std.Client | nil
        ---@return boolean success
        engine_hook.catch( "dreamwork.game.reconnect", "modules.engine.events.game.reconnect", function( client )
            if client == nil or client.is_bot then
                return false
            end

            if holylib_Reconnect ~= nil then
                local pl = client_toEntity( client )
                if pl ~= nil then
                    return holylib_Reconnect( pl ) ~= false
                end
            end

            send_remote_event( EVENT_RECONNECT, client )
            return true
        end, -1000 )

    end

end

---@param game_info dreamwork.engine.mounts.GameInfo
---@param is_mounted boolean
engine_hook.catch( "dreamwork.game.mount", "modules.engine.events.logs", function( game_info, is_mounted )
    dreamwork_Logger:debug( "Game '%s' (AppID: %d) was %s.", game_info.folder, game_info.depot, is_mounted and "mounted" or "unmounted" )
end )

---@param addon_info dreamwork.engine.mounts.AddonInfo
---@param is_mounted boolean
engine_hook.catch( "dreamwork.addon.mount", "modules.engine.events.logs", function( addon_info, is_mounted )
    dreamwork_Logger:debug( "Addon '%s' (ID: %s) was %s.", addon_info.title, addon_info.folder, is_mounted and "mounted" or "unmounted" )
end )

do

    local timer_name = dreamwork.Prefix .. "::ContentWatcher"

    local function perform_synchronization()
        dreamwork_Logger:debug( "Game content change triggered, synchronization..." )
        time.tick( "ms", false )

        local game_changes, addon_changes = engine_hook.call( "dreamwork.content.update" )

        if game_changes == 0 and addon_changes == 0 then
            dreamwork_Logger:debug( "No changes found, skipped." )
        else
            dreamwork_Logger:debug( "Synchronization finished with %d game(s) and %d addon(s) in %d ms.", game_changes, addon_changes, time.tick( "ms", false ) )
        end
    end

    engine_timer.create( timer_name, 0.5, 1, perform_synchronization )
    perform_synchronization()

    engine_hook.catch( "GameContentChanged", "modules.engine.events.content.update", function()
        engine_timer.start( timer_name )
    end, -1000 )

end

dreamwork_Logger:info( "%d game(s) and %d add-on(s) mounted to game.", dreamwork_engine.mounts.GameCount, dreamwork_engine.mounts.AddonCount )
