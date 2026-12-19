local dreamwork_getUpTime = dreamwork.getUpTime
local dreamwork_storage = dreamwork.storage
local dreamwork_engine = dreamwork.engine
local dreamwork_Logger = dreamwork.Logger

local engine_http = dreamwork_engine.http

local http_ClientName = engine_http.ClientName
local http_request = engine_http.request

local http_storage = dreamwork_storage.http
local http_storage_read = http_storage.read
local http_storage_write = http_storage.write
local http_storage_touch = http_storage.touch
local http_storage_revalidate = http_storage.revalidate
local http_storage_delete = http_storage.delete
local http_storage_prune = http_storage.prune

local dreamwork_cleanup = dreamwork.cleanup
local cleanup_access = dreamwork_cleanup.access
local cleanup_registerCache = dreamwork_cleanup.registerCache
local cleanup_getCacheLifetime = dreamwork_cleanup.getCacheLifetime

local vfs = dreamwork.vfs
local vfs_readFile = vfs.readFile
local vfs_writeFile = vfs.writeFile
local vfs_deleteFile = vfs.deleteFile

local std = dreamwork.std

local raw = std.raw
local raw_type = raw.type
local raw_pairs = raw.pairs
local raw_tonumber = raw.tonumber
local raw_tostring = raw.tostring

local string = std.string
local string_find = string.find
local string_upper = string.upper
local string_lower = string.lower
local string_format = string.format
local string_gmatch = string.gmatch

local table = std.table
local table_sort = table.sort

local codec = std.codec
local crypto = std.crypto
local checksum = std.checksum

local json = std.json
local json_encode = json.encode
local json_serialize = json.serialize

local base64 = codec.base64
local base64_encode = base64.encode

local futures = std.futures
local futures_sleep = futures.sleep
local futures_isCancel = futures.isCancel

local time = std.time
local time_now = time.now

local console = std.console
local console_Variable = console.Variable

local SHA256 = crypto.SHA256
local SHA256_digest = SHA256.digest

local error = std.error
local pcall = std.pcall
local pairs = std.pairs
local tostring = std.tostring
local setTimeout = std.setTimeout
local clearTimeout = std.clearTimeout

local Task = std.Task
local Future = std.Future

local CRC32 = checksum.CRC32
local CRC32_digest = CRC32.digest

local URL = std.URL
local URL_SearchParams = URL.SearchParams
local URL_isSearchParams = URL.isSearchParams
local URL_decodeURIComponent = URL.decodeURIComponent


---@class dreamwork.std.http
local http = std.http
local http_Error = http.Error


--- [SHARED AND MENU]
---
--- The HTTP client library, asynchronous requests over the engine http client
--- (`garrysmod`, `chttp` or `reqwest`) with timeouts, cookies, redirects and caching.
---
---@class dreamwork.std.http.client
local client = {}
http.client = client

---@type dreamwork.std.console.Variable<number>
local timeout_default = console_Variable( {
    name = dreamwork.selectVariableName( "http_timeout" ),
    description = "The default timeout for http requests in seconds.",
    type = "number",
    default = 60,
    min = 0,
    max = 300,
    replicated = true,
    archive = true,
    notify = true,
    hidden = true
} )

---@type dreamwork.std.console.Variable<number>
local cache_ttl_default = console_Variable( {
    name = dreamwork.selectVariableName( "http_cache_ttl" ),
    description = "The cache time to live for the dreamwork http library in minutes.",
    type = "number",
    default = 1,
    min = 0,
    max = 40320,
    replicated = true,
    archive = true,
    notify = true,
    hidden = true
} )

---@type dreamwork.std.console.Variable<integer>
local cache_entries = console_Variable( {
    name = dreamwork.selectVariableName( "http_cache_entries" ),
    description = "The maximum number of responses kept in the dreamwork http session cache, 0 disables it.",
    type = "integer",
    default = 256,
    min = 0,
    max = 65536,
    replicated = true,
    archive = true,
    notify = true,
    hidden = true
} )

---@type dreamwork.std.console.Variable<integer>
local max_redirects_default = console_Variable( {
    name = dreamwork.selectVariableName( "http_max_redirects" ),
    description = "The default maximum number of redirects followed in Lua by the dreamwork http library (with cookies and chttp).",
    type = "integer",
    default = 10,
    min = 0,
    max = 100,
    replicated = true,
    archive = true,
    notify = true,
    hidden = true
} )

---@type dreamwork.std.console.Variable<number>
local timeout_grace = console_Variable( {
    name = dreamwork.selectVariableName( "http_timeout_grace" ),
    description = "Extra seconds the dreamwork http library waits on top of the request timeout, so the http client's own timeout error comes first.",
    type = "number",
    default = 1,
    min = 0,
    max = 60,
    replicated = true,
    archive = true,
    notify = true,
    hidden = true
} )

---@type dreamwork.std.console.Variable<integer>
local cache_size = console_Variable( {
    name = dreamwork.selectVariableName( "http_cache_size" ),
    description = "The largest response body in KB kept on disk by `store` requests of the http library.",
    type = "integer",
    default = 50,
    min = 0,
    max = 16384,
    replicated = true,
    archive = true,
    notify = true,
    hidden = true
} )

