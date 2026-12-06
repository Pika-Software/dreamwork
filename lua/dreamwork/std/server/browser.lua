local dreamwork_engine = dreamwork.engine

---@class garrysmod.serverlist
local glua_serverlist = dreamwork_engine.requireLibrary( "serverlist" )

local serverlist_AddCurrentServerToFavorites = glua_serverlist.AddCurrentServerToFavorites
local serverlist_RemoveServerFromFavorites = glua_serverlist.RemoveServerFromFavorites
local serverlist_AddServerToFavorites = glua_serverlist.AddServerToFavorites

local serverlist_IsCurrentServerFavorite = glua_serverlist.IsCurrentServerFavorite
local serverlist_IsServerFavorite = glua_serverlist.IsServerFavorite

local serverlist_PlayerList = glua_serverlist.PlayerList
local serverlist_PingServer = glua_serverlist.PingServer
local serverlist_Query = glua_serverlist.Query

---@class dreamwork.std
local std = dreamwork.std

---@class dreamwork.std.server
local server = std.server

local setTimeout = std.setTimeout
local clearTimeout = std.clearTimeout

local Future = std.Future


---@type dreamwork.std.console.Variable<number>
local timeout_default = std.console.Variable( {
    name = dreamwork.selectVariableName( "server_browser_timeout" ),
    description = "The default timeout of server browser requests in seconds.",
    type = "number",
    default = 30,
    min = 1,
    max = 300,
    archive = true,
    hidden = true
} )

--- [MENU]
---
--- The server browser library.
---
---@class dreamwork.std.server.browser
local browser = {}
server.browser = browser

---@return dreamwork.std.server.Info info
local function make_info( server_ping, server_name, gamemode_title, level_name, client_count, client_limit, bot_count, has_password, last_played_time, server_address, gamemode_name, gamemode_workshopid, is_anonymous_server, gmod_version, server_localization, gamemode_category )
    local server_address_integer, server_port = dreamwork_engine.parseAddress( server_address )

    return {
        ping = server_ping,
        name = server_name,
        version = gmod_version,
        level = level_name,
        address = server_address_integer or 0x7F000001,
        port = server_port or 27015,
        country = server_localization,
        last_played_time = last_played_time,
        has_password = has_password,
        is_anonymous = is_anonymous_server,
        client_count = client_count,
        client_limit = client_limit,
        client_bots = bot_count,
        client_humans = client_count - bot_count,
        gamemode_name = gamemode_name,
        gamemode_title = gamemode_title,
        gamemode_wsid = gamemode_workshopid,
        gamemode_category = gamemode_category
    }
end

---@param future dreamwork.std.Future
---@param address string
local function timeout_expire( future, address )
    if future:isPending() then
        future:setError( "request to '" .. address .. "' timed out" )
    end
end

---@param future dreamwork.std.Future
---@param address string
---@param timeout ( number | false )?
---@return integer | nil timeout_id
local function start_timeout( future, address, timeout )
    if timeout == false then
        return nil
    end

    return setTimeout( timeout_expire, timeout or timeout_default.value, future, address )
end


--- [MENU]
---
--- Starts a query of a server for its information/ping, without waiting for it.
---
--- Several requests can be awaited together with `futures.all`.
---
---@param address string The address of the server. ( IP:Port like `127.0.0.1:27015` )
---@param timeout ( number | false )? The timeout in seconds, default is `30`, `false` to disable the timeout.
---@return dreamwork.std.Future<dreamwork.std.server.Info> future The future of the server information.
function browser.ping( address, timeout )
    ---@type dreamwork.std.Future<dreamwork.std.server.Info>
    local future = Future()

    local timeout_id = start_timeout( future, address, timeout )

    serverlist_PingServer( address, function( ... )
        if not future:isPending() then return end

        if timeout_id ~= nil then
            clearTimeout( timeout_id )
        end

        future:setResult( make_info( ... ) )
    end )

    return future
end

--- [MENU]
---
--- Starts a query of a server for its client list, without waiting for it.
---
--- Several requests can be awaited together with `futures.all`.
---
---@param address string The address of the server. ( IP:Port like `127.0.0.1:27015` )
---@param timeout ( number | false )? The timeout in seconds, default is `30`, `false` to disable the timeout.
---@return dreamwork.std.Future<dreamwork.std.server.QueryClient[]> future The future of the client list.
function browser.getClients( address, timeout )
    ---@type dreamwork.std.Future<dreamwork.std.server.QueryClient[]>
    local future = Future()

    local timeout_id = start_timeout( future, address, timeout )

    serverlist_PlayerList( address, function( clients )
        if not future:isPending() then return end

        if timeout_id ~= nil then
            clearTimeout( timeout_id )
        end

        if clients == nil then
            future:setError( "request to '" .. address .. "' returned no client list" )
        else
            future:setResult( clients )
        end
    end )

    return future
end

--- [MENU]
---
--- Queries the master server for the server list.
---
---@param data dreamwork.std.server.QueryData The query data to send to the master server.
function browser.query( data )
    local server_queried = data.server_queried

    serverlist_Query( {
        GameDir = data.directory,
        Type = data.type,
        AppID = data.appid,
        Callback = function( ... )
            return server_queried( make_info( ... ) )
        end,
        CallbackFailed = data.query_failed,
        Finished = data.finished
    } )
end

--- [MENU]
---
--- Checks if the given server address is in the client's favorites.
---
---@param address string? The address of the server, current server if `nil`. ( IP:Port like `127.0.0.1:27015` )
---@return boolean is_favorite `true` if the given server is in client favorites, `false` if not.
---@nodiscard
function browser.isFavorite( address )
    if address == nil then
        return serverlist_IsCurrentServerFavorite()
    end

    return serverlist_IsServerFavorite( address )
end

--- [MENU]
---
--- Adds the given server address to the client's favorites.
---
---@param address string? The address of the server, current server if `nil`. ( IP:Port like `127.0.0.1:27015` )
function browser.addFavorite( address )
    if address == nil then
        serverlist_AddCurrentServerToFavorites( true )
    else
        serverlist_AddServerToFavorites( address )
    end
end

--- [MENU]
---
--- Removes the given server address from the client's favorites.
---
---@param address string? The address of the server, current server if `nil`. ( IP:Port like `127.0.0.1:27015` )
function browser.removeFavorite( address )
    if address == nil then
        serverlist_AddCurrentServerToFavorites( false )
    else
        serverlist_RemoveServerFromFavorites( address )
    end
end
