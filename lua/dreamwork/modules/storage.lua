local dreamwork_engine = dreamwork.engine
local engine_hook = dreamwork_engine.hook
local dreamwork_Logger = dreamwork.Logger

--- [SHARED AND MENU]
---
--- A persistent SQLite-backed storage with an in-memory read cache.
---
--- Every write goes to the database first and then to the cache, reads are served from the cache and fall back to the database.
---
---@class dreamwork.storage
local storage = {}
dreamwork.storage = storage

local std = dreamwork.std

local raw = std.raw
local raw_type = raw.type
local raw_pairs = raw.pairs
local raw_tostring = raw.tostring

local string = std.string
local string_format = string.format

local table_concat = std.table.concat

local json = std.json
local json_encode, json_decode = json.encode, json.decode

local sqlite = std.sqlite
local sqlite_cast = sqlite.cast
local sqlite_queryFirst = sqlite.queryFirst
local sqlite_transaction = sqlite.transaction
local sqlite_query, sqlite_rawQuery = sqlite.query, sqlite.rawQuery

local time = std.time
local time_now = time.now
local time_tick = time.tick

local lua = std.lua

local error = std.error
local pcall = std.pcall
local assert = std.assert
local tonumber = std.tonumber


do

    --- [SHARED AND MENU]
    ---
    --- The records of the HTTP responses kept by `store` requests of `http.client`, keyed by URL.
    ---
    --- The bodies are files named by the SHA-256 hashes of their URLs, owned by `http.client`,
    --- the records keep the validators, the freshness, the CRC-32 to check the bodies and their last use.
    ---
    --- The lifetime is owned by the caller, see `http.client`.
    ---
    ---@class dreamwork.storage.http
    local http = {}
    storage.http = http

    ---@type table<string, dreamwork.std.sqlite.ColumnType>
    local record_types = { lifetime = "number", expires = "number", checksum = "number" }

    ---@type table<string, dreamwork.storage.http.Record>
    local cache = {}

    --- Missing text values are stored as empty strings.
    ---
    ---@param value string
    ---@return string | nil
    local function optional( value )
        if value == "" then
            return nil
        end

        return value
    end

    --- [SHARED AND MENU]
    ---
    --- Returns the record of the cached response for the specified URL.
    ---
    --- The returned record is shared with the in-memory cache, do not modify it.
    ---
    ---@param url string The URL of the cached response.
    ---@return dreamwork.storage.http.Record | nil record The record, or `nil` if the URL is not cached.
    ---@nodiscard
    function http.read( url )
        ---@type dreamwork.storage.http.Record | nil
        local record = cache[ url ]
        if record ~= nil then
            return record
        end

        local row = sqlite_cast( sqlite_queryFirst( "SELECT etag, modified, content_type, lifetime, expires, checksum FROM 'dreamwork.storage.http' WHERE url=? LIMIT 1", url ), record_types )
        if row == nil then
            return nil
        end

        ---@cast row dreamwork.storage.http.Row

        record = {
            etag = optional( row.etag ),
            modified = optional( row.modified ),
            content_type = optional( row.content_type ),
            lifetime = row.lifetime,
            expires = row.expires,
            checksum = row.checksum
        }

        cache[ url ] = record
        return record
    end

    --- [SHARED AND MENU]
    ---
    --- Stores the record of the response for the specified URL, replacing the previous one, marked as used now.
    ---
    --- The record is kept by the in-memory cache, do not modify it after.
    ---
    ---@param url string The URL of the response.
    ---@param record dreamwork.storage.http.Record The record of the response.
    function http.write( url, record )
        sqlite_query(
            "INSERT INTO 'dreamwork.storage.http' (url, etag, modified, content_type, lifetime, expires, timestamp, checksum) VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT( url ) DO UPDATE SET etag = excluded.etag, modified = excluded.modified, content_type = excluded.content_type, lifetime = excluded.lifetime, expires = excluded.expires, timestamp = excluded.timestamp, checksum = excluded.checksum",
            url, record.etag or "", record.modified or "", record.content_type or "", record.lifetime, record.expires, time_now( "ms", false ), record.checksum
        )

        cache[ url ] = record
    end

    --- [SHARED AND MENU]
    ---
    --- Marks the cached response as used now, so `prune` keeps it.
    ---
    ---@param url string The URL of the cached response.
    function http.touch( url )
        sqlite_query( "UPDATE 'dreamwork.storage.http' SET timestamp=? WHERE url=?", time_now( "ms", false ), url )
    end

    --- [SHARED AND MENU]
    ---
    --- Updates the validators and the freshness of the cached response confirmed by `304`, marked as used now.
    ---
    ---@param url string The URL of the cached response.
    ---@param etag string | nil The `ETag` of the response.
    ---@param modified string | nil The `Last-Modified` of the response.
    ---@param lifetime integer The freshness lifetime in seconds.
    ---@param expires integer The unix time in seconds the response is fresh until.
    function http.revalidate( url, etag, modified, lifetime, expires )
        sqlite_query(
            "UPDATE 'dreamwork.storage.http' SET etag=?, modified=?, lifetime=?, expires=?, timestamp=? WHERE url=?",
            etag or "", modified or "", lifetime, expires, time_now( "ms", false ), url
        )

        local record = cache[ url ]
        if record ~= nil then
            record.etag, record.modified, record.lifetime, record.expires = etag, modified, lifetime, expires
        end
    end

    --- [SHARED AND MENU]
    ---
    --- Removes the record for the specified URL, does nothing if the URL is not cached.
    ---
    ---@param url string The URL of the cached response.
    function http.delete( url )
        sqlite_query( "DELETE FROM 'dreamwork.storage.http' WHERE url=?", url )
        cache[ url ] = nil
    end

    --- [SHARED AND MENU]
    ---
    --- Empties the in-memory cache, records are loaded from the database again on demand.
    ---
    function http.clearCache()
        cache = {}
    end

    --- [SHARED AND MENU]
    ---
    --- Removes the records not used for `lifetime`, their files are deleted by `dreamwork.cleanup`.
    ---
    ---@param lifetime integer The time a record is kept for since its last use, in milliseconds, `0` keeps them forever.
    function http.prune( lifetime )
        if lifetime <= 0 then
            return
        end

        sqlite_query( "DELETE FROM 'dreamwork.storage.http' WHERE timestamp < ?", time_now( "ms", false ) - lifetime )

        -- records were removed in bulk, so the cache cannot be trusted anymore
        cache = {}
    end

