---@class dreamwork
local dreamwork = dreamwork
local dreamwork_getUpTime = dreamwork.getUpTime

local dreamwork_engine = dreamwork.engine
local engine_hook = dreamwork_engine.hook

local dreamwork_exceptions = dreamwork.exceptions
local exceptions_call = dreamwork_exceptions.call

local vfs = dreamwork.vfs
local vfs_size = vfs.size
local vfs_search = vfs.search
local vfs_isFile = vfs.isFile
local vfs_readFile = vfs.readFile
local vfs_writeFile = vfs.writeFile
local vfs_deleteFile = vfs.deleteFile

local dreamwork_sandbox = dreamwork.sandbox
local sandbox_owner = dreamwork_sandbox.owner
local sandbox_claim = dreamwork_sandbox.claim
local sandbox_prefix = dreamwork_sandbox.prefix

---@class dreamwork.transport
local transport = dreamwork.transport

local channels = transport.Channels
local channel_data = transport.ChannelData

local HTTPThreads = transport.HTTPThreads

local TICK_BUDGET = transport.TickBudget
local STREAM_SLICE = transport.StreamSlice

local Messages = transport.Messages
local ManifestMessage = Messages.Manifest

local BundleMessage = Messages.Bundle
local BundleInfoMessage = Messages.BundleInfo

local UpdateMessage = Messages.Update

local SegmentMessage = Messages.Segment
local SegmentsMessage = Messages.Segments


---@class dreamwork.std
local std = dreamwork.std

local Client = std.Client

local raw = std.raw
local raw_next = raw.next
local raw_pairs = raw.pairs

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
local math_floor = math.floor

local futures = std.futures
local futures_run = futures.run
local futures_pause = futures.pause
local futures_wakeup = futures.wakeup
local futures_pending = futures.pending

local coroutine = std.coroutine
local coroutine_running = coroutine.running

local console = std.console
local console_Variable = console.Variable

local codec = std.codec
local crypto = std.crypto
local compress = std.compress

local crypto_SHA1 = crypto.SHA1
local SHA1_digest = crypto_SHA1.digest

local CRC32 = std.checksum.CRC32
local CRC32_digest = CRC32.digest

local time = std.time
local time_now = time.now

local base16 = codec.base16
local base16_encode = base16.encode
local base16_decode = base16.decode

local base64 = codec.base64
local base64_decode = base64.decode

local gzip = compress.gzip
local deflate = compress.deflate

local lzma = compress.lzma
local lzma_decompress = lzma.decompress

local http = std.http
local http_request = http.client.request

local server = std.server

local ipv4 = std.ipv4
local ipv4_toString = ipv4.toString

local pcall = std.pcall
local setTimeout = std.setTimeout
local clearTimeout = std.clearTimeout

local Event = std.Event
local FileSet = std.net.FileSet
local NetworkClass = std.net.Message


---@class dreamwork.std.net.FileSet
local FileSet = FileSet.__base

--- The transports by their numbers in `OPCODE_MANIFEST`.
---
---@type table<integer, string>
local TRANSPORT_NAMES = {
    [ 0 ] = "network",
    [ 1 ] = "http",
    [ 2 ] = "static"
}

--- The directory of downloaded files on the client.
---
---@type string
local CACHE_DIRECTORY = "/garrysmod/data/dreamwork/cache/transport/client"

local COMPRESSION_NAMES = {
    [ 0 ] = "none",
    [ 1 ] = "lzma",
    [ 2 ] = "deflate",
    [ 3 ] = "gzip"
}

--- The received files of the channels by their names, kept for the channels made later.
---
---@type table<string, table<string, dreamwork.transport.File>>
local received_files = transport.ReceivedFiles or {}
transport.ReceivedFiles = received_files

---@param self dreamwork.std.net.FileSet
local function release_channel( self )
    local data = channel_data[ self ]
    if data == nil then
        return
    end

    data.files = {}
    data.ready = false

    if channels[ data.name ] == self then
        channels[ data.name ] = nil
    end
end

---@param name string The name of the channel, the same as on the server.
---@protected
---@diagnostic disable-next-line: duplicate-set-field
function FileSet:__init( name )
    local owner = sandbox_owner( 2 )
    if owner ~= nil then
        name = sandbox_prefix( owner, name )
        sandbox_claim( owner, self, release_channel )
    end

    channels[ name ] = self

    local files = received_files[ name ]

    channel_data[ self ] = {
        name = name,
        files = files or {},
        ready = files ~= nil,
        Updated = Event( "net.FileSet.Updated" ),
        Received = Event( "net.FileSet.Received" )
    }
