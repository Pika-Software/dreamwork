local dreamwork_engine = dreamwork.engine
local engine_hook = dreamwork_engine.hook
local dreamwork_load = dreamwork.load

---@type garrysmod.steamworks
local glua_steamworks = dreamwork_engine.requireLibrary( "steamworks" )

---@type garrysmod.system
local glua_system = dreamwork_engine.requireLibrary( "system" )

---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug
local debug_fempty = debug.fempty

local string = std.string
local string_format = string.format

local time = std.time
local time_now = time.now
local time_elapsed = time.elapsed

local console = std.console
local console_Variable = console.Variable

local server = std.server

local represent = std.represent
local setTimeout = std.setTimeout
local clearTimeout = std.clearTimeout

local Future = std.Future
local SteamError = std.SteamError

local LUA_CLIENT = std.LUA_CLIENT
local LUA_SERVER = std.LUA_SERVER
local LUA_MENU = std.LUA_MENU


--- [SHARED AND MENU]
---
--- The Steam API library.
---
--- ```lua
--- local id = std.steam.Identifier.parse( "STEAM_0:0:11101" )
---
--- print( tostring( id ) ) -- [U:1:22202]
--- ```
---
---@class dreamwork.std.steam
---@field connected boolean
---@field id dreamwork.std.steam.Identifier | nil
local steam = std.steam or {}
std.steam = steam

steam.connected = steam.connected or (glua_steamworks.IsConnected or debug_fempty)() ~= false

dreamwork_load( "std/net/steam/types/error.lua" )
dreamwork_load( "std/net/steam/types/identifier.lua" )
dreamwork_load( "std/net/steam/workshop.lua" )

dreamwork_load( "std/net/steam/achievements.lua", false, LUA_SERVER )

if LUA_SERVER then

    local function update_identifier()
        local id64_str = (glua_steamworks.GetGameServerSteamID or debug_fempty)()
        if id64_str ~= nil then
            steam.id = steam.Identifier.from64( id64_str )
        end
    end

    engine_hook.catch( "HolyLib:OnSteamConnect", "std.steam.state", function()
        steam.connected = true
        update_identifier()
    end, 1000 )

    ---@param reason_id integer
    engine_hook.catch( "HolyLib:OnSteamDisconnect", "std.steam.state", function( reason_id )
        steam.connected = false
        steam.id = nil
    end, 1000 )

    dreamwork_engine.nextTick( update_identifier )

end

if LUA_SERVER and server.dedicated then

    function steam.getAwayTime()
        return 0
    end

    function steam.getAppTime()
        return time_elapsed()
    end

    function steam.getTime()
        return time_now()
    end

else

    --- [SHARED AND MENU]
    ---
    --- Returns the amount of seconds since the Steam user last moved their mouse.
    ---
    --- Always `0` on dedicated servers.
    ---
    ---@return number seconds The amount of seconds since the user was last active.
    ---@nodiscard
    steam.getAwayTime = glua_system.UpTime

    --- [SHARED AND MENU]
    ---
    --- Returns the total uptime of the application in seconds as reported by Steam.
    ---
    --- Uses `time.elapsed` on dedicated servers.
    ---
    ---@return number seconds The uptime in seconds.
    ---@nodiscard
    steam.getAppTime = glua_system.AppTime

    --- [SHARED AND MENU]
    ---
    --- Returns the Steam synchronized Unix time in seconds.
    ---
    --- Uses `time.now` on dedicated servers.
    ---
    ---@return integer timestamp The Unix timestamp in seconds.
    ---@nodiscard
    steam.getTime = glua_system.SteamTime

end

if LUA_CLIENT or LUA_MENU then

    local steamworks_RequestPlayerInfo = glua_steamworks.RequestPlayerInfo or debug_fempty

    local http_timeout = console_Variable.get( dreamwork.selectVariableName( "http_timeout" ), "number" )

    --- [CLIENT AND MENU]
    ---
    --- Requests the Steam name of the user with the given Steam ID.
    ---
    --- Fails with `SteamError` if Steam doesn't know the account (`EResult` 42) or doesn't respond in time (`EResult` 16).
    ---
    ---@param id dreamwork.std.steam.Identifier The Steam ID of the user, or its SteamID64 string.
    ---@param timeout number? The timeout in seconds, `10` by default.
    ---@return dreamwork.std.Future<string> future Resolves with the Steam name of the user.
    ---@nodiscard
    function steam.getUserName( id, timeout )
        ---@type dreamwork.std.Future<string>
        local future = Future()

        local timeout_id = setTimeout( function()
            if future:isPending() then
                future:setError( SteamError( 16, string_format( "player info request for `%s` timed out", represent( id ) ) ) )
            end
        end, timeout or http_timeout.value )

        steamworks_RequestPlayerInfo( id:to64(), function( name )
            if not future:isPending() then return end

            clearTimeout( timeout_id )

            -- Steam answers with "[unknown]" for accounts it can't find
            if name == nil or name == "" or name == "[unknown]" then
                future:setError( SteamError( 42, string_format( "player info request for `%s` returned no name", represent( id ) ) ) )
                return
            end

            future:setResult( name )
        end )

        return future
    end

end
