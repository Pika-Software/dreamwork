if dreamwork == nil then

    --- [SHARED AND MENU]
    ---
    --- Dreamwork global table: a cross-realm Lua runtime (standard library) and package manager.
    ---
    --- - `std` is the standard library (types, codecs, filesystem, networking).
    --- - `engine` is the link to the host game: entities, hooks, console, timers, networking.
    ---
    --- Framework files are pulled in with `dreamwork.load`; packages sit on top of that.
    ---
    ---@class dreamwork
    ---@field Version string Framework version in semver format (e.g., `"0.1.0"`).
    ---@field Prefix string Framework name and version joined by `@`, used in logs and identifiers (e.g., `"dreamwork@0.1.0"`).
    ---@field License string SPDX license id of the framework (`"GPL-3.0"`).
    ---@field DevTeam string Team that maintains the framework (`"Pika Software"`).
    ---@field Copyright string Copyright line built from `Prefix`, the current year, `DevTeam`, and `License`.
    ---@field InitTime number `getUpTime()` captured when the runtime finishes starting, in seconds.
    ---@field std dreamwork.std Standard library: the Lua runtime environment (types, utilities, filesystem, etc.).
    ---@field engine dreamwork.engine Engine linking interface: glue between the framework and the host engine's native API.
    dreamwork = {
        Version = "0.1.0",
        License = "GPL-3.0",
        DevTeam = "Pika Software",
        ---@diagnostic disable-next-line: missing-fields
        engine = {},
        ---@diagnostic disable-next-line: missing-fields
        std = {
            GAME_VERSION = VERSION or 0,
            GAME_BRANCH = BRANCH or "unknown"
        },
    }

    dreamwork.Prefix = "dreamwork@" .. dreamwork.Version

end

---@class dreamwork.std
---@field _G dreamwork.std
---@field _R table The registry of Lua.
---@field LUA_VERSION integer The version of the Lua interpreter.
---@field GAME_VERSION integer Contains the version number of the Garrys Mod. For example: `201211` = `01.01.2012`
---@field GAME_BRANCH "x86-64" | "dev" | "prerelease" | "unknown" | string The branch the Garry's Mod is running on. This will be `unknown` on main branch.
---@field LUA_REALM "server" | "client" | "menu" | "unknown" The realm the code is running on.
---@field LUA_MENU boolean `true` if code is running on the menu, `false` otherwise.
---@field LUA_CLIENT boolean `true` if code is running on the client, `false` otherwise.
---@field LUA_SERVER boolean `true` if code is running on the server, `false` otherwise.
---@field DEVELOPER integer A cached value of `developer` console variable.
---@field null dreamwork.std.null A sentinel symbol that represents an explicit "no value", compare it by identity.
local std = dreamwork.std
std._G = std

local LUA_MENU = MENU_DLL == true
std.LUA_MENU = LUA_MENU

local LUA_CLIENT = CLIENT == true and not LUA_MENU
std.LUA_CLIENT = LUA_CLIENT

local LUA_SERVER = SERVER == true and not LUA_MENU
std.LUA_SERVER = LUA_SERVER

if LUA_SERVER then
    std.LUA_REALM = "server"
elseif LUA_CLIENT then
    std.LUA_REALM = "client"
elseif LUA_MENU then
    std.LUA_REALM = "menu"
else
    std.LUA_REALM = "unknown"
end

--- [SHARED AND MENU]
---
--- Small util function for internal console variables.
---
---@param name string
---@return string full_name
function dreamwork.selectVariableName( name )
    if LUA_MENU then
        return "dreamwork_menu_" .. name
    end

    return "dreamwork_" .. name
end

local error = error

do

    ---@type fun( lua_path: string ): ...
    local include = include

    ---@type fun( lua_path: string ): ...
    local dofile = dofile

    ---@type fun( lua_path: string )
    local send_file

    if LUA_SERVER then
        send_file = AddCSLuaFile
    end

    if include == nil and dofile == nil then
        error( "`dofile` not found, dreamwork cannot be loaded!" )
    end

    --- [SHARED AND MENU]
    ---
    --- Loads a Lua file of the framework.
    ---
    ---@param relative_path string Path to the file including the leading `lua/` folder (e.g., `"lua/dreamwork/std/raw.lua"`), which is stripped for `include` and `AddCSLuaFile`.
    ---@param skip_client boolean? If `true`, the file is also marked to be sent to clients (server only).
    ---@param skip_include boolean? If `true`, the file is not executed, only (optionally) sent to clients.
    ---@return any ... Values returned by the loaded file, nothing if `skip_include` is set.
    function dreamwork.load( relative_path, skip_client, skip_include )
        if LUA_SERVER then
            if not skip_client and send_file ~= nil then
                send_file( "dreamwork/" .. relative_path )
            end
        end

        if skip_include then return end

        if include == nil then
            return dofile( "lua/dreamwork/" .. relative_path )
        end

        return include( "dreamwork/" .. relative_path )
    end

end

local dreamwork_load = dreamwork.load
dreamwork_load( "loader.lua", false, true )

std.getmetatable = getmetatable
std.setmetatable = setmetatable

std.xpcall = xpcall
std.pcall = pcall

local setmetatable = std.setmetatable
local pcall = std.pcall

-- raw data library
dreamwork_load( "std/raw.lua" )

---@class dreamwork.std.raw
local raw = std.raw
local raw_get = raw.get
local raw_next = raw.next
local raw_pairs = raw.pairs
local raw_select = raw.select
local raw_tonumber = raw.tonumber

--- [SHARED AND MENU]
---
--- Throws an error with the specified message and level.
---
---@param value any? The error value to throw.
---@param stack_level integer? The stack level to throw the error.
function std.error( value, stack_level )
    return error( value, stack_level )
end

-- debug library
dreamwork_load( "std/debug.lua" )

---@class dreamwork.std.debug
local debug = std.debug
local debug_fempty = debug.fempty

local raw_type = raw.type

-- garbage collector
dreamwork_load( "std/gc.lua" )

local gc = std.gc
local startup_memory = gc.getMemory()

std.getfenv = getfenv or debug.getfenv

if std.getfenv == nil then

    local debug_getupvalue = debug.getupvalue
    local debug_getf = debug.getf

    local _G = _G or _ENV

    --- [SHARED AND MENU]
    ---
    --- Returns the current environment in use by the function.
    ---
    ---@param location integer | function Can be a Lua `function` or a `number` that specifies the function at that stack level.
    ---@return table fenv Specified function environment.
    ---@nodiscard
    function std.getfenv( location )
        ---@type function | nil
        local func

        local location_type = raw_type( location )
        if location_type == "function" then
            ---@cast location function
            func = location
        elseif location_type == "number" then
            func = debug_getf( (location or 1) + 1 )
            if func == nil then
                return _G
            end
        else
            return _G
        end

        ---@type integer
        local index = 1

        ::fenv_search_loop::

        local name, value = debug_getupvalue( func, index )

        if name == nil then
            return _G
        elseif name == "_ENV" then
            return value
        end

        index = index + 1

        ---@diagnostic disable-next-line: missing-return
        goto fenv_search_loop
    end

end

std.setfenv = setfenv or debug.setfenv

if std.setfenv == nil then

    local debug_getupvalue = debug.getupvalue
    local debug_setupvalue = debug.setupvalue
    local debug_getf = debug.getf

    --- [SHARED AND MENU]
    ---
    --- Sets the environment of the specified function.
    ---
    ---@generic F: function
    ---@param location integer | F Can be a Lua `function` or a `number` that specifies the function at that stack level.
    ---@param env table The environment table to set.
    ---@return F location The function with the updated environment.
    std.setfenv = setfenv or debug.setfenv or function( location, env )
        local func

        if location == nil or raw_type( location ) == "number" then
            func = debug_getf( (location or 1) + 1 )
            if func == nil then
                error( "environment was corrupted; setfenv failed", 2 )
            end
        else
            func = location
        end

        ---@cast func function

        local index = 1

        ::fenv_setup_loop::

        local name = debug_getupvalue( func, index )
        if name == "_ENV" then
            debug_setupvalue( func, index, env )
        elseif name ~= nil then
            index = index + 1
            goto fenv_setup_loop
        end

        return location
    end

end

local isTable = istable

if isTable == nil then

    --- [SHARED AND MENU]
    ---
    --- Checks whether the value is a `table`.
    ---
    ---@param value any The value to check.
    ---@return boolean is_table `true` if the value is a `table`, `false` otherwise.
    ---@nodiscard
    function isTable( value )
        return raw_type( value ) == "table"
    end

end

std.isTable = isTable

-- jit library
dreamwork_load( "std/jit.lua" )

local jit = std.jit

---@class dreamwork.std.ffi
local ffi = std.ffi

