---@class dreamwork
local dreamwork = dreamwork

local dreamwork_engine = dreamwork.engine

local vfs = dreamwork.vfs
local vfs_isFile = vfs.isFile
local vfs_readFile = vfs.readFile
local vfs_writeFile = vfs.writeFile
local vfs_deleteFile = vfs.deleteFile
local vfs_createDirectory = vfs.createDirectory

local dreamwork_getUpTime = dreamwork.getUpTime

local dreamwork_cleanup = dreamwork.cleanup
local cleanup_access = dreamwork_cleanup.access
local cleanup_registerCache = dreamwork_cleanup.registerCache

---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_pairs = raw.pairs

local string = std.string
local string_sub = string.sub
local string_format = string.format

local table = std.table
local table_concat = table.concat

local math = std.math
local math_floor = math.floor

local futures = std.futures
local futures_run = futures.run
local futures_pause = futures.pause

local console = std.console
local console_Variable = console.Variable

local crypto = std.crypto

local crypto_SHA1 = crypto.SHA1
local SHA1_digest = crypto_SHA1.digest

local checksum = std.checksum

local CRC32 = checksum.CRC32
local CRC32_digest = CRC32.digest

local compress = std.compress

local gzip = compress.gzip
local deflate = compress.deflate

local lzma = compress.lzma
local lzma_compress = lzma.compress

local Future = std.Future

local pcall = std.pcall

---@class dreamwork.transport
local transport = dreamwork.transport

local channel_data = transport.ChannelData

local TICK_BUDGET = transport.TickBudget
local STREAM_SLICE = transport.StreamSlice


---@type dreamwork.std.console.Variable<string>
local CompressionVariable = console_Variable( {
    name = dreamwork.selectVariableName( "transport_compression" ),
    description = "The compression of the files, each file is compressed once: 'auto' (the smallest of 'lzma' and 'deflate' on a sample, or 'none' if they do not help), 'lzma', 'deflate', 'gzip' or 'none'. Applies to the files compressed after the change.",
    default = "auto",
    archive = true,
    type = "string"
} )

--- The directory of the compressed files, kept for the next start of the server.
---
--- Not in the client cache, a listen server shares the data directory with its client.
local COMPRESSED_DIRECTORY = "/garrysmod/data/dreamwork/cache/transport/server"

--- The format of the compressed files: the header, the number of the compression as a byte, the CRC-32 of the data as a big endian uint32 and the data.
local COMPRESSED_HEADER = "DWT2"
local COMPRESSED_HEADER_SIZE = #COMPRESSED_HEADER + 1 + 4

--- Files up to this size are not compressed.
local MIN_COMPRESSED_SIZE = 128
--- `auto` compresses this many slices of this size from the bundle to pick the compression.
local SAMPLE_SLICE = 0x40000
local SAMPLE_SLICES = 4

--- `auto` keeps the bundle uncompressed unless the sample is at least 3% smaller.
local SAMPLE_GAIN = 0.97

--- Without HolyLib lzma runs on the main thread, larger bundles use deflate instead.
local LZMA_SYNC_LIMIT = 0x400000

local DEFLATE_LEVEL = 6
local LZMA_LEVEL = 5

---@type garrysmod.util
local glua_util = dreamwork_engine.requireLibrary( "util" )
local is_lzma_async = glua_util.AsyncCompress ~= nil

--- The files of all channels by their hashes, the same content in several channels is kept once.
---
---@type table<string, dreamwork.transport.File>
local files_by_hash = {}

--- The number of files of all channels with the hash.
---
---@type table<string, integer>
local hash_references = {}

---@alias dreamwork.transport.Compression
---| 0 # none
---| 1 # lzma
---| 2 # deflate
---| 3 # gzip

--- [SERVER]
---
--- The content of a file compressed for the bundles.
---
---@class dreamwork.transport.Compressed
---@field method dreamwork.transport.Compression The compression: `none`, `lzma`, `deflate` or `gzip`.
---@field data string The compressed content.

--- The compressed contents of the files by their hashes, every file is compressed once.
---
---@type table<string, dreamwork.transport.Compressed>
local compressed_by_hash = transport.Compressed or {}
transport.Compressed = compressed_by_hash

--- The files being compressed by their hashes, the futures give `dreamwork.transport.Compressed` or `nil`.
---
---@type table<string, dreamwork.std.Future>
local compressing = transport.Compressing or {}
transport.Compressing = compressing

