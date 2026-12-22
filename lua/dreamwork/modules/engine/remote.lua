---@class dreamwork.engine
local dreamwork_engine = dreamwork.engine

local dreamwork_Logger = dreamwork.Logger

local std = dreamwork.std

local string = std.string
local string_format = string.format

local lua = std.lua
local lua_server = lua.server


--- [SHARED]
---
--- Remote events between the server and its clients, carried by one `std.net.Message` channel.
---
--- A realm receives only the events it has handlers for, register them under `LUA_*` checks,
--- e.g. `if lua.server then` for client -> server events, both realms for shared ones.
---
--- An event is awaited only if this realm has its handler and the handler returns `true`,
--- the server kicks a client for any other event, the client logs it.
---
---@class dreamwork.engine.remote
local remote = {}
dreamwork_engine.remote = remote

local remote_network = std.net.Message( "dreamwork.remote", true )

-- the module can run again on reload, the receiver below replaces the old one
remote_network:clear()

--- Returns `true` if the event is correct and was really awaited, anything else rejects it.
---
---@alias dreamwork.engine.remote.Handler fun( reader: dreamwork.std.BinaryReader, sender: dreamwork.std.Client | nil ): boolean | nil

---@type table<string, dreamwork.engine.remote.Handler>
local handlers = {}

--- [SHARED]
---
--- Sets the handler of the remote event, this realm accepts the event only while it has one.
---
---@param name string The name of the event, must not contain `\0`.
---@param handler dreamwork.engine.remote.Handler | nil The handler of the event, `nil` to stop accepting it.
function remote.receive( name, handler )
    handlers[ name ] = handler
end

--- [SHARED]
---
--- Sends the remote event with optional payload, the handler reads it after the event name.
---
---@param name string The name of the event.
---@param data string? The payload of the event.
---@param target dreamwork.std.Client? The target client, required on the server, ignored on the client.
function remote.send( name, data, target )
    remote_network:send( name .. "\0" .. (data or ""), target )
end

---@param reader dreamwork.std.BinaryReader
---@param sender dreamwork.std.Client | nil
remote_network:attach( function( _, reader, sender )
    local name = reader:readString()

    local handler = handlers[ name ]
    if handler ~= nil and handler( reader, sender ) == true then return end

    if lua_server then
        ---@cast sender dreamwork.std.Client
        dreamwork_Logger:warn( "Client '%s' [%d] was disconnected for sending an unexpected remote event '%s'.", sender.name or "unknown", sender.user_id, name )
        sender:disconnect( string_format( "Server received an unexpected remote event '%s'.", name ) )
    else
        dreamwork_Logger:warn( "Client received an unexpected remote event '%s'.", name )
    end
end )
