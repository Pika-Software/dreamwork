---@class dreamwork
local dreamwork = dreamwork

local dreamwork_engine = dreamwork.engine

local engine_hook = dreamwork_engine.hook

local vfs = dreamwork.vfs
local vfs_readFile = vfs.readFile
local vfs_writeFile = vfs.writeFile
local vfs_deleteFile = vfs.deleteFile
local vfs_search = vfs.search
local vfs_createDirectory = vfs.createDirectory
local vfs_isAllowedExtension = vfs.isAllowedExtension

local dreamwork_getUpTime = dreamwork.getUpTime

local dreamwork_cleanup = dreamwork.cleanup

---@class dreamwork.std
local std = dreamwork.std

local Client = std.Client

local raw = std.raw
local raw_next = raw.next
local raw_pairs = raw.pairs

local setmetatable = std.setmetatable
local raw_tonumber = raw.tonumber

local string = std.string
local string_sub = string.sub
local string_lower = string.lower
local string_match = string.match
local string_format = string.format

local table = std.table
local table_sort = table.sort
local table_concat = table.concat

local math = std.math
local math_min = math.min
local math_max = math.max
local math_ceil = math.ceil
local math_random = math.random

local futures = std.futures
local futures_run = futures.run

local console = std.console
local console_Variable = console.Variable

local crypto = std.crypto
local crypto_SHA1 = crypto.SHA1
local SHA1_digest = crypto_SHA1.digest

local json = std.json
local json_serialize = json.serialize

local codec = std.codec

local base16 = codec.base16
local base16_encode = base16.encode
local base16_decode = base16.decode

local base64 = codec.base64
local base64_encode = base64.encode

local http = std.http

local Future = std.Future
local NetworkClass = std.net.Message

local dreamwork_sandbox = dreamwork.sandbox
local sandbox_owner = dreamwork_sandbox.owner
local sandbox_claim = dreamwork_sandbox.claim
local sandbox_prefix = dreamwork_sandbox.prefix

local pcall = std.pcall
local error = std.error
local setTimeout = std.setTimeout

---@class dreamwork.transport
local transport = dreamwork.transport

local channels = transport.Channels
local channel_data = transport.ChannelData

---@class dreamwork.std.net.FileSet
local FileSet = std.net.FileSet.__base

local HTTPThreads = transport.HTTPThreads
local TypeVariable = transport.TypeVariable

--- The transports by their numbers in `OPCODE_MANIFEST`.
---
---@type table<integer, string>
local TRANSPORT_IDS = {
    network = 0,
    http = 1,
    static = 2
}

local Messages = transport.Messages
local ManifestMessage = Messages.Manifest
local BundleMessage = Messages.Bundle
local BundleInfoMessage = Messages.BundleInfo
local UpdateMessage = Messages.Update
local SegmentsMessage = Messages.Segments
local SegmentMessage = Messages.Segment

local files_by_hash = transport.Files
local reference_file = transport.referenceFile
local release_file = transport.releaseFile
local get_compressed = transport.getCompressed

local PACKAGES_CHANNEL = "dreamwork.packages"

---@type dreamwork.std.console.Variable<integer>
local http_port = console_Variable( {
    name = dreamwork.selectVariableName( "transport_http_port" ),
    description = "The port of the 'http' transport server.",
    default = 27080,
    min = 1,
    max = 65535,
    archive = true,
    type = "integer"
} )

---@type dreamwork.std.console.Variable<string>
local http_url = console_Variable( {
    name = dreamwork.selectVariableName( "transport_http_url" ),
    description = "The public URL of the 'http' transport files (e.g. behind a reverse proxy), the address of the server and 'dreamwork_transport_http_port' by default. Required by the 'static' transport, the URL the web server serves 'data/dreamwork/transport' at.",
    default = "",
    archive = true,
    type = "string"
} )

---@type dreamwork.std.console.Variable<boolean>
local http_whitelist = console_Variable( {
    name = dreamwork.selectVariableName( "transport_http_whitelist" ),
    description = "If enabled, only the IP addresses of connected players can download from the 'http' transport. Disable it behind a reverse proxy or CDN, the bundle names in the URLs are known only to connected players.",
    default = true,
    archive = true,
    type = "boolean"
} )

---@type dreamwork.std.console.Variable<integer>
local segment_size = console_Variable( {
    name = dreamwork.selectVariableName( "transport_segment_size" ),
    description = "The size of the bundle segments in bytes, '0' splits the compressed bundle into two segments per 'http' connection, from 256 KiB to 4 MiB.",
    default = 0,
    min = 0,
    max = 0x4000000,
    archive = true,
    type = "integer"
} )