--- Starts the compression of the file, defined with the compressor below.
---
---@type fun( hash: string ): dreamwork.std.Future
local request_compression

---@param file dreamwork.transport.File
local function reference_file( file )
    local hash = file.hash

    local count = hash_references[ hash ]
    if count == nil then
        hash_references[ hash ] = 1
        files_by_hash[ hash ] = file

        -- compressed in the background, the bundles only join the compressed files
        if request_compression ~= nil then
            request_compression( hash )
        end
    else
        hash_references[ hash ] = count + 1
    end
end

---@param file dreamwork.transport.File
local function release_file( file )
    local hash = file.hash

    local count = hash_references[ hash ] - 1
    if count == 0 then
        hash_references[ hash ] = nil
        files_by_hash[ hash ] = nil
        compressed_by_hash[ hash ] = nil
    else
        hash_references[ hash ] = count
    end
end

for _, data in raw_pairs( channel_data ) do
    for _, file in raw_pairs( data.files ) do
        -- the files of a transport with another hash get the hash of this one
        if #file.hash ~= 40 --[[ HASH_BYTES * 2 ]] then
            file.hash = SHA1_digest( file.content, true )
        end

        reference_file( file )
    end
end

for hash in raw_pairs( compressed_by_hash ) do
    if hash_references[ hash ] == nil then
        compressed_by_hash[ hash ] = nil
    end
end

--- Compresses the data with the stream compressor, a part every tick.
---
---@param compressor dreamwork.std.compress.deflate.Compressor
---@param data string
---@return string compressed_data
---@async
local function compress_stream( compressor, data )
    local started = dreamwork_getUpTime()

    for position = 1, #data, STREAM_SLICE do
        compressor:update( string_sub( data, position, position + (STREAM_SLICE - 1) ) )

        started = futures_pause( started, TICK_BUDGET )
    end

    return compressor:flush()
end

---@param method dreamwork.transport.Compression
---@param data string
---@return string compressed_data
---@async
local function compress( method, data )
    if method == 1 --[[ lzma ]] then
        -- a dictionary as large as the data (up to 16 MiB) finds repeats across the files
        local dictionary_size = 0x10000

        while dictionary_size < #data and dictionary_size < 0x1000000 do
            dictionary_size = dictionary_size * 2
        end

        return lzma_compress( data, LZMA_LEVEL, dictionary_size )
    elseif method == 2 --[[ deflate ]] then
        return compress_stream( deflate.Compressor( { level = DEFLATE_LEVEL } ), data )
    elseif method == 3 --[[ gzip ]] then
        return compress_stream( gzip.Compressor( { level = DEFLATE_LEVEL } ), data )
    end

    return data
end

--- Returns slices from the whole data, or the data itself if it is small.
---
---@param data string
---@return string sample
local function take_sample( data )
    local length = #data
    if length <= SAMPLE_SLICE * SAMPLE_SLICES then
        return data
    end

    ---@type string[]
    local slices = {}
    local step = (length - SAMPLE_SLICE) / (SAMPLE_SLICES - 1)

    for index = 1, SAMPLE_SLICES, 1 do
        local start = math_floor( step * (index - 1) ) + 1
        slices[ index ] = string_sub( data, start, start + (SAMPLE_SLICE - 1) )
    end

    return table_concat( slices, "", 1, SAMPLE_SLICES )
end

