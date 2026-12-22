---@class dreamwork.std
local std = dreamwork.std

local glua_math = math
local math_min, math_max = glua_math.min, glua_math.max

local debug = std.debug
local debug_fempty = debug.fempty
local debug_getmetavalue = debug.getmetavalue

local raw = std.raw
local raw_type = raw.type
local raw_next = raw.next
local raw_pairs = raw.pairs

local setmetatable = std.setmetatable

-- `std.apairs` (async iterators) lives in `futures.lua`.

--- [SHARED AND MENU]
---
--- If `t` has a metamethod `__pairs`, calls it with t as argument and returns the first three results from the call.
---
--- Otherwise, returns three values: the [next](command:extension.lua.doc?["en-us/54/manual.html/pdf-next"]) function, the table `t`, and `nil`, so that the construction
---
--- ```lua
---     for k,v in pairs(t) do body end
--- ```
---
--- will iterate over all key–value pairs of table `t`.
---
--- See function [next](command:extension.lua.doc?["en-us/54/manual.html/pdf-next"]) for the caveats of modifying the table during its traversal.
---
---@generic K, V
---@param tbl table<K, V>
---@param key K | nil
---@return K, V
---@nodiscard
function std.next( tbl, key )
    return (debug_getmetavalue( tbl, "__pairs" ) or raw_next)( tbl, key )
end

--- [SHARED AND MENU]
---
--- If `t` has a metamethod `__pairs`, calls it with t as argument and returns the first three results from the call.
---
--- Otherwise, returns three values: the [next](command:extension.lua.doc?["en-us/54/manual.html/pdf-next"]) function, the table `t`, and `nil`, so that the construction
--- ```lua
---     for k,v in pairs(t) do body end
--- ```
--- will iterate over all key–value pairs of table `t`.
---
--- See function [next](command:extension.lua.doc?["en-us/54/manual.html/pdf-next"]) for the caveats of modifying the table during its traversal.
---
---
--- [View documents](command:extension.lua.doc?["en-us/54/manual.html/pdf-pairs"])
---
---@generic K, V
---@param t table<K, V>
---@return fun( table: table<K, V>, index: ( K | nil ) ): K, V
---@return table<K, V>
---@nodiscard
function std.pairs( t )
    local next_fn = debug_getmetavalue( t, "__pairs" )
    if next_fn == nil then
        return raw_pairs( t )
    end

    return next_fn( t, nil ), t
end

do

    --- [SHARED AND MENU]
    ---
    --- Returns the next value in the table `t`, with the given `index`.
    ---
    ---@param tbl table
    ---@param index integer
    ---@return integer | nil, any
    ---@nodiscard
    local function inext( tbl, index )
        index = index + 1

        local value = tbl[ index ]
        if value == nil then
            return nil, nil
        end

        return index, value
    end

    std.inext = inext

    local raw_ipairs = raw.ipairs

    --- [SHARED AND MENU]
    ---
    --- Returns three values (an iterator function, the table `t`, and `0`) so that the construction
    --- ```lua
    ---     for i,v in ipairs(t) do body end
    --- ```
    --- will iterate over the key–value pairs `(1,t[1]), (2,t[2]), ...`, up to the first absent index.
    ---
    ---
    --- [View documents](command:extension.lua.doc?["en-us/51/manual.html/pdf-ipairs"])
    ---
    ---@generic V
    ---@param t V[]
    ---@return fun( table: V[], i: ( integer | nil ) ): integer, V
    ---@return V[]
    ---@return integer i
    ---@nodiscard
    function std.ipairs( t )
        if debug_getmetavalue( t, "__index" ) == nil then
            return raw_ipairs( t )
        end

        return inext, t, 0
    end

end

do

    local next = std.next

    --- [SHARED AND MENU]
    ---
    --- Returns the next non-integer key–value pair in the table `tbl`.
    ---
    --- Integer keys (the array part) are skipped; only hash/map keys are yielded.
    ---
    ---@generic K, V
    ---@param tbl table<K, V>
    ---@param key K | nil
    ---@return K, V
    ---@nodiscard
    local function knext( tbl, key )
        local value

        ::knext_loop::

        key, value = next( tbl, key )

        if raw_type( key ) == "number" and (key % 1) == 0 then
            goto knext_loop
        end

        return key, value
    end

    std.knext = knext

    --- [SHARED AND MENU]
    ---
    --- Returns two values (an iterator function and the table `tbl`) so that the construction
    --- ```lua
    ---     local t = { "a", "b", foo = 1, bar = 2 }
    ---
    ---     for k, v in kpairs( t ) do
    ---         print( k, v )
    ---     end
    ---
    ---     -- foo    1
    ---     -- bar    2
    --- ```
    --- will iterate over the non-integer key–value pairs of table `t` (the hash/map part).
    ---
    --- Integer keys are skipped; use [ipairs](command:extension.lua.doc?["en-us/51/manual.html/pdf-ipairs"]) for the array part.
    ---
    ---@generic K, V
    ---@param tbl table<K, V>
    ---@return fun( table: table<K, V>, key: ( K | nil ) ): K, V
    ---@return table<K, V>
    ---@nodiscard
    function std.kpairs( tbl )
        return knext, tbl
    end

end

do

    ---@type table<integer, function>
    local range_iterators = {
        [ 0 ] = debug_fempty
    }

    setmetatable( range_iterators, {
        ---@param self table<integer, function>
        ---@param step_size integer
        ---@return function
        __index = function( self, step_size )
            local math_fn = (step_size < 0) and math_max or math_min

            local function fn( break_point, index )
                local next_index = math_fn( index + step_size, break_point )
                if next_index == break_point then return nil end

                return next_index
            end

            self[ step_size ] = fn
            return fn
        end
    } )

    --- [SHARED AND MENU]
    ---
    --- Creates a stateless numeric `for`-loop iterator that steps from `from` to `to`
    --- (inclusive), incrementing (or decrementing) by `step` each iteration.
    ---
    --- Intended to be used directly in a generic `for` loop,
    --- e.g. `for i in range( 1, 10, 2 ) do ... end`.
    ---
    ---@param from integer The starting value of the range.
    ---@param to integer The ending value of the range (inclusive).
    ---@param step integer? The amount to step by each iteration. Defaults to `1`. Can be negative to count down.
    ---@return fun( break_point: integer, index: integer ): integer | nil iterator The iterator function to be used with a generic `for` loop.
    ---@return integer to The final value, passed through as the loop's invariant state.
    ---@return integer start The initial value, passed to the iterator on the first call.
    ---@nodiscard
    function std.range( from, to, step )
        return range_iterators[ step or 1 ], to, from - (step or 1)
    end

end