--- The directory of the bodies kept by `store` requests, `<sha256 of the url>.dat` files.
---
--- The files are registered in `dreamwork.cleanup`, every use keeps them for `dreamwork_cache_lifetime` days more.
local CACHE_DIRECTORY = "/garrysmod/data/dreamwork/cache/http"

---@param url string
---@return string
local function disk_path( url )
    return CACHE_DIRECTORY .. "/" .. SHA256_digest( url, true ) .. ".dat"
end

--- Drops the stored record and body of the URL.
---
---@param url string
---@async
local function disk_delete( url )
    http_storage_delete( url )
    pcall( vfs_deleteFile, disk_path( url ), true )
end

--- Returns the stored record and body of the URL, a missing, empty or damaged body drops the record.
---
---@param url string
---@return dreamwork.storage.http.Record | nil record
---@return string | nil content
---@async
local function disk_read( url )
    local record = http_storage_read( url )
    if record == nil then
        return nil, nil
    end

    local file_path = disk_path( url )

    local success, content = pcall( vfs_readFile, file_path )
    if success and #content ~= 0 and CRC32_digest( content ) == record.checksum then
        return record, content
    end

    if success then
        dreamwork_Logger:warn( "The cached body of '%s' is damaged, it is downloaded again.", url )
        pcall( vfs_deleteFile, file_path, true )
    end

    http_storage_delete( url )
    return nil, nil
end

--- Marks the stored body of the URL as used now, so `dreamwork.cleanup` keeps it.
---
---@param url string
local function disk_touch( url )
    http_storage_touch( url )
    cleanup_access( disk_path( url ) )
end

--- Marks the stored body of the URL as confirmed by `304`, with its new validators and freshness.
---
---@param url string
---@param etag string | nil
---@param modified string | nil
---@param lifetime integer
---@param expires integer
local function disk_revalidate( url, etag, modified, lifetime, expires )
    http_storage_revalidate( url, etag, modified, lifetime, expires )
    cleanup_access( disk_path( url ) )
end

--- Stores the body of the URL, replacing the previous one, empty bodies are not stored.
---
---@param url string
---@param record dreamwork.storage.http.Record The record without the checksum.
---@param content string
---@async
local function disk_write( url, record, content )
    -- the record goes first, so a body interrupted while written is never served
    http_storage_delete( url )

    if #content == 0 then
        return
    end

    local file_path = disk_path( url )

    -- registered before the write, so a file left by a failed write still expires
    cleanup_registerCache( file_path )

    vfs_writeFile( file_path, content )

    record.checksum = CRC32_digest( content )
    http_storage_write( url, record )
end

--- Removes the records not used for `dreamwork_cache_lifetime`, their files are deleted by `dreamwork.cleanup`.
local function prune_cache()
    http_storage_prune( cleanup_getCacheLifetime() * 1000 )
end

-- on load and every hour, like `dreamwork.cleanup`, so a long-running server doesn't keep outdated records
prune_cache()

dreamwork_engine.timer.create( "dreamwork.http.cache.prune", 3600, 0, function()
    dreamwork.exceptions.call( prune_cache )
end )

---@type table<string, boolean>
local supported_methods = {
    [ "HEAD" ] = true,
    [ "GET" ] = true,
    [ "POST" ] = true,
    [ "PUT" ] = true,
    [ "PATCH" ] = true,
    [ "DELETE" ] = true,
    [ "OPTIONS" ] = true
}

---@type table<string, boolean>
local query_methods = {
    [ "HEAD" ] = true,
    [ "GET" ] = true,
    [ "OPTIONS" ] = true
}

--- Response header names differ in case between clients,
--- so they are always lowercased, repeated names are joined with `", "`.
---
---@param headers table<string, string> | nil
---@return dreamwork.std.http.ResponseHeaders
local function normalize_headers( headers )
    if headers == nil then
        return {}
    end

    -- `reqwest` already lowercases names and keeps one value per name
    if http_ClientName == "reqwest" then
        return headers
    end

    ---@type dreamwork.std.http.ResponseHeaders
    local normalized = {}

    for name, value in raw_pairs( headers ) do
        local lower_name = string_lower( name )

        -- `HTTP()` reports every header twice, in its original case and lowercased, only the lowercase copy is kept
        if lower_name == name or headers[ lower_name ] == nil then
            local previous = normalized[ lower_name ]
            if previous == nil then
                normalized[ lower_name ] = value
            else
                normalized[ lower_name ] = previous .. ", " .. value
            end
        end
    end

    return normalized
end

---@param a { [1]: string, [2]: string }
---@param b { [1]: string, [2]: string }
---@return boolean
local function compare_pairs( a, b )
    local a_name, b_name = a[ 1 ], b[ 1 ]
    if a_name == b_name then
        return a[ 2 ] < b[ 2 ]
    end

    return a_name < b_name
end

--- Collects the string pairs of a table sorted by name,
--- so equal tables always give the same order, non-string pairs are skipped like the clients do.
---
---@param tbl table
---@param lowercase boolean
---@return { [1]: string, [2]: string }[]
local function sorted_pairs( tbl, lowercase )
    local list, list_size = {}, 0

    for key, value in pairs( tbl ) do
        local key_str, value_str = tostring( key ), tostring( value )

        if lowercase then
            key_str = string_lower( key_str )
        end

        list_size = list_size + 1
        list[ list_size ] = { key_str, value_str }
    end

    if list_size > 1 then
        table_sort( list, compare_pairs )
    end

    return list
end