--- Picks the compression with the smallest sample.
---
---@param data string
---@return dreamwork.transport.Compression method
---@return string | nil compressed_data The compressed data if the sample was the whole data.
---@async
local function select_method( data )
    local sample = take_sample( data )

    local best_method, best_data = 0 --[[ none ]], nil
    local best_size = #sample * SAMPLE_GAIN

    if is_lzma_async or (#data <= LZMA_SYNC_LIMIT) then
        local compressed_data = compress( 1 --[[ lzma ]], sample )
        if #compressed_data < best_size then
            best_method, best_data, best_size = 1 --[[ lzma ]], compressed_data, #compressed_data
        end
    end

    local compressed_data = compress( 2 --[[ deflate ]], sample )
    if #compressed_data < best_size then
        best_method, best_data = 2 --[[ deflate ]], compressed_data
    end

    if sample ~= data then
        best_data = nil
    end

    return best_method, best_data
end

--- The names of the compressed files on the disk by their compression, with its level.
---
--- Named by the compression they hold, not by the settings, so `auto` and `lzma` share the same file.
---
---@type table<dreamwork.transport.Compression, string>
local METHOD_TAGS = {
    [ 1 ] = "lzma" .. LZMA_LEVEL,
    [ 2 ] = "deflate" .. DEFLATE_LEVEL,
    [ 3 ] = "gzip" .. DEFLATE_LEVEL
}

---@param hash string
---@param method dreamwork.transport.Compression
---@return string
local function compressed_path( hash, method )
    return string_format( "%s/%s-%s.dat", COMPRESSED_DIRECTORY, hash, METHOD_TAGS[ method ] )
end

--- Compresses the content with the method of the settings.
---
---@param content string
---@return dreamwork.transport.Compression method
---@return string compressed_data
---@async
local function compress_file( content )
    local size = #content
    if size <= MIN_COMPRESSED_SIZE then
        return 0 --[[ none ]], content
    end

    local requested_method = CompressionVariable.value

    ---@type dreamwork.transport.Compression
    local method

    ---@type string | nil
    local compressed_data

    if requested_method == "auto" then
        method, compressed_data = select_method( content )
    elseif requested_method == "lzma" then
        if is_lzma_async or (size <= LZMA_SYNC_LIMIT) then
            method = 1 --[[ lzma ]]
        else
            method = 2 --[[ deflate ]]
        end
    elseif requested_method == "deflate" then
        method = 2 --[[ deflate ]]
    elseif requested_method == "gzip" then
        method = 3 --[[ gzip ]]
    else
        method = 0 --[[ none ]]

    end

    if compressed_data == nil then
        compressed_data = compress( method, content )
    end

    -- a file that does not get smaller goes as it is
    if #compressed_data >= size then
        return 0 --[[ none ]], content
    end

    return method, compressed_data
end

local load_compressed

do

    local string_char, string_byte = string.char, string.byte

    local bytepack = std.bytepack
    local bytepack_readUInt32BE = bytepack.readUInt32BE
    local bytepack_writeInt32BE = bytepack.writeInt32BE

    --- Reads the compressed file kept by a previous start of the server.
    ---
    ---@param hash string
    ---@param method dreamwork.transport.Compression
    ---@return dreamwork.transport.Compressed | nil compressed `nil` if there is none or it is damaged.
    ---@async
    local function read_compressed( hash, method )
        local path = compressed_path( hash, method )
        if not vfs_isFile( path ) then
            return nil
        end

        local success, content = pcall( vfs_readFile, path )
        if not success or content == nil or #content < COMPRESSED_HEADER_SIZE or string_sub( content, 1, #COMPRESSED_HEADER ) ~= COMPRESSED_HEADER then
            return nil
        end

        local checksum = bytepack_readUInt32BE( string_byte( content, #COMPRESSED_HEADER + 2, COMPRESSED_HEADER_SIZE ) )

        local data = string_sub( content, COMPRESSED_HEADER_SIZE + 1 )

        if string_byte( content, #COMPRESSED_HEADER + 1 ) ~= method or checksum ~= CRC32_digest( data ) then
            dreamwork.Logger:warn( "Transport deletes the damaged compressed file '%s'.", path )
            pcall( vfs_deleteFile, path, true )
            return nil
        end

        -- kept for `dreamwork_cache_lifetime` days since the last use
        if not cleanup_access( path ) then
            cleanup_registerCache( path )
        end

        return {
            method = method,
            data = data
        }
    end

    --- Returns the compressed content of the file, from the disk or compressed now.
    ---
    ---@param hash string
    ---@return dreamwork.transport.Compressed | nil compressed `nil` if the file is gone.
    ---@async
    function load_compressed( hash )
        local file = files_by_hash[ hash ]
        if file == nil then
            return nil
        end

        local requested_method = CompressionVariable.value

        -- the server cannot always read the files it wrote since its start, so the disk is only for the next start
        ---@type dreamwork.transport.Compressed | nil
        local compressed

        if file.size <= MIN_COMPRESSED_SIZE then
            -- small files go uncompressed and are never kept
            compressed = nil
        elseif requested_method == "auto" then
            -- the smallest file kept, whatever settings made it
            for method = 1, 3, 1 do
                local kept = read_compressed( hash, method )
                if kept ~= nil and (compressed == nil or #kept.data < #compressed.data) then
                    compressed = kept
                end
            end
        elseif requested_method == "lzma" then
            compressed = read_compressed( hash, (is_lzma_async or (file.size <= LZMA_SYNC_LIMIT)) and 1 --[[ lzma ]] or 2 --[[ deflate ]] )
        elseif requested_method == "deflate" then
            compressed = read_compressed( hash, 2 --[[ deflate ]] )
        elseif requested_method == "gzip" then
            compressed = read_compressed( hash, 3 --[[ gzip ]] )
        end

        if compressed ~= nil then
            return compressed
        end

        local started = dreamwork_getUpTime()

        local success, method, data = pcall( compress_file, file.content )
        if not success then
            dreamwork.Logger:error( "Transport failed to compress '%s', it goes uncompressed: %s", file.name, method )
            method, data = 0 --[[ none ]], file.content
        end

        transport.Compressions = (transport.Compressions or 0) + 1

        dreamwork.Logger:debug( "Transport compressed '%s': %d -> %d bytes (%s) in %.2f s.", file.name, file.size, #data, method, dreamwork_getUpTime() - started )

        if method ~= 0 then
            local path = compressed_path( hash, method )
            local written, message = pcall( vfs_writeFile, path, COMPRESSED_HEADER .. string_char( method, bytepack_writeInt32BE( CRC32_digest( data ) ) ) .. data )
            if written then
                cleanup_registerCache( path )
            else
                dreamwork.Logger:warn( "Transport cannot keep the compressed '%s': %s", file.name, message )
            end
        end

        return {
            method = method,
            data = data
        }
    end

end

--- The hashes waiting for the compressor, one file is compressed at a time.
---
---@type string[]
local compress_queue = {}
local queue_head, queue_tail = 1, 0

local is_compressing = false

---@async
local function compress_worker()
    local started = dreamwork_getUpTime()

    ::file_compressor::

    if queue_head <= queue_tail then
        local hash = compress_queue[ queue_head ]
        compress_queue[ queue_head ] = nil
        queue_head = queue_head + 1

        local success, result = pcall( load_compressed, hash )
        if not success then
            dreamwork.Logger:error( "Transport failed to compress '%s': %s", hash, result )
            result = nil
        end

        -- a file released while it was compressed is not kept
        if result ~= nil and hash_references[ hash ] ~= nil then
            compressed_by_hash[ hash ] = result
        end

        local future = compressing[ hash ]
        compressing[ hash ] = nil

        if future ~= nil then
            future:setResult( result )
        end

        started = futures_pause( started, TICK_BUDGET )
        goto file_compressor
    end

    queue_head, queue_tail = 1, 0
    is_compressing = false
end

---@param hash string
---@return dreamwork.std.Future future Gives `dreamwork.transport.Compressed` or `nil`.
function request_compression( hash )
    local future = compressing[ hash ]
    if future ~= nil then
        return future
    end

    future = Future()
    compressing[ hash ] = future

    queue_tail = queue_tail + 1
    compress_queue[ queue_tail ] = hash

    if not is_compressing then
        is_compressing = true

        futures_run( compress_worker, function( success, message )
            if not success then
                is_compressing = false
                dreamwork.Logger:error( "Transport compressor failed: %s", message )
            end
        end )
    end

    return future
end

--- Returns the compressed content of the file, made once,
--- the settings apply to the files compressed after they change ( the clients decompress any of them ).
---
---@param hash string
---@return dreamwork.transport.Compressed | nil compressed `nil` if the file is gone.
---@async
local function get_compressed( hash )
    local compressed = compressed_by_hash[ hash ]
    if compressed ~= nil then
        return compressed
    end

    return request_compression( hash ):await()
end

do

    local success, message = pcall( vfs_createDirectory, COMPRESSED_DIRECTORY )
    if not success then
        dreamwork.Logger:warn( "Transport cannot create '%s', the files are compressed again on every start: %s", COMPRESSED_DIRECTORY, message )
    end

    -- the files of a reloaded transport that are not compressed yet
    for hash in raw_pairs( files_by_hash ) do
        if compressed_by_hash[ hash ] == nil then
            request_compression( hash )
        end
    end

end

transport.Files = files_by_hash
transport.referenceFile = reference_file
transport.releaseFile = release_file
transport.getCompressed = get_compressed