end

---@type dreamwork.std.Event
local Receiving = transport.Receiving or Event( "transport.Receiving" )
transport.Receiving = Receiving

---@type dreamwork.std.Event
local Progress = transport.Progress or Event( "transport.Progress" )
transport.Progress = Progress

---@type dreamwork.std.Event
local Received = transport.Received or Event( "transport.Received" )
transport.Received = Received

--- The time to wait for the server to make the bundle, in seconds.
local BUNDLE_TIMEOUT = 300

--- The time without new segments from the network before it is given up, in seconds.
local STALL_TIMEOUT = 60

--- The http transport is given up after this many failed segments in a row.
local MAX_HTTP_FAILURES = 3

--- The bytes of segments asked over the network at once (at least one segment), more are asked as they come,
--- so other messages and the next download do not wait behind the whole bundle.
local NETWORK_WINDOW = 0x200000

--- The bytes of all files being downloaded.
local progress_total = 0

---@class dreamwork.transport.ManifestEntry
---@field channel string The name of the channel of the file.
---@field name string
---@field hash string
---@field size integer

--- The files of a ready channel, or a channel that is not ready without them.
---
---@class dreamwork.transport.ManifestChannel
---@field name string
---@field ready boolean
---@field entries dreamwork.transport.ManifestEntry[]
---@field entry_count integer

---@class dreamwork.transport.Manifest
---@field revision integer
---@field transport string
---@field port integer
---@field url string
---@field extension string The extension of the segment urls of `http` and `static`.
---@field channels dreamwork.transport.ManifestChannel[]
---@field channel_count integer

--- [CLIENT]
---
--- The bundle being downloaded.
---
---@class dreamwork.transport.Download
---@field ticket integer The number of the bundle request, answers to older requests are ignored.
---@field thread thread | nil The coroutine waiting for the download, `nil` once woken up.
---@field id string | nil The name of the bundle, `""` if the server has none, `nil` until the server answers.
---@field compressed_size integer
---@field segment_size integer
---@field segment_count integer
---@field file_count integer
---@field methods dreamwork.transport.Compression[] The compressions of the files, in the order of their hashes.
---@field sizes integer[] The compressed sizes of the files, in the order of their hashes.
---@field segments table<integer, string> The received segments.
---@field received integer The number of received segments.
---@field done_bytes integer The bytes of the received segments.
---@field reported_bytes integer The bytes of the last progress report.
---@field is_lost boolean `true` if the server has no bundle anymore.
---@field used_network boolean `true` if any segment came over the network.
---@field next_index integer The next segment for the http workers.
---@field workers integer The number of running http workers.
---@field is_fetching boolean `true` while the http workers are waited for.
---@field http_failures integer The failed http segments in a row.
---@field failed integer[] The segments that the http workers failed.
---@field failed_count integer
---@field requested table<integer, boolean> The segments asked over the network and not received yet.
---@field waiting integer The number of `requested` segments.
---@field queue integer[] The segments to ask over the network.
---@field queue_count integer
---@field queue_position integer The next segment of `queue` to ask.

---@type dreamwork.std.net.Message | nil
local network

--- The revision of the applied manifest, `-1` before the first one.
local applied_revision = -1

--- The manifest that arrived while the previous one was applied.
---
---@type dreamwork.transport.Manifest | nil
local pending_manifest

local is_applying = false

--- The number of the last bundle request, continued by a reloaded transport,
--- so the downloads of the previous instance never take the answers to the new one.
local last_ticket = transport.Ticket or 0

--- The bundle the segments go to.
---
---@type dreamwork.transport.Download | nil
local current_download

--- Counts the file as downloaded (or not) and tells about it.
---
---@param entry dreamwork.transport.ManifestEntry
---@param transport_name string
---@param success boolean
local function file_done( entry, transport_name, success )
    Received:call( entry, transport_name, success )

    local channel = channels[ entry.channel ]
    if channel ~= nil then
        channel_data[ channel ].Received:call( entry, transport_name, success )
    end
end

--- Tells about the progress, the compressed bytes are scaled to the size of the files.
---
---@param download dreamwork.transport.Download
---@param done_bytes integer
local function report_progress( download, done_bytes )
    -- the partial bytes of a network message count its header too, so the progress never goes back
    local compressed_size = download.compressed_size
    if compressed_size ~= 0 and progress_total ~= 0 and done_bytes > download.reported_bytes then
        download.reported_bytes = done_bytes
        Progress:call( math_min( math_floor( progress_total * (done_bytes / compressed_size) ), progress_total ), progress_total )
    end