--- The directory of the segment files of the `static` transport.
local STATIC_DIRECTORY = "/garrysmod/data/dreamwork/transport"

--- Changes of the format make new bundle names, so CDNs never mix them.
local BUNDLE_VERSION = 3

--- The bundles are dropped from the oldest used while they take more memory.
local MAX_BUNDLE_MEMORY = 0x10000000

--- The memory a bundle is counted for besides its segments: its tables and strings, and its lists of files,
--- so many small bundles cannot pile up.
local BUNDLE_OVERHEAD = 512
local BUNDLE_FILE_OVERHEAD = 64

--- The revision of the file list, changes with every change.
---
---@type integer
local revision = transport.Revision or 0

--- The changes of the packages channel, new clients wait until the bundle covers the last one.
local packages_revision = 0

--- The `packages_revision` the bundle of all ready files was made (or failed) for, `-1` before the first one.
local prepared_revision = -1

--- The key of the bundle of all ready files, never dropped as unused.
---
---@type string | nil
local prepared_key

--- [SERVER]
---
--- The compressed files joined and split into segments.
---
---@class dreamwork.transport.Bundle
---@field key string The SHA-1 of the hashes of the files and the settings, lowercase hex.
---@field id string The name of the bundle in URLs and messages, unique for every bundle made.
---@field file_count integer
---@field methods dreamwork.transport.Compression[] The compressions of the files, in the order of their hashes.
---@field sizes integer[] The compressed sizes of the files, in the order of their hashes.
---@field size integer The size of the files in bytes.
---@field compressed_size integer The size of the joined compressed files in bytes.
---@field segment_size integer The size of every segment but the last one, in bytes.
---@field segment_count integer
---@field segments string[] The parts of the compressed bundle, empty if `stored`.
---@field stored boolean `true` if the segments are in the files of the `static` transport.
---@field encoded table<integer, string> The segments in base64 for the `http` transport, made on the first request.
---@field memory integer The bytes of the segments and their base64, with `BUNDLE_OVERHEAD` and `BUNDLE_FILE_OVERHEAD` for every file.
---@field used number The uptime of the last use.

-- the bundles survive a reload of the transport, the clients can be downloading them,
-- and the bundles the previous instance is still making end up in the same tables

---@type table<string, dreamwork.transport.Bundle>
local bundles_by_key = transport.Bundles or {}
transport.Bundles = bundles_by_key

---@type table<string, dreamwork.transport.Bundle>
local bundles_by_id = transport.BundlesById or {}
transport.BundlesById = bundles_by_id

--- The bundles being made by their keys, the futures give the bundle or `nil`.
---
---@type table<string, dreamwork.std.Future>
local building = transport.Building or {}
transport.Building = building

--- [SERVER]
---
--- The limits of a client, so one client cannot keep the server compressing or sending.
---
---@class dreamwork.transport.Peer
---@field building boolean `true` while a bundle is made for the client.
---@field build_bytes integer The bytes of the files of the bundles made for the client in the current window.
---@field window number The uptime the current window started.
---@field queued integer The bytes of segments sent to the client and not delivered yet.

--- The bytes of files a client can have bundled in `CLIENT_BUILD_WINDOW` seconds, bundles that exist already are free,
--- a bundle counts at least `CLIENT_BUILD_MIN_BYTES`, so many small bundles cost as well.
local CLIENT_BUILD_BYTES = 0x4000000
local CLIENT_BUILD_MIN_BYTES = 0x10000
local CLIENT_BUILD_WINDOW = 60

--- The bytes of segments a client can have queued, the client asks for 2 MiB at once.
local CLIENT_QUEUED_BYTES = 0x800000

---@type table<dreamwork.std.Client, dreamwork.transport.Peer>
local peers = setmetatable( {}, { __mode = "k" } )

---@param client dreamwork.std.Client
---@return dreamwork.transport.Peer
local function get_peer( client )
    local peer = peers[ client ]
    if peer == nil then
        ---@type dreamwork.transport.Peer
        peer = {
            building = false,
            build_bytes = 0,
            window = 0,
            queued = 0
        }

        peers[ client ] = peer
    end

    return peer
end

---@type dreamwork.std.net.Message | nil
local network

--- The transport the clients are told about: `"network"`, `"http"` or `"static"`.
local active_transport = "network"