end

do

    --- [SHARED AND MENU]
    ---
    --- The persistent state of `std.dns`: cached answers and static records, by their questions (`"<type> <name>"`).
    ---
    ---@class dreamwork.storage.dns
    local dns = {}
    storage.dns = dns

    ---@type table<string, dreamwork.std.sqlite.ColumnType>
    local entry_types = { rcode = "number", expires = "number" }

    --- Static records have no `rcode` column, they always answer.
    ---
    ---@param row table
    ---@return dreamwork.std.dns.Entry
    local function row_to_entry( row )
        sqlite_cast( row, entry_types )

        return {
            rcode = row.rcode or 0,
            expires = row.expires,
            records = json_decode( row.records )
        }
    end

    do

        --- [SHARED AND MENU]
        ---
        --- The cached answers of `std.dns`, `expires` is the unix time in seconds.
        ---
        ---@class dreamwork.storage.dns.cache : dreamwork.std.dns.Store
        local cache = {}
        dns.cache = cache

        ---@type table<string, dreamwork.std.dns.Entry>
        local entries = {}

        --- [SHARED AND MENU]
        ---
        --- Returns the cached answer to the question, expired answers included.
        ---
        --- The returned entry is shared with the in-memory cache, do not modify it.
        ---
        ---@param question string The question, `"<type> <name>"`.
        ---@return dreamwork.std.dns.Entry | nil entry The answer, or `nil` if the question is not cached.
        ---@nodiscard
        function cache.read( question )
            local entry = entries[ question ]
            if entry ~= nil then
                return entry
            end

            local row = sqlite_queryFirst( "SELECT rcode, records, expires FROM 'dreamwork.storage.dns' WHERE question=? LIMIT 1", question )
            if row == nil then
                return nil
            end

            entry = row_to_entry( row )
            entries[ question ] = entry
            return entry
        end

        --- [SHARED AND MENU]
        ---
        --- Stores the answer to the question, replacing the previous one.
        ---
        --- The entry is kept by the in-memory cache, do not modify it after.
        ---
        ---@param question string The question, `"<type> <name>"`.
        ---@param entry dreamwork.std.dns.Entry The answer.
        function cache.write( question, entry )
            sqlite_query(
                "INSERT INTO 'dreamwork.storage.dns' (question, rcode, records, expires) VALUES (?, ?, ?, ?) ON CONFLICT( question ) DO UPDATE SET rcode = excluded.rcode, records = excluded.records, expires = excluded.expires",
                question, entry.rcode, json_encode( entry.records, false ), entry.expires
            )

            entries[ question ] = entry
        end

        --- [SHARED AND MENU]
        ---
        --- Removes the answer to the question, does nothing if it is not cached.
        ---
        ---@param question string The question, `"<type> <name>"`.
        function cache.delete( question )
            sqlite_query( "DELETE FROM 'dreamwork.storage.dns' WHERE question=?", question )
            entries[ question ] = nil
        end

        --- [SHARED AND MENU]
        ---
        --- Returns all cached answers by their questions, expired answers included, read from the database.
        ---
        ---@return table<string, dreamwork.std.dns.Entry> answers
        ---@nodiscard
        function cache.list()
            ---@type table<string, dreamwork.std.dns.Entry>
            local answers = {}

            local rows = sqlite_query( "SELECT question, rcode, records, expires FROM 'dreamwork.storage.dns'" )
            if rows ~= nil then
                for index = 1, #rows, 1 do
                    local row = rows[ index ]
                    answers[ row.question ] = row_to_entry( row )
                end
            end

            return answers
        end

        --- [SHARED AND MENU]
        ---
        --- Removes all cached answers.
        ---
        function cache.clear()
            sqlite_query( "DELETE FROM 'dreamwork.storage.dns'" )
            entries = {}
        end

        --- [SHARED AND MENU]
        ---
        --- Removes the answers expired at `now`.
        ---
        ---@param now number The unix time in seconds.
        function cache.prune( now )
            sqlite_query( "DELETE FROM 'dreamwork.storage.dns' WHERE expires <= ?", now )

            for question, entry in raw_pairs( entries ) do
                if entry.expires <= now then
                    entries[ question ] = nil
                end
            end
        end

        --- [SHARED AND MENU]
        ---
        --- Empties the in-memory cache, answers are loaded from the database again on demand.
        ---
        function cache.clearCache()
            entries = {}
        end

    end

    do

        --- [SHARED AND MENU]
        ---
        --- The static records of `std.dns`, answered before the cache, `expires` is `0` for records kept until removed.
        ---
        ---@class dreamwork.storage.dns.records : dreamwork.std.dns.Store
        local records = {}
        dns.records = records

        ---@type table<string, dreamwork.std.dns.Entry>
        local entries = {}

        --- [SHARED AND MENU]
        ---
        --- Returns the static records for the question, expired records included.
        ---
        --- The returned entry is shared with the in-memory cache, do not modify it.
        ---
        ---@param question string The question, `"<type> <name>"`.
        ---@return dreamwork.std.dns.Entry | nil entry The records, or `nil` if the question has none.
        ---@nodiscard
        function records.read( question )
            local entry = entries[ question ]
            if entry ~= nil then
                return entry
            end

            local row = sqlite_queryFirst( "SELECT records, expires FROM 'dreamwork.storage.dns.records' WHERE question=? LIMIT 1", question )
            if row == nil then
                return nil
            end

            entry = row_to_entry( row )
            entries[ question ] = entry
            return entry
        end

        --- [SHARED AND MENU]
        ---
        --- Stores the static records for the question, replacing the previous ones.
        ---
        --- The entry is kept by the in-memory cache, do not modify it after.
        ---
        ---@param question string The question, `"<type> <name>"`.
        ---@param entry dreamwork.std.dns.Entry The records, `rcode` is ignored.
        function records.write( question, entry )
            sqlite_query(
                "INSERT INTO 'dreamwork.storage.dns.records' (question, records, expires) VALUES (?, ?, ?) ON CONFLICT( question ) DO UPDATE SET records = excluded.records, expires = excluded.expires",
                question, json_encode( entry.records, false ), entry.expires
            )

            entry.rcode = 0
            entries[ question ] = entry
        end

        --- [SHARED AND MENU]
        ---
        --- Removes the static records for the question, does nothing if it has none.
        ---
        ---@param question string The question, `"<type> <name>"`.
        function records.delete( question )
            sqlite_query( "DELETE FROM 'dreamwork.storage.dns.records' WHERE question=?", question )
            entries[ question ] = nil
        end

        --- [SHARED AND MENU]
        ---
        --- Returns all static records by their questions, expired records included, read from the database.
        ---
        ---@return table<string, dreamwork.std.dns.Entry> entries
        ---@nodiscard
        function records.list()
            ---@type table<string, dreamwork.std.dns.Entry>
            local result = {}

            local rows = sqlite_query( "SELECT question, records, expires FROM 'dreamwork.storage.dns.records'" )
            if rows ~= nil then
                for index = 1, #rows, 1 do
                    local row = rows[ index ]
                    result[ row.question ] = row_to_entry( row )
                end
            end

            return result
        end

        --- [SHARED AND MENU]
        ---
        --- Removes all static records.
        ---
        function records.clear()
            sqlite_query( "DELETE FROM 'dreamwork.storage.dns.records'" )
            entries = {}
        end

        --- [SHARED AND MENU]
        ---
        --- Removes the records expired at `now`, records with `expires = 0` are kept.
        ---
        ---@param now number The unix time in seconds.
        function records.prune( now )
            sqlite_query( "DELETE FROM 'dreamwork.storage.dns.records' WHERE expires > 0 AND expires <= ?", now )

            for question, entry in raw_pairs( entries ) do
                local expires = entry.expires
                if expires > 0 and expires <= now then
                    entries[ question ] = nil
                end
            end
        end

        --- [SHARED AND MENU]
        ---
        --- Empties the in-memory cache, records are loaded from the database again on demand.
        ---
        function records.clearCache()
            entries = {}
        end

    end