--- Serializes parameters as `application/x-www-form-urlencoded`,
--- plain tables are sorted, so the same parameters give the same url for caching.
---
---@param parameters dreamwork.std.http.Parameters | dreamwork.std.URL.SearchParams
---@return string
local function serialize_parameters( parameters )
    if URL_isSearchParams( parameters ) then
        return raw_tostring( parameters )
    end

    ---@diagnostic disable-next-line: param-type-mismatch
    return raw_tostring( URL_SearchParams( sorted_pairs( parameters, false ) ) )
end

---@param response dreamwork.std.http.Response
---@return dreamwork.std.http.Response
local function copy_response( response )
    ---@type dreamwork.std.http.ResponseHeaders
    local headers = {}

    for name, value in raw_pairs( response.headers ) do
        headers[ name ] = value
    end

    return {
        status = response.status,
        body = response.body,
        headers = headers,
        stale = response.stale
    }
end

---@type table<string, dreamwork.std.http.client.SessionCache>
local session_cache = {}

local session_cache_count = 0

---@param method string
---@param url string
---@param body string | nil
---@param content_type string | nil
---@param headers dreamwork.std.http.RequestHeaders
---@return string
local function session_identifier( method, url, body, content_type, headers )
    return json_serialize( { method, url, body or false, content_type or false, sorted_pairs( headers, true ) }, false )
end

--- Once the cache is full, expired entries are removed first, then the oldest one.
---
--- A lowered limit is reached gradually, one eviction per insert.
---
---@param entry dreamwork.std.http.client.SessionCache
---@param now number
local function session_insert( entry, now )
    local identifier = entry.identifier

    if session_cache[ identifier ] == nil then
        local limit = cache_entries.value
        if limit <= 0 then return end

        if session_cache_count >= limit then
            ---@type string | nil
            local oldest_identifier

            local oldest_start = now

            for other_identifier, other in raw_pairs( session_cache ) do
                local start = other.start
                if (now - start) >= other.age and not other.future:isPending() then
                    session_cache[ other_identifier ] = nil
                    session_cache_count = session_cache_count - 1
                elseif start <= oldest_start then
                    oldest_identifier, oldest_start = other_identifier, start
                end
            end

            if session_cache_count >= limit and oldest_identifier ~= nil then
                session_cache[ oldest_identifier ] = nil
                session_cache_count = session_cache_count - 1
            end
        end

        session_cache_count = session_cache_count + 1
    end

    session_cache[ identifier ] = entry
end

---@param entry dreamwork.std.http.client.SessionCache
local function session_remove( entry )
    local identifier = entry.identifier

    if session_cache[ identifier ] == entry then
        session_cache[ identifier ] = nil
        session_cache_count = session_cache_count - 1
    end
end

--- Parses the directives of a `Cache-Control` header, numbers for the ones with seconds.
---
---@param cache_control string
---@return table<string, ( boolean | number )>
local function parse_cache_control( cache_control )
    ---@type table<string, ( boolean | number )>
    local cache_options = {}

    for key, value in string_gmatch( string_lower( cache_control ), "([%w_-]+)=?\"?([%w_-]*)" ) do
        if string_find( value, "^%d+$" ) == nil then
            cache_options[ key ] = true
        else
            cache_options[ key ] = raw_tonumber( value, 10 )
        end
    end

    return cache_options
end

--- Returns the freshness lifetime of the response by its `Cache-Control` in seconds,
--- `0` if it has to be revalidated, `nil` if it must not be stored.
---
---@param cache_control string | nil
---@return integer | nil
local function freshness_lifetime( cache_control )
    if cache_control == nil then
        return 0
    end

    local cache_options = parse_cache_control( cache_control )

    if cache_options[ "no-store" ] then
        return nil
    elseif cache_options[ "no-cache" ] then
        return 0
    end

    -- `s-maxage` is meant for shared caches, this one is private
    local max_age = cache_options[ "max-age" ]
    if raw_type( max_age ) ~= "number" then
        return 0
    end

    ---@cast max_age integer
    return max_age
end

--- Returns the unix time in seconds the response is fresh until, `0` if it has to be revalidated.
---
---@param lifetime integer The freshness lifetime in seconds.
---@param age string | nil The `Age` header, the time the response already spent in shared caches.
---@return integer
local function fresh_until( lifetime, age )
    -- `Age` is digits only, other values are ignored
    if age ~= nil and string_find( age, "^%d+$" ) ~= nil then
        lifetime = lifetime - raw_tonumber( age, 10 )
    end

    if lifetime <= 0 then
        return 0
    end

    return time_now() + lifetime
end

--- Builds the response of a stored body.
---
---@param record dreamwork.storage.http.Record
---@param content string
---@param stale boolean | nil
---@return dreamwork.std.http.Response
local function stored_response( record, content, stale )
    return {
        status = 200,
        body = content,
        headers = {
            [ "content-type" ] = record.content_type,
            [ "etag" ] = record.etag,
            [ "last-modified" ] = record.modified
        },
        stale = stale
    }
end

--- The statuses answered with the stored body, the server can't give a fresh one now.
---
---@param status integer
---@param response_headers dreamwork.std.http.ResponseHeaders
---@return boolean
local function is_unavailable( status, response_headers )
    -- `403` with no requests left is how Github and others report rate limits
    return status >= 500 or status == 429 or (status == 403 and response_headers[ "x-ratelimit-remaining" ] == "0")