-- we need more sugar!!1
local debug_getmetatable = debug.getmetatable
raw.getmetatable = debug_getmetatable
raw.setmetatable = debug.setmetatable

--- [SHARED AND MENU]
---
--- Returns the value of the given key in the metatable of the given value.
---
--- Returns `nil` if not found.
---
---@param value any The value to get the metatable from.
---@param key string The searchable key.
---@return any | nil value The value of the given key.
---@nodiscard
function debug.getmetavalue( value, key, allow_index )
    local metatable = debug_getmetatable( value )
    if metatable == nil then
        return nil
    elseif allow_index then
        return metatable[ key ]
    end

    return raw_get( metatable, key )
end

local debug_getmetavalue = debug.getmetavalue

do

    local raw_tostring = raw.tostring

    --- [SHARED AND MENU]
    ---
    --- Receives a value of any type and converts it to a string in a human-readable format.
    ---
    --- If the metatable of `v` has a `__tostring` field, then `tostring` calls the corresponding value with `v` as argument, and uses the result of the call as its result.
    ---
    --- Otherwise, if the metatable of `v` has a `__name` field with a string value, `tostring` may use that string in its final result.
    ---
    --- For complete control of how numbers are converted, use [string.format](http://www.lua.org/manual/5.4/manual.html#pdf-string.format).
    ---
    ---
    --- [View documents](http://www.lua.org/manual/5.4/manual.html#pdf-tostring)
    ---
    ---@param value any The value to convert to a string.
    ---@return string str The string representation of `value`.
    ---@nodiscard
    function std.tostring( value )
        return debug_getmetavalue( value, "__name" ) or raw_tostring( value )
    end

end

--- [SHARED AND MENU]
---
--- Returns the length of the given value.
---
---@param value any The value to get the length of.
---@return number length The length of the given value.
---@nodiscard
function std.len( value )
    ---@type nil | fun( value: any ): number
    local fn = debug_getmetavalue( value, "__len" )
    if fn == nil then
        return #value
    end

    return fn( value )
end

--
-- ONLY REASON WHY CODE BELOW EXISTS
-- IS THAT FACEPUNCH IS BUNCH
-- OF MOTHERF1CKERS
--
-- 🤡 issue exists more than 10 years 🤡
--
-- -DLUAJIT_ENABLE_LUA52COMPAT
--

--- [SHARED AND MENU]
---
--- Compares two values for equality.
---
--- Unlike Lua's `==` operator, this function invokes the `__eq` metamethod
--- from either operand if one is available. If neither operand defines
--- `__eq`, it falls back to the built-in equality operator.
---
---@param a any The first value to compare.
---@param b any The second value to compare.
---@return boolean is_equal `true` if the values are considered equal; otherwise `false`.
---@nodiscard
function std.equal( a, b )
    ---@type nil | fun( a: any, b: any ): boolean
    local a__eq = debug_getmetavalue( a, "__eq" )
    if a__eq == nil then
        ---@type nil | fun( b: any, a: any ): boolean
        local b__eq = debug_getmetavalue( b, "__eq" )
        if b__eq == nil then
            return a == b
        end

        return b__eq( b, a )
    end

    return a__eq( a, b )
end

--- [SHARED AND MENU]
---
--- Compares two values, returning whether the first is less than the second.
---
--- Unlike Lua's `<` operator, this function invokes the `__lt` metamethod
--- from either operand if one is available. If neither operand defines
--- `__lt`, it falls back to the built-in less-than operator.
---
---@param a any The first value to compare.
---@param b any The second value to compare.
---@return boolean is_less_than `true` if `a` is less than `b`; otherwise `false`.
---@nodiscard
function std.lessThan( a, b )
    ---@type nil | fun( a: any, b: any ): boolean
    local a__lt = debug_getmetavalue( a, "__lt" )
    if a__lt == nil then
        ---@type nil | fun( b: any, a: any ): boolean
        local b__le = debug_getmetavalue( b, "__le" )
        if b__le == nil then
            return a < b
        end

        return not b__le( b, a )
    end

    return a__lt( a, b )
end

--- [SHARED AND MENU]
---
--- Compares two values, returning whether the first is less than or equal to the second.
---
--- Unlike Lua's `<=` operator, this function invokes the `__le` metamethod
--- from either operand if one is available. If neither operand defines
--- `__le`, it falls back to the built-in less-than-or-equal operator.
---
---@param a any The first value to compare.
---@param b any The second value to compare.
---@return boolean is_less_equal `true` if `a` is less than or equal to `b`; otherwise `false`.
---@nodiscard
function std.lessEqual( a, b )
    ---@type nil | fun( a: any, b: any ): boolean
    local a__le = debug_getmetavalue( a, "__le" )
    if a__le == nil then
        ---@type nil | fun( b: any, a: any ): boolean
        local b__lt = debug_getmetavalue( b, "__lt" )
        if b__lt == nil then
            return a <= b
        end

        return not b__lt( b, a )
    end

    return a__le( a, b )
end

--- [SHARED AND MENU]
---
--- Returns binary size of the `value` as integer of bit/bytes.
---
---@param value any The value to get the size of.
---@param as_bytes boolean? Whether return size as bytes. By default: `false`
---@return integer | nil size The size of the `value`.
---@nodiscard
function std.sizeof( value, as_bytes )
    ---@type nil | fun( value: any, as_bytes: boolean ): integer
    local fn = debug_getmetavalue( value, "__sizeof" )
    if fn == nil then
        return nil
    end

    return fn( value, as_bytes == true )
end

--- [SHARED AND MENU]
---
--- Returns the copy of the `value`.
---
---@generic T
---@param value T The value to copy.
---@return T copy The copy of the `value`.
---@nodiscard
function std.copy( value )
    local fn = debug_getmetavalue( value, "__copy" )
    if fn == nil then
        return nil
    end

    return fn( value )
end

--- [SHARED AND MENU]
---
--- If `e` has a metamethod `__tonumber`, calls it with `e` and `base` as arguments and returns its result.
---
--- When called with no `base`, `tonumber` tries to convert its argument to a number. If the argument is already a number or a string convertible to a number, then `tonumber` returns this number; otherwise, it returns `fail`.
---
--- The conversion of strings can result in integers or floats, according to the lexical conventions of Lua (see [§3.1](command:extension.lua.doc?["en-us/51/manual.html/3.1"])). The string may have leading and trailing spaces and a sign.
---
---
--- [View documents](command:extension.lua.doc?["en-us/51/manual.html/pdf-tonumber"])
---
---@param e any The value to convert to a number.
---@param base numberbase? The number base, default is `10`.
---@return number | nil x The number value of `e`, or `nil` if `e` cannot be converted to a number.
---@nodiscard
function std.tonumber( e, base )
    local fn = debug_getmetavalue( e, "__tonumber" )
    if fn == nil then
        return nil
    end

    return fn( e, base or 10 )
end

--- [SHARED AND MENU]
---
--- If `e` has a metamethod `__toboolean`, calls it with `e` as argument and returns its result.
---
--- Otherwise, returns `nil`.
---
---@param e any The value to convert to a `boolean`.
---@return boolean | nil bool The boolean value of `e`, or `nil` if `e` cannot be converted to a boolean.
---@nodiscard
function std.toboolean( e )
    local fn = debug_getmetavalue( e, "__toboolean" )
    if fn == nil then
        return nil
    end

    return fn( e )
end

-- Alias for lazy developers
std.tobool = std.toboolean

--- [SHARED AND MENU]
---
--- If `value` has a metamethod `__tocolor`, calls it with `value` as argument and returns its result.
---
--- Otherwise, returns `nil`.
---
---@param value any The value to convert to a `color`.
---@return dreamwork.std.Color | nil clr The color value of `value`, or `nil` if `value` cannot be converted to a color.
---@nodiscard
function std.tocolor( value )
    ---@type fun(value: any): dreamwork.std.Color | nil
    local fn = debug_getmetavalue( value, "__tocolor" )
    if fn == nil then
        return nil
    end

    return fn( value )
end

--- [SHARED AND MENU]
---
--- Checks if the value is valid.
---
---@param value any The value to check for validity.
---@return boolean is_valid `true` if object is still valid and should be kept alive, `false` otherwise.
---@nodiscard
function std.isValid( value )
    local fn = debug_getmetavalue( value, "__isvalid" )
    if fn == nil then
        return false
    end

    return fn( value )
end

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

-- math library
dreamwork_load( "std/math/init.lua" )
dreamwork_load( "std/math/bezier.lua" )

---@class dreamwork.std.math
local math = std.math
local math_floor = math.floor
local math_min, math_max = math.min, math.max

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

--- [SHARED AND MENU]
---
--- The global environment table (outside of DreamWork).
---
---@type _G
dreamwork.global = std.getfenv( 1 )

dreamwork_load( "std/os.lua" )

---@class dreamwork.std.os
local os = std.os

--- [SHARED AND MENU]
---
--- Returns a highly accurate amount of seconds since Lua/Engine started.
---
---@type fun(): number
dreamwork.getUpTime = SysTime or os.clock

local dreamwork_getUpTime = dreamwork.getUpTime
dreamwork.InitTime = dreamwork_getUpTime()

dreamwork_load( "modules/detour.lua" )
dreamwork_load( "std/table.lua" )

dreamwork_load( "std/vararg.lua" )

---@class dreamwork.std.table
local table = std.table
local table_concat = table.concat
local table_unpack = table.unpack

dreamwork_load( "std/ascii/init.lua" )

dreamwork_load( "std/string.lua" )
dreamwork_load( "std/coroutine.lua" )

local coroutine = std.coroutine

---@class dreamwork.std.string
local string = std.string
local string_sub = string.sub
local string_byte = string.byte
local string_match = string.match
local string_format = string.format

dreamwork.Copyright = string_format( "%s - Copyright (c) 2023-%s %s. Licensed under %s.", dreamwork.Prefix, os.date( "!%Y" ), dreamwork.DevTeam, dreamwork.License )

std.LUA_VERSION = raw_tonumber( string_match( _VERSION or "0", "Lua ([%d.]+)" ) or 0, 10 ) or 0

do

    local string_toNumber = string.toNumber

    --- [SHARED AND MENU]
    ---
    --- Returns the hash of the given value.
    ---
    ---@param value any The value to get the hash of.
    ---@return integer hash The hash of the given value.
    ---@nodiscard
    function std.hash( value )
        ---@type fun( value: any ): integer
        local fn = debug_getmetavalue( value, "__hash" )
        if fn == nil then
            return string_toNumber( string_format( "%p", value ), 16 ) or 0
        end

        return fn( value )
    end

end

do

    local string_byteRep = string.byteRep

    --- [SHARED AND MENU]
    ---
    --- Returns a hexadecimal string identifying the given value.
    ---
    --- If `value`'s metatable defines a `__hash` metamethod, that function is called on `value`
    --- and its integer result is formatted as hex. Otherwise the value's raw memory address is
    --- used (via `%p`), which is stable for the lifetime of the value but has no meaning beyond
    --- identifying it — this is mainly useful for tables, functions, threads, and userdata.
    ---
    --- If `desired_length` is given, the resulting string is padded with leading zeros to reach
    --- that length, or truncated from the left if it's already longer.
    ---
    ---@param value any The value to get a hexadecimal identifier for.
    ---@param desired_length integer? The exact length the returned string should be. If omitted, the natural length is used.
    ---@return string hex_str The hexadecimal identifier of `value`, optionally padded or truncated to `desired_length`.
    ---@nodiscard
    function std.tohex( value, desired_length )
        local hex_str

        ---@type fun( value: any ): string
        local tohex_fn = debug_getmetavalue( value, "__tohex" )
        if tohex_fn == nil then
            ---@type fun( value: any ): integer
            local hash_fn = debug_getmetavalue( value, "__hash" )
            if hash_fn == nil then
                hex_str = string_sub( string_format( "%p", value ), 3 )
            else
                hex_str = string_format( "%x", hash_fn( value ) )
            end
        else
            hex_str = tohex_fn( value )
        end

        if desired_length ~= nil then
            local length = #hex_str
            if length < desired_length then
                return string_byteRep( 0x30, desired_length - length ) .. string_sub( hex_str, 1, length )
            elseif length > desired_length then
                return string_sub( hex_str, 1, desired_length )
            end
        end

        return hex_str
    end

end

dreamwork_load( "std/types/symbol.lua" )

do

    ---@class dreamwork.std
    ---@field SYSTEM_OSX boolean `true` if the game is running on OSX.
    ---@field SYSTEM_LINUX boolean `true` if the game is running on Linux.
    ---@field SYSTEM_WINDOWS boolean `true` if the game is running on Windows.
    ---@field SYSTEM_X64 boolean `true` if the game is running on 64-bit architecture.
    ---@field SYSTEM_X32 boolean `true` if the game is running on 32-bit architecture.
    ---@field SYSTEM_NAME "osx64" | "osx" | "linux64" | "linux" | "win64" | "win32" The short name of the currently running system with architecture.

    local jit_os = string.lower( jit.os )

    local SYSTEM_OSX = jit_os == "osx"
    std.SYSTEM_OSX = SYSTEM_OSX

    local SYSTEM_LINUX = jit_os == "linux"
    std.SYSTEM_LINUX = SYSTEM_LINUX

    local SYSTEM_WINDOWS = jit_os == "windows"
    std.SYSTEM_WINDOWS = SYSTEM_WINDOWS

    local SYSTEM_X64 = string.match( jit.arch, "64" ) ~= nil
    std.SYSTEM_X64 = SYSTEM_X64

    local SYSTEM_X32 = not SYSTEM_X64
    std.SYSTEM_X32 = SYSTEM_X32

    std.SYSTEM_NAME = ({ "osx64", "osx", "linux64", "linux", "win64", "win32" })[ (SYSTEM_WINDOWS and 4 or 0) + (SYSTEM_LINUX and 2 or 0) + (SYSTEM_X32 and 1 or 0) + 1 ]

end

do

    local debug_registermetatable = debug.registermetatable
    local debug_setmetatable = debug.setmetatable

    -- nil ( 0 )
    do

        ---@class dreamwork.std.Nil : metatable
        local Nil = debug_getmetatable( nil )

        if Nil == nil then
            Nil = {}
            debug_setmetatable( nil, Nil )
        end

        debug_registermetatable( "nil", Nil )

        Nil.__type = "nil"
        std.Nil = Nil

        ---@private
        function Nil.__toboolean()
            return false
        end

        ---@private
        function Nil.__tonumber()
            return 0
        end

        Nil.__len = Nil.__tonumber

        ---@param value nil
        ---@return string
        ---@private
        function Nil.__represent( value )
            return "nil: 0x00000000"
        end

        --- [SHARED AND MENU]
        ---
        --- Checks whether the value type is `nil`.
        ---
        ---@param value any
        ---@return boolean is_nil
        ---@nodiscard
        function std.isNil( value )
            return value == nil
        end

    end

    -- boolean ( 1 )
    do

        ---@class dreamwork.std.Boolean : metatable
        local Boolean = debug_getmetatable( false )

        if Boolean == nil then
            Boolean = {}
            debug_setmetatable( false, Boolean )
        end

        debug_registermetatable( "boolean", Boolean )

        Boolean.__type = "boolean"
        std.Boolean = Boolean

        ---@param value boolean
        ---@private
        function Boolean.__toboolean( value )
            return value
        end

        ---@param value boolean
        ---@private
        function Boolean.__tonumber( value )
            return value == true and 1 or 0
        end

        ---@param value boolean
        ---@private
        function Boolean.__hash( value )
            return value == true and 1 or 0
        end

        ---@private
        function Boolean.__len()
            return 1
        end

        ---@param value boolean
        ---@return string
        ---@private
        function Boolean.__represent( value )
            return string_format( "boolean: 0x00000000 [%s]", value )
        end

        --- [SHARED AND MENU]
        ---
        --- Checks whether the value type is `boolean`.
        ---
        ---@param value any
        ---@return boolean is_bool
        ---@nodiscard
        function std.isBoolean( value )
            return value == true or value == false
        end

    end

    -- number ( 3 )
    do

        ---@class dreamwork.std.Number : metatable
        local Number = debug_getmetatable( 0 )

        if Number == nil then
            Number = {}
            debug_setmetatable( 0, Number )
        end

        debug_registermetatable( "number", Number )

        Number.__type = "number"
        std.Number = Number

        ---@param value number
        ---@private
        function Number.__toboolean( value )
            return value ~= 0
        end

        ---@param value number
        ---@private
        function Number.__tonumber( value )
            return value
        end

        ---@param value number
        ---@private
        function Number.__hash( value )
            return value
        end

        ---@return string
        ---@private
        function Number:__represent()
            return string_format( "%s: 0x00000000 [%.14g]", (self % 1) == 0 and "integer" or "number", self, self )
        end

        do

            local math_ceil, math_log, math_isFinite = math.ceil, math.log, math.isFinite

            ---@param value number
            ---@private
            function Number.__len( value )
                if math_isFinite( value ) then
                    if (value % 1) == 0 then
                        return math_ceil( (
                            math_ceil( math_log( value + 1, 2 ) ) +
                            (((1 / value) > 0) and 1 or 0)
                        ) / 8 )
                    elseif value >= 1.175494351E-38 and value <= 3.402823466E+38 then
                        return 4
                    end

                    return 8
                end

                return 0
            end

        end

        --- [SHARED AND MENU]
        ---
        --- Checks whether the value type is a `number`.
        ---
        ---@param value any
        ---@return boolean is_number
        ---@nodiscard
        function std.isNumber( value )
            return debug_getmetatable( value ) == Number
        end

        ---@class dreamwork.std.Integer : metatable
        local Integer = debug.initmetatable( "Integer" )
        Integer.__type = "integer"
        std.Integer = Integer

        setmetatable( Integer, {
            ---@param value number
            __eq = function( _, value )
                return (value % 1) == 0
            end
        } )

        --- [SHARED AND MENU]
        ---
        --- Checks whether the value type is a `integer`.
        ---
        ---@param value any
        ---@return boolean is_integer
        ---@nodiscard
        function std.isInteger( value )
            return debug_getmetatable( value ) == Number and (value % 1) == 0
        end

    end

    -- string ( 4 )
    do

        ---@class dreamwork.std.String : metatable
        local String = debug_getmetatable( "" )

        if String == nil then
            String = {}
            debug_setmetatable( "", String )
        end

        debug_registermetatable( "string", String )

        String.__type = "string"
        std.String = String

        ---@param value string
        ---@return boolean
        ---@private
        function String.__toboolean( value )
            return value ~= "" and value ~= "0" and value ~= "false"
        end

        String.__tonumber = raw_tonumber
        String.__div = string.divide
        String.__len = string.len

        --- [SHARED AND MENU]
        ---
        --- Checks whether the value type is a `string`.
        ---
        ---@param value any
        ---@return boolean is_string
        ---@nodiscard
        function std.isString( value )
            return debug_getmetatable( value ) == String
        end

    end

    -- table ( 5 )

    -- function ( 6 )
    do

        ---@class dreamwork.std.Function : metatable
        local Function = debug_getmetatable( debug_fempty )

        if Function == nil then
            Function = {}
            debug_setmetatable( debug_fempty, Function )
        end

        debug_registermetatable( "function", Function )

        Function.__type = "function"
        std.Function = Function

        ---@param value function
        ---@return string
        ---@private
        function Function.__represent( value )
            return string_format( "function: %p", value )
        end

        --- [SHARED AND MENU]
        ---
        --- Checks whether the value type is a `function`.
        ---
        ---@param value any
        ---@return boolean is_function
        ---@nodiscard
        function std.isFunction( value )
            return debug_getmetatable( value ) == Function
        end

        --- [SHARED AND MENU]
        ---
        --- Checks if the value is callable, basically it's a function or a table with a callable `__call` metamethod.
        ---
        ---@param value any
        ---@return boolean is_callable
        ---@nodiscard
        function std.isCallable( value )
            local metatable = debug_getmetatable( value )
            return metatable ~= nil and (metatable == Function or debug_getmetatable( metatable.__call ) == Function)
        end

    end

    -- thread ( 8 )
    do

        local object = coroutine.create( debug_fempty )

        ---@class dreamwork.std.Thread : metatable
        local Thread = debug_getmetatable( object )

        if Thread == nil then
            Thread = {}
            debug_setmetatable( object, Thread )
        end

        debug_registermetatable( "thread", Thread )

        Thread.__type = "thread"
        std.Thread = Thread

        ---@param value thread
        ---@return string
        ---@private
        function Thread.__represent( value )
            return string_format( "thread: %p", value )
        end

        --- [SHARED AND MENU]
        ---
        --- Checks whether the value type is a `thread`.
        ---
        ---@param value any
        ---@return boolean is_thread
        ---@nodiscard
        function std.isThread( value )
            return debug_getmetatable( value ) == Thread
        end

    end

end

do

    local getfenv = std.getfenv
    local setfenv = std.setfenv

    ---@alias dreamwork.Compiler fun( lua_code: string, chunk_name: string, handle_error: ( boolean | "t" | nil ), env: table ): ( function | string | nil ), ( string | nil )

    -- Compiler candidates in priority order, each init returns
    -- `compiler, handle_error, native_env` or `nil` if unavailable,
    -- the last one always succeeds with a stub that reports the missing compiler.
    ---@type ( fun(): dreamwork.Compiler?, ( boolean | "t" | nil ), boolean )[]
    local compilers = {
        function()
            return CompileString, false, false
        end,
        function()
            return loadstring, "t", false
        end,
        function()
            return load, "t", true
        end,
        function()
            local RunString = RunString
            if RunString == nil then
                return nil, nil, false
            end

            -- RunString executes the chunk, so the code is wrapped into a function
            -- and passed back through a global; the header shares the first line
            -- with the code to keep error line numbers intact.
            return function( lua_code, chunk_name )
                local error_message = RunString( "dreamwork.CompileBridge = function( ... ) " .. lua_code .. "\nend", chunk_name, false )
                if error_message ~= nil then
                    return nil, error_message
                end

                local fn = dreamwork.CompileBridge
                dreamwork.CompileBridge = nil

                return fn, nil
            end, false, false
        end,
        function()
            return function()
                return nil, "Lua compiler is missing"
            end, false, false
        end
    }

    ---@type dreamwork.Compiler
    local compiler

    ---@type boolean | "t" | nil
    local handle_error

    ---@type boolean
    local native_env

    for index = 1, #compilers, 1 do
        local fn
        fn, handle_error, native_env = compilers[ index ]()
        if fn ~= nil then
            compiler = fn
            break
        end
    end

    --- [SHARED AND MENU]
    ---
    --- Loads a string as a lua code chunk in the specified
    --- environment and returns new function as a compile result.
    ---
    ---@param lua_code string The lua code chunk.
    ---@param chunk_name string | nil The lua code chunk name.
    ---@param env table | nil The environment of compiled function.
    ---@return function fn The compiled function.
    ---@nodiscard
    function std.loadstring( lua_code, chunk_name, env )
        if env == nil then
            env = getfenv( 2 )
        end

        ---@diagnostic disable-next-line: param-type-mismatch
        local fn, err_msg = compiler( lua_code, chunk_name or "=(loadstring)", handle_error, env )
        if raw_type( fn ) == "function" then
            ---@cast fn function

            if not native_env then
                setfenv( fn, env )
            end

            return fn
        end

        ---@cast fn string | nil
        error( err_msg or fn or "lua code compilation failed", 2 )
    end

end


if ffi == nil then

    local Number = std.Number

    --- [SHARED AND MENU]
    ---
    --- Returns a string representing the name of the type of the passed object.
    ---
    ---@param value any The value to get the type of.
    ---@return type type_name The type name of the given value.
    ---@nodiscard
    function std.type( value )
        local metatable = debug_getmetatable( value )
        if metatable ~= nil then
            if metatable == Number and (value % 1) == 0 then
                return "integer"
            end

            local type_name = raw_get( metatable, "__type" )
            if type_name ~= nil then
                return type_name
            end
        end

        local type_name = raw_type( value )
        if type_name == "UserData" then
            return "userdata" -- unf*ck gmod userdata
        end

        return type_name
    end

else

    function std.type( value )
        local type_name = raw_type( value )
        if type_name == "number" then
            if value % 1 == 0 then
                return "integer"
            end

            return type_name
        end

        if type_name == "UserData" then
            return "userdata" -- unf*ck gmod userdata
        end

        ---@type metatable | nil
        local metatable = debug_getmetatable( value )
        if metatable == nil then
            return type_name
        end

        return raw_get( metatable, "__type" ) or type_name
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

    local native_newproxy = debug.newproxy

    local ok, result = coroutine.resume( coroutine.create( function()
        return native_newproxy( true )
    end ) )

    if not ok or std.type( result ) ~= "userdata" then

        function debug.newproxy( add_metatable )
            local fake_userdata = {}

            if add_metatable then
                ---@type metatable | nil
                local metatable

                if add_metatable == true then
                    metatable = {}
                else
                    metatable = debug.getmetatable( add_metatable )
                end

                setmetatable( fake_userdata, metatable )
            end

            ---@diagnostic disable-next-line: cast-type-mismatch
            ---@cast fake_userdata userdata

            return fake_userdata
        end

        raw.print( "newproxy is missing or broken, fallback created!" )

    end

end

dreamwork_load( "modules/engine.lua" )
local dreamwork_engine = dreamwork.engine

-- class library
dreamwork_load( "std/class.lua" )

do

    local isClass = std.isClass
    local isInherited = std.class.isInherited

    --- [SHARED AND MENU]
    ---
    --- Checks if the value is an instance of the given parent.
    ---
    ---@param object any The object to check for being an instance of the given parent.
    ---@param ... any The parent classes/metatables to check against.
    ---@return boolean is_instance `true` if `object` is an instance of any of the given parent classes/metatables, `false` otherwise.
    ---@nodiscard
    function std.isInstance( object, ... )
        local metatable = debug_getmetatable( object )

        for i = 1, raw_select( "#", ... ) do
            local parent = raw_select( i, ... )
            if isClass( parent ) then
                if isInherited( object, parent ) then
                    return true
                end
            elseif metatable == parent then
                return true
            end
        end

        return false
    end

    --- [SHARED AND MENU]
    ---
    --- Checks if the value is an instance of the given parent.
    ---
    ---@param object any The object to check for being an instance of the given parent.
    ---@param value any The parent class/metatable to check against.
    ---@return boolean is_instance `true` if `object` is an instance of the given parent class/metatable, `false` otherwise.
    ---@nodiscard
    function std.isType( object, value )
        if isClass( value ) then
            if isInherited( object, value ) then
                return true
            end
        elseif debug_getmetatable( object ) == value then
            return true
        end

        return false
    end

end

dreamwork_load( "std/types/stack.lua" )
dreamwork_load( "std/types/queue.lua" )
dreamwork_load( "std/types/node.lua" )

dreamwork_load( "std/raw.ext.lua" )
dreamwork_load( "std/bit.lua" )

dreamwork_load( "std/codec/bitpack.lua" )
dreamwork_load( "std/codec/bytepack.lua" )

dreamwork_load( "std/string.ext.lua" )
dreamwork_load( "std/table.ext.lua" )

dreamwork_load( "std/types/version.lua" )

dreamwork_load( "std/checksum/types/crc.lua" )
dreamwork_load( "std/checksum/types/adler.lua" )
dreamwork_load( "std/checksum/types/fletcher.lua" )

dreamwork_load( "std/codec/base16.lua" )
dreamwork_load( "std/codec/base32.lua" )
dreamwork_load( "std/codec/base64.lua" )

dreamwork_load( "std/codec/utf8.lua" )
dreamwork_load( "std/codec/utf16.lua" )
dreamwork_load( "std/codec/utf32.lua" )

dreamwork_load( "std/codec/unicode.lua" )
dreamwork_load( "std/codec/percent.lua" )
dreamwork_load( "std/codec/punycode.lua" )

dreamwork_load( "modules/exceptions.lua" )
dreamwork_load( "modules/engine/mounts.lua" )

do

    local string_escape = string.escape

    ---@class dreamwork.std.String
    local String = debug.findmetatable( "string" )

    ---@param value string
    ---@return string
    ---@private
    function String.__represent( value )
        return string_format( "string: %p [%s][%d]", value, string_escape( value, false ), #value )
    end

end

local type = std.type
local len = std.len

--- [SHARED AND MENU]
---
--- Returns a string representation of the given value.
---
---@param value any The value to get the string representation of.
---@return string str The string representation of the given value.
---@nodiscard
function std.represent( value )
    local name = type( value )
    if name ~= "cdata" then
        ---@type fun( value: any ): string
        local fn = debug_getmetavalue( value, "__represent" )
        if fn ~= nil then
            return fn( value )
        end
    end

    return string_format( "%s: %p", name, value )
end

local represent = std.represent

dreamwork_load( "std/path.lua" )
dreamwork_load( "std/color.lua" )

dreamwork_load( "std/math/types/vector2.lua" )
dreamwork_load( "std/math/types/vector3.lua" )
dreamwork_load( "std/math/types/vector4.lua" )
dreamwork_load( "std/math/types/matrix3.lua" )

dreamwork_load( "std/math/types/quaternion.lua" )
dreamwork_load( "std/math/types/vmatrix.lua" )
dreamwork_load( "std/math/types/angle3.lua" )

dreamwork_load( "modules/engine/proxies.lua" )

dreamwork_load( "modules/engine/console.lua" )

if os.exit == nil then

    local engine_console = dreamwork_engine.console

    --- [SHARED AND MENU]
    ---
    --- Calls the ISO C function exit to terminate the host program.
    ---
    function os.exit()
        engine_console.commandRun( "_restart" )
    end

end

---@class dreamwork.std.color
local color_lib = std.color

--- [SHARED AND MENU]
---
--- A table containing named colors.
---
--- Also takes colors from `resource/ClientScheme.res` if available. [CLIENT/MENU?]
---
--- If no color is found, a new empty color will be created and assigned to specified name.
---
--- Table key must be `string` or `integer`.
---
---@class dreamwork.std.color.Scheme
local color_scheme = color_lib.Scheme or {}
color_lib.Scheme = color_scheme

do

    local color_fromRGB = color_lib.fromRGB
    local color_fromRGBA = color_lib.fromRGBA

    do

        local Scheme = std.getmetatable( color_scheme ) or {}
        setmetatable( color_scheme, Scheme )

        ---@return string
        ---@protected
        function Scheme:__tostring()
            return string_format( "ColorScheme: %p", self )
        end

        local NamedColor = NamedColor or debug_fempty

        local tmp = { r = 255, g = 255, b = 255, a = 255 }

        ---@param name string | integer
        ---@protected
        function Scheme:__index( name )
            local color

            if raw_type( name ) == "string" then
                ---@cast name string
                local engine_color = NamedColor( name ) or tmp
                color = color_fromRGBA( engine_color.r, engine_color.g, engine_color.b, engine_color.a )
            elseif raw_type( name ) == "number" then
                ---@cast name integer
                color = color_fromRGB( name, name, name )
            else
                error( "color name must be string or integer to resolve color.", 3 )
            end

            self[ name ] = color
            return color
        end

    end

    -- Basic Colors
    color_scheme.white = 0xFFFFFFFF
    color_scheme.white_smoke = 0xF0F0F0FF

    color_scheme.black = 0x000000FF

    color_scheme.red = 0xFF0000FF
    color_scheme.mona_lisa = 0xFF8A80FF

    color_scheme.green = 0x00FF00FF

    color_scheme.blue = 0x0000FFFF
    color_scheme.spray = 0x7EC8E3FF
    color_scheme.robin_egg_blue = 0x7EC8E3FF

    color_scheme.yellow = 0xFFFF00FF
    color_scheme.sandstone = 0xC9B896FF

    color_scheme.cyan = 0x00FFFFFF
    color_scheme.magenta = 0xFF00FFFF

    color_scheme.gray = 0x808080FF
    color_scheme.dark_gray = 0xA9A9A9FF
    color_scheme.light_gray = 0xD0D0D0FF
    color_scheme.suva_gray = 0x8A8A8AFF

    color_scheme.turquoise = 0x40E0D0FF
    color_scheme.dark_turquoise = 0x00D0D0FF

    -- https://palettehex.com/palette/star-sky-color-palette/
    color_scheme.starlight = 0x87CEEBFF

    -- https://officialcolorregistry.com/colors/lists/space-and-galaxy-colors
    color_scheme.moonlight = 0xF5DEB3FF

    -- Garry's Mod
    -- Thank you code_gs <3
    -- https://discord.com/channels/565105920414318602/565108080300261398/905385921283756062
    color_scheme.server_message = color_fromRGB( 156, 241, 255 )
    color_scheme.server_error = color_fromRGB( 136, 221, 255 )

    color_scheme.client_message = color_fromRGB( 255, 241, 122 )
    color_scheme.client_error = color_fromRGB( 255, 221, 102 )

    color_scheme.menu_message = color_fromRGB( 100, 220, 100 )
    color_scheme.menu_error = color_fromRGB( 120, 220, 100 )

    -- DreamWork
    color_scheme.dreamwork_main = color_fromRGB( 180, 180, 255 )

    color_scheme.dreamwork_info = color_fromRGB( 70, 135, 255 )
    color_scheme.dreamwork_warn = color_fromRGB( 255, 130, 90 )
    color_scheme.dreamwork_error = color_fromRGB( 250, 55, 40 )
    color_scheme.dreamwork_debug = color_fromRGB( 0, 200, 150 )

    color_scheme.dreamwork_menu = color_fromRGB( 75, 175, 80 )
    color_scheme.dreamwork_client = color_fromRGB( 225, 170, 10 )
    color_scheme.dreamwork_server = color_fromRGB( 5, 170, 250 )

    -- Dynamic
    if LUA_CLIENT then
        color_scheme.realm = color_scheme.dreamwork_client
        color_scheme.message = color_scheme.client_message
        color_scheme.error = color_scheme.client_error
    elseif LUA_MENU then
        color_scheme.realm = color_scheme.dreamwork_menu
        color_scheme.message = color_scheme.menu_message
        color_scheme.error = color_scheme.menu_error
    else
        color_scheme.realm = color_scheme.dreamwork_server
        color_scheme.message = color_scheme.server_message
        color_scheme.error = color_scheme.server_error
    end

end

do

    local string_hasPrefix = string.hasPrefix

    --- [SHARED AND MENU]
    ---
    --- Returns the value of the key in a table.
    ---
    ---@param tbl table The table.
    ---@param key any The key.
    ---@return any
    ---@nodiscard
    function raw.index( tbl, key )
        if raw_type( key ) == "string" then
            ---@cast key string
            if string_hasPrefix( key, "__" ) then
                return nil
            end
        end

        return raw_get( tbl, key )
    end

end

dreamwork_load( "std/math/types/big_integer.lua" )
dreamwork_load( "std/math/types/big_fixed.lua" )

dreamwork_load( "std/gc.ext.lua", false, LUA_MENU )
dreamwork_load( "std/time.lua" )

local time = std.time

if math.randomseed == 0 then
    math.randomseed = time.now( "ms", false )
end

dreamwork_load( "std/coroutine.ext.lua" )

local engine_hook = dreamwork_engine.hook
local engine_console = dreamwork_engine.console

do

    local time_transform = time.transform
    local jit_flush = jit.flush

    ---@param seconds number
    ---@return string
    local function format_duration( seconds )
        local unit
        if seconds < 1e-6 then
            unit = "ns"
        elseif seconds < 1e-3 then
            unit = "us"
        elseif seconds < 1 then
            unit = "ms"
        else
            unit = "s"
        end

        return string_format( "%.2f %s", time_transform( seconds, "s", unit, true ), unit )
    end

    --- keeps results observable, so the JIT can't eliminate pure work
    local sink = {}

    ---@param fn function
    ---@param iterations integer
    ---@return number seconds
    local function run( fn, iterations )
        local start = dreamwork_getUpTime()

        for _ = 1, iterations do
            sink[ 1 ] = fn()
        end

        return dreamwork_getUpTime() - start
    end

    --- [SHARED AND MENU]
    ---
    --- Runs a benchmark on the given function, measuring the time it takes to execute a specified number of iterations.
    ---
    --- Flushes all JIT traces before running, so results don't depend on previously benchmarked functions.
    ---
    ---@param name string The name of the benchmark.
    ---@param fn function The function to benchmark.
    ---@param iterations integer? The number of iterations per round, `1000` by default.
    ---@param rounds integer? The number of timed rounds, `5` by default.
    ---@return number best The best time per iteration in seconds.
    ---@return number mean The mean time per iteration in seconds.
    ---@return number allocated The bytes allocated per iteration.
    function dreamwork.bench( name, fn, iterations, rounds )
        if iterations == nil then
            iterations = 1000
        end

        if rounds == nil then
            rounds = 5
        end

        -- the `run` loop trace is specialized to the function it was recorded with
        jit_flush()

        -- enough calls for LuaJIT to record and compile the hot loop (hotloop = 56)
        run( fn, math_max( math_floor( iterations / 10 ), 200 ) )

        -- allocation pass, gc is stopped only for a short bounded run
        local sample = math_min( iterations, 1000 )

        gc.collect()
        gc.stop()

        local memory_before = gc.getMemory()
        local success, err_msg = pcall( run, fn, sample )
        local allocated = (gc.getMemory() - memory_before) * 1024 / sample

        gc.restart()

        if not success then
            sink[ 1 ] = nil
            error( err_msg, 2 )
        end

        local best, total = math.huge, 0

        for _ = 1, rounds do
            gc.collect()

            local took = run( fn, iterations )
            total = total + took

            if took < best then
                best = took
            end
        end

        sink[ 1 ] = nil

        best = best / iterations
        local mean = total / (iterations * rounds)

        raw.print( string_format(
            "[DW] Benchmark `%s`\n" ..
            "    rounds      %d x %d\n" ..
            "    best        %s/op\n" ..
            "    mean        %s/op\n" ..
            "    throughput  %.0f op/s\n" ..
            "    allocated   %.1f B/op\n" ..
            "    total       %s",
            name, rounds, iterations, format_duration( best ), format_duration( mean ), 1 / best, allocated, format_duration( total )
        ) )

        return best, mean, allocated
    end

end

dreamwork_load( "std/types/error.lua" )
error = std.error

dreamwork_load( "std/ipv4.lua" )
dreamwork_load( "std/ipv6.lua" )

dreamwork_load( "std/unit.lua" )
dreamwork_load( "modules/engine/utils.lua" )

dreamwork_load( "std/codec/pack.lua" )

dreamwork_load( "std/codec/types/binary_reader.lua" )
dreamwork_load( "std/codec/types/binary_writer.lua" )

do

    local debug_getlocal = debug.getlocal
    local debug_getinfo = debug.getinfo

    local equal = std.equal
    local isType = std.isType

    local ValueError = std.ValueError
    local TypeError = std.TypeError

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

        local loadstring = std.loadstring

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

do

    local console_messageColored = engine_console.messageColored
    local console_message        = engine_console.message

    local string_gmatch          = string.gmatch
    local string_escape          = string.escape
    local string_indent          = string.indent
    local string_gsub            = string.gsub
    local string_find            = string.find
    local string_diff            = string.diff

    local Stack                  = std.Stack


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

end

dreamwork_load( "modules/sandbox.lua" )
dreamwork_load( "modules/engine/timer.lua" )

do

    local dreamwork_exceptions = dreamwork.exceptions
    local exceptions_call      = dreamwork_exceptions.call

    local timer                = dreamwork_engine.timer
    local timer_create         = timer.create
    local timer_remove         = timer.remove
    local timer_simple         = timer.simple

    local sandbox              = dreamwork.sandbox
    local sandbox_owner        = sandbox.owner
    local sandbox_claim        = sandbox.claim
    local sandbox_unclaim      = sandbox.unclaim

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
            if fn == nil then return end -- cleared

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

end

-- futures library
dreamwork_load( "std/futures.lua" )

dreamwork_load( "std/codec/json.lua" )
dreamwork_load( "std/codec/vdf.lua" )

dreamwork_load( "std/fluent.lua" )

dreamwork_load( "std/codec/types/xml.lua" )
dreamwork_load( "std/codec/types/html.lua" )

dreamwork_load( "std/types/url.lua" )

--- [SHARED AND MENU]
---
--- A collection of cryptographic utilities.
---
---@class dreamwork.std.crypto
std.crypto = std.crypto or {}

dreamwork_load( "std/crypto/types/md5.lua" )
dreamwork_load( "std/crypto/types/sha1.lua" )
dreamwork_load( "std/crypto/types/sha256.lua" )
dreamwork_load( "std/crypto/types/sha512.lua" )
dreamwork_load( "std/crypto/types/sha384.lua" )

dreamwork_load( "std/crypto/hmac.lua" )
dreamwork_load( "std/crypto/pbkdf2.lua" )
dreamwork_load( "std/crypto/hkdf.lua" )

dreamwork_load( "std/crypto/chacha20.lua" )
dreamwork_load( "std/crypto/random.lua" )

dreamwork_load( "std/uuid.lua" )

dreamwork_load( "std/compress/lzw.lua" )
dreamwork_load( "std/compress/lz4.lua" )
dreamwork_load( "std/compress/deflate.lua" )
dreamwork_load( "std/compress/zlib.lua" )
dreamwork_load( "std/compress/gzip.lua" )
dreamwork_load( "std/compress/lzma.lua" )

--- [SHARED AND MENU]
---
--- Lua 5.1 / LuaJIT code library: lexer, parser and generator.
---
---@class dreamwork.std.lua
std.lua = std.lua or {}

dreamwork_load( "std/lua/lexer.lua" )
dreamwork_load( "std/lua/parser.lua" )
dreamwork_load( "std/lua/generator.lua" )

dreamwork_load( "std/types/mixin.lua" )
dreamwork_load( "std/types/hook.lua" )
dreamwork_load( "std/types/event.lua" )
dreamwork_load( "std/types/emitter.lua" )
dreamwork_load( "std/types/timer.lua" )

dreamwork_load( "std/io/console.lua" )

local console = std.console

local logger = console.Logger( {
    color = color_scheme.dreamwork_main,
    title = string.gsub( string.lower( dreamwork.DevTeam ), "[^%w]", "-" ) .. "/" .. dreamwork.Prefix,
    interpolation = false
} )

dreamwork.Logger = logger

dreamwork_load( "std/db/sqlite.lua" )
dreamwork_load( "modules/storage.lua" )

dreamwork_load( "std/io/types/variable.lua" )

do

    local developer = console.Variable.get( "developer", "integer" )

    developer:attach( function( _, value )
        std.DEVELOPER = value
    end )

    std.DEVELOPER = developer.value

end

dreamwork_load( "std/server/init.lua" )
dreamwork_load( "std/ascii/art.lua" )

-- Welcome message
do

    ---@type table<string, string>
    local variables = {}

    local cvar = console.Variable.get( LUA_SERVER and "hostname" or "name", "string" )
    if cvar ~= nil then
        local value = cvar.value
        if not string.isEmpty( value ) and value ~= "unnamed" then
            variables.username = value
        end
    end

    if variables.username == nil then
        variables.username = std.DEVELOPER ~= 0 and "develoer" or "stranger"
    end

    ---@type string[]
    local splashes = {
        "We'll Sandblast these walls and paint them again ♪",
        ";fix these broken wings, then show me how to fly ♪",
        "And I feel like I could spread my wings and fly ♪",
        "They'll wait for me to fall under the pressure ♪",
        "nf2ca53pnz2caytfebzw6idfmfzxsidun4qho2lo * 0.5",
        "eW91dHViZS5jb20vd2F0Y2g/dj1kUXc0dzlXZ1hjUQ==",
        "Woah-oh-oh, tell me where you wanna go ♪",
        "Let's write our names here in the sky ♪",
        "We will have a great Future together.",
        "Millions of pieces without a tether ♪",
        "It always seems time is on the side ♪",
        "Why are we always looking for more ♪",
        "Never forget to finish your Task's!",
        "They'll wait for me to give it up ♪",
        "This distance is getting shorter...",
        "I don't care who I'm meant to be ♪",
        "Flip through the pages of reality ♪",
        "Take it in and breathe the light ♪",
        "T2gsIHlvdSdyZSBhIHNtYXJ0IG9uZS4=",
        "I'm tired of these darker days ♪",
        "You my light in the darkness ♪",
        "...shooting star in the sky ♪",
        "As we build it once agai1n ♪",
        "I'm turning the lights on ♪",
        "Big Brother is watching you",
        "Don't worry, {username} :>",
        "I'm calling out for help ♪",
        "I'll make you a promise.",
        "Flying over rooftops...",
        "Dream + Framework = <3",
        "We need more packages!",
        "You my reason to try ♪",
        "Pew-pew-pew-pew-pew! ♪",
        "I'm watching you o///o",
        "Do you feel it too?",
        "Play SOMA sometime;",
        "Where's fireworks!?",
        "Let the sun arise ♪",
        "so sHow me heAVEn ♪",
        "Looking For More ♪",
        "Dreams get bigger!",
        "Hello, {username}!",
        "Faster than ever.",
        "Love Wins Again ♪",
        "Made with love <3",
        "Thin Distance ♪",
        "I burn my sky ♪",
        "Blazing fast ☄",
        "Ancient Tech ♪",
        "Here For You ♪",
        "Good Enough ♪",
        "Manifest It ♪",
        "MAKE A MOVE ♪",
        "Unrequited ♪",
        "v" .. dreamwork.Version,
        "Hello World!",
        "all_the_same",
        "Star Glide ♪",
        "Once Again ♪",
        "Without Us ♪",
        "Data Loss ♪",
        "Sandblast ♪",
        "Now on LLS!",
        "Light Up ♪",
        "Majesty ♪",
        "Eat Me ♪",
        "FLY ♪",
        "𓆤"
    }

    local splash_count = #splashes + 1
    splashes[ splash_count ] = "Wow, there are over " .. (splash_count - 1) .. " splashes here!"

    local star = color_scheme.starlight
    local moon = color_scheme.moonlight
    local title = color_scheme.dreamwork_main
    local splash_color = color_scheme.light_gray
    local frame = color_scheme.dark_gray
    local label = color_scheme.dreamwork_main
    local value = color_scheme.light_gray
    local bullet = color_scheme.dreamwork_debug

    local sky = { { 1, star } }
    local row_map = { { 1, frame }, { 3, bullet }, { 5, label }, { 16, value }, { 57, frame } }
    local row_star_map = { { 1, frame }, { 3, bullet }, { 5, label }, { 16, value }, { 57, frame }, { 59, star } }
    local top_map = { { 1, frame }, { 58, star } }
    local rule_map = { { 1, frame } }

    local string_interpolate = string.interpolate
    local unicode_pad = std.unicode.pad

    local splash = string_interpolate( splashes[ math.random( 1, splash_count ) ], variables )

    local lines = {
        "               /          .      +           /                                    ",
        "          .   *                             /  '           '     .                ",
        "   .             .             '           /           *                `         ",
        "                     +                    *        *                         .    ",
        "     '              /                                 _|_     '    *              ",
        "           ,       +            .            .         |              +     |     ",
        "            '       \\            \\                       .     '          --o--   ",
        "  `      * .         +            \\          ,                         '    |     ",
        "             ____                  \\        __        __            __            ",
        "    .       / __ \\ ____ __   __ __  __ ____\\  \\      /  /___  _____/ /__ ` .     .",
        "   /   .   / / / / __// _ \\ /  _` || '_ ` _ \\  \\ __ /  / _  \\/ ___/ //_/  `     / ",
        "  /   /   / /_/ / /  /  __//  (_) || | | | | \\  V  V  / (_) / /  / ,<\\         /  ",
        " *   *   /_____/_/   \\ ___|\\ __/__||_| |_| |_|\\ _/\\_/ \\ ___/_/  /_/|_|        /   ",
        "  ,                 .      +              \\                 '                *    ",
        "       +         \\  %s `",
        "  .               \\              *           \\               *              ,     ",
        "     .-.    `      *                          *        |         '                ",
        "      ) )               *     '                      --o--         ,   +          ",
        "     '-´                           *                   |                          ",
        "         '        +           *           *   '               +                   ",
        ""
    }

    local maps = {
        sky, sky, sky, sky, sky, sky, sky, sky,

        -- title
        { { 1, star }, { 14, title }, { 18, star }, { 45, title }, { 47, star }, { 55, title }, { 57, star }, { 69, title }, { 71, star } },
        { { 1, star }, { 13, title }, { 78, star } },
        { { 1, star }, { 12, title }, { 77, star } },
        { { 1, star }, { 11, title }, { 80, star } },
        { { 1, star }, { 10, title }, { 79, star } },
        sky,

        -- splash
        { { 1, star }, { 21, splash_color }, { 72, star } },
        sky,

        -- moon
        { { 1, star }, { 6, moon },          { 9, star } },
        { { 1, star }, { 7, moon },          { 10, star } },
        { { 1, star }, { 6, moon },          { 9, star } },
        sky,

        -- empty
        sky
    }

    local box_lines = std.ascii.art.keyValues( {
        {
            { "GitHub",  "https://github.com/Pika-Software" },
            { "Discord", "https://discord.gg/Gzak99XGvv" },
            { "Website", "https://p1ka.eu" },
            { "DevTeam", dreamwork.DevTeam },
            { "License", dreamwork.License }
        },
        {
            { "JIT",      jit.version .. " (" .. (jit.status() and "on" or "off") .. ")" },
            { "Lua",      string_format( "%.1f (%s)", std.LUA_VERSION, std.LUA_REALM ) },
            { "Game",     string_format( "%d (%s)", std.GAME_VERSION, std.GAME_BRANCH ) },
            { "Platform", string_format( "%s %s", jit.os, jit.arch ) }
        }
    } )

    do

        local first_row = true

        for i = 1, #box_lines do
            local item = box_lines[ i ]
            local line = item.text
            local map = rule_map

            if item.kind == "top" then
                line = line .. " ` ."
                map = top_map
            elseif item.kind == "text" then
                if first_row then
                    line = line .. " `"
                    map = row_star_map
                    first_row = false
                else
                    map = row_map
                end
            end

            lines[ #lines + 1 ] = line
            maps[ #maps + 1 ] = map
        end

    end

    for i = 1, #lines, 1 do
        lines[ i ] = unicode_pad( string_format( lines[ i ], unicode_pad( splash, 50, true, true ) ), 82, false, true )
    end

    local utf8_charpattern = std.utf8.charpattern
    local string_gmatch = string.gmatch
    local string_find = string.find

    local function color_at( map, column )
        local color = map[ 1 ][ 2 ]

        for i = 2, #map, 1 do
            if map[ i ][ 1 ] > column then
                break
            end

            color = map[ i ][ 2 ]
        end

        return color
    end

    local function write_mapped_line( line, map )
        local color = frame
        local buffer = {}
        local buffer_size = 0
        local column = 0

        for ch in string_gmatch( line, utf8_charpattern ) do
            column = column + 1

            local next_color = color
            if ch ~= " " then
                next_color = color_at( map, column )
            end

            if next_color ~= color then
                if buffer_size ~= 0 then
                    console.write( color, table_concat( buffer, "", 1, buffer_size ) )
                    buffer_size = 0
                end

                color = next_color
            end

            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = ch
        end

        if buffer_size ~= 0 then
            console.write( color, table_concat( buffer, "", 1, buffer_size ) )
        end
    end

    console.write( "\n" )

    local welcome_art = table_concat( lines, "\n", 1 )
    local line_index = 1
    local position = 1

    while position <= (#welcome_art + 1) do
        local ending = string_find( welcome_art, "\n", position, true ) or (#welcome_art + 1)

        write_mapped_line(
            string_sub( welcome_art, position, ending - 1 ),
            maps[ line_index ] or sky
        )

        console.write( "\n" )

        line_index = line_index + 1
        position = ending + 1
    end

    console.write( "\n" )

end

if ffi ~= nil then
    if not ffi.SANDBOXED then
        logger:warn( "FFI is in unsafe mode, raw memory access is enabled and FFI fast paths are used." )
    elseif ffi.string ~= nil then
        logger:warn( "FFI is in safe mode (sandboxed), `ffi.C` and `ffi.load` are disabled, raw memory functions are emulated with `string.buffer`." )
    else
        logger:warn( "FFI is in safe mode (sandboxed), raw memory access is disabled and FFI fast paths fall back to pure Lua." )
    end
end

dreamwork.storage.init()

dreamwork_load( "modules/vfs.lua" )
dreamwork_load( "std/io/fs.lua" )

dreamwork_load( "modules/cleanup.lua" )
dreamwork_load( "std/codec/protobuf.lua" )

local vfs = dreamwork.vfs

dreamwork_load( "modules/sigil.lua" )

do

    local HolyLib = HolyLib

    if HolyLib ~= nil and raw_type( HolyLib.GetRegistry ) == "function" then
        -- https://github.com/RaphaelIT7/gmod-holylib
        debug.setregistry( HolyLib.GetRegistry() )
        logger:info( "`holylib` was connected, enjoy full access to `debug.getregistry`." )
    elseif std.loadbinary( "getregistry" ) and getregistry ~= nil then
        -- https://github.com/wrefgtzweve/gm_getregistry
        debug.setregistry( (getregistry.Get or debug.getregistry)() )
        logger:info( "`gm_getregistry` was loaded & connected, enjoy full access to `debug.getregistry`." )
    end

end

if LUA_SERVER then

    -- https://github.com/unknown-gd/gmsv_workshop
    -- https://github.com/WilliamVenner/gmsv_workshop
    if std.loadbinary( "workshop" ) then
        logger:info( "`gmsv_workshop` was loaded & connected as server-side Steam Workshop API." )
    else
        logger:warn( "`gmsv_workshop` is missing, `steam.workshop.Item:download` will cause an error on the server." )
    end

    -- https://github.com/WilliamVenner/gmsv_serverstat
    if std.loadbinary( "serverstat" ) then
        logger:info( "`gmsv_serverstat` was loaded & connected as server performance stats API." )
    else
        logger:warn( "`gmsv_serverstat` is missing, server performance stats will be unavailable." )
    end

end

dreamwork_load( "modules/engine/gui.lua", false, LUA_SERVER )

dreamwork_load( "std/gfx/window.lua", false, LUA_SERVER )
dreamwork_load( "std/gfx/types/viewport_layout.lua", false, LUA_SERVER )
dreamwork_load( "std/gfx/types/font.lua", false, LUA_SERVER )

dreamwork_load( "std/menu/init.lua" )

dreamwork_load( "std/game/types/game.lua" )
dreamwork_load( "std/game/init.lua" )
dreamwork_load( "std/futures.ext.lua" )

dreamwork_load( "modules/engine/network.lua", false, LUA_MENU )
dreamwork_load( "modules/engine/http.lua" )
dreamwork_load( "std/net/http.lua" )

dreamwork_load( "modules/engine/entity.lua", false, LUA_MENU )

dreamwork_load( "std/net/steam.lua" )

dreamwork_load( "std/compress/types/zip.lua" )
dreamwork_load( "std/compress/types/tar.lua" )
dreamwork_load( "std/compress/types/addon.lua" )

dreamwork_load( "modules/engine/client.lua" )
dreamwork_load( "modules/engine/injection.lua" )

dreamwork_load( "std/net/types/web_client.lua", false, LUA_SERVER )
dreamwork_load( "std/net/types/wasm.lua", false, LUA_SERVER )

dreamwork_load( "modules/engine/websocket.lua" )
dreamwork_load( "std/net/types/websocket.lua" )

dreamwork_load( "std/net/types/network.lua", false, LUA_MENU )
dreamwork_load( "std/net/types/message.lua" )

dreamwork_load( "std/i18n.lua" )

dreamwork_load( "modules/engine/material.lua" )
dreamwork_load( "modules/engine/matproxy.lua", false, not LUA_CLIENT )

dreamwork_load( "std/net/steam/workshop.lua" )

-- MCP bridge: https://github.com/unknown-gd/gm_mcp (`require( "mcp" )` / `gmsv_mcp_*`)
if (LUA_SERVER or LUA_MENU) then
    if std.loadbinary( "mcp" ) then
        dreamwork_load( "modules/mcp.lua" )
        logger:info( "'gm_mcp' was loaded & connected as MCP bridge." )
    end
elseif LUA_CLIENT and vfs.isFile( "/game/lua/dreamwork/modules/mcp.lua" ) then
    dreamwork_load( "modules/mcp.lua" )
    -- TODO: server request to check is mcp available
end

dreamwork_load( "modules/engine/events.lua" )
dreamwork_load( "modules/cli/init.lua" )

do

    ---@type fun( bytecode: string ): function | nil
    local compile_bytecode

    -- https://github.com/unknown-gd/gm_bytecode
    if std.loadbinary( "bytecode" ) and raw_type( load_bytecode ) == "function" then
        logger:info( "'gm_bytecode' was loaded & connected as LuaJIT bytecode compiler." )
        compile_bytecode = load_bytecode
    else

        -- right now is broken in holylib so no bytecode :c

        -- local load = load or loadstring
        -- if load ~= nil and jit.isFFI( load ) then
        --     function compile_bytecode( bytecode )
        --         return load( bytecode, "=(load)", "b" )
        --     end

        --     logger:debug( "Native bytecode compilation is available, skipping custom implementation." )
        -- end

        if compile_bytecode == nil then
            function compile_bytecode()
                return error( "bytecode compilation not available.", 1 )
            end

            logger:warn( "'gm_bytecode' is missing, bytecode compilation not available." )
        end

    end

    --- [SHARED AND MENU]
    ---
    --- Loads a string as
    --- a bytecode chunk in the specified environment
    --- and returns function as a compile result.
    ---
    ---@param bytecode string The luajit bytecode chunk.
    ---@param env table | nil The environment of compiled function.
    ---@return function fn The compiled function.
    ---@nodiscard
    function std.loadbytecode( bytecode, env )
        local success, result = pcall( compile_bytecode, bytecode )
        if success and raw_type( result ) == "function" then
            ---@cast result function
            setfenv( result, env or getfenv( 2 ) )
            return result
        end

        ---@diagnostic disable-next-line: cast-type-mismatch
        ---@cast result string | nil

        error( result or "unknown error", 2 )
    end

end

do

    local vfs_readFile = vfs.readFile

    local string_isBytecode = string.isBytecode

    local loadbytecode = std.loadbytecode
    local loadstring = std.loadstring

    --- [SHARED AND MENU]
    ---
    --- Loads a file as a lua code chunk in the specified environment
    --- and returns function as a compile result.
    ---
    ---@param file_path string The path to the file to read.
    ---@param env table | nil The environment of compiled function.
    ---@return function fn The compiled function.
    ---@nodiscard
    function std.loadfile( file_path, env )
        local content = vfs_readFile( file_path, false, 2 )

        if env == nil then
            env = getfenv( 2 )
        end

        if string_isBytecode( content, jit.version_byte ) then
            return loadbytecode( content, env )
        end

        return loadstring( content, file_path, env )
    end

end

dreamwork_load( "modules/transport.lua", false, LUA_MENU )

dreamwork_load( "modules/loader/init.lua" )
dreamwork_load( "modules/loading.lua", false, not LUA_CLIENT )

local total_memory = gc.getMemory()
logger:info( "Start-up time: %.2f ms, memory used during startup: %.02f MB.", (dreamwork_getUpTime() - dreamwork.InitTime) * 1000, (total_memory - startup_memory) / 1024 )

-- Memory clean-up
time.tick( "ms" )
gc.collect()

local cleanup_memory = gc.getMemory()
logger:info( "Clean-up finished, took %.2f ms, cleaned up %.02f MB of garbage, total memory used by LuaJIT: %.02f MB.", time.tick( "ms" ), (total_memory - cleanup_memory) / 1024, cleanup_memory / 1024 )