end

do

    --- [SHARED AND MENU]
    ---
    --- The records of the files downloaded by `dreamwork.transport`, by their SHA-1 hashes:
    --- the size and CRC-32 to check the cached file quickly and the last use for the cleanup.
    ---
    ---@class dreamwork.storage.transport
    local transport = {}
    storage.transport = transport

    ---@type table<string, dreamwork.std.sqlite.ColumnType>
    local record_types = { size = "number", checksum = "number", timestamp = "number" }

    --- [SHARED AND MENU]
    ---
    --- Returns the record of the file.
    ---
    ---@param hash string The SHA-1 hash of the file, lowercase hex.
    ---@return dreamwork.storage.transport.Record | nil record The record, or `nil` if the file is not stored.
    ---@nodiscard
    function transport.read( hash )
        ---@type dreamwork.storage.transport.Record | nil
        return sqlite_cast( sqlite_queryFirst( "SELECT hash, size, checksum, timestamp FROM 'dreamwork.storage.transport' WHERE hash=?", hash ), record_types )
    end

    --- [SHARED AND MENU]
    ---
    --- Stores the record of the file, marked as used now.
    ---
    ---@param hash string The SHA-1 hash of the file, lowercase hex.
    ---@param size integer The size of the file in bytes.
    ---@param checksum integer The CRC-32 of the file.
    function transport.write( hash, size, checksum )
        sqlite_query( "INSERT INTO 'dreamwork.storage.transport' (hash, size, checksum, timestamp) VALUES (?, ?, ?, ?) ON CONFLICT( hash ) DO UPDATE SET size = excluded.size, checksum = excluded.checksum, timestamp = excluded.timestamp", hash, size, checksum, time_now( "ms", false ) )
    end

    --- [SHARED AND MENU]
    ---
    --- Marks the file as used now, so the cleanup keeps it.
    ---
    ---@param hash string The SHA-1 hash of the file, lowercase hex.
    function transport.touch( hash )
        sqlite_query( "UPDATE 'dreamwork.storage.transport' SET timestamp=? WHERE hash=?", time_now( "ms", false ), hash )
    end

    --- [SHARED AND MENU]
    ---
    --- Removes the record of the file, does nothing if the file is not stored.
    ---
    ---@param hash string The SHA-1 hash of the file, lowercase hex.
    function transport.delete( hash )
        sqlite_query( "DELETE FROM 'dreamwork.storage.transport' WHERE hash=?", hash )
    end

    --- [SHARED AND MENU]
    ---
    --- Removes the records of the files not used since `used_before`: the ones older than `lifetime`,
    --- then the oldest ones until the files take no more than `total_size`, and returns their hashes, so their files can be deleted.
    ---
    ---@param used_before integer The files used at or after this unix time in milliseconds are never removed (e.g. the ones used in this session).
    ---@param lifetime integer The time a file is kept for since its last use, in milliseconds, `0` keeps it forever.
    ---@param total_size integer The size of all files in bytes, `0` does not limit it.
    ---@return string[] hashes The hashes of the removed files.
    ---@return integer hash_count
    function transport.prune( used_before, lifetime, total_size )
        ---@type string[]
        local hashes = {}
        local hash_count = 0

        -- running total from the most recently used file, everything past the limit goes
        local rows = sqlite_query( string.unindentLines( [[
            SELECT hash FROM (
                SELECT hash, timestamp, SUM( size ) OVER ( ORDER BY timestamp DESC, hash ) AS total_size
                FROM 'dreamwork.storage.transport'
            ) WHERE timestamp < ? AND ((? > 0 AND timestamp < ?) OR (? > 0 AND total_size > ?))
        ]], 12 ), used_before, lifetime, time_now( "ms", false ) - lifetime, total_size, total_size )

        if rows == nil then
            return hashes, 0
        end

        for index = 1, #rows, 1 do
            local hash = raw_tostring( rows[ index ].hash )
            hash_count = hash_count + 1
            hashes[ hash_count ] = hash
        end

        if hash_count ~= 0 then
            sqlite_transaction( function( query )
                for index = 1, hash_count, 1 do
                    query( "DELETE FROM 'dreamwork.storage.transport' WHERE hash=?", hashes[ index ] )
                end
            end )
        end

        return hashes, hash_count
    end

