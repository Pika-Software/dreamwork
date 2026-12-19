local dreamwork_engine     = dreamwork.engine

local dreamwork_exceptions = dreamwork.exceptions
local exceptions_call      = dreamwork_exceptions.call


local timer        = dreamwork_engine.timer
local timer_create = timer.create
local timer_remove = timer.remove
local timer_simple = timer.simple


local sandbox         = dreamwork.sandbox
local sandbox_owner   = sandbox.owner
local sandbox_claim   = sandbox.claim
local sandbox_unclaim = sandbox.unclaim


---@class dreamwork.std
local std           = dreamwork.std

local raw           = std.raw
local raw_select    = raw.select

local string        = std.string
local string_format = string.format

local table         = std.table
local table_unpack  = table.unpack


do

    ---@type table<integer, function>
    local timeouts          = {}

    ---@type table<integer, any[]>
    local timeout_arguments = {}

    local timeout_count     = 0

    ---@type fun( timeout_id: integer ): boolean
    local clear_timeout

    ---@param timeout_id integer
    local function timeout_call( timeout_id )
        local fn = timeouts[ timeout_id ]
        if fn == nil then return end     -- cleared

        local args = timeout_arguments[ timeout_id ]

        timeouts[ timeout_id ] = nil
        timeout_arguments[ timeout_id ] = nil
        sandbox_unclaim( timeout_id )

        if args == nil then
            exceptions_call( fn )
        else
            exceptions_call( fn, table_unpack( args, 1, args[ 0 ] ) )
        end
    end

    dreamwork_exceptions.hide( timeout_call )

    --- [SHARED AND MENU]
    ---
    --- Calls the `fn` function after `delay` seconds.
    ---
    --- **Usage example:**
    ---
    --- ```lua
    --- std.setTimeout( function()
    ---     print( "Hello, world!" )
    --- end, 5 ) -- Calls the function after 5 seconds.
    --- ```
    ---
    ---@param fn function The callback function.
    ---@param delay number? The delay in seconds, default is `0`.
    ---@param ... any Additional arguments to pass to the callback function.
    ---@return integer timeout_id The identifier of the timeout, used to cancel it with `std.clearTimeout`.
    function std.setTimeout( fn, delay, ... )
        timeout_count = timeout_count + 1

        local timeout_id = timeout_count
        timeouts[ timeout_id ] = fn

        local arg_count = raw_select( "#", ... )
        if arg_count ~= 0 then
            timeout_arguments[ timeout_id ] = { [ 0 ] = arg_count, ... }
        end

        local owner = sandbox_owner( 2 )
        if owner ~= nil then
            sandbox_claim( owner, timeout_id, clear_timeout )
        end

        timer_simple( delay or 0, function()
            return timeout_call( timeout_id )
        end )

        return timeout_id
    end

    --- [SHARED AND MENU]
    ---
    --- Cancels a timeout created by `std.setTimeout`, so its callback will not be called.
    ---
    --- **Usage example:**
    ---
    --- ```lua
    --- local timeout_id = std.setTimeout( function()
    ---     print( "This will never be printed." )
    --- end, 5 )
    ---
    --- std.clearTimeout( timeout_id )
    --- ```
    ---
    ---@param timeout_id integer The identifier of the timeout returned by `std.setTimeout`.
    ---@return boolean is_cleared Returns `true` if the timeout was found and cancelled, otherwise `false`.
    function std.clearTimeout( timeout_id )
        local fn = timeouts[ timeout_id ]
        if fn == nil then
            return false
        end

        timeout_arguments[ timeout_id ] = nil
        timeouts[ timeout_id ] = nil
        sandbox_unclaim( timeout_id )

        return true
    end

    clear_timeout = std.clearTimeout

end

do

    local interval_count = 0

    --- [SHARED AND MENU]
    ---
    --- Calls the `fn` function every `delay` seconds, until the interval is cancelled with `std.clearInterval`.
    ---
    --- **Usage example:**
    ---
    --- ```lua
    --- local interval_id = std.setInterval( function()
    ---     print( "Hello, world!" )
    --- end, 1 ) -- Calls the function every second.
    ---
    --- std.setTimeout( function()
    ---     std.clearInterval( interval_id )
    --- end, 5 ) -- Stops it after 5 seconds.
    --- ```
    ---
    ---@param fn function The callback function.
    ---@param delay number? The delay between calls in seconds, default is `1`.
    ---@param ... any Additional arguments to pass to the callback function.
    ---@return integer interval_id The identifier of the interval, used to cancel it with `std.clearInterval`.
    function std.setInterval( fn, delay, ... )
        interval_count = interval_count + 1

        local arg_count = raw_select( "#", ... )
        if arg_count ~= 0 then
            local args = { ... }
            local callback = fn

            function fn()
                return callback( table_unpack( args, 1, arg_count ) )
            end
        end

        local name = string_format( "dreamwork.interval.%d", interval_count )
        timer_create( name, delay or 1, 0, fn, true )

        local owner = sandbox_owner( 2 )
        if owner ~= nil then
            -- keyed by the timer name, interval and timeout identifiers overlap
            sandbox_claim( owner, name, timer.remove )
        end

        return interval_count
    end

    --- [SHARED AND MENU]
    ---
    --- Cancels an interval created by `std.setInterval`, so its callback will not be called anymore.
    ---
    --- **Usage example:**
    ---
    --- ```lua
    --- local interval_id = std.setInterval( function()
    ---     print( "Hello, world!" )
    --- end, 1 )
    ---
    --- std.clearInterval( interval_id )
    --- ```
    ---
    ---@param interval_id integer The identifier of the interval returned by `std.setInterval`.
    ---@return boolean is_cleared Returns `true` if the interval was found and cancelled, otherwise `false`.
    function std.clearInterval( interval_id )
        local name = string_format( "dreamwork.interval.%d", interval_id )
        sandbox_unclaim( name )
        return timer_remove( name )
    end

end
