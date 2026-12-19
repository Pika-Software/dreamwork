local dreamwork_Logger = dreamwork.Logger

local dreamwork_storage = dreamwork.storage
local storage_dns = dreamwork_storage.dns

---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_type = raw.type
local raw_next = raw.next
local raw_tonumber = raw.tonumber
local raw_tostring = raw.tostring

local math = std.math
local math_huge = math.huge
local math_floor = math.floor
local math_min, math_max = math.min, math.max

local table = std.table
local table_isSequential = table.isSequential

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local string = std.string
local string_find = string.find
local string_gsub = string.gsub
local string_match = string.match
local string_lower = string.lower
local string_upper = string.upper
local string_format = string.format
local string_gmatch = string.gmatch

local class = std.class

local time = std.time
local time_now = time.now

local console = std.console
local console_Variable = console.Variable

local json = std.json
local json_deserialize = json.deserialize

local error = std.error
local pcall = std.pcall

local http = std.http
local HTTPError = http.Error
local http_client = http.client

local URL = std.URL
local URL_parse = URL.parse
local URL_domainToASCII = URL.domainToASCII

local Task = std.Task


--- [SHARED AND MENU]
---
--- The DNS library, name resolution over DNS-over-HTTPS.
---
---@class dreamwork.std.dns
local dns = std.dns
std.dns = dns

local DNSError = dns.Error


--- Expired entries are swept from the cache once per this many insertions.
local SWEEP_INTERVAL = 64

--- The endpoints of new resolvers, in fallback order.
local DEFAULT_ENDPOINTS = {
    "https://cloudflare-dns.com/dns-query",
    "https://dns.google/resolve",
}

---@type dreamwork.std.console.Variable<string>
local endpoints_variable = console_Variable( {
    name = dreamwork.selectVariableName( "dns_endpoints" ),
    description = "The DNS-over-HTTPS endpoints of the dreamwork DNS resolver, separated by spaces, in fallback order.",
    type = "string",
    default = DEFAULT_ENDPOINTS[ 1 ] .. " " .. DEFAULT_ENDPOINTS[ 2 ],
    archive = true,
    hidden = true
} )

---@type dreamwork.std.console.Variable<integer>
local negative_ttl_variable = console_Variable( {
    name = dreamwork.selectVariableName( "dns_negative_ttl" ),
    description = "The longest time a missing DNS name or record type is cached, in seconds, 0 disables it.",
    type = "integer",
    default = 300,
    min = 0,
    max = 86400,
    archive = true,
    hidden = true
} )

---@type table<string, integer>
local types = {
    A = 1,
    NS = 2,
    CNAME = 5,
    SOA = 6,
    PTR = 12,
    MX = 15,
    TXT = 16,
    AAAA = 28,
    SRV = 33,
    NAPTR = 35,
    DS = 43,
    SSHFP = 44,
    RRSIG = 46,
    DNSKEY = 48,
    TLSA = 52,
    SVCB = 64,
    HTTPS = 65,
    CAA = 257
}

--- [SHARED AND MENU]
---
--- The codes of the known record types by their names, `std.dns.types.AAAA` is `28`.
---
--- Other types are given by their code.
---
dns.types = types

---@param name string
---@param record_type string | integer | nil
---@return string key
---@return string owner
---@return integer code
local function question( name, record_type )
    if name ~= "." then
        name = string_gsub( URL_domainToASCII( name ), "%.$", "" )

        if name == "" or #name > 253 or string_find( name, "^%." ) or string_find( name, "%.$" ) or string_find( name, "..", 1, true ) then
            error( "Invalid DNS name" )
        end

        for label in string_gmatch( name, "[^.]+" ) do
            if #label > 63 then
                error( "DNS label is too long" )
            end
        end
    end

    local code = record_type
    if code == nil then
        code = 1
    elseif raw_type( code ) == "string" then
        code = types[ string_upper( code ) ] or raw_tonumber( code )
    end

    if code == nil or code ~= math_floor( code ) or code < 1 or code > 65535 then
        error( "Invalid DNS record type" )
    end

    ---@cast code integer
    return code .. " " .. name, name, code
end