end

--- Waits until `wake` or the timeout.
---
---@param download dreamwork.transport.Download
---@param seconds number
---@async
local function wait( download, seconds )
    local co = coroutine_running()
    ---@cast co thread

    download.thread = co

    local timeout_id = setTimeout( function()
        if download.thread == co then
            download.thread = nil
            futures_wakeup( co )
        end
    end, seconds )

    futures_pending()

    download.thread = nil
    clearTimeout( timeout_id )
end

---@param download dreamwork.transport.Download
local function wake( download )
    local co = download.thread
    if co ~= nil then
        download.thread = nil
        futures_wakeup( co )
    end
end

---@type dreamwork.std.console.Variable<integer>
local cache_lifetime = console_Variable( {
    name = dreamwork.selectVariableName( "transport_cache_lifetime" ),
    description = "The number of days the files downloaded from servers are kept for since their last use, '0' keeps them forever.",
    type = "integer",
    default = 30,
    min = 0,
    max = 3650,
    archive = true,
    hidden = true
} )

---@type dreamwork.std.console.Variable<integer>
local cache_size = console_Variable( {
    name = dreamwork.selectVariableName( "transport_cache_size" ),
    description = "The size of all files downloaded from servers in MiB, the least recently used ones are deleted first, '0' does not limit it.",
    type = "integer",
    default = 2048,
    min = 0,
    max = 1048576,
    archive = true,
    hidden = true
} )

local dreamwork_storage = dreamwork.storage
local storage_transport = dreamwork_storage.transport

--- The start of this session, the cleanup never deletes the files used since.
local session_start = transport.SessionStart or time_now( "ms", false )
transport.SessionStart = session_start

---@param hash string
---@return string
local function cache_path( hash )
    return CACHE_DIRECTORY .. "/" .. hash .. ".dat"
end

--- Deletes the cached file and its record.
---
---@param hash string
local function drop_cache( hash )
    pcall( vfs_deleteFile, cache_path( hash ), true )
    exceptions_call( storage_transport.delete, hash )
end