--- The extension of the segment files of `static`, `.bin` where `DATA` takes any extension (HolyLib), `.dat` otherwise.
local static_extension = ".dat"

--- `true` while the change notification is scheduled.
local update_scheduled = false

---@param id string
---@param index integer
---@return string
local function segment_path( id, index )
    return string_format( "%s/%s-%d%s", STATIC_DIRECTORY, id, index, static_extension )
end

--- Deletes the segment files of the bundle, the missing ones are ignored.
---
---@param bundle dreamwork.transport.Bundle
local function delete_segments( bundle )
    local id = bundle.id

    for index = 1, bundle.segment_count, 1 do
        pcall( vfs_deleteFile, segment_path( id, index ), true )
    end
end

--- Writes the segments into files for the `static` transport and drops them from memory.
---
---@param bundle dreamwork.transport.Bundle
---@async
local function store_segments( bundle )
    local id, segments = bundle.id, bundle.segments

    for index = 1, bundle.segment_count, 1 do
        vfs_writeFile( segment_path( id, index ), segments[ index ] )
    end

    bundle.segments = {}
    bundle.stored = true
end

--- Returns the segment of the bundle, read from its file if it is stored.
---
---@param bundle dreamwork.transport.Bundle
---@param index integer
---@return string | nil segment `nil` if there is no such segment.
local function read_segment( bundle, index )
    if not bundle.stored then
        return bundle.segments[ index ]
    end

    if index < 1 or index > bundle.segment_count then
        return nil
    end

    local success, data = pcall( vfs_readFile, segment_path( bundle.id, index ), true )
    if success then
        return data
    end

    return nil
end

--- The memory of all bundles, see `dreamwork.transport.Bundle.memory`.
local bundle_memory = 0

for _, bundle in raw_pairs( bundles_by_key ) do
    bundle_memory = bundle_memory + bundle.memory
end

---@param bundle dreamwork.transport.Bundle
local function drop_bundle( bundle )
    bundles_by_key[ bundle.key ] = nil
    bundles_by_id[ bundle.id ] = nil
    bundle_memory = bundle_memory - bundle.memory

    if bundle.stored then
        delete_segments( bundle )
    end
end

--- Drops the least recently used bundles, except the given one, while they take too much memory.
---
---@param kept dreamwork.transport.Bundle
local function trim_bundles( kept )
    ::bundle_trimmer::

    if bundle_memory > MAX_BUNDLE_MEMORY then
        local oldest

        for _, bundle in raw_pairs( bundles_by_key ) do
            if bundle ~= kept and (oldest == nil or bundle.used < oldest.used) then
                oldest = bundle
            end
        end

        if oldest ~= nil then
            drop_bundle( oldest )
            goto bundle_trimmer
        end
    end
end

--- Joins the compressed files and splits them into segments.
---
---@param key string
---@param hashes string[]
---@param count integer
---@return dreamwork.transport.Bundle
---@async
local function build_bundle( key, hashes, count )
    local started = dreamwork_getUpTime()

    ---@type string[]
    local parts = {}

    ---@type dreamwork.transport.Compression[]
    local methods = {}

    ---@type integer[]
    local sizes = {}

    local size = 0

    for index = 1, count, 1 do
        local hash = hashes[ index ]

        local compressed = get_compressed( hash )
        if compressed == nil then
            error( string_format( "the file '%s' is gone", hash ) )
        end

        local data = compressed.data
        parts[ index ] = data
        methods[ index ] = compressed.method
        sizes[ index ] = #data

        local file = files_by_hash[ hash ]
        if file ~= nil then
            size = size + file.size
        end
    end

    local compressed_data = table_concat( parts, "", 1, count )
    local compressed_size = #compressed_data

    local part_size = segment_size.value
    if part_size == 0 then
        -- every request costs a round trip (~0.5 s behind a CDN), two rounds of requests are enough to hide the slow ones
        part_size = math_min( math_max( math_ceil( compressed_size / (HTTPThreads.value * 2) ), 0x40000 ), 0x400000 )
    end

    ---@type string[]
    local segments = {}
    local segment_count = math_ceil( compressed_size / part_size )

    for index = 1, segment_count, 1 do
        segments[ index ] = string_sub( compressed_data, (index - 1) * part_size + 1, index * part_size )
    end

    ---@type dreamwork.transport.Bundle
    local bundle = {
        key = key,
        id = string_format( "%s%08x", string_sub( key, 1, 24 ), math_random( 0, 0x7FFFFFFF ) ),
        file_count = count,
        methods = methods,
        sizes = sizes,
        size = size,
        compressed_size = compressed_size,
        segment_size = part_size,
        segment_count = segment_count,
        segments = segments,
        stored = false,
        encoded = {},
        memory = compressed_size + BUNDLE_OVERHEAD + count * BUNDLE_FILE_OVERHEAD,
        used = dreamwork_getUpTime()
    }

    dreamwork.Logger:debug( "Transport bundle %s: %d file(s), %d -> %d bytes, %d segment(s), made in %.2f s.", bundle.id, count, size, compressed_size, segment_count, dreamwork_getUpTime() - started )

    return bundle