--- Providers disagree on the trailing dot (Google keeps it, Cloudflare drops it).
---
---@param name string
---@return string
local function normalize_name( name )
    if name == "." then
        return name
    end

    return (string_gsub( string_lower( name ), "%.$", "" ))
end

---@param records dreamwork.std.dns.Record[]
---@param remaining integer | nil The seconds left until the entry expires, `nil` keeps the stored TTLs.
---@return dreamwork.std.dns.Record[]
local function copy_records( records, remaining )
    ---@type dreamwork.std.dns.Record[]
    local result = {}

    for i = 1, #records, 1 do
        local record = records[ i ]
        local ttl = record.ttl

        if ttl ~= nil and remaining ~= nil then
            ttl = remaining
        end

        result[ i ] = {
            name = record.name,
            type = record.type,
            data = record.data,
            ttl = ttl
        }
    end

    return result
end

--- Returns a copy of the unexpired entry, an expired one is deleted.
---
---@param store dreamwork.std.dns.Store
---@param key string
---@return dreamwork.std.dns.Record[] | nil records
---@return integer | nil rcode
local function read_entry( store, key )
    local entry = store.read( key )
    if entry == nil then
        return nil, nil
    end

    local expires = entry.expires
    if expires == 0 then
        return copy_records( entry.records, nil ), entry.rcode
    end

    local remaining = expires - time_now( "s", true )
    if remaining > 0 then
        return copy_records( entry.records, math_floor( remaining ) ), entry.rcode
    end

    store.delete( key )
    return nil, nil
end

---@param state dreamwork.std.dns.State
---@param key string
---@param records dreamwork.std.dns.Record[]
---@param rcode integer
---@param lifetime number
local function cache_store( state, key, records, rcode, lifetime )
    local cache = state.cache
    local now = time_now( "s", true )

    local inserts = state.inserts + 1
    if inserts >= SWEEP_INTERVAL then
        inserts = 0
        cache.prune( now )
    end

    state.inserts = inserts

    cache.write( key, {
        records = records,
        rcode = rcode,
        expires = now + lifetime
    } )
end

--- An in-memory store with the functions of `dreamwork.storage.dns.cache`.
---
---@return dreamwork.std.dns.Store
local function memory_store()
    ---@type table<string, dreamwork.std.dns.Entry>
    local entries = {}

    return {
        read = function( key )
            return entries[ key ]
        end,
        write = function( key, entry )
            entries[ key ] = entry
        end,
        delete = function( key )
            entries[ key ] = nil
        end,
        clear = function()
            entries = {}
        end,
        prune = function( now )
            for key, entry in raw_next, entries do
                local expires = entry.expires
                if expires ~= 0 and expires <= now then
                    entries[ key ] = nil
                end
            end
        end
    }
end

---@param state dreamwork.std.dns.State
---@param name string
---@param record_type ( string | integer )?
---@return dreamwork.std.dns.Record[] | nil
local function get_records( state, name, record_type )
    return (read_entry( state.records, question( name, record_type ) ))
end

---@param state dreamwork.std.dns.State
---@param name string
---@param record_type string | integer
---@param values ( string | dreamwork.std.dns.LocalRecord )[]
local function set_records( state, name, record_type, values )
    local key, owner, code = question( name, record_type )

    local records = {}

    ---@type number | nil
    local lifetime

    for i = 1, #values, 1 do
        local value = values[ i ]

        ---@type string
        local data

        ---@type integer | nil
        local ttl

        if raw_type( value ) == "string" then
            data = value
        else
            ---@cast value dreamwork.std.dns.LocalRecord
            data, ttl = value.data, value.ttl

            if ttl ~= nil then
                lifetime = math_min( lifetime or ttl, ttl )
            end
        end

        records[ i ] = {
            name = owner,
            type = code,
            data = data,
            ttl = ttl
        }
    end

    state.records.write( key, {
        records = records,
        rcode = 0,
        expires = lifetime == nil and 0 or time_now( "s", true ) + lifetime
    } )
end

---@param state dreamwork.std.dns.State
---@param name string
---@param record_type ( string | integer )?
local function remove_records( state, name, record_type )
    state.records.delete( question( name, record_type ) )
