---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug
local debug_fempty = debug.fempty
local debug_getinfo = debug.getinfo
local debug_getlocal = debug.getlocal

local raw = std.raw
local raw_type = raw.type
local raw_select = raw.select

local math = std.math
local math_max = math.max
local math_floor = math.floor

local table = std.table
local table_concat = table.concat

local len = std.len
local type = std.type
local error = std.error
local equal = std.equal
local isType = std.isType
local represent = std.represent
local loadstring = std.loadstring
local setmetatable = std.setmetatable

local TypeError = std.TypeError
local ValueError = std.ValueError


--- [SHARED AND MENU]
---
--- Checks that the local variable at the given stack `index` (in the calling function)
--- matches one of the expected types/classes given in `...`. If the value's type/instance
--- does not match any of the expected types, a `TypeError` is raised, otherwise the
--- function returns without doing anything.
---
---@param index integer The stack index of the local variable to check (as used by `debug.getlocal`).
---@param ... any The expected type names (strings) or class/type tables (with an optional `__type` field) to check the value against.
function std.checktype( index, ... )
    local value_name, value = debug_getlocal( 2, index )
    local value_type = type( value )

    local type_count = raw_select( "#", ... )

    for i = 1, type_count, 1 do
        local expected = raw_select( i, ... )
        if raw_type( expected ) == "string" then
            if expected == value_type then return end
        elseif equal( expected, value ) or isType( value, expected ) then
            return
        end
    end

    ---@type string
    local expected_names

    for i = 1, type_count, 1 do
        local expected = raw_select( i, ... )
        if raw_type( expected ) == "string" then
            expected_name = expected
        elseif raw_type( expected ) == "table" then
            expected_name = expected.__type or represent( expected )
        else
            expected_name = represent( expected )
        end

        if i == 1 then
            expected_names = expected_name
        else
            expected_names = expected_names .. ", " .. expected_name
        end
    end

    return error( TypeError( index, value, expected_names, value_name, debug_getinfo( 2, "n" ).name ), 2 )
end

--- [SHARED AND MENU]
---
--- Validates a local variable of the calling function (typically one of its parameters)
--- against one or more validator functions, raising a `ValueError` on the first failure.
---
--- `index` is the index of the local variable in the function that called `checkvalue`,
--- as in `debug.getlocal`. Parameters come first, so `1` is the first parameter, `2` the
--- second, and so on. The variable's current value is read at call time, so reassigning
--- a parameter before the check changes what gets validated.
---
--- Each validator receives the value and must return `true` if it is valid, or `false`
--- plus an error message if it isn't. Validators run in the order given and checking stops
--- at the first failure. Only a strict `false` counts as a failure, so a validator that
--- returns `nil` (or nothing) is treated as passing.
---
--- On failure, the error is raised with level `2`, so it points at the function that
--- called `checkvalue` rather than at `checkvalue` itself.
---
--- ```lua
--- local function is_positive( value )
---     if value > 0 then
---         return true
---     end
---
---     return false, "must be positive"
--- end
---
--- local function set_speed( speed )
---     std.checkvalue( 1, is_positive )
---     -- ...
--- end
--- ```
---
---@param index integer The index of the calling function's local variable to validate (`1` = its first parameter/argument).
---@param ... ( fun( value: any ): true, nil ) | ( fun( value: any ): false, string ) The validators to run, in order. Each returns `true`, or `false` and an error message.
function std.checkvalue( index, ... )
    local _, value = debug_getlocal( 2, index )

    for i = 1, raw_select( "#", ... ), 1 do
        local is_valid, error_msg = raw_select( i, ... )( value )
        if is_valid == false then
            return error( ValueError( value, error_msg ), 2 )
        end
    end
end

--- [SHARED AND MENU]
---
--- A single signature entry for `dispatch`: a list of argument types paired with the
--- function to call when a call's arguments match those types.
---
---@generic F: function
---@class dreamwork.std.OverloadInput<F>
---@field match string[] | string The Lua type name (or ordered list of type names, as returned by `type`) that a call's arguments must have for `fn` to be selected.
---@field fn F The function to call when the arguments match.