end

--- Returns the key of the bundle of the files with the current settings.
---
---@param hashes string[] The hashes of the files, sorted, without duplicates.
---@param count integer
---@return string key
local function bundle_key( hashes, count )
    -- the bundles of `static` are in files, the others are in memory
    return SHA1_digest( string_format( "%d|%d|%s|", BUNDLE_VERSION, segment_size.value, active_transport == "static" and "files" or "memory" ) .. table_concat( hashes, ",", 1, count ), true )
end

--- Returns the hashes of the files of the ready channels, sorted, without duplicates.
---
---@return string[] hashes
---@return integer count
local function ready_hashes()
    ---@type string[]
    local hashes = {}
    local count = 0

    ---@type table<string, boolean>
    local seen = {}

    for _, data in raw_pairs( channel_data ) do
        if data.ready and not data.released then
            for _, file in raw_pairs( data.files ) do
                local hash = file.hash
                if not seen[ hash ] then
                    seen[ hash ] = true
                    count = count + 1
                    hashes[ count ] = hash
                end
            end
        end
    end

    table_sort( hashes )
    return hashes, count
end

--- Returns the bundle of the files, made once for the same files and settings.
---
---@param key string The key of the bundle, see `bundle_key`.
---@param hashes string[] The hashes of the files, sorted, without duplicates, all known.
---@param count integer
---@return dreamwork.transport.Bundle | nil bundle The bundle, `nil` if it could not be made.
---@async
local function get_bundle( key, hashes, count )
    local bundle = bundles_by_key[ key ]
    if bundle ~= nil then
        bundle.used = dreamwork_getUpTime()
        return bundle
    end

    local future = building[ key ]
    if future ~= nil then
        return future:await()
    end

    future = Future()
    building[ key ] = future

    local success, result = pcall( build_bundle, key, hashes, count )

    -- the files are written before the clients get the name of the bundle
    if success and active_transport == "static" then
        local stored, message = pcall( store_segments, result )
        if not stored then
            delete_segments( result )
            ---@diagnostic disable-next-line: cast-local-type
            success, result = false, message
        end
    end

    building[ key ] = nil

    if not success then
        dreamwork.Logger:error( "Transport bundle of %d file(s) failed: %s", count, result )
        future:setResult( nil )
        return nil
    end

    ---@cast result dreamwork.transport.Bundle

    bundles_by_key[ key ] = result
    bundles_by_id[ result.id ] = result
    bundle_memory = bundle_memory + result.memory
    trim_bundles( result )

    future:setResult( result )
    return result
end

--- Makes the bundle of all ready files, the one every new client asks for.
---
--- A bundle that could not be made lets new clients in anyway, they would wait forever otherwise.
---
---@async
local function prepare_bundle()
    local prepared = packages_revision

    local hashes, count = ready_hashes()
    if count ~= 0 then
        local key = bundle_key( hashes, count )
        prepared_key = key
        get_bundle( key, hashes, count )
    end

    if prepared > prepared_revision then
        prepared_revision = prepared
    end
end

--- The uptime of the last cleanup of the bundles.
local last_cleanup = dreamwork_getUpTime()

-- every `dreamwork_gc_interval` the bundles not used since the last time are dropped,
-- the downloads use their bundles with every segment and the bundle of all ready files waits for new clients
dreamwork_cleanup.attachCache( "dreamwork.transport.bundles", function()
    local previous = last_cleanup
    last_cleanup = dreamwork_getUpTime()

    local dropped = 0

    for key, bundle in raw_pairs( bundles_by_key ) do
        if key ~= prepared_key and bundle.used < previous then
            drop_bundle( bundle )
            dropped = dropped + 1
        end
    end

    if dropped ~= 0 then
        dreamwork.Logger:debug( "Transport dropped %d unused bundle(s).", dropped )
    end
end )