end

---@param state dreamwork.std.dns.State
local function clear_cache( state )
    state.cache.clear()
    state.pending = {}
    state.inserts = 0
end

---@return dreamwork.std.dns.Stats
local function new_stats()
    return {
        lookups = 0,
        static_hits = 0,
        cache_hits = 0,
        requests = 0,
        failures = 0,
        missing = 0
    }
end

---@param state dreamwork.std.dns.State
---@return dreamwork.std.dns.Status
local function get_stats( state )
    local stats = state.stats
    local endpoints = state.endpoints

    local endpoints_copy = {}
    for i = 1, #endpoints, 1 do
        endpoints_copy[ i ] = endpoints[ i ]
    end

    return {
        lookups = stats.lookups,
        static_hits = stats.static_hits,
        cache_hits = stats.cache_hits,
        requests = stats.requests,
        failures = stats.failures,
        missing = stats.missing,
        endpoints = endpoints_copy,
        endpoint = endpoints[ state.current ]
    }
end

---@type table<dreamwork.std.dns.DoH, dreamwork.std.dns.State>
local states = {}
gc_setTableRules( states, true, false )

--- [SHARED AND MENU]
---
--- A DNS-over-HTTPS resolver with its own cache and manual records.
---
--- Uses the JSON API (`application/dns-json`) served by Cloudflare and Google.
---
--- Manual records work like a hosts file: they answer before the cache and the network,
--- and clearing the cache keeps them.
---
---@class dreamwork.std.dns.DoH : dreamwork.std.Object
---@field __class dreamwork.std.dns.DoHClass
local DoH = class.base( "dns.DoH", true )

---@param key string
---@protected
function DoH:__newindex( key )
    error( string_format( "attempt to modify unknown dns.DoH property '%s'", key ), 2 )
end

---@param endpoints ( string | string[] )?
---@protected
function DoH:__init( endpoints )
    ---@type string[]
    local list

    if endpoints == nil then
        list = { DEFAULT_ENDPOINTS[ 1 ], DEFAULT_ENDPOINTS[ 2 ] }
    elseif raw_type( endpoints ) == "string" then
        list = { endpoints }
    else
        list = {}

        for i = 1, #endpoints, 1 do
            list[ i ] = endpoints[ i ]
        end
    end

    if list[ 1 ] == nil then
        error( "DoH requires at least one endpoint" )
    end

    for i = 1, #list, 1 do
        if URL_parse( list[ i ] ).scheme ~= "https" then
            error( "DoH requires an HTTPS endpoint" )
        end
    end

    states[ self ] = {
        endpoints = list,
        current = 1,
        records = memory_store(),
        cache = memory_store(),
        pending = {},
        inserts = 0,
        stats = new_stats()
    }
end

--- [SHARED AND MENU]
---
--- Returns a copy of the manual records for one question, or nil if there are none.
---
---@param name string
---@param record_type ( string | integer )?
---@return dreamwork.std.dns.Record[] | nil
function DoH:getRecords( name, record_type )
    return get_records( states[ self ], name, record_type )
end

--- [SHARED AND MENU]
---
--- Replaces the manual records for one question. Strings are shorthand for records without a TTL.
---
--- The whole set expires at its shortest TTL, omit all TTLs to keep it until removed.
--- Records without a TTL report `ttl = nil` even when others in the same set have one.
---
--- An empty list answers the question with no records.
---
---@param name string
---@param record_type string | integer
---@param values ( string | dreamwork.std.dns.LocalRecord )[]
function DoH:setRecords( name, record_type, values )
    set_records( states[ self ], name, record_type, values )
end

--- [SHARED AND MENU]
---
--- Removes the manual records for one question, the cache and the network answer it again.
---
---@param name string
---@param record_type ( string | integer )?
function DoH:removeRecords( name, record_type )
    remove_records( states[ self ], name, record_type )
end

--- [SHARED AND MENU]
---
--- Removes all manual records.
function DoH:clearRecords()
    states[ self ].records.clear()
end

