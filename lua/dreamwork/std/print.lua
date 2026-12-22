local engine_console         = dreamwork.engine.console

local console_messageColored = engine_console.messageColored
local console_message        = engine_console.message


---@class dreamwork.std
local std           = dreamwork.std

local raw           = std.raw
local raw_next      = raw.next
local raw_select    = raw.select
local raw_type      = raw.type

local string        = std.string
local string_sub    = string.sub
local string_byte   = string.byte
local string_gsub   = string.gsub
local string_find   = string.find
local string_diff   = string.diff
local string_format = string.format
local string_gmatch = string.gmatch
local string_escape = string.escape
local string_indent = string.indent

local table         = std.table
local table_concat  = table.concat
local table_unpack  = table.unpack


local color        = std.color
local color_scheme = color.Scheme

local represent    = std.represent

local Stack        = std.Stack


local COLOR_SUVA_GRAY  = color_scheme.suva_gray
local COLOR_SANDSTONE  = color_scheme.sandstone
local COLOR_LIGHT_GRAY = color_scheme.light_gray


--- [SHARED AND MENU]
---
--- Prints the given arguments to the console.
---
---@param ... any The arguments to print.
function std.print( ... )
    local arg_count = raw_select( "#", ... )
    if arg_count == 0 then
        console_message( "\n" )
        return
    end

    if arg_count == 1 then
        console_message( represent( ... ) .. "\n" )
        return
    end

    ---@type string[]
    local values = {}

    for i = 1, arg_count, 1 do
        values[ i ] = represent( raw_select( i, ... ) )
    end

    console_message( table_concat( values, "\t", 1, arg_count ) .. "\n" )
end

--- [SHARED AND MENU]
---
--- Prints a formatted string to the console.
---
--- Basically the same as `print( string.format( fmt, ... ) )`
---
---@param fmt string The format string.
---@param ... any The arguments to format/interpolate.
function std.printf( fmt, ... )
    if string_find( fmt, "%%[-+ #0]*%d*%.?%d*r" ) == nil then
        return console_message( string_format( fmt, ... ) .. "\n" )
    end

    local arg_count = raw_select( "#", ... )
    local args = { ... }
    local index = 1

    for key in string_gmatch( fmt, "%%[-+ #0]*%d*%.?%d*(%l)" ) do
        if index > arg_count then
            break
        elseif string_byte( key, 1, 1 ) == 0x72 --[[ r ]] then
            args[ index ] = represent( args[ index ] )
        end

        index = index + 1
    end

    return console_message( string_format( string_gsub( fmt, "%%r", "%%s" ), table_unpack( args, 1, arg_count ) ) .. "\n" )
end