---@return dreamwork.transport.Channel | nil
local function packages_data()
    local packages = channels[ PACKAGES_CHANNEL ]
    if packages == nil then
        return nil
    end

    return channel_data[ packages ]
end

--- [SERVER]
---
--- Checks if new clients can download the package files right away: the packages channel is ready
--- and the bundle of all ready files was made after its last change.
---
--- With no package files there is nothing to wait for. `CheckPassword` rejects until this is true,
--- the other channels never delay joins.
---
---@return boolean is_prepared
---@nodiscard
function transport.isPrepared()
    local data = packages_data()
    if network == nil or data == nil or not data.ready then
        return false
    end

    if raw_next( data.files ) == nil then
        return true
    end

    return prepared_revision >= packages_revision
end

local function notify()
    update_scheduled = false

    if network == nil then
        return
    end

    futures_run( prepare_bundle )

    ---@type dreamwork.std.Client[]
    local targets = {}
    local target_count = 0

    -- every initialized client runs the transport, the ones that are still loading ask by themselves
    local clients, client_count = Client.getAll( true )

    for index = 1, client_count, 1 do
        local client = clients[ index ]
        if client.is_initialized then
            target_count = target_count + 1
            targets[ target_count ] = client
        end
    end

    if target_count == 0 then
        return
    end

    network:send( "\5" --[[ OPCODE_UPDATE ]] .. UpdateMessage:encode( { revision = revision } ), targets )
end

--- Changes come in batches (a package with its dependencies), the clients are told once.
---
---@param data dreamwork.transport.Channel
local function changed( data )
    revision = (revision + 1) % 0x100000000
    transport.Revision = revision

    if data.name == PACKAGES_CHANNEL then
        packages_revision = packages_revision + 1
    end

    if not update_scheduled then
        update_scheduled = true
        setTimeout( notify, 0.5 )
    end
end

---@param self dreamwork.std.net.FileSet
local function release_channel( self )
    local data = channel_data[ self ]
    if data == nil or data.released then
        return
    end

    -- not ready first, so the files go without another change
    local was_ready = data.ready
    data.ready = false

    self:clear()
    data.released = true

    if channels[ data.name ] == self then
        channels[ data.name ] = nil
    end

    if was_ready then
        changed( data )
    end
end

---@param name string The name of the channel, unique on the server, the same on the clients.
---@protected
function FileSet:__init( name )
    local owner = sandbox_owner( 2 )
    if owner ~= nil then
        name = sandbox_prefix( owner, name )
        sandbox_claim( owner, self, release_channel )
    end

    channels[ name ] = self

    channel_data[ self ] = {
        name = name,
        files = {},
        ready = false
    }
end

--- [SERVER]
---
--- Adds the file, a file with the same name is replaced, the same content again changes nothing.
---
--- Does nothing once the package that made the channel unloaded.
---
---@param name string The name of the file, must not contain `\0`.
---@param content string The content of the file.
function FileSet:addFile( name, content )
    local data = channel_data[ self ]
    if data.released then
        return
    end

    local files = data.files
    local hash = SHA1_digest( content, true )

    local previous = files[ name ]
    if previous ~= nil then
        if previous.hash == hash then
            return
        end

        release_file( previous )
    end

    ---@type dreamwork.transport.File
    local file = {
        name = name,
        content = content,
        hash = hash,
        size = #content
    }

    files[ name ] = file
    reference_file( file )

    if data.ready then
        changed( data )
    end
end

--- [SERVER]
---
--- Removes the file.
---
---@param name string The name of the file.
---@return boolean removed `true` if the file existed, `false` once the package that made the channel unloaded.
function FileSet:delFile( name )
    local data = channel_data[ self ]
    if data.released then
        return false
    end

    local files = data.files

    local file = files[ name ]
    if file == nil then
        return false
    end

    files[ name ] = nil
    release_file( file )

    if data.ready then
        changed( data )
    end

    return true
end

--- [SERVER]
---
--- Removes all files.
---
function FileSet:clear()
    local data = channel_data[ self ]
    if data == nil then
        return
    end

    local files = data.files
    if raw_next( files ) == nil then
        return
    end

    for name, file in raw_pairs( files ) do
        files[ name ] = nil
        release_file( file )
    end

    if data.ready then
        changed( data )
    end
end

