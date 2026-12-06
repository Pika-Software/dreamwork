---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_select = raw.select

local math = std.math
local math_max = math.max
local math_range = math.range

local table = std.table
local table_unpack = table.unpack

local tostring = std.tostring

--- [SHARED AND MENU]
---
--- The vararg library.
---
--- Utilities for working with `...` without losing `nil`s.
--- Negative indexes count from the end.
---
--- What it provides:
--- * Indexing — `select`, `get`, `set`
--- * Ranges — `slice`, `reverse`, `map`, `concat`
--- * Tables — `pack` keeps the count at index `0`, `unpack` restores it
---
--- ```lua
--- print( vararg.select( "#", "a", nil, "c" ) ) -- 3
--- print( vararg.get( 1, "a", nil, "c" ) ) -- a
--- print( vararg.get( -1, "a", nil, "c" ) ) -- c
---
--- print( vararg.concat( ",", vararg.set( 2, "b", "a", nil, "c" ) ) ) -- a,b,c
--- print( vararg.concat( ",", vararg.slice( 2, 3, "a", "b", "c", "d" ) ) ) -- b,c
--- print( vararg.concat( ",", vararg.reverse( "a", "b", "c" ) ) ) -- c,b,a
---
--- print( vararg.concat( ",", vararg.map( function( index, value )
---     return value .. index
--- end, "a", "b", "c" ) ) ) -- a1,b2,c3
---
--- local packed = vararg.pack( "a", nil, "c" )
--- print( packed[ 0 ] ) -- 3
--- print( packed[ 3 ] ) -- c
--- print( vararg.concat( ",", vararg.unpack( packed ) ) ) -- a,nil,c
--- ```
---
---@class dreamwork.std.vararg
local vararg = {}
std.vararg = vararg

