---@class dreamwork
local dreamwork = dreamwork

---@class dreamwork.std
local std = dreamwork.std

local gc = std.gc

local raw = std.raw
local raw_get = raw.get

local string = std.string
local string_format = string.format

local console = std.console
local console_Variable = console.Variable

local class = std.class

local dreamwork_sandbox = dreamwork.sandbox
local sandbox_owner = dreamwork_sandbox.owner
local sandbox_prefix = dreamwork_sandbox.prefix

local LUA_SERVER = std.LUA_SERVER


--- [SHARED]
---
--- Delivers files from the server to the clients, the files are given to it by `std.FileChannel` channels,
--- the package manager sends the client bundles with the `dreamwork.packages` channel.
---
--- The list of files (channels, names, SHA-1 hashes and sizes) always goes over `std.Network`.
--- The server compresses every file once by its hash (see `dreamwork_transport_compression`), in the background,
--- and keeps the compressed files in `/garrysmod/data/dreamwork/cache/transport/server` for its next start
--- (deleted by `dreamwork.cleanup` after `dreamwork_cache_lifetime` days without use).
--- The client asks for the files it has no cache of, the server joins their compressed contents into one bundle
--- and splits it into segments (see `dreamwork_transport_segment_size`), the client decompresses every file alone.
--- The segments are downloaded with the transport selected by `dreamwork_transport`:
---
--- * `network` - `std.Network`, works everywhere;
--- * `http` - `std.http.Server` on the server (HolyLib) and `std.http.client` on the client,
---   `dreamwork_transport_http_threads` segments at once, segments that fail to download fall back to `network`.
---   Only connected players can download (see `dreamwork_transport_http_whitelist`),
---   the segments are sent as base64 (HolyLib cuts binary content at `\0`).
---   `GET /dreamwork/health` is open for monitors: `200` with `{ "status": "ok", "ready", "revision", "files", "uptime" }`,
---   `503` with `"status": "starting"` until the package files are ready.
---   The game client refuses requests to private addresses, so on LAN set `dreamwork_transport_http_url`
---   to a public address or the files come over `network`.
--- * `static` - the segments are written to `/garrysmod/data/dreamwork/transport` as `<bundle>-<index>.bin`
---   (`.dat` without HolyLib, `file.Write` allows only a few extensions)
---   and a web server installed in the system (Caddy, nginx) serves that directory at `dreamwork_transport_http_url`,
---   the clients download them like with `http`, but without base64 and without HolyLib.
---   Nothing checks who downloads, the bundle names are known only to connected players,
---   so do not let the web server list the directory. The files are not in memory, the `network` fallback reads them.
---
--- Bundles are kept on the server (the bundle of all ready files is made as soon as they change),
--- so clients that miss the same files share one bundle, files with the same content in several channels are sent once.
--- Bundles not used for a `dreamwork_gc_interval` are dropped, except the bundle of all ready files,
--- and the least recently used ones while they take more than 256 MiB.
---
--- Clients keep downloaded files in `/garrysmod/data/dreamwork/cache/transport` by their hashes,
--- so only changed files are downloaded on the next connection. `dreamwork.storage.transport` keeps their CRC-32,
--- checked on every use (a damaged file is downloaded again), and their last use: files not used for
--- `dreamwork_transport_cache_lifetime` days, or the least recently used ones over `dreamwork_transport_cache_size`, are deleted.
--- The cache is shared by every server, files used in the current session are never deleted.
---
---@class dreamwork.transport
---@field Packages dreamwork.std.FileChannel The channel of the client bundles of the packages, new clients cannot join until it is ready.
---@field Receiving dreamwork.std.Event Called on the client when files of any channel start to download, with `dreamwork.transport.ManifestEntry[]`, their count, their total size in bytes and the transport of the server (`"http"`, `"static"` or `"network"`).
---@field Progress dreamwork.std.Event Called on the client while files download, with the downloaded bytes and the total bytes, compressed bytes are scaled to the size of the files.
---@field Received dreamwork.std.Event Called on the client for every downloaded file of any channel, with its `dreamwork.transport.ManifestEntry`, the transport that delivered it (`"http"`, `"static"`, or `"network"` if any segment of the bundle came over the network) and `true` if it was received.
---@field TickBudget number The time in seconds a compressor or decompressor runs before it waits for the next tick.
---@field StreamSlice integer The size in bytes of the parts the stream compressors and decompressors get their input in.
---@field Messages table<string, dreamwork.std.protobuf.Type> The protobuf types of the network messages by their names in `dreamwork/transport.proto`, each message is sent as its opcode byte and the encoded type.
---@field Files table<string, dreamwork.transport.File> | nil [SERVER] The files of all channels by their hashes, the same content in several channels is kept once.
---@field referenceFile fun( file: dreamwork.transport.File ) | nil [SERVER] Counts a channel file by its hash, the first file with a hash is kept in `Files` and compressed in the background.
---@field releaseFile fun( file: dreamwork.transport.File ) | nil [SERVER] Uncounts a channel file, the last file with a hash is dropped from `Files` with its compressed content.
---@field getCompressed ( async fun( hash: string ): dreamwork.transport.Compressed | nil ) | nil [SERVER] Returns the compressed content of the file with the hash, compressed once, waits for the compression if it is not done; `nil` if the file is gone.
local transport = dreamwork.transport or {}
dreamwork.transport = transport