--- [SHARED AND MENU]
---
--- Prints the contents of a table to the engine console as a colorized, indented,
--- pseudo-Lua literal, recursing into any nested tables.
---
--- String keys are printed as escaped bare keys, non-string keys are printed as `[ key ]`,
--- and values are rendered with `represent`.
---
--- Nested tables are expanded as `{ ... }` blocks and indented one level deeper for each
--- level of nesting; if a nested table has already been visited higher up the current
--- branch (a cycle back to an ancestor, including `tbl` itself), it is printed inline
--- followed by a `-- RECURSION` comment instead of being expanded again.
---
--- If expanding a nested table would exceed `max_depth`, it is likewise printed inline
--- followed by a `-- TOO DEEP` comment instead of being walked further.
---
---@param tbl table The table to print the contents of.
---@param max_depth integer | nil The maximum depth of nested tables to recurse into. Defaults to `8`.
function std.printTable( tbl, max_depth )
    if max_depth == nil then
        max_depth = 8
    end

    local output_size = 0
    local depth = 1

    ---@type ( string | dreamwork.std.Color )[]
    local output = {}

    ---@type table<table, table>
    local parents = {}

    --- last key returned by raw_next for each table on the stack
    ---@type table<table, any>
    local iter_state = {}

    ---@type dreamwork.std.Stack<table>
    local stack = Stack()

    ---@type table | nil
    local current = tbl
    stack:push( tbl )

    ---@cast current table

    ::print_table_loop::

    local prev_key = iter_state[ current ]
    local key, value = raw_next( current, prev_key )
    iter_state[ current ] = key

    if key == nil then
        -- only strip a trailing comma if this table actually had entries
        if prev_key ~= nil and output_size > 0 then
            output[ output_size - 1 ] = string_sub( output[ output_size - 1 ], 1, -3 ) .. "\n"
        end

        parents[ current ] = nil
        stack:pop()

        current = stack:peek()
        depth = depth - 1

        if current == nil then
            goto print_table_loop_finish
        end

        output[ output_size + 1 ] = string_indent( "},\n", depth * 2 )
        output[ output_size + 2 ] = COLOR_SUVA_GRAY

        output_size = output_size + 2

        goto print_table_loop
    end

    if raw_type( key ) == "string" then
        output[ output_size + 1 ] = string_indent( "[ \"" .. string_escape( key, true ) .. "\" ]", depth * 2 )
    elseif raw_type( key ) == "number" then
        output[ output_size + 1 ] = string_indent( string_format( "[ %.14g ]", key ), depth * 2 )
    else
        output[ output_size + 1 ] = string_indent( string_format( "[ %s ]", represent( key ) ), depth * 2 )
    end

    output[ output_size + 2 ] = COLOR_LIGHT_GRAY

    output[ output_size + 3 ] = " = "
    output[ output_size + 4 ] = COLOR_SUVA_GRAY

    output_size = output_size + 4

    if raw_type( value ) == "table" then
        if value == tbl or parents[ value ] ~= nil then
            output[ output_size + 1 ] = represent( value )
            output[ output_size + 2 ] = COLOR_SANDSTONE

            output[ output_size + 3 ] = ",  "
            output[ output_size + 4 ] = COLOR_SUVA_GRAY

            output[ output_size + 5 ] = "-- RECURSION\n"
            output[ output_size + 6 ] = COLOR_SUVA_GRAY

            output_size = output_size + 6
        elseif (depth + 2) > max_depth then
            output[ output_size + 1 ] = represent( value )
            output[ output_size + 2 ] = COLOR_SANDSTONE

            output[ output_size + 3 ] = ",  "
            output[ output_size + 4 ] = COLOR_SUVA_GRAY

            output[ output_size + 5 ] = "-- TOO DEEP\n"
            output[ output_size + 6 ] = COLOR_SUVA_GRAY

            output_size = output_size + 6
        else
            output[ output_size + 1 ] = "{  -- " .. represent( value ) .. "\n"
            output[ output_size + 2 ] = COLOR_SUVA_GRAY

            output_size = output_size + 2
            depth = depth + 1

            parents[ value ] = current
            stack:push( value )
            current = value
        end
    else
        output[ output_size + 1 ] = represent( value )
        output[ output_size + 2 ] = COLOR_SANDSTONE

        output[ output_size + 3 ] = ",\n"
        output[ output_size + 4 ] = COLOR_SUVA_GRAY

        output_size = output_size + 4
    end

    goto print_table_loop

    ::print_table_loop_finish::

    console_messageColored( "{\n", COLOR_SUVA_GRAY )

    for i = 1, output_size, 2 do
        ---@diagnostic disable-next-line: param-type-mismatch
        console_messageColored( output[ i ], output[ i + 1 ] )
    end

    console_messageColored( "}\n", COLOR_SUVA_GRAY )
end

---@type table<dreamwork.std.string.DifferenceType, dreamwork.std.Color>
local diff_colors = {
    [ 0 ] = COLOR_SUVA_GRAY,
    [ 1 ] = color_scheme.green,
    [ 2 ] = color_scheme.red
}

--- [SHARED AND MENU]
---
--- Prints the difference between two strings to the console.
---
--- The difference is computed with `string.diff` and printed inline as a single
--- colored line, terminated with a newline:
--- - unchanged parts are printed in gray;
--- - parts inserted in `b` are printed in green;
--- - parts removed from `a` are printed in red.
---
---@param a string The source string.
---@param b string The target string.
---@param minimal boolean? If `true`, prints the raw minimal edit script without the readability cleanup. Defaults to `false`.
function std.printDiff( a, b, minimal )
    local diff_ops, diff_op_count = string_diff( a, b, minimal )

    for i = 1, diff_op_count, 1 do
        local diff_op = diff_ops[ i ]
        console_messageColored( string_escape( string_sub( diff_op.source, diff_op.start_position, diff_op.end_position ), false ), diff_colors[ diff_op.type ] )
    end

    console_message( "\n" )
end