--- [SHARED AND MENU]
---
--- If `index` is a number, returns all arguments after argument number `index`;
---
--- a negative number indexes from the end (`-1` is the last argument).
---
--- Otherwise, `index` must be the string `"#"`, and `select` returns the total number of extra arguments it received.
---
--- [View documents](http://www.lua.org/manual/5.4/manual.html#pdf-select)
---
---@overload fun( parameter: "#", ...: any ): integer
---@overload fun( parameter: integer, ...: any ): ...: any
vararg.select = raw_select

--- [SHARED AND MENU]
---
--- Returns the value at the specified argument `index`.
---
--- A positive index starts at `1`.
---
--- A negative index starts from the end, where `-1` is the last argument.
---
--- [View documents](http://www.lua.org/manual/5.4/manual.html#pdf-select)
---
---@param index integer The index of the value to retrieve.
---@param ... any The argument list to retrieve the value from.
---@return any value The value at `index`.
---@nodiscard
function vararg.get( index, ... )
    return (raw_select( index, ... ))
end

do

    ---@param index integer
    ---@param value any
    ---@param ... any
    ---@return any ...
    local function set( index, value, ... )
        if index == 0 then
            return ...
        elseif index == 1 then
            return value, raw_select( 2, ... )
        elseif index == 2 then
            return (...), value, raw_select( 3, ... )
        else
            return (...), set( index - 1, value, raw_select( 2, ... ) )
        end
    end

    --- [SHARED AND MENU]
    ---
    --- Sets the value at `index` with `value` in the argument list.
    ---
    --- If `index` is out of bounds, the argument list is returned unchanged.
    ---
    --- A positive index starts at `1`.
    ---
    --- A negative index starts from the end, where `-1` is the last argument.
    ---
    ---@param index integer The index at which to replace the value.
    ---@param value any The value to set.
    ---@param ... any The argument list to modify.
    ---@return any ... The argument list with the value at `index` replaced.
    ---@nodiscard
    function vararg.set( index, value, ... )
        local count = raw_select( "#", ... )

        if index < 0 then
            index = math_max( 0, (count + index) + 1 )
            if index > count then return ... end
        end

        if index == 0 then
            return ...
        elseif index == 1 then
            return value, raw_select( 2, ... )
        else
            return set( index, value, ... )
        end
    end

end

do

    ---@param length integer
    ---@param ... any
    ---@return any ...
    local function slice( length, ... )
        length = length - 1

        if length == 0 then
            return (...)
        else
            return (...), slice( length, raw_select( 2, ... ) )
        end
    end

    --- [SHARED AND MENU]
    ---
    --- Returns a slice of the argument list between `start_position` and
    --- `end_position`, inclusive.
    ---
    --- Positive positions start at `1`.
    ---
    --- Negative positions start from the end, where `-1` is the last argument.
    ---
    --- If `start_position` is omitted, `1` is used.
    ---
    --- If `end_position` is omitted, the last argument is used.
    ---
    --- Positions outside the argument list are clamped to its bounds.
    ---
    ---@param start_position integer? The first position to include.
    ---@param end_position integer? The last position to include.
    ---@param ... any The argument list to slice.
    ---@return any ... The selected portion of the argument list.
    ---@nodiscard
    function vararg.slice( start_position, end_position, ... )
        local count = raw_select( "#", ... )
        if count == 0 then return end

        local start_index, end_index = math_range( count, start_position, end_position )

        local length = math_max( 0, (end_index - start_index) + 1 )
        if length == 0 then
            return
        elseif length == 1 then
            return (raw_select( start_index, ... ))
        end

        return slice( length, raw_select( start_index, ... ) )
    end

end

do

    ---@param index integer
    ---@param ... any
    ---@return any ...
    local function reverse( index, ... )
        if index == 1 then
            return (...)
        else
            return (raw_select( index, ... )), reverse( index - 1, ... )
        end
    end

    --- [SHARED AND MENU]
    ---
    --- Returns the argument list in reverse order.
    ---
    --- `nil` values are preserved.
    ---
    ---@param ... any The argument list to reverse.
    ---@return any ... The reversed argument list.
    ---@nodiscard
    function vararg.reverse( ... )
        local count = raw_select( "#", ... )

        if count < 2 then
            return ...
        elseif count == 2 then
            local a, b = ...
            return b, a
        elseif count == 3 then
            local a, b, c = ...
            return c, b, a
        elseif count == 4 then
            local a, b, c, d = ...
            return d, c, b, a
        elseif count <= 16 then
            return reverse( count, ... )
        end

        local tbl = { ... }
        local i, j = 1, count

        while i < j do
            tbl[ i ], tbl[ j ] = tbl[ j ], tbl[ i ]
            i, j = i + 1, j - 1
        end

        return table_unpack( tbl, 1, count )
    end

end

--- [SHARED AND MENU]
---
--- Packs the argument list into a table.
---
--- The number of arguments is stored at index `0`, allowing `nil` values
--- to be preserved.
---
---@param ... any The values to pack.
---@return table packed A table containing the packed values.
---@return integer A size of the given table.
---@nodiscard
function vararg.pack( ... )
    local count = raw_select( "#", ... )
    return { [ 0 ] = count, ... }, count
end

--- [SHARED AND MENU]
---
--- Unpacks a table created by `vararg.pack` into an argument list.
---
--- The argument count must be stored at index `0`.
---
---@param tbl table The packed argument table.
---@return any ... The values stored in the table.
---@nodiscard
function vararg.unpack( tbl )
    local size = tbl[ 0 ]

    if size == 0 then
        return
    elseif size == 1 then
        return tbl[ 1 ]
    elseif size == 2 then
        return tbl[ 1 ], tbl[ 2 ]
    elseif size == 3 then
        return tbl[ 1 ], tbl[ 2 ], tbl[ 3 ]
    elseif size == 4 then
        return tbl[ 1 ], tbl[ 2 ], tbl[ 3 ], tbl[ 4 ]
    end

    return table_unpack( tbl, 1, size )
end

--- [SHARED AND MENU]
---
--- Concatenates all given values into a single string, separated by `sep`.
---
--- Each value is converted to a string using `tostring` before being joined.
---
---@param sep string The separator to insert between each concatenated value.
---@param ... any The values to concatenate (converted via `tostring`).
---@return string str The resulting concatenated string.
---@nodiscard
function vararg.concat( sep, ... )
    local str

    for i = 1, raw_select( "#", ... ), 1 do
        local value = tostring( raw_select( i, ... ) )
        if i == 1 then
            str = value
        else
            str = str .. sep .. value
        end
    end

    return str or ""
end

do

    ---@param fn function
    ---@param index integer
    ---@param count integer
    ---@param value any
    ---@param ... any
    ---@return any ...
    local function map( fn, index, count, value, ... )
        if index == count then
            return (fn( index, value ))
        else
            return (fn( index, value )), map( fn, index + 1, count, ... )
        end
    end

    --- [SHARED AND MENU]
    ---
    --- Calls `fn` for each argument and returns the results as a new argument list.
    ---
    --- `fn` receives the index first and the value second, same as `table.map`.
    ---
    --- Only the first return value of `fn` is used for each argument.
    ---
    --- The number of arguments is preserved, including `nil` values.
    ---
    ---@generic T
    ---@param fn fun( index: integer, value: T ): T | nil The function to apply to each argument.
    ---@param ... T The argument list to map.
    ---@return T ... The mapped argument list.
    ---@nodiscard
    function vararg.map( fn, ... )
        local count = raw_select( "#", ... )

        if count == 0 then
            return
        elseif count == 1 then
            return (fn( 1, ... ))
        elseif count == 2 then
            local a, b = ...
            return (fn( 1, a )), (fn( 2, b ))
        elseif count == 3 then
            local a, b, c = ...
            return (fn( 1, a )), (fn( 2, b )), (fn( 3, c ))
        elseif count == 4 then
            local a, b, c, d = ...
            return (fn( 1, a )), (fn( 2, b )), (fn( 3, c )), (fn( 4, d ))
        elseif count <= 16 then
            return map( fn, 1, count, ... )
        end

        local tbl = { ... }

        for i = 1, count, 1 do
            tbl[ i ] = fn( i, tbl[ i ] )
        end

        return table_unpack( tbl, 1, count )
    end

end