end

do

    --- [SHARED AND MENU]
    ---
    --- The persistent cookies of `http.CookieJar:save`, by the names of the jars.
    ---
    ---@class dreamwork.storage.cookies
    local cookies = {}
    storage.cookies = cookies

    ---@type table<string, dreamwork.std.sqlite.ColumnType>
    local record_types = { host_only = "boolean", secure = "boolean", http_only = "boolean", expires = "number" }

    --- [SHARED AND MENU]
    ---
    --- Returns the not expired cookies of the jar, in the order they were written.
    ---
    ---@param jar string The name of the jar.
    ---@return dreamwork.storage.cookies.Record[] records The cookies.
    ---@return integer record_count
    ---@nodiscard
    function cookies.read( jar )
        local rows = sqlite_query( "SELECT name, value, domain, path, host_only, secure, http_only, same_site, expires FROM 'dreamwork.storage.cookies' WHERE jar=? AND expires>? ORDER BY position", jar, time_now() )
        if rows == nil then
            return {}, 0
        end

        local row_count = #rows

        for index = 1, row_count, 1 do
            local row = rows[ index ]
            sqlite_cast( row, record_types )

            -- `NOT NULL` keeps the columns of every row, no `SameSite` is an empty string
            if row.same_site == "" then
                row.same_site = nil
            end
        end

        ---@cast rows dreamwork.storage.cookies.Record[]
        return rows, row_count
    end

    --- [SHARED AND MENU]
    ---
    --- Replaces the cookies of the jar, an empty list removes the jar.
    ---
    --- Expired cookies of every jar are removed on the way.
    ---
    ---@param jar string The name of the jar.
    ---@param records dreamwork.storage.cookies.Record[] The cookies, kept in this order.
    ---@param record_count integer? The number of cookies, `#records` by default.
    function cookies.write( jar, records, record_count )
        if record_count == nil then
            record_count = #records
        end

        sqlite_transaction( function( query )
            query( "DELETE FROM 'dreamwork.storage.cookies' WHERE jar=? OR expires<=?", jar, time_now() )

            for index = 1, record_count, 1 do
                local record = records[ index ]
                query( "INSERT INTO 'dreamwork.storage.cookies' (jar, position, name, value, domain, path, host_only, secure, http_only, same_site, expires) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    jar, index, record.name, record.value, record.domain, record.path, record.host_only, record.secure, record.http_only, record.same_site or "", record.expires
                )
            end
        end )
    end

    --- [SHARED AND MENU]
    ---
    --- Removes the cookies of the jar, does nothing if the jar is not stored.
    ---
    ---@param jar string The name of the jar.
    function cookies.delete( jar )
        sqlite_query( "DELETE FROM 'dreamwork.storage.cookies' WHERE jar=?", jar )
    end