--- [SHARED AND MENU]
---
--- Clears the cached answers, manual records are kept.
---
--- Lookups already in flight are not cached when they finish.
function DoH:clear()
    clear_cache( states[ self ] )
end

--- [SHARED AND MENU]
---
--- Returns the counters of this resolver and its endpoints.
---
---@return dreamwork.std.dns.Status
function DoH:getStats()
    return get_stats( states[ self ] )
end

--- The negative caching time from the SOA record in the authority section (RFC 2308).
---
---@param authority any
---@param age integer
---@return number lifetime
local function negative_lifetime( authority, age )
    if raw_type( authority ) ~= "table" then
        return 0
    end

    for i = 1, #authority, 1 do
        local record = authority[ i ]
        if raw_type( record ) == "table" and record.type == 6 and raw_type( record.TTL ) == "number" and raw_type( record.data ) == "string" then
            local minimum = raw_tonumber( string_match( record.data, "(%d+)%s*$" ) )
            if minimum ~= nil then
                return math_max( 0, math_min( record.TTL, minimum, negative_ttl_variable.value ) - age )
            end
        end
    end

    return 0
end

--- Sends one question to one endpoint.
---
--- Throws on transport failures, malformed responses and response codes another endpoint may answer differently.
---
---@param endpoint string
---@param name string
---@param record_type integer
---@return dreamwork.std.dns.Record[] records
---@return integer rcode `0` or `3`.
---@return number lifetime How long the answer can be cached, in seconds.
local function fetch( endpoint, name, record_type )
    -- looked up per call, tests swap `http.client.request`
    local response = http_client.request( {
        method = "GET",
        url = endpoint,
        headers = {
            Accept = "application/dns-json",
        },
        parameters = {
            name = name,
            type = raw_tostring( record_type ),
        }
    } ):await()

    if response.status ~= 200 then
        error( HTTPError( response.status, endpoint ) )
    end

    local success, message = pcall( json_deserialize, response.body )
    if not success or raw_type( message.Status ) ~= "number" then
        error( DNSError( nil, name, "Invalid DNS response" ) )
    end

    ---@cast message dreamwork.std.dns.DoH.Message

    local rcode = message.Status
    if message.TC then
        error( DNSError( nil, name, "Truncated DNS response" ) )
    elseif rcode ~= 0 and rcode ~= 3 then
        error( DNSError( rcode, name ) )
    end

    local answers = message.Answer
    if answers == nil then
        answers = {}
    elseif raw_type( answers ) ~= "table" or not table_isSequential( answers ) then
        error( DNSError( nil, name, "Invalid DNS answer section" ) )
    end

    local headers = response.headers
    local age = math_max( 0, math_floor( headers and raw_tonumber( headers.age ) or 0 ) )

    local records = {}
    local lifetime = math_huge

    for i = 1, #answers, 1 do
        local answer = answers[ i ]
        if raw_type( answer ) ~= "table" or raw_type( answer.name ) ~= "string" or raw_type( answer.type ) ~= "number"
            or raw_type( answer.data ) ~= "string" or raw_type( answer.TTL ) ~= "number" or answer.TTL < 0
            or answer.TTL ~= math_floor( answer.TTL ) or answer.TTL > 2147483647
            or answer.type ~= math_floor( answer.type ) or answer.type < 1 or answer.type > 65535 then
            error( DNSError( nil, name, "Invalid DNS answer record" ) )
        end

        local ttl = math_max( 0, answer.TTL - age )
        lifetime = math_min( lifetime, ttl )

        records[ i ] = {
            name = normalize_name( answer.name ),
            type = answer.type,
            data = answer.data,
            ttl = ttl
        }
    end

    if records[ 1 ] == nil then
        lifetime = negative_lifetime( message.Authority, age )
    end

    return records, rcode, lifetime
end

--- Tries the endpoints in order, starting from the last one that answered.
---
---@param state dreamwork.std.dns.State
---@param name string
---@param record_type integer
---@return dreamwork.std.dns.Record[] records
---@return integer rcode
---@return number lifetime
local function fetch_any( state, name, record_type )
    local endpoints = state.endpoints
    local count = #endpoints
    local index = state.current

    local stats = state.stats
    local last_error

    for _ = 1, count, 1 do
        stats.requests = stats.requests + 1

        local success, records, rcode, lifetime = pcall( fetch, endpoints[ index ], name, record_type )
        if success then
            state.current = index
            return records, rcode, lifetime
        end

        stats.failures = stats.failures + 1
        last_error = records
        index = index % count + 1
    end

    error( last_error, 0 )