--- Writes the downloaded file into the cache.
---
---@param hash string
---@param content string
---@async
local function write_cache( hash, content )
    if exceptions_call( vfs_writeFile, cache_path( hash ), content ) then
        exceptions_call( storage_transport.write, hash, #content, CRC32_digest( content ) )
    end
end

--- Returns the cached file, checked by its size and CRC-32, and marks it as used.
---
---@param entry dreamwork.transport.ManifestEntry
---@return dreamwork.transport.File | nil
---@async
local function read_cache( entry )
    local hash = entry.hash

    local file_path = cache_path( hash )
    if not vfs_isFile( file_path ) then
        return nil
    end

    if vfs_size( file_path ) ~= entry.size then
        drop_cache( hash )
        return nil
    end

    local success, content = pcall( vfs_readFile, file_path )
    if not success or #content ~= entry.size then
        return nil
    end

    local record = storage_transport.read( hash )
    if record == nil then
        -- cached before the records existed, checked once with its hash
        if SHA1_digest( content, true ) ~= hash then
            drop_cache( hash )
            return nil
        end

        exceptions_call( storage_transport.write, hash, entry.size, CRC32_digest( content ) )
    elseif record.size ~= entry.size or CRC32_digest( content ) ~= record.checksum then
        dreamwork.Logger:warn( "Transport cache of '%s' is damaged, it is downloaded again.", entry.name )
        drop_cache( hash )
        return nil
    else
        exceptions_call( storage_transport.touch, hash )
    end

    ---@type dreamwork.transport.File
    return {
        name = entry.name,
        content = content,
        hash = entry.hash,
        size = entry.size
    }
end

--- Returns the base URL of the segments, `nil` if the server cannot be reached over http.
---
---@param manifest dreamwork.transport.Manifest
---@return string | nil
local function http_base( manifest )
    local url = manifest.url
    if url ~= "" then
        if string_sub( url, -1 ) ~= "/" then
            url = url .. "/"
        end

        return url
    end

    -- the web server of `static` has no default address
    if manifest.transport == "static" then
        return nil
    end

    return string_format( "http://%s:%d/dreamwork/transport/", ipv4_toString( server.ipv4 ), manifest.port )
end

---@param download dreamwork.transport.Download
---@param index integer
---@return integer
local function segment_length( download, index )
    if index < download.segment_count then
        return download.segment_size
    end

    return download.compressed_size - (download.segment_count - 1) * download.segment_size
end

--- Asks the server for the next queued segments, up to `NETWORK_WINDOW` bytes at once.
---
---@param download dreamwork.transport.Download
local function request_segments( download )
    local current_network = network
    if current_network == nil or download.is_lost then
        return
    end

    ---@type integer[]
    local indices = {}
    local count = 0

    local queue, queue_count = download.queue, download.queue_count
    local position = download.queue_position

    local requested, segments = download.requested, download.segments
    local free = math_max( 1, math_floor( NETWORK_WINDOW / download.segment_size ) ) - download.waiting

    while count < free and position <= queue_count do
        local index = queue[ position ]
        position = position + 1

        -- the http workers that outlived their timeout can still bring segments
        if segments[ index ] == nil then
            requested[ index ] = true

            count = count + 1
            indices[ count ] = index
        end
    end

    download.queue_position = position

    if count == 0 then
        return
    end

    download.waiting = download.waiting + count

    current_network:send( "\6" --[[ OPCODE_SEGMENTS ]] .. SegmentsMessage:encode( { id = base16_decode( download.id ), indices = indices } ) )
end

--- Keeps the segment and tells about the progress.
---
---@param download dreamwork.transport.Download
---@param index integer
---@param data string
local function add_segment( download, index, data )
    download.segments[ index ] = data

    download.received = download.received + 1
    download.done_bytes = download.done_bytes + #data
    report_progress( download, download.done_bytes )
end

--- Keeps the segment, asks for more segments over the network and wakes the download once they all came.
---
---@param download dreamwork.transport.Download
---@param index integer
---@param data string
local function store_segment( download, index, data )
    local requested = download.requested

    local is_requested = requested[ index ] == true
    if is_requested then
        requested[ index ] = nil
        download.waiting = download.waiting - 1
    end

    -- a late http segment can come before or after it was asked over the network
    if download.segments[ index ] == nil then
        add_segment( download, index, data )
    end

    if is_requested then
        request_segments( download )

        if download.waiting == 0 then
            wake( download )
        end
    end
end

--- Downloads segments over http until there are none left.
---
---@param download dreamwork.transport.Download
---@param base string
---@param is_static boolean `true` if the segments are the files of the `static` transport, sent as they are, not in base64.
---@param extension string The extension of the segment urls.
---@async
local function http_worker( download, base, is_static, extension )
    local prefix = base .. download.id .. "-"

    ::segment_fetcher::

    local index = download.next_index
    if index <= download.segment_count and download.http_failures < MAX_HTTP_FAILURES then
        download.next_index = index + 1

        local request_future = http_request( {
            method = "GET",
            url = prefix .. index .. extension,
            timeout = 120
        } )

        local success, response = pcall( request_future.await, request_future )

        ---@diagnostic disable-next-line: cast-type-mismatch
        ---@cast response dreamwork.std.http.Response

        ---@type string | nil
        local data

        if success and response.status == 200 then
            ---@type string | nil
            local content = response.body

            if not is_static then
                local decoded
                decoded, content = pcall( base64_decode, content )
                if not decoded then
                    content = nil
                end
            end

            if content ~= nil and #content == segment_length( download, index ) then
                data = content
            end
        end

        if data == nil then
            download.http_failures = download.http_failures + 1

            local failed_count = download.failed_count + 1
            download.failed[ failed_count ] = index
            download.failed_count = failed_count
        else
            download.http_failures = 0
            store_segment( download, index, data )
        end

        goto segment_fetcher
    end

    local workers = download.workers - 1
    download.workers = workers

    if workers == 0 and download.is_fetching then
        wake( download )
    end
end

--- Downloads the segments over http, `dreamwork_transport_http_threads` at once.
---
---@param download dreamwork.transport.Download
---@param base string
---@param is_static boolean
---@param extension string
---@async
local function download_http( download, base, is_static, extension )
    local worker_count = math_min( HTTPThreads.value, download.segment_count )

    download.next_index = 1
    download.workers = worker_count
    download.is_fetching = true

    for _ = 1, worker_count, 1 do
        futures_run( http_worker, nil, download, base, is_static, extension )
    end

    -- the requests time out by themselves, the timeout here is the last resort
    if download.workers ~= 0 then
        wait( download, 120 * math_ceil( download.segment_count / worker_count ) + STALL_TIMEOUT )
    end

    -- the workers that are still running after the timeout leave their segments to the network
    download.next_index = download.segment_count + 1
    download.is_fetching = false
end

--- Downloads the missing segments over the network.
---
---@param download dreamwork.transport.Download
---@async
local function download_network( download )
    if network == nil then
        return
    end

    local queue = download.queue
    local count = 0

    local segments = download.segments

    for index = 1, download.segment_count, 1 do
        if segments[ index ] == nil then
            count = count + 1
            queue[ count ] = index
        end
    end

    if count == 0 then
        return
    end

    download.queue_count = count
    download.queue_position = 1
    download.used_network = true

    request_segments( download )

    if download.waiting == 0 then
        return
    end

    -- the network gives up on stalled transfers, here it is given up when nothing comes for a while
    ::segment_waiter::

    local received = download.received
    wait( download, STALL_TIMEOUT )

    if download.waiting ~= 0 and not download.is_lost and download.received ~= received then
        goto segment_waiter
    end
end

--- Decompresses a file of the bundle.
---
---@param compression dreamwork.transport.Compression
---@param data string
---@return string | nil content `nil` if the file cannot be decompressed.
---@async
local function decompress_file( compression, data )
    if compression == 0 --[[ none ]] then
        return data
    end

    if compression == 1 --[[ lzma ]] then
        local success, content = pcall( lzma_decompress, data )
        if success then
            return content
        end

        return nil
    end

    local decompressor
    if compression == 2 --[[ deflate ]] then
        decompressor = deflate.Decompressor()
    elseif compression == 3 --[[ gzip ]] then
        decompressor = gzip.Decompressor()
    else
        return nil
    end

    -- large files are decompressed a part every tick
    local started = dreamwork_getUpTime()

    for position = 1, #data, STREAM_SLICE do
        if not pcall( decompressor.update, decompressor, string_sub( data, position, position + (STREAM_SLICE - 1) ) ) then
            return nil
        end

        started = futures_pause( started, TICK_BUDGET )
    end

    local success, content = pcall( decompressor.flush, decompressor )
    if success then
        return content
    end

    return nil
end

--- Downloads the bundle of the files and keeps the files in the cache.
---
---@param manifest dreamwork.transport.Manifest
---@param hashes string[] The hashes of the files, sorted, without duplicates.
---@param count integer
---@param entries_by_hash table<string, dreamwork.transport.ManifestEntry[]>
---@param files_by_channel table<string, table<string, dreamwork.transport.File>>
---@async
local function download_bundle( manifest, hashes, count, entries_by_hash, files_by_channel )
    local current_network = network

    last_ticket = (last_ticket + 1) % 0x100000000
    transport.Ticket = last_ticket

    local ticket = last_ticket

    ---@type dreamwork.transport.Download
    local download = {
        ticket = ticket,
        compressed_size = 0,
        segment_size = 0,
        segment_count = 0,
        file_count = 0,
        methods = {},
        sizes = {},
        segments = {},
        received = 0,
        done_bytes = 0,
        reported_bytes = 0,
        is_lost = false,
        used_network = false,
        next_index = 1,
        workers = 0,
        is_fetching = false,
        http_failures = 0,
        failed = {},
        failed_count = 0,
        requested = {},
        waiting = 0,
        queue = {},
        queue_count = 0,
        queue_position = 1
    }

    ---@type string | nil
    local data

    if current_network ~= nil then
        current_download = download

        ---@type string[]
        local raw_hashes = {}

        for index = 1, count, 1 do
            raw_hashes[ index ] = base16_decode( hashes[ index ] )
        end

        current_network:send( "\3" --[[ OPCODE_BUNDLE ]] .. BundleMessage:encode( { ticket = ticket, hashes = raw_hashes } ) )

        wait( download, BUNDLE_TIMEOUT )

        local id = download.id

        if id == nil or id == "" then
            dreamwork.Logger:error( "Transport did not get the bundle of %d file(s) from the server.", count )
        elseif download.file_count ~= count then
            dreamwork.Logger:error( "Transport got the bundle '%s' of %d file(s), expected %d.", id, download.file_count, count )
        else
            local transport_name = manifest.transport
            if (transport_name == "http" or transport_name == "static") and download.segment_count ~= 0 then
                local base = http_base( manifest )
                if base ~= nil then
                    download_http( download, base, transport_name == "static", manifest.extension )
                end
            end

            download_network( download )

            if download.received == download.segment_count then
                data = table_concat( download.segments, "", 1, download.segment_count )
                download.segments = {}

                if #data ~= download.compressed_size then
                    dreamwork.Logger:error( "Transport received the bundle '%s' of %d bytes, expected %d.", id, #data, download.compressed_size )
                    data = nil
                end
            else
                dreamwork.Logger:error( "Transport failed to receive the bundle '%s' (%d of %d segment(s)).", id, download.received, download.segment_count )
            end
        end

        if current_download == download then
            current_download = nil
        end
    end

    local transport_name = download.used_network and "network" or manifest.transport
    local methods, sizes = download.methods, download.sizes
    local position = 1

    local started = dreamwork_getUpTime()

    for index = 1, count, 1 do
        local hash = hashes[ index ]
        local entries = entries_by_hash[ hash ]

        local size = entries[ 1 ].size
        local content

        -- every file is compressed alone, a damaged one fails alone
        if data ~= nil then
            local compressed_size = sizes[ index ]

            content = decompress_file( methods[ index ], string_sub( data, position, position + (compressed_size - 1) ) )
            position = position + compressed_size

            if content ~= nil and #content == size and SHA1_digest( content, true ) == hash then
                write_cache( hash, content )
            else
                dreamwork.Logger:error( "Transport received damaged '%s' (%s).", entries[ 1 ].name, COMPRESSION_NAMES[ methods[ index ] ] or "unknown" )
                content = nil
            end

            started = futures_pause( started, TICK_BUDGET )
        end

        for entry_index = 1, #entries, 1 do
            local entry = entries[ entry_index ]

            if content ~= nil then
                files_by_channel[ entry.channel ][ entry.name ] = {
                    name = entry.name,
                    content = content,
                    hash = hash,
                    size = size
                }
            end

            file_done( entry, transport_name, content ~= nil )
        end
    end
end

--- Deletes the cached files that are too old or over the size limit, and the files without a record
--- (cached before the records existed and not used since, or not written completely).
local function prune_cache()
    local hashes, hash_count = storage_transport.prune( session_start, cache_lifetime.value * 86400000, cache_size.value * 0x100000 )

    for index = 1, hash_count, 1 do
        pcall( vfs_deleteFile, cache_path( hashes[ index ] ), true )
    end

    local success, names, name_count = pcall( vfs_search, CACHE_DIRECTORY, "*.dat" )
    if not success then
        return
    end

    local orphan_count = 0

    for index = 1, name_count, 1 do
        local hash = string_match( names[ index ], "^(%x+)%.dat$" )
        if hash == nil or storage_transport.read( hash ) == nil then
            orphan_count = orphan_count + 1
            pcall( vfs_deleteFile, CACHE_DIRECTORY .. "/" .. names[ index ], true )
        end
    end

    if hash_count + orphan_count ~= 0 then
        dreamwork.Logger:debug( "Transport cache cleanup: %d old file(s) and %d file(s) without a record deleted.", hash_count, orphan_count )
    end
end

--- Checks if the file sets have the same names and contents.
---
---@param a table<string, dreamwork.transport.File>
---@param b table<string, dreamwork.transport.File>
---@return boolean
local function is_same_files( a, b )
    for name, file in raw_pairs( a ) do
        local other = b[ name ]
        if other == nil or other.hash ~= file.hash then
            return false
        end
    end

    for name in raw_pairs( b ) do
        if a[ name ] == nil then
            return false
        end
    end

    return true
end

--- Keeps the received files of the channel and tells about them if they changed or came first.
---
---@param name string
---@param files table<string, dreamwork.transport.File> | nil `nil` if the server has no such channel anymore.
local function update_channel( name, files )
    local previous = received_files[ name ]
    if previous ~= nil and files ~= nil and is_same_files( previous, files ) then
        return
    end

    received_files[ name ] = files

    local channel = channels[ name ]
    if channel == nil then
        return
    end

    local data = channel_data[ channel ]
    data.ready = files ~= nil

    if files == nil then
        -- the channel was removed from the server, its files are gone
        files = {}

        if previous == nil or raw_next( previous ) == nil then
            data.files = files
            return
        end
    end

    data.files = files
    data.Updated:call( files )
end

--- The delay before the files that failed to download are asked again, doubled on every failure.
local RETRY_DELAY_MIN = 5
local RETRY_DELAY_MAX = 120

local retry_delay = RETRY_DELAY_MIN

---@type integer | nil
local retry_timeout

local request

--- Asks the server for the files again later.
local function schedule_retry()
    if retry_timeout ~= nil then
        clearTimeout( retry_timeout )
    end

    retry_timeout = setTimeout( function()
        retry_timeout = nil
        request()
    end, retry_delay )

    retry_delay = math_min( retry_delay * 2, RETRY_DELAY_MAX )
end

---@param manifest dreamwork.transport.Manifest
---@async
local function apply_manifest( manifest )
    ---@type table<string, table<string, dreamwork.transport.File>>
    local files_by_channel = {}

    -- the received files are checked already, only the new ones are read from the cache

    ---@type table<string, dreamwork.transport.File>
    local known_files = {}

    for _, files in raw_pairs( received_files ) do
        for _, file in raw_pairs( files ) do
            known_files[ file.hash ] = file
        end
    end

    ---@type table<string, boolean>
    local listed = {}

    ---@type dreamwork.transport.ManifestEntry[]
    local missing = {}
    local missing_count = 0

    ---@type string[]
    local hashes = {}
    local hash_count = 0

    ---@type table<string, dreamwork.transport.ManifestEntry[]>
    local entries_by_hash = {}

    local total_bytes = 0
    local manifest_channels = manifest.channels

    for channel_index = 1, manifest.channel_count, 1 do
        local manifest_channel = manifest_channels[ channel_index ]
        listed[ manifest_channel.name ] = true

        if manifest_channel.ready then
            ---@type table<string, dreamwork.transport.File>
            local files = {}
            files_by_channel[ manifest_channel.name ] = files

            local entries = manifest_channel.entries

            for index = 1, manifest_channel.entry_count, 1 do
                local entry = entries[ index ]

                ---@type dreamwork.transport.File | nil
                local file = known_files[ entry.hash ]
                if file == nil then
                    file = read_cache( entry )
                elseif file.name ~= entry.name then
                    ---@type dreamwork.transport.File
                    file = {
                        name = entry.name,
                        content = file.content,
                        hash = file.hash,
                        size = file.size
                    }
                end

                if file == nil then
                    missing_count = missing_count + 1
                    missing[ missing_count ] = entry

                    -- files with the same content are downloaded once
                    local hash = entry.hash
                    local same = entries_by_hash[ hash ]
                    if same == nil then
                        entries_by_hash[ hash ] = { entry }

                        hash_count = hash_count + 1
                        hashes[ hash_count ] = hash

                        total_bytes = total_bytes + entry.size
                    else
                        same[ #same + 1 ] = entry
                    end
                else
                    files[ entry.name ] = file
                end
            end
        end
    end

    if missing_count ~= 0 then
        progress_total = total_bytes
        Receiving:call( missing, missing_count, total_bytes, manifest.transport )

        table_sort( hashes )
        download_bundle( manifest, hashes, hash_count, entries_by_hash, files_by_channel )
    end

    local failed_count = 0

    -- a channel without all its files keeps the files it had, the packages would unload otherwise
    for channel_index = 1, manifest.channel_count, 1 do
        local manifest_channel = manifest_channels[ channel_index ]
        if manifest_channel.ready then
            local name = manifest_channel.name
            local files = files_by_channel[ name ]

            local file_count = 0
            for _ in raw_pairs( files ) do
                file_count = file_count + 1
            end

            if file_count == manifest_channel.entry_count then
                exceptions_call( update_channel, name, files )
            else
                failed_count = failed_count + (manifest_channel.entry_count - file_count)
            end
        end
    end

    for name in raw_pairs( received_files ) do
        if not listed[ name ] then
            exceptions_call( update_channel, name, nil )
        end
    end

    if failed_count == 0 then
        applied_revision = manifest.revision
        retry_delay = RETRY_DELAY_MIN

        if retry_timeout ~= nil then
            clearTimeout( retry_timeout )
            retry_timeout = nil
        end
    else
        -- the revision is not applied, so the same manifest is taken again
        dreamwork.Logger:warn( "Transport failed to receive %d file(s), asking again in %d s.", failed_count, retry_delay )
        schedule_retry()
    end

    -- once a session, the files of this manifest are marked as used already
    if not transport.CachePruned then
        transport.CachePruned = true
        exceptions_call( prune_cache )
    end
end

---@param manifest dreamwork.transport.Manifest
local function apply( manifest )
    if is_applying then
        pending_manifest = manifest
        return
    end

    is_applying = true

    futures_run( apply_manifest, function()
        is_applying = false

        local next_manifest = pending_manifest
        if next_manifest ~= nil then
            pending_manifest = nil
            apply( next_manifest )
        end
    end, manifest )
end

function request()
    if network ~= nil then
        network:send( "\1" --[[ OPCODE_REQUEST ]] )
    end
end

---@param reader dreamwork.std.BinaryReader
local function receive_manifest( reader )
    local message = ManifestMessage:decode( reader:read() )

    local revision = message.revision
    if revision == applied_revision then
        return
    end

    local message_channels = message.channels
    local channel_count = #message_channels

    ---@type dreamwork.transport.ManifestChannel[]
    local manifest_channels = {}

    for channel_index = 1, channel_count, 1 do
        local message_channel = message_channels[ channel_index ]
        local name = message_channel.name

        local files = message_channel.files
        local count = #files

        ---@type dreamwork.transport.ManifestEntry[]
        local entries = {}

        for index = 1, count, 1 do
            local file = files[ index ]

            entries[ index ] = {
                channel = name,
                name = file.name,
                hash = string_lower( base16_encode( file.hash ) ),
                size = file.size
            }
        end

        manifest_channels[ channel_index ] = {
            name = name,
            ready = message_channel.ready,
            entries = entries,
            entry_count = count
        }
    end

    apply( {
        revision = revision,
        transport = TRANSPORT_NAMES[ message.transport ] or "network",
        port = message.port,
        url = message.url,
        extension = message.extension,
        channels = manifest_channels,
        channel_count = channel_count
    } )
end

---@param reader dreamwork.std.BinaryReader
local function receive_bundle_info( reader )
    local download = current_download
    if download == nil or download.id ~= nil then
        return
    end

    local message = BundleInfoMessage:decode( reader:read() )
    if message.ticket ~= download.ticket then
        return
    end

    local raw_id = message.id

    -- an empty id tells the download there is no bundle
    if raw_id == nil then
        download.id = ""
    else
        download.id = string_lower( base16_encode( raw_id ) )
        download.compressed_size = message.compressed_size
        download.segment_size = message.segment_size
        download.segment_count = message.segment_count

        local methods, sizes = message.methods, message.sizes
        download.file_count = math_min( #methods, #sizes )
        download.methods = methods
        download.sizes = sizes
    end

    wake( download )
end

---@param reader dreamwork.std.BinaryReader
local function receive_segment( reader )
    local download = current_download
    if download == nil then
        return
    end

    local message = SegmentMessage:decode( reader:read() )
    if string_lower( base16_encode( message.id ) ) ~= download.id then
        return
    end

    local data = message.data

    if data == nil then
        download.is_lost = true
        wake( download )
        return
    end

    local index = message.index

    if download.requested[ index ] and #data == segment_length( download, index ) then
        store_segment( download, index, data )
    end
end

---@param reader dreamwork.std.BinaryReader
local function receive( _, reader )
    local opcode = reader:readByte()
    if opcode == 2 --[[ OPCODE_MANIFEST ]] then
        receive_manifest( reader )
    elseif opcode == 4 --[[ OPCODE_BUNDLE_INFO ]] then
        receive_bundle_info( reader )
    elseif opcode == 7 --[[ OPCODE_SEGMENT ]] then
        receive_segment( reader )
    elseif opcode == 5 --[[ OPCODE_UPDATE ]] then
        if UpdateMessage:decode( reader:read() ).revision ~= applied_revision then
            request()
        end
    end
end

---@return dreamwork.std.net.Message
local function open_network()
    return NetworkClass( "dreamwork.transport", true )
end

--- Reports the progress of the segment being received over the network.
---
---@param _peer dreamwork.std.Client | nil
---@param is_outgoing boolean
---@param done_bytes integer
local function watch_progress( _, _peer, is_outgoing, done_bytes )
    local download = current_download
    if not is_outgoing and download ~= nil and download.waiting ~= 0 then
        report_progress( download, download.done_bytes + done_bytes )
    end
end

--- Opens the network and asks the server for the files.
local function connect()
    if network == nil then
        -- the server registers the network, the client can only open it
        local success, result = pcall( open_network )
        if not success then
            dreamwork.Logger:warn( "The server has no transport, packages from the server are not available." )
            return
        end

        ---@cast result dreamwork.std.net.Message

        network = result
        result.limit = 0x40000000

        result:clear()
        result:attach( receive )

        -- networks are kept by name, the watcher of a reloaded transport is replaced
        local previous_watcher = transport.Watcher
        if previous_watcher ~= nil then
            result:unwatch( previous_watcher )
        end

        transport.Watcher = watch_progress
        result:watch( watch_progress )
    end

    request()
end

--- [CLIENT]
---
--- Asks the server for the files once the client is initialized, called by the package manager.
---
---@diagnostic disable-next-line: duplicate-set-field
function transport.startup()
    transport.Started = true

    ---@param client dreamwork.std.Client
    engine_hook.catch( "dreamwork.client.initialized", "modules.transport.connect", function( client )
        if client:isLocal() then
            connect()
        end
    end )

    -- started after the initialization (reload)
    local client = Client.getLocal()
    if client ~= nil and client.is_initialized then
        connect()
    end
end