end

do

    --- [SHARED AND MENU]
    ---
    --- The records of the cached and temporary files of `dreamwork.cleanup`, by their paths: the last use and the lifetime.
    ---
    ---@class dreamwork.storage.files
    local files = {}
    storage.files = files

    --- [SHARED AND MENU]
    ---
    --- Marks the files as used, they expire `lifetime` after `timestamps` (now, when it is omitted).
    ---
    ---@param file_paths string[] The absolute paths of the files.
    ---@param file_count integer The number of files.
    ---@param lifetime integer The time the files are kept for since their timestamp, in milliseconds, `0` keeps them forever.
    ---@param timestamps integer[]? The last use of each file, unix time in milliseconds, now by default.
    function files.write( file_paths, file_count, lifetime, timestamps )
        local timestamp = time_now( "ms", false )

        sqlite_transaction( function( query )
            for index = 1, file_count, 1 do
                if timestamps ~= nil then
                    timestamp = timestamps[ index ]
                end

                query( "INSERT INTO 'dreamwork.storage.files' (path, timestamp, lifetime) VALUES (?, ?, ?) ON CONFLICT( path ) DO UPDATE SET timestamp = excluded.timestamp, lifetime = excluded.lifetime", file_paths[ index ], timestamp, lifetime )
            end
        end )
    end

    --- [SHARED AND MENU]
    ---
    --- Sets the last use of the file to now. The lifetime stays as it was registered.
    ---
    ---@param file_path string The absolute path to the file.
    ---@return boolean updated `true` if the file has a record.
    function files.touch( file_path )
        if sqlite_queryFirst( "SELECT path FROM 'dreamwork.storage.files' WHERE path=? LIMIT 1", file_path ) == nil then
            return false
        end

        sqlite_query( "UPDATE 'dreamwork.storage.files' SET timestamp=? WHERE path=?", time_now( "ms", false ), file_path )
        return true
    end

    --- [SHARED AND MENU]
    ---
    --- Removes the records of the files, the files themselves are kept.
    ---
    ---@param file_paths string[] The absolute paths of the files.
    ---@param file_count integer The number of files.
    function files.delete( file_paths, file_count )
        sqlite_transaction( function( query )
            for index = 1, file_count, 1 do
                query( "DELETE FROM 'dreamwork.storage.files' WHERE path=?", file_paths[ index ] )
            end
        end )
    end

    --- [SHARED AND MENU]
    ---
    --- Returns the paths of the files whose time to live has passed.
    ---
    ---@return string[] file_paths The paths of the expired files.
    ---@return integer file_count
    ---@nodiscard
    function files.expired()
        ---@type string[]
        local file_paths = {}

        local rows = sqlite_query( "SELECT path FROM 'dreamwork.storage.files' WHERE lifetime>0 AND timestamp+lifetime<?", time_now( "ms", false ) )
        if rows == nil then
            return file_paths, 0
        end

        local file_count = #rows

        for index = 1, file_count, 1 do
            file_paths[ index ] = raw_tostring( rows[ index ].path )
        end

        return file_paths, file_count
    end

end

do

    --- [SHARED AND MENU]
    ---
    --- The files downloaded by `dreamwork.engine.downloadMaterialFile`, by their URLs: the name of the cached file and the download time.
    ---
    ---@class dreamwork.storage.materials
    local materials = {}
    storage.materials = materials

    ---@type table<string, dreamwork.std.sqlite.ColumnType>
    local record_types = { timestamp = "number" }

    --- [SHARED AND MENU]
    ---
    --- Returns the record of the downloaded file.
    ---
    ---@param url string The URL of the file.
    ---@return dreamwork.storage.materials.Record | nil record The record, or `nil` if the URL was not downloaded.
    ---@nodiscard
    function materials.read( url )
        ---@type dreamwork.storage.materials.Record | nil
        return sqlite_cast( sqlite_queryFirst( "SELECT file_name, timestamp FROM 'dreamwork.storage.materials' WHERE url=? LIMIT 1", url ), record_types )
    end

    --- [SHARED AND MENU]
    ---
    --- Stores the cached file of the URL, marked as downloaded now.
    ---
    ---@param url string The URL of the file.
    ---@param file_name string The name of the cached file, with its extension.
    function materials.write( url, file_name )
        sqlite_query( "INSERT INTO 'dreamwork.storage.materials' (url, file_name, timestamp) VALUES (?, ?, ?) ON CONFLICT( url ) DO UPDATE SET file_name = excluded.file_name, timestamp = excluded.timestamp", url, file_name, time_now( "ms", false ) )
    end

    --- [SHARED AND MENU]
    ---
    --- Removes the record of the URL, does nothing if the URL was not downloaded.
    ---
    ---@param url string The URL of the file.
    function materials.delete( url )
        sqlite_query( "DELETE FROM 'dreamwork.storage.materials' WHERE url=?", url )
    end

end