end

---@param state dreamwork.std.dns.State
---@param name string
---@param record_type ( string | integer )?
---@return dreamwork.std.dns.Record[] records
---@return integer record_type
local function query( state, name, record_type )
    local key, owner, code = question( name, record_type )

    local stats = state.stats
    stats.lookups = stats.lookups + 1

    local records, rcode = read_entry( state.records, key )
    if records ~= nil then
        stats.static_hits = stats.static_hits + 1
        return records, code
    end

    records, rcode = read_entry( state.cache, key )
    if records ~= nil then
        stats.cache_hits = stats.cache_hits + 1

        if rcode == 3 then
            stats.missing = stats.missing + 1
            error( DNSError( 3, owner ) )
        end

        return records, code
    end

    -- The ticket marks the latest lookup of this question, `clear` takes it away,
    -- so an answer that arrives after it is not cached.
    -- Identical requests in flight are already merged by `http.client.request`.
    local ticket = {}
    state.pending[ key ] = ticket

    local success, lifetime
    success, records, rcode, lifetime = pcall( fetch_any, state, owner, code )

    local current = state.pending[ key ] == ticket
    if current then
        state.pending[ key ] = nil
    end

    if not success then
        error( records, 0 )
    end

    if current and lifetime > 0 then
        cache_store( state, key, copy_records( records, nil ), rcode, lifetime )
    end

    if rcode == 3 then
        stats.missing = stats.missing + 1
        error( DNSError( 3, owner ) )
    end

    return records, code
end

--- [SHARED AND MENU]
---
--- Queries a name and returns the full answer section in provider order, including any CNAME chain.
--- The default type is `A`.
---
--- An existing name without such records returns an empty list.
--- A missing name fails with a `dns.Error` with rcode `3`; HTTP failures, other response codes
--- and malformed responses fail with the error of the last endpoint tried.
---
--- Negative answers are cached for up to `dreamwork_dns_negative_ttl` seconds, 5 minutes by default.
---
---@param name string
---@param record_type ( string | integer )?
---@return dreamwork.std.Task<dreamwork.std.dns.Record[]>
function DoH:query( name, record_type )
    return Task( query, states[ self ], name, record_type )
end

---@param state dreamwork.std.dns.State
---@param name string
---@param record_type ( string | integer )?
---@return string[]
local function resolve( state, name, record_type )
    local records, code = query( state, name, record_type )

    local values, count = {}, 0

    for i = 1, #records, 1 do
        local record = records[ i ]
        if record.type == code then
            count = count + 1
            values[ count ] = record.data
        end
    end

    return values
end

--- [SHARED AND MENU]
---
--- Resolves a name to the data of its records of the requested type, like Node.js `dns.resolve`.
--- The default type is `A`.
---
--- Fails like `:query`.
---
--- ```lua
--- local addresses = resolver:resolve( "example.com" ):await() -- { "93.184.215.14" }
--- ```
---
---@param name string
---@param record_type ( string | integer )?
---@return dreamwork.std.Task<string[]>
function DoH:resolve( name, record_type )
    return Task( resolve, states[ self ], name, record_type )
end

--- [SHARED AND MENU]
---
--- Creates an independent resolver.
---
--- Endpoints are tried in order on failure, the last one that answered is asked first.
--- Defaults to Cloudflare (`https://cloudflare-dns.com/dns-query`) with Google (`https://dns.google/resolve`) as fallback.
---
---@class dreamwork.std.dns.DoHClass : dreamwork.std.dns.DoH, dreamwork.std.Class
---@field __base dreamwork.std.dns.DoH
---@overload fun( endpoints: ( string | string[] )? ): dreamwork.std.dns.DoH
dns.DoH = class.create( DoH )