--- [SERVER]
---
--- Marks the files as ready or not, the clients receive only the files of ready channels
--- and keep the files they have while the channel is not ready.
---
--- Does nothing once the package that made the channel unloaded.
---
---@param ready boolean `true` when the files are ready.
function FileSet:setReady( ready )
    local data = channel_data[ self ]
    if data.released then
        return
    end

    ready = ready == true

    if data.ready ~= ready then
        data.ready = ready
        changed( data )
    end
end

---@param current_network dreamwork.std.net.Message
---@param sender dreamwork.std.Client
local function send_manifest( current_network, sender )
    ---@type table[]
    local manifest_channels = {}
    local channel_count = 0

    -- the clients keep the files of the channels that are not ready
    for name, channel in raw_pairs( channels ) do
        local data = channel_data[ channel ]

        ---@type table[]
        local files = {}
        local file_count = 0

        if data.ready then
            for file_name, file in raw_pairs( data.files ) do
                file_count = file_count + 1
                files[ file_count ] = { name = file_name, hash = base16_decode( file.hash ), size = file.size }
            end
        end

        channel_count = channel_count + 1
        manifest_channels[ channel_count ] = { name = name, ready = data.ready, files = files }
    end

    current_network:send( "\2" --[[ OPCODE_MANIFEST ]] .. ManifestMessage:encode( {
        revision = revision,
        transport = TRANSPORT_IDS[ active_transport ],
        port = http_port.value,
        url = http_url.value,
        extension = active_transport == "static" and static_extension or ".bin",
        channels = manifest_channels
    } ), sender )
end

--- Tells the client about the bundle.
---
---@param current_network dreamwork.std.net.Message
---@param sender dreamwork.std.Client
---@param ticket integer
---@param bundle dreamwork.transport.Bundle | nil `nil` if there is no bundle for the client.
local function send_bundle_info( current_network, sender, ticket, bundle )
    local message = {
        ticket = ticket,
    }

    -- no `id` tells the client there is no bundle
    if bundle ~= nil then
        message.id = base16_decode( bundle.id )
        message.compressed_size = bundle.compressed_size
        message.segment_size = bundle.segment_size
        message.segment_count = bundle.segment_count

        -- the files are in the order of their hashes, the client sorts them the same way
        message.methods = bundle.methods
        message.sizes = bundle.sizes
    end

    current_network:send( "\4" --[[ OPCODE_BUNDLE_INFO ]] .. BundleInfoMessage:encode( message ), sender )
end

--- Checks if the client can make one more bundle that does not exist yet.
---
---@param peer dreamwork.transport.Peer
---@param size integer The bytes of the files of the bundle.
---@return boolean
local function take_build( peer, size )
    local now = dreamwork_getUpTime()
    if (now - peer.window) >= CLIENT_BUILD_WINDOW then
        peer.window = now
        peer.build_bytes = 0
    end

    local build_bytes = peer.build_bytes + math_max( size, CLIENT_BUILD_MIN_BYTES )

    -- the first bundle of a window is always made, the files can be larger than the limit
    if peer.build_bytes ~= 0 and build_bytes > CLIENT_BUILD_BYTES then
        return false
    end

    peer.build_bytes = build_bytes
    return true
end

--- Makes the bundle and tells the client about it.
---
---@param current_network dreamwork.std.net.Message
---@param sender dreamwork.std.Client
---@param peer dreamwork.transport.Peer
---@param ticket integer
---@param hashes string[]
---@param count integer
---@async
local function send_bundle( current_network, sender, peer, ticket, hashes, count )
    local bundle

    -- a file changed after the manifest was sent, the client gets the new one with the update
    local is_known = true
    local size = 0

    for index = 1, count, 1 do
        local file = files_by_hash[ hashes[ index ] ]
        if file == nil then
            is_known = false
            break
        end

        size = size + file.size
    end

    if is_known then
        local key = bundle_key( hashes, count )

        -- every set of files is a new bundle, so a client cannot keep the server compressing
        if bundles_by_key[ key ] ~= nil or building[ key ] ~= nil or take_build( peer, size ) then
            bundle = get_bundle( key, hashes, count )
        else
            dreamwork.Logger:warn( "Transport refused a bundle of %d file(s) to '%s' [%d], too many bytes bundled in %d s.", count, sender.name or "unknown", sender.user_id, CLIENT_BUILD_WINDOW )
        end
    end

    peer.building = false

    if sender.is_connected then
        send_bundle_info( current_network, sender, ticket, bundle )
    end