--- [SHARED]
---
--- A file delivered by the transport.
---
---@class dreamwork.transport.File
---@field name string The name of the file.
---@field content string The content of the file.
---@field hash string The SHA-1 hash of the content, lowercase hex.
---@field size integer The size of the content in bytes.

--- [SHARED]
---
--- The data of a channel.
---
---@class dreamwork.transport.Channel
---@field name string The full name, with the prefix of the package that made it.
---@field files table<string, dreamwork.transport.File> The files by their names.
---@field ready boolean `true` once the server marked the files as ready, on the client `true` once they were received.
---@field released boolean | nil `true` on the server once the package that made the channel unloaded.
---@field Updated dreamwork.std.Event | nil
---@field Received dreamwork.std.Event | nil

--- [SHARED]
---
--- A named set of files sent from the server to the clients over the global transport.
---
--- The server adds files and marks them as ready, the clients receive the ready files
--- of every channel the server has, even before they create the channel.
--- The channels of a package are prefixed with its id (`{id}::{name}`) and dropped when the package unloads.
---
---@class dreamwork.std.FileChannel : dreamwork.std.Object
---@field __class dreamwork.std.FileChannelClass
---@field Updated dreamwork.std.Event Called on the client with `table<string, dreamwork.transport.File>` when the received files of the channel change.
---@field Received dreamwork.std.Event Called on the client for every downloaded file of the channel, with its `dreamwork.transport.ManifestEntry`, the transport that delivered it and `true` if it was received.
local FileChannel = transport.FileChannelBase or class.base( "FileChannel", true )
transport.FileChannelBase = FileChannel

--- [SHARED]
---
--- The class of `FileChannel`, call it to create or get a channel.
---
---@class dreamwork.std.FileChannelClass : dreamwork.std.FileChannel, dreamwork.std.Class
---@field __base dreamwork.std.FileChannel
---@overload fun( name: string ): dreamwork.std.FileChannel
local FileChannelClass = FileChannel.__class or class.create( FileChannel )
std.FileChannel = FileChannelClass

---@type table<string, dreamwork.std.FileChannel>
local channels = transport.Channels or {}
transport.Channels = channels

--- The data of the channels, released channels stay usable without files until they are collected.
---
---@type table<dreamwork.std.FileChannel, dreamwork.transport.Channel>
local channel_data = transport.ChannelData or {}
transport.ChannelData = channel_data

gc.setTableRules( channel_data, true, false )

---@type dreamwork.std.console.Variable<integer>
local HTTPThreads = console_Variable( {
    name = dreamwork.selectVariableName( "transport_http_threads" ),
    description = "The number of segments the clients download at once with the 'http' and 'static' transports.",
    type = "integer",
    default = 8,
    min = 1,
    max = 16,
    replicated = true,
    archive = true,
    hidden = true,
    notify = true
} )

transport.HTTPThreads = HTTPThreads