--- The state of the global resolver, its answers and static records are kept in `dreamwork.storage.dns`.
---
---@type dreamwork.std.dns.State
local global_state = {
    endpoints = { DEFAULT_ENDPOINTS[ 1 ], DEFAULT_ENDPOINTS[ 2 ] },
    records = storage_dns.records,
    cache = storage_dns.cache,
    current = 1,
    pending = {},
    inserts = 0,
    stats = new_stats()
}

--- Removes the expired answers and static records of the global resolver from the database.
local function prune()
    local now = time_now( "s", true )
    storage_dns.cache.prune( now )
    storage_dns.records.prune( now )
end

-- on load and every hour, like the http cache
prune()

dreamwork.engine.timer.create( "dreamwork.dns.prune", 3600, 0, function()
    dreamwork.exceptions.call( prune )
end )

--- The value of `dreamwork_dns_endpoints` the global endpoints were last read from.
---@type string | nil
local endpoints_value

--- Reads the global endpoints from `dreamwork_dns_endpoints` when it changed,
--- a list with a non-HTTPS endpoint is ignored and the previous one stays.
local function sync_endpoints()
    local value = endpoints_variable.value
    if value == endpoints_value then
        return
    end

    endpoints_value = value

    ---@type string[]
    local list = {}

    for endpoint in string_gmatch( value, "%S+" ) do
        local success, url = pcall( URL_parse, endpoint )
        if not success or url.scheme ~= "https" then
            dreamwork_Logger:warn( "DNS endpoint '%s' is not an HTTPS URL, the endpoints stay unchanged.", endpoint )
            return
        end

        list[ #list + 1 ] = endpoint
    end

    if list[ 1 ] == nil then
        dreamwork_Logger:warn( "No DNS endpoints are set, the endpoints stay unchanged." )
        return
    end

    global_state.endpoints = list
    global_state.current = 1
end

--- [SHARED AND MENU]
---
--- Queries a name with the global resolver, like `dns.DoH:query`.
---
--- Answers and static records are stored in the database, so they outlive restarts.
---
---@param name string
---@param record_type ( string | integer )?
---@return dreamwork.std.Task<dreamwork.std.dns.Record[]>
function dns.query( name, record_type )
    sync_endpoints()
    return Task( query, global_state, name, record_type )
end

--- [SHARED AND MENU]
---
--- Resolves a name to the data of its records of the requested type with the global resolver, like `dns.DoH:resolve`.
---
--- ```lua
--- local addresses = std.dns.resolve( "example.com" ):await() -- { "93.184.215.14" }
--- ```
---
---@param name string
---@param record_type ( string | integer )?
---@return dreamwork.std.Task<string[]>
function dns.resolve( name, record_type )
    sync_endpoints()
    return Task( resolve, global_state, name, record_type )
end

--- [SHARED AND MENU]
---
--- Returns a copy of the static records for one question, or nil if there are none.
---
---@param name string
---@param record_type ( string | integer )?
---@return dreamwork.std.dns.Record[] | nil
function dns.getRecords( name, record_type )
    return get_records( global_state, name, record_type )
end

--- [SHARED AND MENU]
---
--- Replaces the static records for one question, like `dns.DoH:setRecords`, they are stored in the database.
---
---@param name string
---@param record_type string | integer
---@param values ( string | dreamwork.std.dns.LocalRecord )[]
function dns.setRecords( name, record_type, values )
    set_records( global_state, name, record_type, values )
end

--- [SHARED AND MENU]
---
--- Removes the static records for one question.
---
---@param name string
---@param record_type ( string | integer )?
function dns.removeRecords( name, record_type )
    remove_records( global_state, name, record_type )
end

--- [SHARED AND MENU]
---
--- Removes all static records.
function dns.clearRecords()
    global_state.records.clear()
end

--- [SHARED AND MENU]
---
--- Clears the cached answers of the global resolver, static records are kept.
function dns.clear()
    clear_cache( global_state )
end

--- [SHARED AND MENU]
---
--- Returns the counters of the global resolver since load and its endpoints.
---
---@return dreamwork.std.dns.Status
function dns.getStats()
    sync_endpoints()
    return get_stats( global_state )
end