end

--- Keeps only successful responses, the lifetime can be shortened by `Cache-Control`.
---
---@param entry dreamwork.std.http.client.SessionCache
---@param response dreamwork.std.http.Response
local function session_update( entry, response )
    -- a stale body stands in for a failed request, the next one has to try again
    local status = response.status
    if entry.age <= 0 or status < 200 or status > 299 or response.stale then
        session_remove( entry )
        return
    end

    local cache_control = response.headers[ "cache-control" ]
    if cache_control == nil then return end

    local cache_options = parse_cache_control( cache_control )

    if cache_options[ "no-cache" ] or cache_options[ "no-store" ] then
        session_remove( entry )
        return
    end

    -- `s-maxage` is meant for shared caches, this one is private
    local max_age = cache_options[ "max-age" ]
    if raw_type( max_age ) == "number" then
        ---@cast max_age number
        if max_age <= 0 then
            session_remove( entry )
        elseif max_age < entry.age then
            entry.age = max_age
        end
    end
end

---@type table<integer, boolean>
local redirect_statuses = {
    [ 301 ] = true,
    [ 302 ] = true,
    [ 303 ] = true,
    [ 307 ] = true,
    [ 308 ] = true
}

--- Builds the options of the next request of a redirect, like browsers do:
--- `303` (and `301`/`302` after `POST`) switch to `GET` without a body,
--- credentials and the caller's `Cookie` header are not sent to another origin.
---
---@param options dreamwork.std.http.Request
---@param url dreamwork.std.URL
---@param method string
---@param body string | nil
---@param content_type string | nil
---@param status integer
---@param location string
---@return dreamwork.std.http.Request
local function redirect_options( options, url, method, body, content_type, status, location )
    local next_url = URL( location, url )

    ---@type dreamwork.std.http.Request
    local next_options = {}

    for key, value in raw_pairs( options ) do
        next_options[ key ] = value
    end

    next_options.url = next_url

    -- already serialized into the url or the body of the first request
    next_options.parameters = nil
    next_options.json = nil

    if (status == 303 and method ~= "HEAD") or ((status == 301 or status == 302) and method == "POST") then
        next_options.method = "GET"
        next_options.body = nil
        next_options.content_type = nil
    else
        next_options.method = method
        next_options.body = body
        next_options.content_type = content_type
    end

    if next_url.origin ~= url.origin then
        next_options.auth = nil

        local headers = options.headers
        if headers ~= nil then
            ---@type dreamwork.std.http.RequestHeaders
            local next_headers = {}

            for name, value in pairs( headers ) do
                local lower_name = string_lower( name )
                if lower_name ~= "authorization" and lower_name ~= "cookie" then
                    next_headers[ name ] = value
                end
            end

            next_options.headers = next_headers
        end
    end

    return next_options
end

--- Builds the response of the engine client, the cookie jar is updated before anything sees it.
---
---@param status integer
---@param response_body string
---@param raw_headers table<string, string> | nil
---@param cookies dreamwork.std.http.CookieJar | nil
---@param url dreamwork.std.URL
---@return dreamwork.std.http.Response
local function receive( status, response_body, raw_headers, cookies, url )
    local response_headers = normalize_headers( raw_headers )

    if cookies ~= nil then
        local set_cookie = response_headers[ "set-cookie" ]
        if set_cookie ~= nil then
            cookies:store( set_cookie, url )
        end
    end

    return {
        status = status,
        body = response_body,
        headers = response_headers
    }
end

--- Sends one request through the engine client, redirects are not followed here.
---
---@param request_options garrysmod.http.Request | gm_reqwest.Request | gm_chttp.Request
---@param cookies dreamwork.std.http.CookieJar | nil
---@param url dreamwork.std.URL
---@return dreamwork.std.http.Response
---@async
local function transmit( request_options, cookies, url )
    local future = Future()
    local url_string = request_options.url

    --- The Lua-side timeout, so a client that never calls back can't hang the coroutine.
    ---@type integer | nil
    local timeout_id

    function request_options.success( status, response_body, raw_headers )
        -- cancelled, timed out or already failed
        if not future:isPending() then return end

        if timeout_id ~= nil then
            clearTimeout( timeout_id )
        end

        local success, response = pcall( receive, status, response_body, raw_headers, cookies, url )
        if success then
            future:setResult( response )
        else
            ---@diagnostic disable-next-line: cast-type-mismatch
            ---@cast response string

            future:setError( response )
        end
    end

    ---@param reason string
    ---@param reason_ext string | nil `reqwest` only, the detailed error message.
    function request_options.failed( reason, reason_ext )
        if not future:isPending() then return end

        if timeout_id ~= nil then
            clearTimeout( timeout_id )
        end

        future:setError( http_Error( nil, url_string, reason_ext or reason ) )
    end

    local timeout = request_options.timeout

    dreamwork_Logger:debug( "%s HTTP request to '%s', using '%s', with timeout %f seconds.", request_options.method, url_string, http_ClientName, timeout )

    -- armed before sending, the client may call back synchronously
    if timeout > 0 then
        timeout_id = setTimeout( request_options.failed, timeout + timeout_grace.value, "timed out, the http client did not respond" )
    end

    local success, sent = pcall( http_request, request_options )
    if not success then
        request_options.failed( raw_tostring( sent ) )
    elseif sent == false then
        request_options.failed( "connection to '" .. http_ClientName .. "' http client was failed" )
    end

    return future:await()