end

---@param current_network dreamwork.std.net.Message
---@param sender dreamwork.std.Client
---@param reader dreamwork.std.BinaryReader
local function receive_bundle( current_network, sender, reader )
    local message = BundleMessage:decode( reader:read() )
    local ticket = message.ticket

    -- one bundle at a time, a client asks for the next one only after the answer
    local peer = get_peer( sender )
    if peer.building then
        send_bundle_info( current_network, sender, ticket, nil )
        return
    end

    ---@type string[]
    local hashes = {}
    local count = 0

    ---@type table<string, boolean>
    local seen = {}

    local message_hashes = message.hashes

    for index = 1, #message_hashes, 1 do
        local hash = string_lower( base16_encode( message_hashes[ index ] ) )
        if not seen[ hash ] then
            seen[ hash ] = true
            count = count + 1
            hashes[ count ] = hash
        end
    end

    table_sort( hashes )

    peer.building = true

    futures_run( send_bundle, function( success, reason )
        if not success then
            peer.building = false
            dreamwork.Logger:error( "Transport bundle for '%s' [%d] failed: %s", sender.name or "unknown", sender.user_id, reason )
        end
    end, current_network, sender, peer, ticket, hashes, count )
end

---@param current_network dreamwork.std.net.Message
---@param sender dreamwork.std.Client
---@param reader dreamwork.std.BinaryReader
local function send_segments( current_network, sender, reader )
    local message = SegmentsMessage:decode( reader:read() )

    local raw_id = message.id
    local id = string_lower( base16_encode( raw_id ) )

    local segment_count = 1

    local bundle = bundles_by_id[ id ]
    if bundle ~= nil then
        bundle.used = dreamwork_getUpTime()
        segment_count = bundle.segment_count
    end

    local peer = get_peer( sender )

    -- an unknown bundle gets one answer that it is gone
    local indices = message.indices

    for position = 1, math_min( #indices, segment_count ), 1 do
        local index = indices[ position ]

        local segment

        if bundle ~= nil then
            segment = read_segment( bundle, index )
        end

        local size = segment == nil and 0 or #segment

        -- the client asks for more only as segments come, so more than that is not answered
        local queued = peer.queued
        if queued ~= 0 and queued + size > CLIENT_QUEUED_BYTES then
            break
        end

        peer.queued = queued + size

        -- no `data` tells the client the bundle is gone
        current_network:send( "\7" --[[ OPCODE_SEGMENT ]] .. SegmentMessage:encode( { id = raw_id, index = index, data = segment } ), sender, function()
            peer.queued = peer.queued - size
        end )
    end
end

---@param current_network dreamwork.std.net.Message
---@param reader dreamwork.std.BinaryReader
---@param sender dreamwork.std.Client | nil
local function receive( current_network, reader, sender )
    if sender == nil then return end

    local opcode = reader:readByte()
    if opcode == 1 --[[ OPCODE_REQUEST ]] then
        send_manifest( current_network, sender )
    elseif opcode == 3 --[[ OPCODE_BUNDLE ]] then
        receive_bundle( current_network, sender, reader )
    elseif opcode == 6 --[[ OPCODE_SEGMENTS ]] then
        send_segments( current_network, sender, reader )
    end
end

---@return dreamwork.std.http.Server
local function create_http_server()
    return http.Server( "dreamwork.transport" )
end

--- Starts the http server of the `http` transport.
---
---@return boolean success
local function start_http()
    if http.Server == nil then
        return false
    end

    local success, result = pcall( create_http_server )
    if not success then
        dreamwork.Logger:warn( "The 'http' transport cannot start: %s", result )
        return false
    end

    ---@cast result dreamwork.std.http.Server

    local is_whitelisted = http_whitelist.value

    -- every made bundle has its own name, so without the whitelist a CDN can keep the segments
    local cache_control = is_whitelisted and "private, no-store" or "public, max-age=31536000, immutable"

    result:get( "/dreamwork/transport/:segment", function( request, response )
        local id, index = string_match( request:getPathParam( "segment" ) or "", "^(%x+)%-(%d+)%.bin$" )

        local bundle, segment, segment_index
        if id ~= nil then
            bundle = bundles_by_id[ id ]
            if bundle ~= nil then
                segment_index = raw_tonumber( index, 10 )
                segment = bundle.segments[ segment_index ]
            end
        end

        if segment == nil then
            response:setHeader( "Cache-Control", "no-store" )
            response:send( 404, "Not Found" )
            return
        end

        ---@cast bundle dreamwork.transport.Bundle
        ---@cast segment_index integer

        bundle.used = dreamwork_getUpTime()

        -- HolyLib cuts the content at the first `\0`, so the segments go as base64
        local encoded = bundle.encoded[ segment_index ]
        if encoded == nil then
            encoded = base64_encode( segment )
            bundle.encoded[ segment_index ] = encoded

            bundle.memory = bundle.memory + #encoded

            -- a dropped bundle can still be answered, it is counted no more
            if bundles_by_id[ bundle.id ] == bundle then
                bundle_memory = bundle_memory + #encoded
                trim_bundles( bundle )
            end
        end

        response:setHeader( "Cache-Control", cache_control )
        response:send( 200, encoded, "text/plain" )
    end, is_whitelisted )

    -- monitors are not players, so it is never whitelisted, `503` until the files are ready
    result:get( "/dreamwork/health", function( _, response )
        local file_count = 0
        for _ in raw_pairs( files_by_hash ) do
            file_count = file_count + 1
        end

        local data = packages_data()
        local is_ready = data ~= nil and data.ready

        response:setHeader( "Cache-Control", "no-store" )

        response:send( is_ready and 200 or 503, json_serialize( {
            status = is_ready and "ok" or "starting",
            ready = is_ready,
            revision = revision,
            files = file_count,
            uptime = dreamwork_getUpTime()
        }, false ), "application/json" )
    end )

    result:start( "0.0.0.0", http_port.value )

    return true
end

--- Prepares the directory of the `static` transport, the files of unknown bundles are deleted.
---
---@return boolean success
local function start_static()
    if http_url.value == "" then
        dreamwork.Logger:warn( "The 'static' transport needs 'dreamwork_transport_http_url', the URL the web server serves '%s' at.", STATIC_DIRECTORY )
        return false
    end

    local success, message = pcall( vfs_createDirectory, STATIC_DIRECTORY )
    if not success then
        dreamwork.Logger:warn( "The 'static' transport cannot create '%s': %s", STATIC_DIRECTORY, message )
        return false
    end

    static_extension = vfs_isAllowedExtension( STATIC_DIRECTORY, "bin" ) and ".bin" or ".dat"

    local names, name_count = vfs_search( STATIC_DIRECTORY, "*" )

    -- the bundles of the previous instance stay, the clients can be downloading them
    for index = 1, name_count, 1 do
        local name = names[ index ]
        local id = string_match( name, "^(%x+)%-%d+%.%w+$" )

        local bundle = id ~= nil and bundles_by_id[ id ] or nil
        if bundle == nil or not bundle.stored or string_sub( name, - #static_extension ) ~= static_extension then
            pcall( vfs_deleteFile, STATIC_DIRECTORY .. "/" .. name, true )
        end
    end

    return true
end

--- [SERVER]
---
--- Starts the transport, called by the package manager.
---
---@diagnostic disable-next-line: duplicate-set-field
function transport.startup()
    if network ~= nil then
        return
    end

    transport.Started = true

    network = NetworkClass( "dreamwork.transport", true )
    network:clear()
    network:attach( receive )

    -- the server of the previous instance still listens on the port
    local HTTPServer = http.Server
    if HTTPServer ~= nil then
        local success, previous = pcall( HTTPServer.findByName, "dreamwork.transport" )
        if success and previous ~= nil then
            previous:destroy()
        end
    end

    local name = TypeVariable.value
    if name == "http" and start_http() then
        active_transport = "http"
        dreamwork.Logger:info( "The 'http' transport is listening on port %d.", http_port.value )
    elseif name == "static" and start_static() then
        active_transport = "static"
        dreamwork.Logger:info( "The 'static' transport writes the segments to '%s' as '*%s', served at '%s'.", STATIC_DIRECTORY, static_extension, http_url.value )
    elseif name ~= "network" then
        if name ~= "http" and name ~= "static" then
            dreamwork.Logger:warn( "Unknown transport '%s', falling back to 'network'.", name )
        end

        TypeVariable:revert()
    end

    -- a reloaded transport has the files ready already
    futures_run( prepare_bundle )

    -- a client that joins earlier would wait in the loading screen for the files
    engine_hook.catch( "CheckPassword", "modules.transport", function()
        if not transport.isPrepared() then
            return false, string_format( "%s : The server is preparing its files, try again in a few seconds.", dreamwork.Prefix )
        end
    end )
end