do

    --- [SHARED AND MENU]
    ---
    --- The modules of `dreamwork.worklets` stored on the disk, by the names of the worklets,
    --- and the last resolved GitHub releases of their sources, used when the GitHub API can't be reached.
    ---
    ---@class dreamwork.storage.worklets
    local worklets = {}
    storage.worklets = worklets

    ---@type table<string, dreamwork.std.sqlite.ColumnType>
    local record_types = { checksum = "number", timestamp = "number" }

    --- [SHARED AND MENU]
    ---
    --- Returns the record of the stored module of the worklet.
    ---
    ---@param name string The name of the worklet.
    ---@return dreamwork.storage.worklets.Record | nil record The record, or `nil` if the worklet has no stored module.
    ---@nodiscard
    function worklets.read( name )
        ---@type dreamwork.storage.worklets.Record | nil
        return sqlite_cast( sqlite_queryFirst( "SELECT url, checksum, timestamp FROM 'dreamwork.storage.worklets' WHERE name=? LIMIT 1", name ), record_types )
    end

    --- [SHARED AND MENU]
    ---
    --- Stores the record of the module of the worklet, marked as downloaded now.
    ---
    ---@param name string The name of the worklet.
    ---@param url string The URL the module was downloaded from.
    ---@param checksum integer The CRC-32 of the module.
    function worklets.write( name, url, checksum )
        sqlite_query( "INSERT INTO 'dreamwork.storage.worklets' (name, url, checksum, timestamp) VALUES (?, ?, ?, ?) ON CONFLICT( name ) DO UPDATE SET url = excluded.url, checksum = excluded.checksum, timestamp = excluded.timestamp", name, url, checksum, time_now( "ms", false ) )
    end

    --- [SHARED AND MENU]
    ---
    --- Removes the record of the module of the worklet, does nothing if the worklet has no stored module.
    ---
    ---@param name string The name of the worklet.
    function worklets.delete( name )
        sqlite_query( "DELETE FROM 'dreamwork.storage.worklets' WHERE name=?", name )
    end

    --- [SHARED AND MENU]
    ---
    --- Returns the last resolved release of a GitHub source.
    ---
    ---@param repository string The repository, `owner/name`.
    ---@param asset string The name of the release asset.
    ---@param version string | nil The version range of the source, `nil` for the latest release.
    ---@return dreamwork.storage.worklets.Release | nil release The release, or `nil` if the source was never resolved.
    ---@nodiscard
    function worklets.readRelease( repository, asset, version )
        ---@type dreamwork.storage.worklets.Release | nil
        return sqlite_queryFirst( "SELECT url, tag FROM 'dreamwork.storage.worklets.releases' WHERE repository=? AND asset=? AND version=? LIMIT 1", repository, asset, version or "" )
    end

    --- [SHARED AND MENU]
    ---
    --- Stores the resolved release of a GitHub source, replacing the previous one.
    ---
    ---@param repository string The repository, `owner/name`.
    ---@param asset string The name of the release asset.
    ---@param version string | nil The version range of the source, `nil` for the latest release.
    ---@param url string The download URL of the asset.
    ---@param tag string The tag of the release.
    function worklets.writeRelease( repository, asset, version, url, tag )
        sqlite_query( "INSERT INTO 'dreamwork.storage.worklets.releases' (repository, asset, version, url, tag) VALUES (?, ?, ?, ?, ?) ON CONFLICT( repository, asset, version ) DO UPDATE SET url = excluded.url, tag = excluded.tag", repository, asset, version or "", url, tag )
    end

end

if lua.menu then

    --- [MENU]
    ---
    --- The saved values of the archived Lua-created console variables, the engine does not save them in the menu.
    ---
    --- Read and written by `console.Variable`.
    ---
    ---@class dreamwork.storage.variables
    local variables = {}
    storage.variables = variables

    --- The stored values, loaded once by `storage.init`.
    ---@type table<string, string>
    local cache = {}

    --- [MENU]
    ---
    --- Returns the saved value of the console variable.
    ---
    ---@param name string The name of the console variable.
    ---@return string | nil value The saved value, or `nil` if the variable has no saved value.
    ---@nodiscard
    function variables.read( name )
        return cache[ name ]
    end

    --- [MENU]
    ---
    --- Saves the value of the console variable, replacing the previous one.
    ---
    ---@param name string The name of the console variable.
    ---@param value string The value to save.
    function variables.write( name, value )
        if cache[ name ] == value then return end

        sqlite_query( "INSERT INTO 'dreamwork.storage.variables' (name, value) VALUES (?, ?) ON CONFLICT( name ) DO UPDATE SET value = excluded.value", name, value )
        cache[ name ] = value
    end

    --- [MENU]
    ---
    --- Removes the saved value of the console variable, does nothing if the variable has no saved value.
    ---
    ---@param name string The name of the console variable.
    function variables.delete( name )
        if cache[ name ] == nil then return end

        sqlite_query( "DELETE FROM 'dreamwork.storage.variables' WHERE name=?", name )
        cache[ name ] = nil
    end

    --- [MENU]
    ---
    --- Loads the saved values, called by `storage.init` after the migrations.
    ---
    function variables.init()
        local rows = sqlite_query( "SELECT name, value FROM 'dreamwork.storage.variables'" )
        if rows == nil then return end

        for index = 1, #rows, 1 do
            local row = rows[ index ]
            cache[ raw_tostring( row.name ) ] = raw_tostring( row.value )
        end
    end