---@generic F: function
---@param inputs dreamwork.std.OverloadInput[]
---@param ... any
---@return function | nil
local function input_select( inputs, ... )
    local arg_count = raw_select( "#", ... )

    ---@type string[]
    local arg_types = {}

    for i = 1, arg_count, 1 do
        arg_types[ i ] = type( raw_select( i, ... ) )
    end

    for i = 1, inputs[ 0 ], 1 do
        local input = inputs[ i ]
        local match = input.match

        if arg_count == match[ 0 ] then
            for j = 1, arg_count, 1 do
                if match[ j ] ~= arg_types[ j ] then
                    break
                end

                if j == arg_count then
                    return input.fn
                end
            end
        end
    end

    return nil
end

--- [SHARED AND MENU]
---
--- Builds a function that dispatches each call to one of several implementations, chosen by
--- the Lua types of the call's arguments. The multi-signature counterpart to `overload`,
--- which only supports a single alternative signature.
---
--- Each entry in `inputs` pairs a `match` signature (a type name, or an ordered list of type
--- names) with a `fn`. On every call, the entries are checked in order, and the first one
--- whose signature matches exactly (same argument count, same types in the same order) has
--- its `fn` called with the arguments. If nothing matches, `fallback_fn` is called instead;
--- if there is no `fallback_fn`, an error is raised at call time.
---
--- `inputs` is validated up front: every `fn` must be a function and every `match` must be
--- a string or a table, otherwise a `TypeError` is raised at definition time (level 2,
--- pointing at the caller of `dispatch`). A bare string `match` is shorthand for a
--- single-type list.
---
--- **NOTE**: `inputs` is modified in place. The entry count is cached in `inputs[0]`, each
--- `match` list gets its own count in `match[0]`, and string `match` values are replaced with
--- table equivalents. Don't reuse or edit the table after passing it in.
---
--- **NOTE**: a signature with no types can never match. Zero-argument calls always fall
--- through to `fallback_fn`.
---
--- ```lua
--- local describe = std.dispatch( {
---     { match = "string",             fn = function( str ) return "a string" end },
---     { match = { "number", "number" }, fn = function( a, b ) return "two numbers" end },
--- }, function( ... ) return "something else" end )
---
--- describe( "hi" )     --> "a string"
--- describe( 1, 2 )     --> "two numbers"
--- describe( 1 )        --> "something else"  (no signature matches: fallback_fn)
--- ```
---
---@generic F: function
---@param inputs dreamwork.std.OverloadInput<F>[] The signatures to dispatch between, checked in order (first match wins).
---@param fallback_fn F? The function called when no input matches. If omitted, a non-matching call raises an error.
---@return F fn_over A function that dispatches to the matching input's `fn`, or to `fallback_fn`.
---@nodiscard
function std.dispatch( inputs, fallback_fn )
    local input_count = len( inputs )
    inputs[ 0 ] = input_count

    for i = 1, input_count, 1 do
        local input = inputs[ i ]
        if raw_type( input.fn ) ~= "function" then
            error( TypeError( i, input.fn, "function", "fn", "dispatch" ), 2 )
        end

        local input_match = input.match
        if input_match == nil then
            error( TypeError( i, input.fn, "string, string[]", "match", "dispatch" ), 2 )
        elseif raw_type( input_match ) == "string" then
            ---@cast input_match string
            input.match = { [ 0 ] = 1, input_match }
        else
            input_match[ 0 ] = len( input_match )
        end
    end

    return function( ... )
        local fn = input_select( inputs, ... )
        if fn == nil then
            if fallback_fn == nil then
                error( "dispatch: no input matches and no fallback function", 2 )
            end

            return fallback_fn( ... )
        end

        return fn( ... )
    end
end