end

--- The statuses sent again by `retries`, the server may answer them later.
---
---@type table<integer, boolean>
local retry_statuses = {
    [ 429 ] = true,
    [ 502 ] = true,
    [ 503 ] = true,
    [ 504 ] = true
}

--- The longest wait before a retry in seconds, a longer `Retry-After` is not waited for.
local MAX_RETRY_DELAY = 60

--- Returns the wait before the next try in seconds, `nil` if the server asks to wait too long.
---
---@param attempt integer The number of the failed try, from `1`.
---@param retry_after string | nil The `Retry-After` header, only its seconds form is used.
---@return number | nil
local function retry_delay( attempt, retry_after )
    if retry_after ~= nil and string_find( retry_after, "^%d+$" ) ~= nil then
        local seconds = raw_tonumber( retry_after, 10 )
        if seconds > MAX_RETRY_DELAY then
            return nil
        end

        return seconds
    end

    -- 1, 2, 4, 8... seconds
    local delay = 2 ^ (attempt - 1)
    if delay > MAX_RETRY_DELAY then
        return MAX_RETRY_DELAY
    end

    return delay
end

--- Sends the request through the engine client, failed requests and `429`, `502`, `503`, `504` are sent again up to `retries` times.
---
---@param request_options garrysmod.http.Request | gm_reqwest.Request | gm_chttp.Request
---@param cookies dreamwork.std.http.CookieJar | nil
---@param url dreamwork.std.URL
---@param retries integer
---@return dreamwork.std.http.Response
---@async
local function transmit_retrying( request_options, cookies, url, retries )
    if retries <= 0 then
        return transmit( request_options, cookies, url )
    end

    local attempt = 0

    ::send_attempt::

    attempt = attempt + 1

    local success, result = pcall( transmit, request_options, cookies, url )

    if attempt <= retries then
        ---@type number | nil
        local delay

        if not success then
            if futures_isCancel( result ) then
                error( result, 0 )
            end

            delay = retry_delay( attempt, nil )
        elseif retry_statuses[ result.status ] then
            delay = retry_delay( attempt, result.headers[ "retry-after" ] )
        end

        if delay ~= nil then
            dreamwork_Logger:debug( "Retrying '%s' in %f seconds, %d of %d.", request_options.url, delay, attempt, retries )
            futures_sleep( delay )
            goto send_attempt
        end
    end

    if not success then
        error( result, 0 )
    end

    return result
end

--- Runs a disk cache action, a failure is only reported, the response is good anyway.
---
---@param action fun( url: string, ...: any )
---@param description string
---@param url string
---@param ... any
local function disk_try( action, description, url, ... )
    local success, message = pcall( action, url, ... )
    if not success then
        dreamwork_Logger:warn( "Failed to %s of '%s': %s", description, url, message )
    end
end

--- Looks up the stored body of the request, a fresh one is the response, an outdated one adds the validators to the headers.
---
---@param state dreamwork.std.http.client.DiskState
---@param headers dreamwork.std.http.RequestHeaders
---@return dreamwork.std.http.Response | nil response The stored body, if it is fresh.
---@async
local function disk_lookup( state, headers )
    local url_string = state.url

    local record, content = disk_read( url_string )
    if record == nil then
        return nil
    end

    ---@cast content string

    -- fresh by `Cache-Control: max-age`, no request at all
    if record.expires > time_now() then
        disk_try( disk_touch, "mark the cached body as used", url_string )
        return stored_response( record, content, nil )
    end

    if record.etag ~= nil then
        headers[ "If-None-Match" ] = record.etag
    end

    if record.modified ~= nil then
        headers[ "If-Modified-Since" ] = record.modified
    end

    state.record, state.content = record, content
    return nil
end

--- Applies the response of the network to the disk cache:
--- `304` is answered with the stored body, `200` replaces it, an unavailable server gets the stale one.
---
---@param state dreamwork.std.http.client.DiskState
---@param response dreamwork.std.http.Response
---@return dreamwork.std.http.Response
---@async
local function disk_resolve( state, response )
    local url_string = state.url
    local record, content = state.record, state.content

    local status = response.status
    local response_headers = response.headers

    if status == 304 then
        -- only the validators sent by this request have their content stored
        if content ~= nil then
            ---@cast record dreamwork.storage.http.Record

            response.status, response.body = 200, content

            -- `304` has no body headers
            if response_headers[ "content-type" ] == nil then
                response_headers[ "content-type" ] = record.content_type
            end

            -- a `304` updates only what it carries
            local cache_control = response_headers[ "cache-control" ]

            local lifetime = record.lifetime
            if cache_control ~= nil then
                lifetime = freshness_lifetime( cache_control ) or 0
            end

            disk_try( disk_revalidate, "mark the cached body as used", url_string,
                response_headers.etag or record.etag,
                response_headers[ "last-modified" ] or record.modified,
                lifetime, fresh_until( lifetime, response_headers.age )
            )
        end
    elseif status == 200 then
        local response_body = response.body
        local etag_value = response_headers.etag
        local modified = response_headers[ "last-modified" ]
        local lifetime = freshness_lifetime( response_headers[ "cache-control" ] )
        local expires = lifetime ~= nil and fresh_until( lifetime, response_headers.age ) or 0

        -- too large bodies and the ones that can't be revalidated or kept fresh are not cached
        if lifetime ~= nil and #response_body <= state.size and (etag_value ~= nil or modified ~= nil or expires ~= 0) then
            ---@cast lifetime integer

            disk_try( disk_write, "cache the body", url_string, {
                etag = etag_value,
                modified = modified,
                content_type = response_headers[ "content-type" ],
                lifetime = lifetime,
                expires = expires,
                checksum = 0
            }, response_body )
        elseif content ~= nil then
            disk_try( disk_delete, "drop the cached body", url_string )
        end
    elseif content ~= nil then
        if is_unavailable( status, response_headers ) then
            ---@cast record dreamwork.storage.http.Record

            dreamwork_Logger:warn( "HTTP %d from '%s', the cached body is used.", status, url_string )
            disk_try( disk_touch, "mark the cached body as used", url_string )

            return stored_response( record, content, true )
        end

        -- moved or gone, the stored body is outdated
        if status >= 300 and status < 500 then
            disk_try( disk_delete, "drop the cached body", url_string )
        end
    end

    return response