end

do

    ---@type dreamwork.storage.Migration[]
    local migrations = {
        {
            name = "0.1.0",
            queries = {
                -- http_cache add primary key
                [[
                    CREATE TABLE 'dreamwork.storage.http' (
                        url TEXT PRIMARY KEY,
                        etag TEXT NOT NULL,
                        modified TEXT NOT NULL,
                        content_type TEXT NOT NULL,
                        lifetime INTEGER NOT NULL,
                        expires INTEGER NOT NULL,
                        timestamp INTEGER NOT NULL,
                        checksum INTEGER NOT NULL
                    )
                ]],

                -- transport data
                [[
                    CREATE TABLE 'dreamwork.storage.transport' (
                        hash TEXT PRIMARY KEY,
                        size INTEGER NOT NULL CHECK(size >= 0),
                        checksum INTEGER NOT NULL,
                        timestamp INTEGER NOT NULL
                    )
                ]],

                -- persistent cookies of `http.CookieJar:save`
                [[
                    CREATE TABLE 'dreamwork.storage.cookies' (
                        jar TEXT NOT NULL,
                        position INTEGER NOT NULL,
                        name TEXT NOT NULL,
                        value TEXT NOT NULL,
                        domain TEXT NOT NULL,
                        path TEXT NOT NULL,
                        host_only INTEGER NOT NULL,
                        secure INTEGER NOT NULL,
                        http_only INTEGER NOT NULL,
                        same_site TEXT NOT NULL,
                        expires REAL NOT NULL,
                        PRIMARY KEY ( jar, name, domain, path )
                    )
                ]],

                -- cached answers of `std.dns`
                [[
                    CREATE TABLE 'dreamwork.storage.dns' (
                        question TEXT PRIMARY KEY,
                        rcode INTEGER NOT NULL,
                        records TEXT NOT NULL,
                        expires REAL NOT NULL
                    )
                ]],

                -- static records of `std.dns`
                [[
                    CREATE TABLE 'dreamwork.storage.dns.records' (
                        question TEXT PRIMARY KEY,
                        records TEXT NOT NULL,
                        expires REAL NOT NULL
                    )
                ]],

                -- cached and temporary files of `dreamwork.cleanup`
                [[
                    CREATE TABLE 'dreamwork.storage.files' (
                        path TEXT PRIMARY KEY,
                        timestamp INTEGER NOT NULL,
                        lifetime INTEGER NOT NULL CHECK(lifetime >= 0)
                    )
                ]],

                -- downloaded files of `dreamwork.engine.downloadMaterialFile`, were `material.url:` keys of the key-value store
                [[
                    CREATE TABLE 'dreamwork.storage.materials' (
                        url TEXT PRIMARY KEY,
                        file_name TEXT NOT NULL,
                        timestamp INTEGER NOT NULL
                    )
                ]],

                -- `dreamwork.worklets` modules and GitHub releases, were JSON `dreamwork.worklets.*` keys of the key-value store
                [[
                    CREATE TABLE 'dreamwork.storage.worklets' (
                        name TEXT PRIMARY KEY,
                        url TEXT NOT NULL,
                        checksum INTEGER NOT NULL,
                        timestamp INTEGER NOT NULL
                    )
                ]],
                [[
                    CREATE TABLE 'dreamwork.storage.worklets.releases' (
                        repository TEXT NOT NULL,
                        asset TEXT NOT NULL,
                        version TEXT NOT NULL,
                        url TEXT NOT NULL,
                        tag TEXT NOT NULL,
                        PRIMARY KEY ( repository, asset, version )
                    )
                ]]
            }
        }
    }

    -- console variables saved by `storage.variables`, the engine does not save them in the menu
    if lua.menu then
        migrations[ #migrations + 1 ] = {
            name = "0.1.0-menu",
            queries = {
                "CREATE TABLE 'dreamwork.storage.variables' (name TEXT PRIMARY KEY, value TEXT NOT NULL)"
            }
        }
    end

    ---@type table<string, integer>
    local migration_indexes = {}

    for i = 1, #migrations, 1 do
        local migration = migrations[ i ]
        local migration_name = migration.name

        if migration_indexes[ migration_name ] ~= nil then
            error( string_format( "Database migration '%s' is defined more than once.", migration_name ) )
        end

        migration_indexes[ migration_name ] = i
    end

    --- [SHARED AND MENU]
    ---
    --- Checks if a migration with the specified name is defined.
    ---
    ---@param name string The name/version of the migration.
    ---@return boolean is_exists `true` if the migration is defined, `false` otherwise.
    ---@nodiscard
    local function is_migration_exists( name )
        return migration_indexes[ name ] ~= nil
    end

    storage.isMigrationExists = is_migration_exists

    --- [SHARED AND MENU]
    ---
    --- Runs the specified migration in a transaction and records it in the migration history.
    ---
    --- The migration history is not checked, so the migration runs even if it was already applied.
    ---
    --- On failure the transaction is rolled back and the error is rethrown.
    ---
    ---@param migration dreamwork.storage.Migration The migration to run.
    ---@return boolean is_success Always `true`, on failure an error is thrown.
    local function migrate_by_table( migration )
        local queries = migration.queries
        assert( raw_type( queries ) == "table", "Database migration '%s' has no 'queries' table.", migration.name )
        dreamwork_Logger:info( "Applying database migration '%s'...", migration.name )

        -- the migration record is written in the same transaction, so a crash can't leave it unrecorded
        local success, error_object = pcall( sqlite_transaction, function( query )
            for i = 1, #queries, 1 do
                sqlite_rawQuery( queries[ i ] )
            end

            query( "insert into 'dreamwork.storage.migrations' (name, timestamp) values (?, ?)", migration.name, time_now( "ms", false ) )
        end )

        if success then
            return true
        end

        -- rethrown as is, the error already carries the stack of where the migration failed
        dreamwork_Logger:error( "Database migration '%s' failed, its changes were rolled back.", migration.name )
        error( error_object, 2 )
    end

    storage.migrateByTable = migrate_by_table

    --- Runs all migrations up to `last_index` that are not in the migration history yet, in definition order.
    ---
    ---@param last_index integer The index of the last migration to run.
    local function migrate_until( last_index )
        ---@type table<string, boolean>
        local finished_migrations = {}

        local history = sqlite_rawQuery( "select name from 'dreamwork.storage.migrations'" )
        if history ~= nil then
            for i = 1, #history, 1 do
                local history_name = history[ i ].name
                if raw_type( history_name ) == "string" then
                    ---@cast history_name string
                    finished_migrations[ history_name ] = true
                end
            end
        end

        ---@type dreamwork.storage.Migration[]
        local pending_migrations = {}
        local pending_count = 0

        for i = 1, last_index, 1 do
            local migration = migrations[ i ]
            if not finished_migrations[ migration.name ] then
                pending_count = pending_count + 1
                pending_migrations[ pending_count ] = migration
            end
        end

        if pending_count == 0 then
            return
        end

        ---@type string[]
        local pending_names = {}

        for i = 1, pending_count, 1 do
            pending_names[ i ] = "\"" .. pending_migrations[ i ].name .. "\""
        end

        dreamwork_Logger:info( "Found %d pending database migration%s: %s", pending_count, pending_count == 1 and "" or "s", table_concat( pending_names, " -> ", 1, pending_count ) )

        for i = 1, pending_count, 1 do
            migrate_by_table( pending_migrations[ i ] )
        end
    end

    --- [SHARED AND MENU]
    ---
    --- Runs all pending migrations up to and including the specified one, in definition order.
    ---
    --- Raises an error if the migration is not defined.
    ---
    ---@param name string The name/version of the last migration to run.
    function storage.migrateByName( name )
        local last_index = migration_indexes[ name ]
        if last_index == nil then
            error( string_format( "Database migration '%s' does not exist.", name ), 2 )
        end

        migrate_until( last_index )
    end

    --- [SHARED AND MENU]
    ---
    --- Runs all pending migrations, in definition order.
    ---
    function storage.migrate()
        migrate_until( #migrations )
    end

end

--- Returns the current values of the specified pragmas, pragmas without a result are omitted.
---
---@param ... string The names of the pragmas.
---@return table<string, string | number> values
local function pragma_read( ... )
    local keys = { ... }
    local key_count = select( "#", ... )

    local results = {}

    -- one query per pragma, so a pragma without a result row can't shift the others
    for i = 1, key_count, 1 do
        local key = keys[ i ]

        local rows = sqlite_rawQuery( "pragma " .. key )
        if rows ~= nil and rows[ 1 ] ~= nil then
            results[ key ] = rows[ 1 ][ key ]
        end
    end

    return results
end

--- [SHARED AND MENU]
---
--- Initializes the database: tunes the SQLite pragmas and runs all pending migrations.
---
--- The HTTP cache is pruned by `http.client`, with its console variable limits.
---
function storage.init()
    dreamwork_Logger:info( "Initializing the database..." )
    time_tick()

    local pragma_values = pragma_read( "foreign_keys", "journal_mode", "synchronous", "wal_autocheckpoint" )
    if pragma_values ~= nil then
        if (tonumber( pragma_values.foreign_keys, 10 ) or 0) == 0 then
            sqlite_rawQuery( "pragma foreign_keys = 1" )
        end

        if pragma_values.journal_mode == "delete" then
            sqlite_rawQuery( "pragma journal_mode = wal" )
        end

        if (tonumber( pragma_values.synchronous, 10 ) or 0) ~= 1 then
            sqlite_rawQuery( "pragma synchronous = normal" )
        end

        if (tonumber( pragma_values.wal_autocheckpoint, 10 ) or 0) > 100 then
            sqlite_rawQuery( "pragma wal_autocheckpoint = 100" )
        end
    end

    -- truncate WAL journal on shutdown
    engine_hook.catch( "ShutDown", "modules.sqlite.wal.truncate", function()
        local success, error_message = pcall( sqlite_rawQuery, "pragma wal_checkpoint(TRUNCATE)" )
        if not success then
            dreamwork_Logger:error( "Failed to truncate the SQLite WAL journal on shutdown: %s", error_message )
        end
    end, -1000 )

    sqlite_rawQuery( "CREATE TABLE IF NOT EXISTS 'dreamwork.storage.migrations' (name TEXT, timestamp INTEGER)" )

    storage.migrate()

    if lua.menu then
        storage.variables.init()
    end

    dreamwork_Logger:info( "Database initialized in %.2f ms.", time_tick( "ms" ) )
end