---@type dreamwork.std.console.Variable<string>
local TypeVariable = console_Variable( {
    name = dreamwork.selectVariableName( "transport_type" ),
    description = "The transport that sends files to the clients: 'network', 'http' (requires HolyLib on the server) or 'static' (a web server serves 'data/dreamwork/transport' at 'dreamwork_transport_http_url').",
    type = "string",
    default = "network",
    replicated = true,
    archive = true,
    hidden = true,
    notify = true
} )

transport.TypeVariable = TypeVariable

transport.TickBudget = 0.004
transport.StreamSlice = 0x8000

-- every message is its opcode byte and the protobuf message of the opcode,
-- hashes and bundle ids are sent as bytes and kept as lowercase hex ( the ids are in the urls )
do

    local schema = std.protobuf.parse( [[
        syntax = "proto3";
        package dreamwork.transport;

        message File {
            string name = 1;
            bytes hash = 2;
            uint32 size = 3;
        }

        message Channel {
            string name = 1;
            bool ready = 2;
            repeated File files = 3;
        }

        // OPCODE_MANIFEST, the files are sent only for the ready channels
        message Manifest {
            uint32 revision = 1;
            uint32 transport = 2;
            uint32 port = 3;
            string url = 4;
            repeated Channel channels = 5;
            // the extension of the segment urls of `http` and `static`
            string extension = 6;
        }

        // OPCODE_BUNDLE
        message Bundle {
            uint32 ticket = 1;
            repeated bytes hashes = 2;
        }

        // OPCODE_BUNDLE_INFO, the files are in the order of their hashes, no `id` if there is no bundle
        message BundleInfo {
            uint32 ticket = 1;
            optional bytes id = 2;
            uint32 compressed_size = 3;
            uint32 segment_size = 4;
            uint32 segment_count = 5;
            repeated uint32 methods = 6;
            repeated uint32 sizes = 7;
        }

        // OPCODE_UPDATE
        message Update {
            uint32 revision = 1;
        }

        // OPCODE_SEGMENTS
        message Segments {
            bytes id = 1;
            repeated uint32 indices = 2;
        }

        // OPCODE_SEGMENT, no `data` if the bundle is gone
        message Segment {
            bytes id = 1;
            uint32 index = 2;
            optional bytes data = 3;
        }
    ]], "dreamwork/transport.proto" )

    ---@type table<string, dreamwork.std.protobuf.Type>
    local messages = {}
    transport.Messages = messages

    for full_name, object in raw.pairs( schema.types ) do
        local name = string.match( full_name, "^dreamwork%.transport%.(.+)$" )
        if name ~= nil then
            ---@cast object dreamwork.std.protobuf.Type
            messages[ name ] = object
        end
    end

end

---@param name string
---@return dreamwork.std.FileChannel | nil object
---@protected
function FileChannelClass:__new( name )
    local owner = sandbox_owner( 2 )
    if owner ~= nil then
        name = sandbox_prefix( owner, name )
    end

    return channels[ name ]
end

---@return string
---@protected
function FileChannel:__represent()
    return string_format( "FileChannel: %p [%s]", self, channel_data[ self ].name )
end

---@param key any
---@protected
function FileChannel:__index( key )
    local value = raw_get( FileChannel, key )
    if value ~= nil then
        return value
    end

    local data = channel_data[ self ]
    if data ~= nil and (key == "Updated" or key == "Received") then
        return data[ key ]
    end

    return nil
end

--- [SHARED]
---
--- Returns the name of the channel, with the prefix of the package that made it.
---
---@return string name
---@nodiscard
function FileChannel:getName()
    return channel_data[ self ].name
end

--- [SHARED]
---
--- Returns the files of the channel: the added files on the server, the received ones on the client.
---
---@return table<string, dreamwork.transport.File> files The files by their names, do not modify.
---@nodiscard
function FileChannel:getFiles()
    return channel_data[ self ].files
end

--- [SHARED]
---
--- Checks if the files are ready: marked as ready on the server, received on the client.
---
---@return boolean is_ready
---@nodiscard
function FileChannel:isReady()
    return channel_data[ self ].ready
end

if LUA_SERVER then
    dreamwork.load( "modules/transport/compression.lua", true )
    dreamwork.load( "modules/transport/server.lua", true )
end

dreamwork.load( "modules/transport/client.lua", false, LUA_SERVER )

transport.Packages = FileChannelClass( "dreamwork.packages" )

if transport.Started then
    transport.startup()
end