end

---@type fun( options: dreamwork.std.http.Request, redirects: integer ): dreamwork.std.http.Response
local send_request

--- Sends the prepared request with the disk cache of `store` and follows the redirects that the engine client stops at.
---
---@param options dreamwork.std.http.Request
---@param redirects integer
---@param url dreamwork.std.URL
---@param request_options garrysmod.http.Request | gm_reqwest.Request | gm_chttp.Request
---@param has_validator boolean
---@return dreamwork.std.http.Response
---@async
local function perform( options, redirects, url, request_options, has_validator )
    local method = request_options.method
    ---@cast method string

    local url_string = request_options.url

    ---@type dreamwork.std.http.client.DiskState | nil
    local state

    if options.store == true and method == "GET" then
        local size = options.store_size
        if raw_type( size ) ~= "number" then
            size = cache_size.value * 1024
        end

        state = {
            url = url_string,
            size = size
        }

        -- the caller's own validators keep the stored body out of it
        if not has_validator then
            local fresh = disk_lookup( state, request_options.headers )
            if fresh ~= nil then
                return fresh
            end
        end
    end

    local cookies = options.cookies

    -- `chttp` can stop at redirects, so they are followed here and the cookies of every hop are stored
    local follow_redirects = cookies ~= nil and http_ClientName == "chttp"
    if follow_redirects then
        request_options.noredirect = true
    end

    local retries = options.retries
    if raw_type( retries ) ~= "number" then
        retries = 0
    end

    ---@cast retries integer

    ---@type dreamwork.std.http.Response
    local response

    if state == nil then
        response = transmit_retrying( request_options, cookies, url, retries )
    elseif state.content == nil then
        response = disk_resolve( state, transmit_retrying( request_options, cookies, url, retries ) )
    else
        local success, result = pcall( transmit_retrying, request_options, cookies, url, retries )
        if success then
            response = disk_resolve( state, result )
        elseif futures_isCancel( result ) then
            error( result, 0 )
        else
            local record = state.record
            ---@cast record dreamwork.storage.http.Record

            -- the stored body is better than nothing
            dreamwork_Logger:warn( "HTTP request to '%s' failed (%s), the cached body is used.", url_string, raw_tostring( result ) )
            disk_try( disk_touch, "mark the cached body as used", url_string )

            response = stored_response( record, state.content, true )
        end
    end

    if follow_redirects then
        local status = response.status
        if redirect_statuses[ status ] then
            local location = response.headers.location
            if location ~= nil then
                -- copied into the options of every hop by `redirect_options`
                local max_redirects = options.max_redirects
                if raw_type( max_redirects ) ~= "number" then
                    max_redirects = max_redirects_default.value
                end

                if redirects >= max_redirects then
                    error( http_Error( status, url_string, "too many redirects" ), 2 )
                end

                return send_request( redirect_options( options, url, method, request_options.body, request_options.type, status, location ), redirects + 1 )
            end
        end
    end

    return response
end