do

    local empty_env = {}

    setmetatable( empty_env, {
        __index = debug_fempty,
        __newindex = debug_fempty
    } )

    --- [SHARED AND MENU]
    ---
    --- Creates a function that accepts a variable
    --- number of arguments and returns them in
    --- the order of the specified indices.
    ---
    --- | `junction(...)` call | `fjn(...)` call | result `...` |
    --- | ---------------------|-----------------|--------------|
    --- | `junction(1)`        | `(A, B, C)`     | `A`          |
    --- | `junction(2)`        | `(A, B, C)`     | `B`          |
    --- | `junction(3)`        | `(A, B, C)`     | `C`          |
    --- | `junction(2, 1)`     | `(A, B, C)`     | `B, A`       |
    --- | `junction(3, 1, 2)`  | `(X, Y, Z)`     | `Z, X, Y`    |
    ---
    ---@param ... integer The indices of arguments to return.
    ---@return function fjn The created junction function.
    ---@nodiscard
    function std.junction( ... )
        local out_arg_count = raw_select( '#', ... )
        local out_args = { ... }

        local in_arg_count = 0

        for i = 1, out_arg_count, 1 do
            local value = out_args[ i ]
            if raw_type( value ) == "number" and (value % 1) == 0 then
                out_args[ i ] = math_floor( value )
                in_arg_count = math_max( in_arg_count, value )
            else
                error( TypeError( i, value, "integer", "1", "junction" ), 2 )
            end
        end

        local locals, local_count = {}, 0

        for i = 1, in_arg_count, 1 do
            local_count = local_count + 1
            locals[ local_count ] = "a" .. i
        end

        local returns, return_count = {}, 0

        for i = 1, out_arg_count, 1 do
            return_count = return_count + 1
            returns[ return_count ] = "a" .. out_args[ i ]
        end

        local fn, err_msg = loadstring( "local " .. table_concat( locals, ",", 1, local_count ) .. " = ...\r\nreturn " .. table_concat( returns, ",", 1, return_count ), "junction", empty_env )
        if fn == nil then
            error( err_msg, 2 )
        end

        return fn
    end

end

--- [SHARED AND MENU]
---
--- Wraps `main_fn` so that calls whose arguments match a specific type signature are routed
--- to `overload_fn` instead, while every other call falls through to `main_fn` unchanged.
---
--- `match` describes the signature to intercept, as the exact list of Lua type names
--- (as returned by `type`, e.g. `"string"`, `"number"`, `"table"`) the arguments must have,
--- in order. A call goes to `overload_fn` only if the number of arguments equals the number
--- of entries in `match` *and* every argument's type matches its entry; any extra or missing
--- arguments, or any type mismatch, calls `main_fn` instead. Trailing `nil` arguments count
--- toward the argument total, and are matched as `"nil"`.
---
--- A single type may be given as a bare string rather than a one-element array. An empty
--- `match` array has nothing to intercept, so `main_fn` is returned as-is without wrapping.
---
--- ```lua
--- local describe = std.overload(
---     function( ... ) return "generic" end,
---     { "string", "number" },
---     function( str, num ) return "string + number" end
--- )
---
--- describe( "a", 1 )   --> "string + number"  (types and count match: overload_fn)
--- describe( "a" )      --> "generic"           (argument count differs: main_fn)
--- describe( 1, "a" )   --> "generic"           (order matters, types differ: main_fn)
--- ```
---
---@generic F: function
---@param main_fn F The default function, called for any arguments that don't match `match`.
---@param match string[] | string The Lua type name (or ordered list of type names) the arguments must have for `overload_fn` to be used.
---@param overload_fn function The function called instead of `main_fn` when the arguments match `match`.
---@return F overloaded_fn A function that dispatches to `overload_fn` or `main_fn` depending on its arguments. If `match` is an empty array, this is `main_fn` itself.
---@nodiscard
function std.overload( main_fn, match, overload_fn )
    local required_args = 0

    if raw_type( match ) == "string" then
        ---@cast match string
        required_args = 1
    else

        ---@cast match string[]

        required_args = len( match )

        if required_args == 1 then
            match = match[ 1 ]
        end

    end

    if required_args == 0 then
        return main_fn
    elseif required_args == 1 then
        ---@cast match string

        return function( ... )
            local arg_count = raw_select( "#", ... )
            if arg_count ~= 1 then
                return main_fn( ... )
            end

            if match == type( raw_select( 1, ... ) ) then
                return overload_fn( ... )
            end

            return main_fn( ... )
        end
    end

    return function( ... )
        local arg_count = raw_select( "#", ... )
        if arg_count == required_args then
            for i = 1, arg_count, 1 do
                local match_type, value_type = match[ i ], type( raw_select( i, ... ) )
                if (match_type == "number" and not (value_type == "number" or value_type == "integer")) or match_type ~= value_type then
                    return main_fn( ... )
                end
            end

            return overload_fn( ... )
        end

        return main_fn( ... )
    end
end
