---@class dreamwork.engine
local dreamwork_engine = dreamwork.engine

-- local dreamwork_getUpTime = dreamwork.getUpTime
local exceptions_call = dreamwork.exceptions.call
local engine_hook = dreamwork_engine.hook

local std = dreamwork.std

local raw = std.raw
local raw_tonumber = raw.tonumber

local string = std.string
local string_match = string.match

local ipv4 = std.ipv4
local ipv4_parse = ipv4.parse

local pcall = std.pcall


do

    ---@type table<integer, fun()>
    local queue = {}

    ---@type table<integer, fun()>
    local spare_queue = {}

    ---@type integer
    local queue_size = 0

    --- [SHARED AND MENU]
    ---
    --- Functions run in the order they were queued, with no arguments, and their return values are ignored.
    ---
    --- Functions queued from inside a `nextTick` callback run on the following tick.
    ---
    ---@param fn fun() The function to call on the next tick.
    function dreamwork_engine.nextTick( fn )
        queue_size = queue_size + 1
        queue[ queue_size ] = fn
    end

    engine_hook.catch( "Tick", "modules.engine.timer.tick", function()
        local size = queue_size
        if size == 0 then return end

        local current = queue
        queue, spare_queue, queue_size = spare_queue, current, 0

        for i = 1, size, 1 do
            local fn = current[ i ]
            current[ i ] = nil

            exceptions_call( fn )
        end
    end, 1000 )

end

--- [SHARED AND MENU]
---
--- Parses an `ip:port` string into an IPv4 address and a UDP port.
---
--- The address must be dotted digits, a `:`, then a decimal port, e.g. `127.0.0.1:27015`.
---
--- `0.0.0.0` and port `0` are returned as `nil` so an unset engine address can fallback.
---
--- Returns `nil, nil` when the string does not match that form.
---
---@param address string The address string to parse.
---@return integer | nil ipv4_address The IPv4 address as an unsigned 32-bit integer, or `nil` for `0.0.0.0` and unmatched strings.
---@return integer | nil port The port, or `nil` for port `0` and unmatched strings.
function dreamwork_engine.parseAddress( address )
    local ip_str, port_str = string_match( address, "([%d%.]+):(%d+)" )
    if ip_str == nil then
        return nil, nil
    end

    ---@type integer | nil
    local ipv4_address

    local success, result = pcall( ipv4_parse, ip_str )
    if success and result ~= 0 then -- 0.0.0.0 magical cases
        ipv4_address = result
    end

    local port = raw_tonumber( port_str, 10 )
    if port == 0 then -- same for port
        port = nil
    end

    return ipv4_address, port
end