---@param options dreamwork.std.http.Request
---@param redirects integer The number of redirects followed in Lua so far.
---@return dreamwork.std.http.Response
---@async
function send_request( options, redirects )
    local method = options.method
    if method == nil then
        method = "GET"
    elseif raw_type( method ) == "string" then
        method = string_upper( method )
    end

    if not supported_methods[ method ] then
        error( string_format( "unsupported http method '%s'", raw_tostring( method ) ), 2 )
    end

    ---@type dreamwork.std.URL
    local url

    local url_value = options.url
    if raw_type( url_value ) == "string" then
        ---@cast url_value string
        url = URL( url_value )
    else
        ---@cast url_value dreamwork.std.URL
        url = url_value
    end

    -- credentials and fragment are never part of the sent url
    local url_search = url.search
    local url_string = string_format( "%s//%s%s%s", url.protocol, url.host, url.pathname, url_search )

    local body = options.body
    local content_type = options.content_type

    local json_value = options.json
    if json_value ~= nil then
        if body ~= nil then
            error( "`body` and `json` cannot be used together", 2 )
        end

        body = json_encode( json_value, false )

        if content_type == nil then
            content_type = "application/json; charset=utf-8"
        end
    end

    -- parameters are serialized here, so every client sends repeated names and the same encoding
    local parameters = options.parameters
    if parameters ~= nil then
        local query = serialize_parameters( parameters )
        if query ~= "" then
            if query_methods[ method ] then
                if url_search == "" then
                    url_string = url_string .. "?" .. query
                else
                    url_string = url_string .. "&" .. query
                end
            elseif body == nil then
                if content_type == nil then
                    content_type = "application/x-www-form-urlencoded"
                elseif string_find( content_type, "^application/x%-www%-form%-urlencoded" ) == nil then
                    error( "parameters can only be sent as 'application/x-www-form-urlencoded', use `body` for '" .. content_type .. "'", 2 )
                end

                body = query
            end
        end
    end

    -- request headers
    ---@type dreamwork.std.http.RequestHeaders
    local headers = {}

    local has_authorization, has_user_agent = false, false

    --- The caller's own validators, the disk cache stays out of such requests.
    local has_validator = false

    ---@type string | nil
    local cookie_name

    local options_headers = options.headers
    if options_headers ~= nil then
        for name, value in pairs( options_headers ) do
            local lower_name = string_lower( name )

            -- sent as the content type of the client, never twice, `content_type` wins
            if lower_name == "content-type" then
                if content_type == nil then
                    content_type = value
                end
            else
                headers[ name ] = value
            end

            if lower_name == "authorization" then
                has_authorization = true
            elseif lower_name == "cookie" then
                cookie_name = name
            elseif lower_name == "if-none-match" or lower_name == "if-modified-since" then
                has_validator = true
            elseif lower_name == "user-agent" then
                has_user_agent = true
            end
        end
    end

    -- the content type describes the body only
    if body == nil then
        content_type = nil
    elseif content_type == nil then
        content_type = "text/plain; charset=utf-8"
    end

    -- authorization header
    if not has_authorization then
        local auth = options.auth
        if auth == nil then
            local username, password = url.username, url.password
            if username ~= nil or password ~= nil then
                headers.Authorization = "Basic " .. base64_encode( URL_decodeURIComponent( username or "" ) .. ":" .. URL_decodeURIComponent( password or "" ) )
            end
        else
            local token = auth.token
            if token == nil then
                headers.Authorization = "Basic " .. base64_encode( (auth.username or "") .. ":" .. (auth.password or "") )
            else
                headers.Authorization = "Bearer " .. token
            end
        end
    end

    -- user-agent header, read on every request, so changes to `engine.http.UserAgent` apply
    if http_ClientName == "garrysmod" then
        headers[ "User-Agent" ] = nil
    else
        if not has_user_agent then
            headers[ "User-Agent" ] = engine_http.UserAgent
        end
    end

    -- identical requests share one, the cookie and validator headers are added after the key
    local cache = options.cache == true
    local cookies = options.cookies

    ---@type string | nil
    local identifier

    if cache or (cookies == nil and (method == "GET" or method == "HEAD")) then
        identifier = session_identifier( method, url_string, body, content_type, headers )

        local entry = session_cache[ identifier ]
        if entry ~= nil then
            local entry_future = entry.future
            if entry_future:isPending() or (cache and (dreamwork_getUpTime() - entry.start) < entry.age) then
                return copy_response( entry_future:await() )
            end
        end
    end

    -- cookie header
    if cookies ~= nil then
        local header_value = cookies:header( url )
        if header_value ~= nil then
            if cookie_name == nil then
                headers.Cookie = header_value
            else
                headers[ cookie_name ] = headers[ cookie_name ] .. "; " .. header_value
            end
        end
    end

    -- request timeout
    local timeout = options.timeout
    if raw_type( timeout ) ~= "number" then
        timeout = timeout_default.value
    end

    ---@cast timeout number

    ---@type garrysmod.http.Request | gm_reqwest.Request | gm_chttp.Request
    local request_options = {
        method = method,
        url = url_string,
        headers = headers,
        body = body,
        type = content_type,
        -- `HTTP()` fails at once with `0`, so "no timeout" is a day for the engine clients
        timeout = timeout > 0 and timeout or 86400
    }

    if identifier == nil then
        return perform( options, redirects, url, request_options, has_validator )
    end

    local cache_ttl = 0
    if cache then
        cache_ttl = options.cache_ttl
        if raw_type( cache_ttl ) ~= "number" then
            cache_ttl = cache_ttl_default.value * 60
        end
    end

    ---@cast cache_ttl number

    local now = dreamwork_getUpTime()

    -- resolved with the final response, after the redirects and the disk cache
    ---@type dreamwork.std.http.client.SessionCache
    local entry = {
        identifier = identifier,
        future = Future(),
        start = now,
        age = cache_ttl
    }

    session_insert( entry, now )

    local success, response = pcall( perform, options, redirects, url, request_options, has_validator )
    if not success then
        ---@diagnostic disable-next-line: cast-type-mismatch
        ---@cast response string | dreamwork.std.Error

        session_remove( entry )
        entry.future:setError( response )
        error( response, 0 )
    end

    session_update( entry, response )
    entry.future:setResult( response )

    -- the response is shared, every caller gets its own copy
    return copy_response( response )
end

