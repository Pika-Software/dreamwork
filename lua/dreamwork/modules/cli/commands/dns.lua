local dreamwork_cli = dreamwork.cli

local cli_error = dreamwork_cli.error
local cli_shift = dreamwork_cli.shift
local cli_complete = dreamwork_cli.complete
local cli_printHeader = dreamwork_cli.printHeader
local cli_printFieldHeader = dreamwork_cli.printFieldHeader

local std = dreamwork.std

local dns = std.dns
local dns_types = dns.types

local storage_dns = dreamwork.storage.dns
local storage_cache = storage_dns.cache
local storage_records = storage_dns.records

local raw_pairs = std.raw.pairs
local raw_tonumber = std.raw.tonumber
local tostring = std.tostring
local table_sort = std.table.sort
local table_concat = std.table.concat
local string_format = std.string.format
local string_match = std.string.match
local math_floor = std.math.floor
local time_now = std.time.now

local LUA_MENU = std.LUA_MENU


--- The names of the known record types by their codes.
---
---@type table<integer, string>
local type_names = {}

---@type string[]
local type_list = {}

for name, code in raw_pairs( dns_types ) do
    type_names[ code ] = name
    type_list[ #type_list + 1 ] = name
end

table_sort( type_list )

---@param code integer
---@return string
local function type_name( code )
    return type_names[ code ] or ("TYPE" .. code)
end

--- Formats a question key `"<type> <name>"` as `"<name> <TYPE>"`.
---
---@param question string
---@return string
local function format_question( question )
    local code, name = string_match( question, "^(%d+) (.+)$" )
    if code == nil then
        return question
    end

    return name .. " " .. type_name( raw_tonumber( code ) or 0 )
end

--- Formats the time left until `expires`, `0` is permanent.
---
---@param expires number
---@param now number
---@return string
local function format_expires( expires, now )
    if expires == 0 then
        return "permanent"
    end

    local left = math_floor( expires - now )
    if left <= 0 then
        return "expired"
    end

    return left .. "s left"
end

---@param records dreamwork.std.dns.Record[]
---@return string
local function format_records( records )
    if records[ 1 ] == nil then
        return "<no records>"
    end

    local parts = {}
    for i = 1, #records, 1 do
        parts[ i ] = records[ i ].data
    end

    return table_concat( parts, ", " )
end

---@param entries table<string, dreamwork.std.dns.Entry>
---@return string[] questions The sorted questions.
local function sorted_questions( entries )
    local questions = {}
    for question in raw_pairs( entries ) do
        questions[ #questions + 1 ] = question
    end

    table_sort( questions )
    return questions
end

---@param entries table<string, dreamwork.std.dns.Entry>
---@return integer
local function count( entries )
    local total = 0
    for _ in raw_pairs( entries ) do
        total = total + 1
    end

    return total
end

--- [SHARED AND MENU]
---
--- The DNS commands, `dreamwork_sci dns <command>`.
---
local dns_group = dreamwork_cli.group( "dns", "DNS resolver commands: lookups, cache and static records." )

dns_group:settings( {
    name = "config",
    description = "Shows or changes the settings of the DNS resolver, 'reset' restores the default.",
    settings = {
        {
            name = "endpoints",
            variable = "dns_endpoints",
            type = "string"
        },
        {
            name = "negative_ttl",
            variable = "dns_negative_ttl",
            type = "integer"
        }
    }
} )

dns_group:register( "status", {
    description = "Shows the endpoints, the counters since load and the stored entries of the DNS resolver.",
    on_run = function()
        local stats = dns.getStats()

        ---@type dreamwork.cli.BoxField[]
        local fields = {}

        -- one field per endpoint, `printFieldBox` breaks on values wider than the box
        local endpoints = stats.endpoints
        for i = 1, #endpoints, 1 do
            local endpoint = endpoints[ i ]
            fields[ i ] = {
                label = "endpoint " .. i,
                value = endpoint == stats.endpoint and (endpoint .. " (current)") or endpoint
            }
        end

        local counters = {
            { label = "lookups",        value = tostring( stats.lookups ) },
            { label = "static hits",    value = tostring( stats.static_hits ) },
            { label = "cache hits",     value = tostring( stats.cache_hits ) },
            { label = "requests",       value = string_format( "%d (%d failed)", stats.requests, stats.failures ) },
            { label = "missing names",  value = tostring( stats.missing ) },
            { label = "cached answers", value = tostring( count( storage_cache.list() ) ) },
            { label = "static records", value = tostring( count( storage_records.list() ) ) }
        }

        for i = 1, #counters, 1 do
            fields[ #fields + 1 ] = counters[ i ]
        end

        cli_printFieldHeader( fields, "DNS" )
    end
} )

---@param argument_string string
---@return string[] | nil
local function complete_type( _, _, argument_string )
    local _, rest = cli_shift( argument_string )
    if rest == nil then
        return nil
    end

    local typed, tail = cli_shift( rest )
    if tail ~= nil then
        return nil
    end

    return cli_complete( typed, type_list )
end

dns_group:register( "lookup", {
    description = "Resolves a name with the DNS resolver and shows the answer and where it came from.",
    usage = "<name> [type]",
    ---@async
    on_run = function( _, args )
        local name = args[ 1 ]
        if name == nil then
            dns_group:printUsage( "lookup" )
            return
        end

        local before = dns.getStats()
        local success, records = pcall( function()
            return dns.query( name, args[ 2 ] ):await()
        end )
        local after = dns.getStats()

        if not success then
            cli_error( "%s", tostring( records ) )
            return
        end

        ---@cast records dreamwork.std.dns.Record[]

        local source = "network"
        if after.static_hits > before.static_hits then
            source = "static record"
        elseif after.cache_hits > before.cache_hits then
            source = "cache"
        end

        local lines = { "source: " .. source }

        if records[ 1 ] == nil then
            lines[ 2 ] = "<no records>"
        end

        for i = 1, #records, 1 do
            local record = records[ i ]
            lines[ #lines + 1 ] = string_format( "%s %s %s %s", record.name, type_name( record.type ), record.ttl and (record.ttl .. "s") or "-", record.data )
        end

        cli_printHeader( lines, "DNS " .. name )
    end,
    on_type = complete_type
} )

local cache_group = dns_group:group( "cache", "The cached answers of the DNS resolver." )

cache_group:register( "list", {
    description = "Lists the cached answers.",
    on_run = function()
        local entries = storage_cache.list()
        local now = time_now( "s", true )

        local lines = {}
        local questions = sorted_questions( entries )

        for i = 1, #questions, 1 do
            local question = questions[ i ]
            local entry = entries[ question ]

            local answer = entry.rcode == 3 and "<missing name>" or format_records( entry.records )
            lines[ i ] = string_format( "%s: %s (%s)", format_question( question ), answer, format_expires( entry.expires, now ) )
        end

        if lines[ 1 ] == nil then
            lines[ 1 ] = "<empty>"
        end

        cli_printHeader( lines, "DNS cache" )
    end
} )

cache_group:register( "clear", {
    dangerous = true,
    description = "Removes all cached answers, static records are kept.",
    on_run = function()
        local total = count( storage_cache.list() )
        dns.clear()
        cli_printHeader( { string_format( "removed %d cached answer%s", total, total == 1 and "" or "s" ) }, "DNS cache" )
    end
} )

local records_group = dns_group:group( "records", "The static records of the DNS resolver, answered before the cache." )

records_group:register( "list", {
    description = "Lists the static records.",
    on_run = function()
        local entries = storage_records.list()
        local now = time_now( "s", true )

        local lines = {}
        local questions = sorted_questions( entries )

        for i = 1, #questions, 1 do
            local question = questions[ i ]
            local entry = entries[ question ]
            lines[ i ] = string_format( "%s: %s (%s)", format_question( question ), format_records( entry.records ), format_expires( entry.expires, now ) )
        end

        if lines[ 1 ] == nil then
            lines[ 1 ] = "<empty>"
        end

        cli_printHeader( lines, "DNS static records" )
    end
} )

records_group:register( "set", {
    dangerous = true,
    description = "Replaces the static records of a name, kept until removed.",
    usage = "<name> <type> <data> [data...]",
    on_run = function( _, args )
        local name, record_type = args[ 1 ], args[ 2 ]
        if name == nil or record_type == nil or args[ 3 ] == nil then
            records_group:printUsage( "set" )
            return
        end

        local values = {}
        for i = 3, #args, 1 do
            values[ #values + 1 ] = args[ i ]
        end

        local success, err = pcall( dns.setRecords, name, record_type, values )
        if not success then
            cli_error( "%s", tostring( err ) )
            return
        end

        cli_printHeader( { string_format( "%s %s: %s", name, record_type, table_concat( values, ", " ) ) }, "DNS static records" )
    end,
    on_type = complete_type
} )

records_group:register( "remove", {
    dangerous = true,
    description = "Removes the static records of a name, the type is 'A' by default.",
    usage = "<name> [type]",
    on_run = function( _, args )
        local name = args[ 1 ]
        if name == nil then
            records_group:printUsage( "remove" )
            return
        end

        local success, err = pcall( dns.removeRecords, name, args[ 2 ] )
        if not success then
            cli_error( "%s", tostring( err ) )
            return
        end

        cli_printHeader( { string_format( "removed %s %s", name, args[ 2 ] or "A" ) }, "DNS static records" )
    end,
    on_type = complete_type
} )

records_group:register( "clear", {
    dangerous = true,
    description = "Removes all static records.",
    on_run = function()
        local total = count( storage_records.list() )
        dns.clearRecords()
        cli_printHeader( { string_format( "removed %d static record set%s", total, total == 1 and "" or "s" ) }, "DNS static records" )
    end
} )