--- [SHARED AND MENU]
---
--- Executes an asynchronous http request with the given options.
---
--- Response header names are always lowercase.
---
--- Responses shared by identical requests (`cache`, or **GET** and **HEAD** sent at the same time) are copies, so they can be changed freely.
---
--- With `cookies` and the `chttp` client, redirects are followed in Lua (up to `max_redirects`),
--- so the cookies set by every redirect response are stored.
---
---@see dreamwork.std.http.Request for the request options structure.
---@see dreamwork.std.http.Response for the response structure.
---
---@param options dreamwork.std.http.Request The request options.
---@return dreamwork.std.Task<dreamwork.std.http.Response> future Resolves with the response, fails with `http.Error`.
---@nodiscard
function client.request( options )
    return Task( send_request, options, 0 )
end

--- [SHARED AND MENU]
---
--- Prunes the disk cache of `store` requests: removes the records not used for `dreamwork_cache_lifetime` days.
---
--- Their files are deleted by `dreamwork.cleanup`, a body is never kept longer than its record.
---
client.pruneCache = prune_cache

do

    local client_request = client.request

    --- [SHARED AND MENU]
    ---
    --- Sends a GET request.
    ---
    ---@param url dreamwork.std.http.RequestURL The URL to send the request to.
    ---@param headers dreamwork.std.http.RequestHeaders? The headers to send with the request.
    ---@param timeout integer? The timeout in seconds.
    ---@return dreamwork.std.Task<dreamwork.std.http.Response> future Resolves with the response.
    ---@nodiscard
    function client.get( url, headers, timeout )
        return client_request( {
            method = "GET",
            url = url,
            headers = headers,
            timeout = timeout
        } )
    end

    --- [SHARED AND MENU]
    ---
    --- Sends a POST request.
    ---
    ---@param url dreamwork.std.http.RequestURL The URL to send the request to.
    ---@param parameters dreamwork.std.http.Parameters? The body to send with the request.
    ---@param headers dreamwork.std.http.RequestHeaders? The headers to send with the request.
    ---@param timeout integer? The timeout in seconds.
    ---@return dreamwork.std.Task<dreamwork.std.http.Response> future Resolves with the response.
    ---@nodiscard
    function client.post( url, parameters, headers, timeout )
        return client_request( {
            method = "POST",
            url = url,
            parameters = parameters,
            headers = headers,
            timeout = timeout
        } )
    end

    --- [SHARED AND MENU]
    ---
    --- Sends a PUT request.
    ---
    ---@param url dreamwork.std.http.RequestURL The URL to send the request to.
    ---@param parameters dreamwork.std.http.Parameters? The body to send with the request.
    ---@param headers dreamwork.std.http.RequestHeaders? The headers to send with the request.
    ---@param timeout integer? The timeout in seconds.
    ---@return dreamwork.std.Task<dreamwork.std.http.Response> future Resolves with the response.
    ---@nodiscard
    function client.put( url, parameters, headers, timeout )
        return client_request( {
            method = "PUT",
            url = url,
            parameters = parameters,
            headers = headers,
            timeout = timeout
        } )
    end

    --- [SHARED AND MENU]
    ---
    --- Sends a PATCH request.
    ---
    ---@param url dreamwork.std.http.RequestURL The URL to send the request to.
    ---@param parameters dreamwork.std.http.Parameters? The body to send with the request.
    ---@param headers dreamwork.std.http.RequestHeaders? The headers to send with the request.
    ---@param timeout integer? The timeout in seconds.
    ---@return dreamwork.std.Task<dreamwork.std.http.Response> future Resolves with the response.
    ---@nodiscard
    function client.patch( url, parameters, headers, timeout )
        return client_request( {
            method = "PATCH",
            url = url,
            parameters = parameters,
            headers = headers,
            timeout = timeout
        } )
    end

    --- [SHARED AND MENU]
    ---
    --- Sends a DELETE request.
    ---
    ---@param url dreamwork.std.http.RequestURL The URL to send the request to.
    ---@param headers dreamwork.std.http.RequestHeaders? The headers to send with the request.
    ---@param timeout integer? The timeout in seconds.
    ---@return dreamwork.std.Task<dreamwork.std.http.Response> future Resolves with the response.
    ---@nodiscard
    function client.delete( url, headers, timeout )
        return client_request( {
            method = "DELETE",
            url = url,
            headers = headers,
            timeout = timeout
        } )
    end

    --- [SHARED AND MENU]
    ---
    --- Sends an OPTIONS request.
    ---
    ---@param url dreamwork.std.http.RequestURL The URL to send the request to.
    ---@param headers dreamwork.std.http.RequestHeaders? The headers to send with the request.
    ---@param timeout integer? The timeout in seconds.
    ---@return dreamwork.std.Task<dreamwork.std.http.Response> future Resolves with the response.
    ---@nodiscard
    function client.options( url, headers, timeout )
        return client_request( {
            method = "OPTIONS",
            url = url,
            headers = headers,
            timeout = timeout
        } )
    end

    --- [SHARED AND MENU]
    ---
    --- Sends a HEAD request.
    ---
    ---@param url dreamwork.std.http.RequestURL The URL to send the request to.
    ---@param headers dreamwork.std.http.RequestHeaders? The headers to send with the request.
    ---@param timeout integer? The timeout in seconds.
    ---@return dreamwork.std.Task<dreamwork.std.http.Response> future Resolves with the response.
    ---@nodiscard
    function client.head( url, headers, timeout )
        return client_request( {
            url = url,
            method = "HEAD",
            headers = headers,
            timeout = timeout
        } )
    end

end
