---@class dreamwork
local dreamwork = dreamwork

local dreamwork_vfs = dreamwork.vfs
local vfs_isFile = dreamwork_vfs.isFile
local vfs_readFile = dreamwork_vfs.readFile

local std = dreamwork.std

local raw = std.raw
local raw_pairs = raw.pairs

local rbit = raw.bit
local rbit_operators = rbit.operators

local string = std.string
local string_rep = string.rep
local string_sub = string.sub
local string_byte = string.byte
local string_find = string.find
local string_gsub = string.gsub
local string_match = string.match
local string_format = string.format
local string_gmatch = string.gmatch

local table = std.table
local table_concat = table.concat

local lua = std.lua
local lua_realm = lua.realm

local error = std.error
local pcall = std.pcall
local tostring = std.tostring
local loadstring = std.loadstring
local setmetatable = std.setmetatable

local CompileError = std.CompileError
local CodeError_excerpt = std.CodeError.excerpt


--- [SHARED AND MENU]
---
--- Dreamwork Code Fabric
---
--- Lua source preprocessor: `#if` / `#include` / `#define` / `#compile` directives, C-style macros and syntax sugar ( compound assignments, `//`, bit operators ).
---
---@class dreamwork.sigil
---@field directives table<string, dreamwork.sigil.Directive> Custom directives, can be extended.
---@field globals table<string, dreamwork.sigil.Macro> Macros shared between all files.
local sigil = {}
dreamwork.sigil = sigil

--- Creates a `std.CompileError` with the lines around the failed one.
---
---@param message string
---@param chunk_name string
---@param line integer
---@param lua_code string
---@return dreamwork.std.CompileError
local function compile_error( message, chunk_name, line, lua_code )
    return CompileError( message, chunk_name, line, CodeError_excerpt( lua_code, line ) )
end

--- Raises a `std.CompileError` at the current line of the file.
---
---@param message string
---@param file dreamwork.sigil.File
local function file_error( message, file )
    error( compile_error( message, file.name, file.line, file.code ), 3 )
end

--[[

    https://en.cppreference.com/w/c/preprocessor
    https://gcc.gnu.org/onlinedocs/cpp/Macros.html

    Directive is a line that starts with `#<name>` ( leading whitespace allowed ),
    a trailing `\` continues the directive on the next line, `--` comments are stripped from parameters.

    Line numbers are preserved: directive lines and disabled blocks become empty lines,
    only `#include` and multi-line `#compile` results shift the following lines.

    <name> - always an identifier, if missing then causes an error
    <value> - rest of the line, if empty then the variable is removed ( `#define` keeps it as empty )
    <code> - lua expression, if missing then causes an error


    > variables ( macros ):

    #global <name> <value> -> defines a global variable, accessible in all files
    #local <name> <value> -> defines a local variable, accessible in the current file, its includes and after them in the including file
    #define <name> <value> -> same as #local, but empty <value> still defines the variable
    #undef <name> -> removes the local variable ( also hides the global one )

    Variables are substituted in code everywhere except strings, comments and field names ( `a.name`, `a:name` ).

    Function-like variables follow C rules:
        `#define max( a, b ) ( (a) > (b) and (a) or (b) )`
        * arguments are fully expanded before the substitution, so `max( max( 1, 2 ), 3 )` works
        * the result is rescanned together with the following code, the expanded variable is disabled during the rescan
        * parameters are substituted everywhere in the body, including field names ( `#define get( t, k ) t.k` )
        * `...` parameter is `__VA_ARGS__`, `__VA_OPT__( <tokens> )` keeps the tokens only if `__VA_ARGS__` is not empty
        * `#<parameter>` turns the argument into a string, use `#( t )` for the length operator
        * `<a> ## <b>` pastes two tokens together, arguments around `##` are not expanded

    Built-in variables: `__LINE__` - the current line, `__FILE__` - the chunk name as a string.


    > conditions:

    #if <code> / #elif <code> / #else / #endif -> lua expression with substituted variables, `defined( <name> )` is available,
        `false`, `nil` and `0` are false, unknown names are read from the environment ( `nil` if missing )

    #ifdef <name> / #ifndef <name> / #elifdef <name> / #elifndef <name> -> checks that a variable is defined,
        same as `defined( <name> )`, the environment is not checked ( use `#if SERVER` for realm flags )


    > binary modules:

    #load <module_name> -> preloads the specified binary module, do nothing if the module is already loaded


    > insertion:

    #include <file_path> [once] -> inserts the preprocessed contents of the file, `once` skips already included files
    #pragma once -> the file is included only once, other pragmas are ignored
    #compile / #endcompile -> lua code executed during preprocessing, non-nil result is inserted into the code


    > syntax sugar ( applied after all directives, `sugar = false` disables it ):

    <target> += <expression> -> <target> = <target> + ( <expression> ), same for `-=`, `*=`, `/=`, `%=`, `^=` and `..=`
    <target> //= <expression> -> <target> = math.fdiv( <target>, <expression> )
    <a> // <b> -> math.fdiv( <a>, <b> ), floor division, `__idiv` metamethod is supported
    <target> |= &= <<= >>= <expression> -> bit compound assignments, there is no xor one ( `~=` is the inequality )

    Bit operators `|`, `~`, `&`, `<<`, `>>` and unary `~` are kept when `bit_operators` is `true` ( native support ),
    otherwise they are rewritten into `bit.bor`, `bit.bxor`, `bit.band`, `bit.lshift`, `bit.rshift` and `bit.bnot` calls.

    All operators use Lua 5.3 precedence: or < and < comparison < | < ~ < & < shift < .. < + - < * / // % < unary < ^

    Compound assignments are statements only, targets with calls or computed keys are evaluated once
    ( `t[ f() ] += 1` -> `do local o, k = t, f(); o[ k ] = o[ k ] + ( 1 ) end` ).


    > notices:

    #info <message> -> produces an information notice
    #warn <message> / #warning <message> -> produces a warning notice
    #debug <message> -> produces a debug notice
    #error <message> -> halts preprocessing and produces an error

--]]

---@class dreamwork.sigil.Macro
---@field name string
---@field body string
---@field parameters string[] | nil Named parameters of function-like macro, `nil` for object-like one.
---@field arity integer | nil The number of named parameters, `nil` for object-like macro.
---@field vararg boolean
---@field indexes table<string, integer> | nil Argument indexes of parameter names, `__VA_ARGS__` is the last one.
---@field types integer[] Body tokens.
---@field values string[]
---@field count integer
---@field pastes boolean | nil `true` if the body has `##`.
---@field builtin ( fun( file: dreamwork.sigil.File ): integer, string ) | nil Produces the token of a built-in macro.

---@class dreamwork.sigil.File
---@field name string The chunk name used in errors and notices.
---@field path string | nil The file path used to resolve relative includes.
---@field line integer The current line.
---@field code string The code of the file, errors show the lines around the failed one.

---@class dreamwork.sigil.Context
---@field locals table<string, dreamwork.sigil.Macro | false>
---@field env table
---@field sandbox? table Created only when there are directives to run.
---@field read fun( file_path: string ): string | nil
---@field logger dreamwork.std.console.Logger | false
---@field comments boolean
---@field sugar boolean
---@field bit_operators boolean
---@field hide table<string, boolean>
---@field included table<string, boolean>
---@field including table<string, boolean>
---@field once table<string, boolean>
---@field types integer[] Output tokens, shared by included files.
---@field values string[]
---@field count integer

---@class dreamwork.sigil.Options
---@field name? string The chunk name used in errors and notices, defaults to `path` or `"sigil"`.
---@field path? string The path of processed file, used to resolve relative `#include` paths.
---@field defines? table<string, any> The initial local variables, values are converted with `tostring`.
---@field env? table The environment of `#if` expressions and `#compile` blocks, defaults to `sigil.environment( std.lua.realm )`.
---@field read? fun( file_path: string ): string | nil The file reader used by `#include`, defaults to `dreamwork.vfs.readFile`.
---@field logger? dreamwork.std.console.Logger | false The logger used by notices, `false` disables them, defaults to `dreamwork.Logger`.
---@field comments? boolean If `false`, comments will be removed from the result, defaults to `true`.
---@field sugar? boolean If `false`, compound assignments ( `+=`, `//=`, ... ), `//` floor division and bit operators are left as is, defaults to `true`.
---@field bit_operators? boolean If `true`, the result keeps native bit operators ( `|`, `&`, `~`, `<<`, `>>` ), otherwise they are rewritten into `bit` library calls, defaults to `dreamwork.std.raw.bit.operators` ( set `false` for code that runs in another realm ).

---@alias dreamwork.sigil.Directive fun( context: dreamwork.sigil.Context, file: dreamwork.sigil.File, parameters: string ): string | nil

--- [SHARED AND MENU]
---
--- Creates the environment of `#if` expressions and `#compile` blocks for the given realm, missing names are read from `std`.
---
--- Realm constants, set for every realm:
--- * `LUA_REALM` - `"server"`, `"client"` or `"menu"`.
--- * `LUA_SERVER`, `LUA_CLIENT`, `LUA_MENU` and their short aliases `SERVER`, `CLIENT`, `MENU`.
--- * `LUA_VERSION` - the version of the Lua interpreter, e.g. `5.1`.
---
--- Machine constants describe the machine that runs the preprocessor,
--- so they are set only for its own realm and are `nil` for another one ( e.g. client bundles built on the server ):
--- * `GAME_VERSION`, `GAME_BRANCH` - see `std.game.version` and `std.game.branch`.
--- * `OS_NAME`, `OS_WINDOWS`, `OS_LINUX`, `OS_OSX`, `OS_X64`, `OS_X32` - see `std.os`.
--- * `JIT_VERSION` - see `std.jit.version_number`.
--- * `FFI` - `true` if `std.jit.ffi` is available.
--- * `DEBUG` - `true` if the `developer` console variable is not `0`, read on every lookup.
---
--- ```lua
--- #if LUA_SERVER and OS_LINUX
---     print( "linux server" )
--- #endif
--- ```
---
---@param realm "server" | "client" | "menu" | string The realm of the preprocessed code.
---@return table env The environment table.
function sigil.environment( realm )
    local is_server = realm == "server"
    local is_client = realm == "client"
    local is_menu = realm == "menu"

    local env = {
        LUA_REALM = realm,
        LUA_SERVER = is_server,
        LUA_CLIENT = is_client,
        LUA_MENU = is_menu,
        SERVER = is_server,
        CLIENT = is_client,
        MENU = is_menu,
        LUA_VERSION = std.lua.version
    }

    if realm == lua_realm then
        local os = std.os
        local game = std.game
        local jit = std.jit

        env.GAME_VERSION = game.version
        env.GAME_BRANCH = game.branch

        env.OS_NAME = os.name
        env.OS_WINDOWS = os.windows
        env.OS_LINUX = os.linux
        env.OS_OSX = os.osx
        env.OS_X64 = os.x64
        env.OS_X32 = os.x32

        env.JIT_VERSION = jit.version_number or 0
        env.FFI = jit.ffi ~= nil

        return setmetatable( env, {
            __index = function( _, key )
                if key == "DEBUG" then
                    return dreamwork.DEBUG
                end

                return std[ key ]
            end,
        } )
    end

    return setmetatable( env, { __index = std } )
end

local lexer = std.lua.lexer
local tokenize = lexer.tokenize
local count_newlines = lexer.countNewlines


--- Directives that are handled by the preprocessor itself.
---@type table<string, boolean>
local reserved = {
    [ "if" ] = true,
    [ "ifdef" ] = true,
    [ "ifndef" ] = true,
    [ "elif" ] = true,
    [ "elseif" ] = true,
    [ "elifdef" ] = true,
    [ "elifndef" ] = true,
    [ "else" ] = true,
    [ "endif" ] = true,
    [ "compile" ] = true,
    [ "endcompile" ] = true
}

--- [SHARED AND MENU]
---
--- Custom directives, can be extended.
---
---@type table<string, dreamwork.sigil.Directive>
local directives = {}
sigil.directives = directives

--- [SHARED AND MENU]
---
--- Global variables, accessible in all files.
---
---@type table<string, dreamwork.sigil.Macro>
sigil.globals = {}

---@param name string
---@return boolean
local function is_directive( name )
    return reserved[ name ] or directives[ name ] ~= nil
end

---@param str string
---@return string
local function trim( str )
    return string_match( str, "^%s*(.-)%s*$" )
end

--- Built-in macros, can be hidden with `#undef`.
---
---@type table<string, dreamwork.sigil.Macro>
local builtins = {
    [ "__LINE__" ] = {
        name = "__LINE__",
        body = "",
        vararg = false,
        types = {},
        values = {},
        count = 0,
        builtin = function( file )
            return 5 --[[ number ]], tostring( file.line )
        end
    },
    [ "__FILE__" ] = {
        name = "__FILE__",
        body = "",
        vararg = false,
        types = {},
        values = {},
        count = 0,
        builtin = function( file )
            return 4 --[[ string ]], string_format( "%q", file.name )
        end
    }
}

---@param context dreamwork.sigil.Context
---@param name string
---@return dreamwork.sigil.Macro | nil
local function find_macro( context, name )
    local macro = context.locals[ name ]
    if macro == nil then
        return sigil.globals[ name ] or builtins[ name ]
    elseif macro == false then
        return nil
    end

    return macro
end

---@param context dreamwork.sigil.Context
---@param name string
---@return boolean
local function is_defined( context, name )
    return find_macro( context, name ) ~= nil
end

--- Creates a macro, the body is tokenized once here.
---
---@param name string
---@param parameters string[] | nil Parameter names, `...` must be the last one.
---@param body string
---@return dreamwork.sigil.Macro
local function make_macro( name, parameters, body )
    local types, values, _, count = tokenize( body )

    ---@type dreamwork.sigil.Macro
    local macro = {
        name = name,
        body = body,
        vararg = false,
        types = types,
        values = values,
        count = count
    }

    if parameters ~= nil then
        local arity = #parameters
        if parameters[ arity ] == "..." then
            parameters[ arity ] = nil
            arity = arity - 1
            macro.vararg = true
        end

        ---@type table<string, integer>
        local indexes = {}

        for i = 1, arity, 1 do
            indexes[ parameters[ i ] ] = i
        end

        if macro.vararg then
            indexes.__VA_ARGS__ = arity + 1
        end

        macro.parameters, macro.arity, macro.indexes = parameters, arity, indexes
        macro.pastes = string_find( body, "##", 1, true ) ~= nil
    end

    return macro
end

--- Parses `<name> <value>` or `<name>( <parameters> ) <value>`.
---
---@param file dreamwork.sigil.File
---@param directive_name string
---@param parameters string
---@return string name
---@return string | nil parameter_list
---@return string value
local function parse_definition( file, directive_name, parameters )
    local name, parameter_list, value = string_match( parameters, "^([%a_][%w_]*)(%b())(.*)$" )
    if name == nil then
        name, value = string_match( parameters, "^([%a_][%w_]*)(.*)$" )
        if name == nil then
            file_error( string_format( "Missing <name> in #%s.", directive_name ), file )
        end
    end

    ---@cast name string
    ---@cast value string

    return name, parameter_list, trim( value )
end

---@param file dreamwork.sigil.File
---@param name string
---@param parameter_list string | nil
---@param value string
---@return dreamwork.sigil.Macro
local function parse_macro( file, name, parameter_list, value )
    if parameter_list == nil then
        return make_macro( name, nil, value )
    end

    ---@type string[]
    local parameters = {}

    local inner = trim( string_sub( parameter_list, 2, -2 ) )
    if inner ~= "" then
        local parameter_count = 0

        for parameter in string_gmatch( inner .. ",", "([^,]*)," ) do
            parameter = trim( parameter )

            if parameter_count ~= 0 and parameters[ parameter_count ] == "..." then
                file_error( string_format( "Parameter '...' must be the last one in macro '%s'.", name ), file )
            end

            if parameter ~= "..." and string_find( parameter, "^[%a_][%w_]*$" ) == nil then
                file_error( string_format( "Invalid parameter '%s' in macro '%s'.", parameter, name ), file )
            end

            parameter_count = parameter_count + 1
            parameters[ parameter_count ] = parameter
        end
    end

    return make_macro( name, parameters, value )
end

---@param types integer[]
---@param values string[]
---@param count integer
---@return string | nil
local function last_significant( types, values, count )
    for i = count, 1, -1 do
        local token_type = types[ i ]
        if token_type ~= 1 --[[ space ]] and token_type ~= 2 --[[ newline ]] and token_type ~= 3 --[[ comment ]] and token_type ~= 0 --[[ placemarker ]] then
            return values[ i ]
        end
    end

    return nil
end

---@param types integer[]
---@param index integer
---@param stop integer
---@return integer | nil
local function next_significant( types, index, stop )
    for i = index, stop, 1 do
        local token_type = types[ i ]
        if token_type ~= 1 --[[ space ]] and token_type ~= 2 --[[ newline ]] and token_type ~= 3 --[[ comment ]] then
            return i
        end
    end

    return nil
end

--- Checks that the tokens at `index` are `##`.
---
---@param types integer[]
---@param values string[]
---@param index integer
---@return boolean
local function is_paste( types, values, index )
    return types[ index ] == 7 --[[ symbol ]] and values[ index ] == "#" and types[ index + 1 ] == 7 --[[ symbol ]] and values[ index + 1 ] == "#"
end

--- Replaces the last token with its concatenation with `right_value`.
---
---@param types integer[]
---@param values string[]
---@param count integer
---@param right_value string
---@return integer count
local function paste( types, values, count, right_value )
    local left_value = ""
    if count ~= 0 then
        left_value = values[ count ]
        count = count - 1
    end

    local pasted_types, pasted_values, _, pasted_count = tokenize( left_value .. right_value )

    for i = 1, pasted_count, 1 do
        count = count + 1
        types[ count ], values[ count ] = pasted_types[ i ], pasted_values[ i ]
    end

    return count
end

--- Turns the argument tokens into a string literal, whitespace runs become a single space.
---
---@param types integer[]
---@param values string[]
---@param count integer
---@return string
local function stringify( types, values, count )
    local buffer, buffer_size = {}, 0
    local space = false

    for i = 1, count, 1 do
        local token_type = types[ i ]
        if token_type == 1 --[[ space ]] or token_type == 2 --[[ newline ]] or token_type == 3 --[[ comment ]] then
            space = true
        else
            if space and buffer_size ~= 0 then
                buffer_size = buffer_size + 1
                buffer[ buffer_size ] = " "
            end

            space = false

            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = values[ i ]
        end
    end

    -- `%q` keeps newlines as `\` + newline, that would shift the following lines
    return (string_gsub( string_format( "%q", table_concat( buffer, "", 1, buffer_size ) ), "\\\n", "\\n" ))
end

local expand_into, expand_list

---@class dreamwork.sigil.Call
---@field context dreamwork.sigil.Context
---@field file dreamwork.sigil.File
---@field macro dreamwork.sigil.Macro
---@field types integer[][] Raw argument tokens.
---@field values string[][]
---@field counts integer[]
---@field expanded_types integer[][] Fully expanded argument tokens, filled on demand.
---@field expanded_values string[][]
---@field expanded_counts integer[]
---@field placemarkers boolean

--- Substitutes the body tokens in `start..stop` into the output.
---
---@param call dreamwork.sigil.Call
---@param start integer
---@param stop integer
---@param out_types integer[]
---@param out_values string[]
---@param out_count integer
---@return integer out_count
local function substitute_range( call, start, stop, out_types, out_values, out_count )
    local macro = call.macro
    local body_types, body_values, indexes = macro.types, macro.values, macro.indexes
    ---@cast indexes table<string, integer>

    local index = start
    while index <= stop do
        local token_type, value = body_types[ index ], body_values[ index ]

        if token_type == 7 --[[ symbol ]] and value == "#" then
            if index < stop and is_paste( body_types, body_values, index ) then
                while out_count ~= 0 and out_types[ out_count ] == 1 --[[ space ]] do
                    out_count = out_count - 1
                end

                local right = next_significant( body_types, index + 2, stop )
                if right == nil then
                    index = stop
                else
                    local right_value = body_values[ right ]

                    local argument_index = body_types[ right ] == 6 --[[ name ]] and indexes[ right_value ] or nil
                    if argument_index == nil then
                        out_count = paste( out_types, out_values, out_count, right_value )
                    else
                        local argument_count = call.counts[ argument_index ]
                        if argument_count ~= 0 then
                            local argument_types, argument_values = call.types[ argument_index ], call.values[ argument_index ]
                            out_count = paste( out_types, out_values, out_count, argument_values[ 1 ] )

                            for i = 2, argument_count, 1 do
                                out_count = out_count + 1
                                out_types[ out_count ], out_values[ out_count ] = argument_types[ i ], argument_values[ i ]
                            end
                        end
                    end

                    index = right
                end
            else
                local operand = next_significant( body_types, index + 1, stop )

                local argument_index = operand ~= nil and body_types[ operand ] == 6 --[[ name ]] and indexes[ body_values[ operand ] ] or nil
                if argument_index == nil then
                    out_count = out_count + 1
                    out_types[ out_count ], out_values[ out_count ] = token_type, value
                else
                    ---@cast operand integer

                    out_count = out_count + 1
                    out_types[ out_count ], out_values[ out_count ] = 4 --[[ string ]], stringify( call.types[ argument_index ], call.values[ argument_index ], call.counts[ argument_index ] )
                    index = operand
                end
            end
        elseif token_type == 6 --[[ name ]] and indexes[ value ] ~= nil then
            local argument_index = indexes[ value ]

            local following = macro.pastes and next_significant( body_types, index + 1, stop ) or nil
            if following ~= nil and following < stop and is_paste( body_types, body_values, following ) then
                local argument_count = call.counts[ argument_index ]
                if argument_count == 0 then
                    out_count = out_count + 1
                    out_types[ out_count ], out_values[ out_count ] = 0 --[[ placemarker ]], ""
                    call.placemarkers = true
                else
                    local argument_types, argument_values = call.types[ argument_index ], call.values[ argument_index ]

                    for i = 1, argument_count, 1 do
                        out_count = out_count + 1
                        out_types[ out_count ], out_values[ out_count ] = argument_types[ i ], argument_values[ i ]
                    end
                end
            else
                local argument_types, argument_values, argument_count = call.expanded_types[ argument_index ], call.expanded_values[ argument_index ], call.expanded_counts[ argument_index ]
                if argument_types == nil then
                    argument_types, argument_values, argument_count = expand_list( call.context, call.file, call.types[ argument_index ], call.values[ argument_index ], call.counts[ argument_index ], false )
                    call.expanded_types[ argument_index ], call.expanded_values[ argument_index ], call.expanded_counts[ argument_index ] = argument_types, argument_values, argument_count
                end

                for i = 1, argument_count, 1 do
                    out_count = out_count + 1
                    out_types[ out_count ], out_values[ out_count ] = argument_types[ i ], argument_values[ i ]
                end
            end
        elseif token_type == 6 --[[ name ]] and value == "__VA_OPT__" and macro.vararg then
            local opening = next_significant( body_types, index + 1, stop )
            if opening == nil or body_types[ opening ] ~= 7 --[[ symbol ]] or body_values[ opening ] ~= "(" then
                file_error( string_format( "Missing '(' after __VA_OPT__ in macro '%s'.", macro.name ), call.file )
            end

            ---@cast opening integer

            local closing, depth = nil, 0

            for i = opening, stop, 1 do
                if body_types[ i ] == 7 --[[ symbol ]] then
                    local symbol = body_values[ i ]
                    if symbol == "(" then
                        depth = depth + 1
                    elseif symbol == ")" then
                        depth = depth - 1

                        if depth == 0 then
                            closing = i
                            break
                        end
                    end
                end
            end

            if closing == nil then
                file_error( string_format( "Unterminated __VA_OPT__ in macro '%s'.", macro.name ), call.file )
            end

            ---@cast closing integer

            if call.counts[ macro.arity + 1 ] ~= 0 then
                out_count = substitute_range( call, opening + 1, closing - 1, out_types, out_values, out_count )
            end

            index = closing
        else
            out_count = out_count + 1
            out_types[ out_count ], out_values[ out_count ] = token_type, value
        end

        index = index + 1
    end

    return out_count
end

--- Substitutes the arguments into the body of function-like macro.
---
---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param macro dreamwork.sigil.Macro
---@param argument_types integer[][]
---@param argument_values string[][]
---@param argument_counts integer[]
---@return integer[] types
---@return string[] values
---@return integer count
local function substitute( context, file, macro, argument_types, argument_values, argument_counts )
    ---@type dreamwork.sigil.Call
    local call = {
        context = context,
        file = file,
        macro = macro,
        types = argument_types,
        values = argument_values,
        counts = argument_counts,
        expanded_types = {},
        expanded_values = {},
        expanded_counts = {},
        placemarkers = false
    }

    local types, values = {}, {}
    local count = substitute_range( call, 1, macro.count, types, values, 0 )

    if call.placemarkers then
        local compact_count = 0

        for i = 1, count, 1 do
            if types[ i ] ~= 0 --[[ placemarker ]] then
                compact_count = compact_count + 1
                types[ compact_count ], values[ compact_count ] = types[ i ], values[ i ]
            end
        end

        for i = compact_count + 1, count, 1 do
            types[ i ], values[ i ] = nil, nil
        end

        count = compact_count
    end

    return types, values, count
end

--- The frame stack of `expand_into`, shared by nested calls ( argument prescan ), each call works above the depth it started at.
---@type integer[][]
local frame_types = {}

---@type string[][]
local frame_values = {}

---@type integer[]
local frame_positions, frame_counts = {}, {}

---@type ( string | false )[]
local frame_names = {}

local frame_depth = 0

--- Expands the macro at `index` and rescans the result together with the following tokens.
---
--- The expansion is a stack of frames over the base tokens, a macro is disabled while its frame is on the stack,
--- function-like macro calls can take `(` and arguments from the frames below and from the base tokens.
---
--- The first frame is the macro name itself, a window into the base tokens.
---
---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param base_types integer[]
---@param base_values string[]
---@param index integer The index of the macro name.
---@param base_count integer
---@param out_types integer[]
---@param out_values string[]
---@param out_count integer
---@return integer last_index The last consumed base token.
---@return integer out_count
---@return integer newlines The number of newlines removed from the base tokens.
function expand_into( context, file, base_types, base_values, index, base_count, out_types, out_values, out_count )
    local hide = context.hide

    local base_depth = frame_depth
    local depth = base_depth + 1

    frame_types[ depth ] = base_types
    frame_values[ depth ] = base_values
    frame_positions[ depth ] = index
    frame_counts[ depth ] = index
    frame_names[ depth ] = false

    local newlines, base_index = 0, index

    ---@type string | nil
    local previous = nil

    ::rescan::

    if depth == base_depth then
        frame_depth = base_depth
        return base_index, out_count, newlines
    end

    local position = frame_positions[ depth ]
    if position > frame_counts[ depth ] then
        local frame_name = frame_names[ depth ]
        if frame_name then
            hide[ frame_name ] = nil
        end

        depth = depth - 1
        goto rescan
    end

    local token_type, value = frame_types[ depth ][ position ], frame_values[ depth ][ position ]
    frame_positions[ depth ] = position + 1

    local macro = nil
    if token_type == 6 --[[ name ]] and previous ~= "." and previous ~= ":" and not hide[ value ] then
        macro = find_macro( context, value )
    end

    if macro == nil then
        out_count = out_count + 1
        out_types[ out_count ], out_values[ out_count ] = token_type, value

        if token_type ~= 1 --[[ space ]] and token_type ~= 2 --[[ newline ]] and token_type ~= 3 --[[ comment ]] then
            previous = value
        end

        goto rescan
    end

    local builtin = macro.builtin
    if builtin ~= nil then
        local builtin_type, builtin_value = builtin( file )

        out_count = out_count + 1
        out_types[ out_count ], out_values[ out_count ] = builtin_type, builtin_value

        previous = builtin_value
        goto rescan
    end

    local arity = macro.arity
    if arity == nil then
        depth = depth + 1
        -- separate stores, the multiple assignment aborts traces ( register coalescing )
        frame_types[ depth ] = macro.types
        frame_values[ depth ] = macro.values
        frame_positions[ depth ] = 1
        frame_counts[ depth ] = macro.count
        frame_names[ depth ] = value
        hide[ value ] = true
        goto rescan
    end

    -- looking for `(` in the frames below and then in the base tokens
    local level, cursor = depth, frame_positions[ depth ]

    while level ~= base_depth do
        local level_types, level_count = frame_types[ level ], frame_counts[ level ]

        while cursor <= level_count do
            local cursor_type = level_types[ cursor ]
            if cursor_type ~= 1 --[[ space ]] and cursor_type ~= 2 --[[ newline ]] and cursor_type ~= 3 --[[ comment ]] then
                break
            end

            cursor = cursor + 1
        end

        if cursor <= level_count then
            break
        end

        level = level - 1

        if level ~= base_depth then
            cursor = frame_positions[ level ]
        end
    end

    local is_call
    if level == base_depth then
        cursor = next_significant( base_types, base_index + 1, base_count ) or (base_count + 1)
        is_call = base_types[ cursor ] == 7 --[[ symbol ]] and base_values[ cursor ] == "("
    else
        is_call = frame_types[ level ][ cursor ] == 7 --[[ symbol ]] and frame_values[ level ][ cursor ] == "("
    end

    if not is_call then
        out_count = out_count + 1
        out_types[ out_count ], out_values[ out_count ] = token_type, value

        previous = value
        goto rescan
    end

    while depth > level do
        local frame_name = frame_names[ depth ]
        if frame_name then
            hide[ frame_name ] = nil
        end

        depth = depth - 1
    end

    if level == base_depth then
        for i = base_index + 1, cursor - 1, 1 do
            local skipped_type = base_types[ i ]
            if skipped_type == 2 --[[ newline ]] then
                newlines = newlines + 1
            elseif skipped_type == 3 --[[ comment ]] then
                newlines = newlines + count_newlines( base_values[ i ] )
            end
        end

        base_index = cursor
    else
        frame_positions[ level ] = cursor + 1
    end

    do

        local vararg = macro.vararg

        ---@type integer[][]
        local argument_types = { {} }

        ---@type string[][]
        local argument_values = { {} }

        ---@type integer[]
        local argument_counts = { 0 }

        local argument_index, nesting = 1, 1
        local current_types, current_values, current_count = argument_types[ 1 ], argument_values[ 1 ], 0

        while nesting ~= 0 do
            local argument_type, argument_value

            if depth ~= base_depth then
                local frame_position = frame_positions[ depth ]
                if frame_position > frame_counts[ depth ] then
                    local frame_name = frame_names[ depth ]
                    if frame_name then
                        hide[ frame_name ] = nil
                    end

                    depth = depth - 1
                else
                    argument_type, argument_value = frame_types[ depth ][ frame_position ], frame_values[ depth ][ frame_position ]
                    frame_positions[ depth ] = frame_position + 1
                end
            else
                base_index = base_index + 1

                if base_index > base_count then
                    file_error( string_format( "Unterminated argument list of macro '%s'.", value ), file )
                end

                argument_type, argument_value = base_types[ base_index ], base_values[ base_index ]

                if argument_type == 2 --[[ newline ]] then
                    newlines = newlines + 1
                    argument_type, argument_value = 1 --[[ space ]], " "
                elseif argument_type == 3 --[[ comment ]] then
                    newlines = newlines + count_newlines( argument_value )
                    argument_type, argument_value = 1 --[[ space ]], " "
                elseif argument_type == 8 --[[ directive ]] then
                    file_error( string_format( "Directives are not allowed inside of macro '%s' arguments.", value ), file )
                end
            end

            if argument_type ~= nil then
                if argument_type == 2 --[[ newline ]] or argument_type == 3 --[[ comment ]] then
                    argument_type, argument_value = 1 --[[ space ]], " "
                end

                local is_separator = false

                if argument_type == 7 --[[ symbol ]] then
                    if argument_value == "(" or argument_value == "{" or argument_value == "[" then
                        nesting = nesting + 1
                    elseif argument_value == ")" or argument_value == "}" or argument_value == "]" then
                        nesting = nesting - 1
                        is_separator = nesting == 0
                    elseif argument_value == "," and nesting == 1 and not (vararg and argument_index > arity) then
                        is_separator = true
                    end
                end

                if is_separator then
                    while current_count ~= 0 and current_types[ current_count ] == 1 --[[ space ]] do
                        current_types[ current_count ], current_values[ current_count ] = nil, nil
                        current_count = current_count - 1
                    end

                    argument_counts[ argument_index ] = current_count

                    if nesting ~= 0 then
                        argument_index = argument_index + 1
                        current_types, current_values, current_count = {}, {}, 0
                        argument_types[ argument_index ], argument_values[ argument_index ], argument_counts[ argument_index ] = current_types, current_values, 0
                    end
                elseif argument_type ~= 1 --[[ space ]] or current_count ~= 0 then
                    current_count = current_count + 1
                    current_types[ current_count ], current_values[ current_count ] = argument_type, argument_value
                end
            end
        end

        local argument_count = argument_index
        if argument_count == 1 and argument_counts[ 1 ] == 0 and arity == 0 then
            argument_count = 0
        end

        if vararg then
            if argument_count == arity then
                argument_count = arity + 1
                argument_types[ argument_count ], argument_values[ argument_count ], argument_counts[ argument_count ] = {}, {}, 0
            end
        end

        if argument_count < arity or (argument_count > arity and not vararg) then
            file_error( string_format( "Macro '%s' expects %d argument(s), got %d.", value, arity, argument_count ), file )
        end

        -- the argument prescan expands above the current frames
        frame_depth = depth

        local types, values, count = substitute( context, file, macro, argument_types, argument_values, argument_counts )

        depth = depth + 1
        -- separate stores, the multiple assignment aborts traces ( register coalescing )
        frame_types[ depth ] = types
        frame_values[ depth ] = values
        frame_positions[ depth ] = 1
        frame_counts[ depth ] = count
        frame_names[ depth ] = value
        hide[ value ] = true

    end

    ---@diagnostic disable-next-line: missing-return
    goto rescan
end

--- Parses `defined( <name> )` or `defined <name>` at `index`.
---
---@param types integer[]
---@param values string[]
---@param index integer The index of `defined` token.
---@param count integer
---@return string | nil name
---@return integer last_index
local function parse_defined( types, values, index, count )
    local with_paren = false

    for i = index + 1, count, 1 do
        local token_type, value = types[ i ], values[ i ]

        if token_type == 6 --[[ name ]] then
            if not with_paren then
                return value, i
            end

            for j = i + 1, count, 1 do
                if types[ j ] ~= 1 --[[ space ]] then
                    if values[ j ] == ")" then
                        return value, j
                    end

                    return nil, j
                end
            end

            return nil, count
        elseif token_type == 7 --[[ symbol ]] and value == "(" and not with_paren then
            with_paren = true
        elseif token_type ~= 1 --[[ space ]] then
            return nil, i
        end
    end

    return nil, count
end

--- Expands all macros in the tokens.
---
---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param types integer[]
---@param values string[]
---@param count integer
---@param is_condition boolean If `true`, `defined( <name> )` will be replaced with `true` or `false`.
---@return integer[] types
---@return string[] values
---@return integer count
function expand_list( context, file, types, values, count, is_condition )
    local hide = context.hide

    local out_types, out_values, out_count = {}, {}, 0

    ---@type string | nil
    local previous = nil

    local index = 1
    while index <= count do
        local token_type, value = types[ index ], values[ index ]

        if token_type == 6 --[[ name ]] and is_condition and value == "defined" then
            local name, last_index = parse_defined( types, values, index, count )
            if name == nil then
                file_error( "Invalid 'defined' usage, expected 'defined( <name> )'.", file )
            end

            ---@cast name string

            value = is_defined( context, name ) and "true" or "false"
            index = last_index

            out_count = out_count + 1
            out_types[ out_count ], out_values[ out_count ] = 6 --[[ name ]], value

            previous = value
        elseif token_type == 6 --[[ name ]] and previous ~= "." and previous ~= ":" and not hide[ value ] and find_macro( context, value ) ~= nil then
            index, out_count = expand_into( context, file, types, values, index, count, out_types, out_values, out_count )
            previous = last_significant( out_types, out_values, out_count )
        else
            out_count = out_count + 1
            out_types[ out_count ], out_values[ out_count ] = token_type, value

            if token_type ~= 1 --[[ space ]] and token_type ~= 2 --[[ newline ]] and token_type ~= 3 --[[ comment ]] then
                previous = value
            end
        end

        index = index + 1
    end

    return out_types, out_values, out_count
end

--- Appends the tokens of the code to the output.
---
---@param out_types integer[]
---@param out_values string[]
---@param out_count integer
---@param code string
---@return integer out_count
local function append_code( out_types, out_values, out_count, code )
    local types, values, _, count = tokenize( code )

    for i = 1, count, 1 do
        out_count = out_count + 1
        out_types[ out_count ], out_values[ out_count ] = types[ i ], values[ i ]
    end

    return out_count
end

local desugar_tokens, desugar_code, needs_desugar

do

    local keywords = lexer.keywords

    --- Operators of compound assignments, `<operator>=`.
    ---
    --- There is no xor assignment, `~=` is the inequality.
    ---
    ---@type table<string, boolean>
    local compound_operators = {
        [ "+" ] = true,
        [ "-" ] = true,
        [ "*" ] = true,
        [ "/" ] = true,
        [ "//" ] = true,
        [ "%" ] = true,
        [ "^" ] = true,
        [ ".." ] = true,
        [ "|" ] = true,
        [ "&" ] = true,
        [ "<<" ] = true,
        [ ">>" ] = true
    }

    --- Priorities of binary operators, Lua 5.3 order.
    ---
    ---@type table<string, integer>
    local binary_priorities = {
        [ "or" ] = 1,
        [ "||" ] = 1,
        [ "and" ] = 2,
        [ "&&" ] = 2,
        [ "<" ] = 3,
        [ ">" ] = 3,
        [ "<=" ] = 3,
        [ ">=" ] = 3,
        [ "~=" ] = 3,
        [ "!=" ] = 3,
        [ "==" ] = 3,
        [ "|" ] = 4,
        [ "~" ] = 5,
        [ "&" ] = 6,
        [ "<<" ] = 7,
        [ ">>" ] = 7,
        [ ".." ] = 9,
        [ "+" ] = 10,
        [ "-" ] = 10,
        [ "*" ] = 11,
        [ "/" ] = 11,
        [ "//" ] = 11,
        [ "%" ] = 11,
        [ "^" ] = 14
    }

    --- Unary operators bind tighter than all binary operators except `^`.
    local UNARY_PRIORITY = 12

    ---@type table<string, boolean>
    local unary_operators = {
        [ "-" ] = true,
        [ "~" ] = true,
        [ "not" ] = true,
        [ "#" ] = true,
        [ "!" ] = true
    }

    --- Binary operators that are rewritten into function calls, `bit` ones only without native bit operators.
    ---
    ---@type table<string, string>
    local binary_functions = {
        [ "//" ] = "__sigil_fdiv",
        [ "|" ] = "__sigil_bor",
        [ "~" ] = "__sigil_bxor",
        [ "&" ] = "__sigil_band",
        [ "<<" ] = "__sigil_lshift",
        [ ">>" ] = "__sigil_rshift"
    }

    --- Locals of the rewritten operators, in the order of declaration.
    ---
    ---@type string[]
    local function_names = { "__sigil_fdiv", "__sigil_bor", "__sigil_bxor", "__sigil_band", "__sigil_bnot", "__sigil_lshift", "__sigil_rshift" }

    ---@type string[]
    local function_sources = { "math.fdiv", "bit.bor", "bit.bxor", "bit.band", "bit.bnot", "bit.lshift", "bit.rshift" }

    --- Tokens after which a new statement can start, besides the ends of expressions.
    ---
    ---@type table<string, boolean>
    local statement_starts = {
        [ ";" ] = true,
        [ "::" ] = true,
        [ "do" ] = true,
        [ "then" ] = true,
        [ "else" ] = true,
        [ "repeat" ] = true,
        [ "end" ] = true,
        [ "break" ] = true
    }

    ---@type table<string, string>
    local closing_brackets = {
        [ "(" ] = ")",
        [ "[" ] = "]",
        [ "{" ] = "}"
    }

    --- Significant tokens ( without spaces, newlines and comments ) of the current code.
    ---@type integer[]
    local sugar_types = {}

    ---@type string[]
    local sugar_values = {}

    --- Indexes of significant tokens in the full token list.
    ---@type integer[]
    local sugar_tokens = {}

    local sugar_count = 0

    --- Released token arrays, never written.
    local empty = {}

    --- Matching bracket indexes, in both directions.
    ---@type table<integer, integer>
    local sugar_match = {}

    local sugar_name = "sigil"

    --- All tokens of the code being desugared, errors show the lines around the failed one.
    ---@type integer[]
    local sugar_all_types = {}

    ---@type string[]
    local sugar_all_values = {}

    local sugar_all_count = 0

    ---@param message string
    ---@param index integer
    local function sugar_error( message, index )
        local token_index = sugar_tokens[ index ] or sugar_tokens[ sugar_count ] or 1
        local line = 1

        for i = 1, token_index - 1, 1 do
            local token_type = sugar_all_types[ i ]
            if token_type == 2 --[[ newline ]] then
                line = line + #sugar_all_values[ i ]
            elseif token_type == 3 --[[ comment ]] or token_type == 4 --[[ string ]] then
                line = line + count_newlines( sugar_all_values[ i ] )
            end
        end

        error( compile_error( message, sugar_name, line, table_concat( sugar_all_values, "", 1, sugar_all_count ) ), 2 )
    end

    --- Checks that the token can end an expression.
    ---
    ---@param index integer
    ---@return boolean
    local function is_value_end( index )
        local token_type, value = sugar_types[ index ], sugar_values[ index ]
        if token_type == 6 --[[ name ]] then
            return keywords[ value ] == nil or value == "nil" or value == "true" or value == "false"
        elseif token_type == 7 --[[ symbol ]] then
            return value == ")" or value == "]" or value == "}" or value == "..."
        end

        return token_type == 4 --[[ string ]] or token_type == 5 --[[ number ]]
    end

    --- Checks that the token can end a prefix expression, which can be called or indexed.
    ---
    ---@param index integer
    ---@return boolean
    local function is_prefix_end( index )
        local token_type, value = sugar_types[ index ], sugar_values[ index ]
        if token_type == 6 --[[ name ]] then
            return keywords[ value ] == nil
        elseif token_type == 7 --[[ symbol ]] then
            return value == ")" or value == "]" or value == "}"
        end

        return token_type == 4 --[[ string ]]
    end

    --- Checks that the token is a unary operator, `-` and `~` are binary after a value.
    ---
    ---@param index integer
    ---@return boolean
    local function is_unary( index )
        local value = sugar_values[ index ]
        if value == "-" or value == "~" then
            return sugar_types[ index ] == 7 --[[ symbol ]] and not is_value_end( index - 1 )
        end

        return unary_operators[ value ] == true and sugar_types[ index ] ~= 4 --[[ string ]]
    end

    ---@param index integer
    ---@return integer
    local function closing_of( index )
        local closing_index = sugar_match[ index ]
        if closing_index == nil then
            sugar_error( string_format( "Unbalanced '%s'.", sugar_values[ index ] ), index )
        end

        ---@cast closing_index integer

        return closing_index
    end

    --- Finds the `end` of the `function` at `index`.
    ---
    ---@param index integer
    ---@return integer
    local function function_end( index )
        local depth = 0

        for i = index, sugar_count, 1 do
            if sugar_types[ i ] == 6 --[[ name ]] then
                local value = sugar_values[ i ]
                if value == "function" or value == "if" or value == "do" or value == "repeat" then
                    depth = depth + 1
                elseif value == "end" or value == "until" then
                    depth = depth - 1

                    if depth == 0 then
                        return i
                    end
                end
            end
        end

        sugar_error( "'end' expected to close 'function'.", index )
        return sugar_count
    end

    --- Finds the end of the suffixed expression ( `a.b[c]( d ):e()` ) that starts at `index`.
    ---
    ---@param index integer
    ---@return integer
    local function suffix_end( index )
        local token_type, value = sugar_types[ index ], sugar_values[ index ]

        if token_type == 7 --[[ symbol ]] then
            if value == "{" then
                return closing_of( index )
            elseif value == "..." then
                return index
            elseif value ~= "(" then
                sugar_error( string_format( "Unexpected '%s', expected an expression.", value ), index )
            end

            index = closing_of( index )
        elseif token_type == 6 --[[ name ]] then
            if value == "function" then
                return function_end( index )
            elseif keywords[ value ] ~= nil then
                if value == "nil" or value == "true" or value == "false" then
                    return index
                end

                sugar_error( string_format( "Unexpected '%s', expected an expression.", value ), index )
            end
        elseif token_type == 4 --[[ string ]] or token_type == 5 --[[ number ]] then
            return index
        else
            sugar_error( "Unexpected end of code, expected an expression.", index )
        end

        ::suffix_scanner::

        local next_type, next_value = sugar_types[ index + 1 ], sugar_values[ index + 1 ]
        if next_type == 7 --[[ symbol ]] then
            if next_value == "." or next_value == ":" then
                index = index + 2
                goto suffix_scanner
            elseif closing_brackets[ next_value ] ~= nil then
                index = closing_of( index + 1 )
                goto suffix_scanner
            end
        elseif next_type == 4 --[[ string ]] then
            index = index + 1
            goto suffix_scanner
        end

        return index
    end

    --- Finds the start of the suffixed expression that ends at `index`.
    ---
    ---@param index integer
    ---@return integer
    local function suffix_start( index )
        ::prefix_scanner::

        local token_type, value = sugar_types[ index ], sugar_values[ index ]

        if token_type == 7 --[[ symbol ]] and (value == ")" or value == "]" or value == "}") then
            local opening_index = closing_of( index )
            if is_prefix_end( opening_index - 1 ) then
                index = opening_index - 1
                goto prefix_scanner
            end

            return opening_index
        elseif token_type == 6 --[[ name ]] and keywords[ value ] == nil then
            local previous_value = sugar_values[ index - 1 ]
            if sugar_types[ index - 1 ] == 7 --[[ symbol ]] and (previous_value == "." or previous_value == ":") then
                index = index - 2
                goto prefix_scanner
            end

            return index
        elseif token_type == 4 --[[ string ]] then
            if is_prefix_end( index - 1 ) then
                index = index - 1
                goto prefix_scanner
            end

            return index
        elseif is_value_end( index ) then
            return index
        end

        sugar_error( string_format( "Unexpected '%s', expected an expression.", tostring( value ) ), index )
        return index
    end

    --- Checks that the token is a binary operator, `-` and `~` must not be unary.
    ---
    ---@param index integer
    ---@return integer | nil priority
    local function binary_priority( index )
        if sugar_types[ index ] ~= 7 --[[ symbol ]] and sugar_types[ index ] ~= 6 --[[ name ]] then
            return nil
        end

        local priority = binary_priorities[ sugar_values[ index ] ]
        if priority == nil or is_unary( index ) then
            return nil
        end

        return priority
    end

    --- Finds the start of the left operand of the binary operator at `index`.
    ---
    ---@param index integer
    ---@param priority integer The priority of the operator, operators with the same or higher priority continue the operand.
    ---@return integer
    local function left_operand( index, priority )
        if index == 1 then
            sugar_error( string_format( "Missing left operand of '%s'.", sugar_values[ index ] ), index )
        end

        local start_index = index - 1

        ::operand_scanner::

        start_index = suffix_start( start_index )

        while is_unary( start_index - 1 ) do
            start_index = start_index - 1
        end

        local previous_priority = binary_priority( start_index - 1 )
        if previous_priority ~= nil and previous_priority >= priority then
            start_index = start_index - 2
            goto operand_scanner
        end

        return start_index
    end

    --- Finds the end of the right operand of the operator at `index`.
    ---
    ---@param index integer
    ---@param priority integer The priority of the operator, operators with a higher priority continue the operand.
    ---@return integer
    local function right_operand( index, priority )
        ::operand_scanner::

        index = index + 1

        while unary_operators[ sugar_values[ index ] ] and sugar_types[ index ] ~= 4 --[[ string ]] do
            index = index + 1
        end

        index = suffix_end( index )

        local next_priority = binary_priority( index + 1 )
        if next_priority ~= nil and next_priority > priority then
            index = index + 1
            goto operand_scanner
        end

        return index
    end

    --- Checks that the suffixed expression is a plain lookup ( `a.b[c][1]` ), safe to evaluate twice.
    ---
    ---@param start_index integer
    ---@param end_index integer
    ---@return boolean
    local function is_plain_lookup( start_index, end_index )
        local depth = 0

        for i = start_index, end_index, 1 do
            local token_type, value = sugar_types[ i ], sugar_values[ i ]
            if token_type == 6 --[[ name ]] then
                if keywords[ value ] ~= nil then
                    return false
                end
            elseif token_type == 7 --[[ symbol ]] then
                if value == "[" then
                    depth = depth + 1
                elseif value == "]" then
                    depth = depth - 1
                elseif value ~= "." then
                    return false
                end
            elseif depth == 0 then
                return false
            end
        end

        return true
    end

    --- Plain substrings of the rewritten operators, the cheap check before tokenizing.
    ---@type string[]
    local sugar_substrings = { "//", "+=", "-=", "*=", "/=", "%=", "^=", "..=", "|=", "&=", "<<=", ">>=" }
    local sugar_substring_count = #sugar_substrings

    ---@type string[]
    local bit_substrings = { "|", "&", "<<", ">>" }
    local bit_substring_count = #bit_substrings

    --- Checks that the code may contain something to rewrite, comments and strings can give false positives.
    ---
    ---@param code string
    ---@param bit_operators boolean
    ---@return boolean
    local function has_sugar( code, bit_operators )
        for i = 1, sugar_substring_count, 1 do
            if string_find( code, sugar_substrings[ i ], 1, true ) ~= nil then
                return true
            end
        end

        if bit_operators then
            return false
        end

        for i = 1, bit_substring_count, 1 do
            if string_find( code, bit_substrings[ i ], 1, true ) ~= nil then
                return true
            end
        end

        -- `~` that is not `~=`
        local position = 1

        ::tilde_finder::

        local tilde_position = string_find( code, "~", position, true )
        if tilde_position == nil then
            return false
        elseif string_byte( code, tilde_position + 1 ) ~= 0x3D --[[ = ]] then
            return true
        end

        position = tilde_position + 2
        ---@diagnostic disable-next-line: missing-return
        goto tilde_finder
    end

    --- Bit operators that are rewritten without native bit operators.
    ---@type table<string, boolean>
    local bit_symbols = {
        [ "|" ] = true,
        [ "~" ] = true,
        [ "&" ] = true,
        [ "<<" ] = true,
        [ ">>" ] = true
    }

    --- Checks that the tokens contain something to rewrite.
    ---
    ---@param types integer[]
    ---@param values string[]
    ---@param count integer
    ---@param bit_operators boolean
    ---@return boolean
    function needs_desugar( types, values, count, bit_operators )
        for i = 1, count, 1 do
            if types[ i ] == 7 --[[ symbol ]] then
                local value = values[ i ]
                if value == "//" or (value == "=" and types[ i - 1 ] == 7 --[[ symbol ]] and compound_operators[ values[ i - 1 ] ]) or (not bit_operators and bit_symbols[ value ]) then
                    return true
                end
            end
        end

        return false
    end

    --- Rewrites compound assignments, `//` floor divisions and bit operators ( without native ones ) into plain Lua.
    ---
    --- Tokens are edited in place, so line numbers are preserved.
    ---
    ---@param types integer[]
    ---@param values string[] Edited in place.
    ---@param count integer
    ---@param name string The chunk name used in errors.
    ---@param bit_operators boolean If `false`, bit operators are rewritten into `bit` library calls.
    ---@return string
    function desugar_tokens( types, values, count, name, bit_operators )
        sugar_types, sugar_values, sugar_tokens, sugar_match = {}, {}, {}, {}
        sugar_count, sugar_name = 0, name
        sugar_all_types, sugar_all_values, sugar_all_count = types, values, count

        ---@type integer[]
        local stack, stack_size = {}, 0

        for i = 1, count, 1 do
            local token_type = types[ i ]
            if token_type ~= 1 --[[ space ]] and token_type ~= 2 --[[ newline ]] and token_type ~= 3 --[[ comment ]] then
                local value = values[ i ]

                sugar_count = sugar_count + 1
                sugar_types[ sugar_count ], sugar_values[ sugar_count ], sugar_tokens[ sugar_count ] = token_type, value, i

                if token_type == 7 --[[ symbol ]] then
                    if closing_brackets[ value ] ~= nil then
                        stack_size = stack_size + 1
                        stack[ stack_size ] = sugar_count
                    elseif value == ")" or value == "]" or value == "}" then
                        local opening_index = stack[ stack_size ]
                        if opening_index ~= nil and closing_brackets[ sugar_values[ opening_index ] ] == value then
                            sugar_match[ opening_index ], sugar_match[ sugar_count ] = sugar_count, opening_index
                            stack[ stack_size ] = nil
                            stack_size = stack_size - 1
                        end
                    end
                end
            end
        end

        ---@type table<integer, string>
        local prefixes, suffixes = {}, {}
        ---@type table<string, boolean>
        local used = {}
        local changed = false

        local index = 1
        while index <= sugar_count do
            local value = sugar_values[ index ]

            if sugar_types[ index ] == 7 --[[ symbol ]] then
                if compound_operators[ value ] and sugar_values[ index + 1 ] == "=" and sugar_tokens[ index + 1 ] == sugar_tokens[ index ] + 1 then
                    if index == 1 then
                        sugar_error( string_format( "Missing target of '%s='.", value ), index )
                    end

                    local target_end = index - 1
                    local target_start = suffix_start( target_end )

                    if target_start ~= 1 and not (is_value_end( target_start - 1 ) or statement_starts[ sugar_values[ target_start - 1 ] ]) then
                        sugar_error( string_format( "Compound assignment '%s=' must be a statement.", value ), index )
                    end

                    local target_type, target_value = sugar_types[ target_end ], sugar_values[ target_end ]
                    if not (target_value == "]" or (target_type == 6 --[[ name ]] and keywords[ target_value ] == nil and sugar_values[ target_end - 1 ] ~= ":")) then
                        sugar_error( string_format( "Cannot assign to a function call with '%s='.", value ), index )
                    end

                    local expression_last = right_operand( index + 1, 0 )

                    ---@type string
                    local target

                    -- `= ` for plain targets, `; <target> = ` for hoisted ones
                    ---@type string
                    local assignment

                    local closing = " )"

                    if is_plain_lookup( target_start, target_end ) then
                        local buffer, buffer_size = {}, 0

                        for i = sugar_tokens[ target_start ], sugar_tokens[ target_end ], 1 do
                            local token_type = types[ i ]

                            buffer_size = buffer_size + 1
                            buffer[ buffer_size ] = (token_type == 2 --[[ newline ]] or token_type == 3 --[[ comment ]]) and " " or values[ i ]
                        end

                        target = table_concat( buffer, "", 1, buffer_size )
                        assignment = "= "
                    elseif target_value == "]" then
                        local opening_index = sugar_match[ target_end ]
                        ---@cast opening_index integer

                        prefixes[ sugar_tokens[ target_start ] ] = "do local __sigil_object, __sigil_key = " .. (prefixes[ sugar_tokens[ target_start ] ] or "")
                        values[ sugar_tokens[ opening_index ] ] = ","
                        values[ sugar_tokens[ target_end ] ] = ""

                        target, closing = "__sigil_object[ __sigil_key ]", " ) end"
                        assignment = "; " .. target .. " = "
                    else
                        prefixes[ sugar_tokens[ target_start ] ] = "do local __sigil_object = " .. (prefixes[ sugar_tokens[ target_start ] ] or "")
                        values[ sugar_tokens[ target_end - 1 ] ] = ""
                        values[ sugar_tokens[ target_end ] ] = ""

                        target, closing = "__sigil_object." .. target_value, " ) end"
                        assignment = "; " .. target .. " = "
                    end

                    local function_name = binary_functions[ value ]
                    if function_name ~= nil and (value == "//" or not bit_operators) then
                        values[ sugar_tokens[ index ] ] = assignment .. function_name .. "( " .. target .. ","
                        used[ function_name ] = true
                    else
                        values[ sugar_tokens[ index ] ] = assignment .. target .. " " .. value .. " ("
                    end

                    values[ sugar_tokens[ index + 1 ] ] = ""

                    local last_token = sugar_tokens[ expression_last ]
                    suffixes[ last_token ] = closing .. (suffixes[ last_token ] or "")

                    changed = true
                    index = index + 1
                elseif value == "//" or (not bit_operators and binary_functions[ value ] ~= nil) then
                    if is_unary( index ) then
                        if value ~= "~" then
                            sugar_error( string_format( "Missing left operand of '%s'.", value ), index )
                        end

                        local last_token = sugar_tokens[ right_operand( index, UNARY_PRIORITY ) ]

                        values[ sugar_tokens[ index ] ] = "__sigil_bnot( "
                        suffixes[ last_token ] = " )" .. (suffixes[ last_token ] or "")

                        used.__sigil_bnot = true
                    else
                        local priority = binary_priorities[ value ]
                        local function_name = binary_functions[ value ]

                        local first_token = sugar_tokens[ left_operand( index, priority ) ]
                        local last_token = sugar_tokens[ right_operand( index, priority ) ]

                        prefixes[ first_token ] = function_name .. "( " .. (prefixes[ first_token ] or "")
                        suffixes[ last_token ] = " )" .. (suffixes[ last_token ] or "")
                        values[ sugar_tokens[ index ] ] = ","

                        used[ function_name ] = true
                    end

                    changed = true
                end
            end

            index = index + 1
        end

        sugar_types, sugar_values, sugar_tokens, sugar_match = empty, empty, empty, empty
        sugar_all_types, sugar_all_values = empty, empty
        sugar_count, sugar_all_count = 0, 0

        if not changed then
            return table_concat( values, "", 1, count )
        end

        ---@type string[]
        local locals, sources, local_count = {}, {}, 0

        for i = 1, #function_names, 1 do
            local function_name = function_names[ i ]
            if used[ function_name ] then
                local_count = local_count + 1
                locals[ local_count ], sources[ local_count ] = function_name, function_sources[ i ]
            end
        end

        if local_count ~= 0 then
            local declaration = "local " .. table_concat( locals, ", ", 1, local_count ) .. " = " .. table_concat( sources, ", ", 1, local_count ) .. "; "

            if types[ 1 ] == 3 --[[ comment ]] and string_byte( values[ 1 ], 1 ) == 0x23 --[[ # ]] then
                -- right after the shebang line, without adding a line
                suffixes[ 2 ] = (suffixes[ 2 ] or "") .. declaration
            else
                prefixes[ 1 ] = declaration .. (prefixes[ 1 ] or "")
            end
        end

        for i = 1, count, 1 do
            local prefix, suffix = prefixes[ i ], suffixes[ i ]
            if prefix ~= nil or suffix ~= nil then
                values[ i ] = (prefix or "") .. values[ i ] .. (suffix or "")
            end
        end

        return table_concat( values, "", 1, count )
    end

    --- Rewrites the syntax sugar in the code.
    ---
    ---@param code string
    ---@param name string The chunk name used in errors.
    ---@param bit_operators boolean If `false`, bit operators are rewritten into `bit` library calls.
    ---@return string
    function desugar_code( code, name, bit_operators )
        if not has_sugar( code, bit_operators ) then
            return code
        end

        local types, values, _, count = tokenize( code )
        if not needs_desugar( types, values, count, bit_operators ) then
            return code
        end

        return desugar_tokens( types, values, count, name, bit_operators )
    end

end


---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param code string
---@return any
local function execute( context, file, code )
    if context.sugar then
        -- runs here, so the native support of this realm decides
        code = desugar_code( code, file.name, rbit_operators )
    end

    return loadstring( code, file.name, context.sandbox )()
end

---@type table<string, boolean>
local name_conditions = {
    ifdef = true,
    ifndef = true,
    elifdef = true,
    elifndef = true
}

---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param directive_name string
---@param expression string
---@return boolean
local function evaluate( context, file, directive_name, expression )
    if name_conditions[ directive_name ] then
        local name = string_match( expression, "^([%a_][%w_]*)$" )
        if name == nil then
            file_error( string_format( "Missing <name> in #%s.", directive_name ), file )
        end

        ---@cast name string

        return is_defined( context, name ) == (directive_name == "ifdef" or directive_name == "elifdef")
    end

    if expression == "" then
        file_error( string_format( "Missing <code> in #%s.", directive_name ), file )
    end

    local types, values, _, count = tokenize( expression )
    local _, expanded_values, expanded_count = expand_list( context, file, types, values, count, true )

    local success, result = pcall( execute, context, file, "return " .. table_concat( expanded_values, "", 1, expanded_count ) )
    if not success then
        file_error( string_format( "Failed to evaluate #%s '%s': %s", directive_name, expression, tostring( result ) ), file )
    end

    return result ~= nil and result ~= false and result ~= 0
end

--- Removes `--` comments and surrounding whitespace from directive parameters.
---
---@param parameters string
---@return string
local function clean_parameters( parameters )
    if string_find( parameters, "--", 1, true ) == nil then
        return trim( parameters )
    end

    local types, values, _, count = tokenize( parameters )
    local buffer, buffer_size = {}, 0

    for i = 1, count, 1 do
        if types[ i ] ~= 3 --[[ comment ]] then
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = values[ i ]
        end
    end

    return trim( table_concat( buffer, "", 1, buffer_size ) )
end

---@class dreamwork.sigil.Condition
---@field parent boolean
---@field taken boolean
---@field else_line integer | nil
---@field line integer
---@field name string

--- Processes the code, the result is appended to the output tokens of the context.
---
---@param context dreamwork.sigil.Context
---@param code string
---@param name string
---@param file_path string | nil
local function process( context, code, name, file_path )
    local types, values, lines, count = tokenize( code, is_directive )

    ---@type dreamwork.sigil.File
    local file = {
        name = name,
        path = file_path,
        line = 1,
        code = code
    }

    local out_types, out_values = context.types, context.values
    local out_count = context.count

    local locals, globals = context.locals, sigil.globals
    local keep_comments = context.comments

    ---@type dreamwork.sigil.Condition[]
    local conditions, depth = {}, 0
    local active = true

    ---@type string[] | nil
    local compile_buffer = nil
    local compile_size, compile_line, compile_active = 0, 0, false

    ---@type string | nil
    local previous = nil

    local index = 1
    while index <= count do
        local token_type, value = types[ index ], values[ index ]

        if token_type == 8 --[[ directive ]] then
            local line = lines[ index ]
            file.line = line

            local directive_name, parameters = string_match( string_gsub( value, "\\[ \t\r]*\n", " " ), "^%s*#[ \t]*([%a_][%w_]*)(.*)$" )
            parameters = clean_parameters( parameters )

            if directive_name == "if" or directive_name == "ifdef" or directive_name == "ifndef" then
                local result = active and evaluate( context, file, directive_name, parameters )

                depth = depth + 1
                conditions[ depth ] = { parent = active, taken = result, else_line = nil, line = line, name = directive_name }
                active = result
            elseif directive_name == "elif" or directive_name == "elseif" or directive_name == "elifdef" or directive_name == "elifndef" or directive_name == "else" or directive_name == "endif" then
                local condition = conditions[ depth ]
                if condition == nil then
                    file_error( string_format( "#%s without #if.", directive_name ), file )
                end

                ---@cast condition dreamwork.sigil.Condition

                if directive_name == "endif" then
                    conditions[ depth ] = nil
                    depth = depth - 1
                    active = condition.parent
                else
                    if condition.else_line ~= nil then
                        file_error( string_format( "#%s after #else at line %d.", directive_name, condition.else_line ), file )
                    end

                    if not condition.parent or condition.taken then
                        active = false
                    elseif directive_name == "else" then
                        active = true
                    else
                        active = evaluate( context, file, directive_name, parameters )
                    end

                    if directive_name == "else" then
                        condition.else_line = line
                    end

                    condition.taken = condition.taken or active
                end
            elseif directive_name == "compile" then
                if compile_buffer ~= nil then
                    file_error( string_format( "Nested #compile, previous one at line %d.", compile_line ), file )
                end

                compile_buffer = { string_rep( "\n", line - 1 ) }
                compile_size, compile_line, compile_active = 1, line, active
            elseif directive_name == "endcompile" then
                if compile_buffer == nil then
                    file_error( "#endcompile without #compile.", file )
                end

                ---@cast compile_buffer string[]

                if compile_active then
                    local success, result = pcall( execute, context, file, table_concat( compile_buffer, "", 1, compile_size ) )
                    if not success then
                        file_error( string_format( "#compile at line %d failed: %s", compile_line, tostring( result ) ), file )
                    end

                    if result ~= nil then
                        out_count = append_code( out_types, out_values, out_count, tostring( result ) )
                    end
                end

                compile_buffer = nil
            elseif compile_buffer ~= nil then
                if active then
                    file_error( string_format( "#%s is not allowed inside #compile.", directive_name ), file )
                end
            elseif active then
                context.count = out_count

                local result = directives[ directive_name ]( context, file, parameters )

                out_count = context.count

                if result ~= nil then
                    out_count = append_code( out_types, out_values, out_count, result )
                end
            end

            local newlines = count_newlines( value )
            if newlines ~= 0 then
                out_count = out_count + 1
                out_types[ out_count ], out_values[ out_count ] = 2 --[[ newline ]], string_rep( "\n", newlines )

                if compile_buffer ~= nil then
                    compile_size = compile_size + 1
                    compile_buffer[ compile_size ] = out_values[ out_count ]
                end
            end
        elseif not active or compile_buffer ~= nil then
            -- disabled code and #compile blocks, everything up to the next directive
            local stop = index
            while stop < count and types[ stop + 1 ] ~= 8 --[[ directive ]] do
                stop = stop + 1
            end

            local newlines
            if stop < count then
                newlines = lines[ stop + 1 ] - lines[ index ]
            else
                newlines = lines[ stop ] + count_newlines( values[ stop ] ) - lines[ index ]
            end

            if compile_buffer ~= nil then
                compile_size = compile_size + 1
                compile_buffer[ compile_size ] = active and table_concat( values, "", index, stop ) or string_rep( "\n", newlines )
            end

            if newlines ~= 0 then
                out_count = out_count + 1
                out_types[ out_count ], out_values[ out_count ] = 2 --[[ newline ]], string_rep( "\n", newlines )
            end

            index = stop
        elseif token_type == 6 --[[ name ]] then
            local macro = nil
            if previous ~= "." and previous ~= ":" then
                macro = locals[ value ]
                if macro == nil then
                    macro = globals[ value ] or builtins[ value ]
                end
            end

            if macro then
                file.line = lines[ index ]

                local newlines
                index, out_count, newlines = expand_into( context, file, types, values, index, count, out_types, out_values, out_count )

                if newlines ~= 0 then
                    out_count = out_count + 1
                    out_types[ out_count ], out_values[ out_count ] = 2 --[[ newline ]], string_rep( "\n", newlines )
                end

                previous = last_significant( out_types, out_values, out_count )
            else
                out_count = out_count + 1
                out_types[ out_count ], out_values[ out_count ] = token_type, value

                previous = value
            end
        elseif token_type == 3 --[[ comment ]] and not keep_comments then
            local newlines = count_newlines( value )

            out_count = out_count + 1

            if newlines == 0 then
                out_types[ out_count ], out_values[ out_count ] = 1 --[[ space ]], " "
            else
                out_types[ out_count ], out_values[ out_count ] = 2 --[[ newline ]], string_rep( "\n", newlines )
            end
        else
            out_count = out_count + 1
            out_types[ out_count ], out_values[ out_count ] = token_type, value

            if token_type ~= 1 --[[ space ]] and token_type ~= 2 --[[ newline ]] and token_type ~= 3 --[[ comment ]] then
                previous = value
            end
        end

        index = index + 1
    end

    context.count = out_count

    if compile_buffer ~= nil then
        file.line = compile_line
        file_error( "Unterminated #compile.", file )
    end

    if depth ~= 0 then
        local condition = conditions[ depth ]
        file.line = condition.line
        file_error( string_format( "Unterminated #%s.", condition.name ), file )
    end
end

do

    ---@type table<string, boolean>
    local binary_modules = {}

    ---@param _ dreamwork.sigil.Context
    ---@param file dreamwork.sigil.File
    ---@param parameters string
    function directives.load( _, file, parameters )
        local module_name = string_match( parameters, "^['\"]?([%a_][%w_%.%-]*)['\"]?$" )
        if module_name == nil then
            file_error( "Missing <module_name> in #load.", file )
        end

        ---@cast module_name string

        if not binary_modules[ module_name ] then
            if std.loadbinary( module_name ) then
                binary_modules[ module_name ] = true
            else
                file_error( string_format( "Failed to load binary module '%s'.", module_name ), file )
            end
        end
    end

end

---@param _ dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param parameters string
function directives.global( _, file, parameters )
    local name, parameter_list, value = parse_definition( file, "global", parameters )
    if value == "" and parameter_list == nil then
        sigil.globals[ name ] = nil
    else
        sigil.globals[ name ] = parse_macro( file, name, parameter_list, value )
    end
end

---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param parameters string
directives[ "local" ] = function( context, file, parameters )
    local name, parameter_list, value = parse_definition( file, "local", parameters )
    if value == "" and parameter_list == nil then
        context.locals[ name ] = false
    else
        context.locals[ name ] = parse_macro( file, name, parameter_list, value )
    end
end

---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param parameters string
function directives.define( context, file, parameters )
    local name, parameter_list, value = parse_definition( file, "define", parameters )
    context.locals[ name ] = parse_macro( file, name, parameter_list, value )
end

---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param parameters string
function directives.undef( context, file, parameters )
    local name = string_match( parameters, "^([%a_][%w_]*)$" )
    if name == nil then
        file_error( "Missing <name> in #undef.", file )
    end

    context.locals[ name ] = false
end

--- `#pragma once` marks the file as included only once, other pragmas are ignored like in C.
---
---@param context dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param parameters string
function directives.pragma( context, file, parameters )
    local file_path = file.path
    if parameters == "once" and file_path ~= nil then
        context.once[ file_path ] = true
    end
end

do

    ---@param base_path string | nil
    ---@param file_path string
    ---@return string
    local function resolve_path( base_path, file_path )
        if base_path ~= nil and string_find( file_path, "^%.%.?/" ) ~= nil then
            file_path = (string_match( base_path, "^(.*/)" ) or "") .. file_path
        end

        local segments, segment_count = {}, 0
        local is_absolute = string_byte( file_path, 1 ) == 0x2F --[[ / ]]

        for segment in string_gmatch( file_path, "[^/\\]+" ) do
            if segment == ".." then
                if segment_count ~= 0 and segments[ segment_count ] ~= ".." then
                    segments[ segment_count ] = nil
                    segment_count = segment_count - 1
                elseif not is_absolute then
                    segment_count = segment_count + 1
                    segments[ segment_count ] = segment
                end
            elseif segment ~= "." then
                segment_count = segment_count + 1
                segments[ segment_count ] = segment
            end
        end

        return (is_absolute and "/" or "") .. table_concat( segments, "/", 1, segment_count )
    end

    --- Appends the preprocessed file to the output tokens of the context.
    ---
    ---@param context dreamwork.sigil.Context
    ---@param file dreamwork.sigil.File
    ---@param parameters string
    function directives.include( context, file, parameters )
        parameters = string_match( parameters, "^%((.*)%)$" ) or parameters

        local _, file_path, flag = string_match( parameters, "^%s*([\"'])(.-)%1%s*,?%s*(.-)%s*$" )
        if file_path == nil then
            file_path, flag = string_match( parameters, "^%s*<(.-)>%s*,?%s*(.-)%s*$" )
            if file_path == nil then
                file_path, flag = string_match( parameters, "^%s*([^%s,]+)%s*,?%s*(.-)%s*$" )
            end
        end

        if file_path == nil or file_path == "" then
            file_error( "Missing <file_path> in #include.", file )
        end

        ---@cast file_path string

        local once = flag == "once" or flag == "true"
        if not once and flag ~= "" and flag ~= "false" then
            file_error( string_format( "Invalid #include flag '%s', expected 'once'.", flag ), file )
        end

        file_path = resolve_path( file.path, file_path )

        if context.once[ file_path ] or (once and context.included[ file_path ]) then
            return
        end

        if context.including[ file_path ] then
            file_error( string_format( "Recursive #include of '%s'.", file_path ), file )
        end

        local content = context.read( file_path )
        if content == nil then
            file_error( string_format( "Failed to #include '%s', file not found.", file_path ), file )
        end

        ---@cast content string

        context.included[ file_path ] = true
        context.including[ file_path ] = true

        process( context, content, file_path, file_path )

        context.including[ file_path ] = nil
    end

end

---@param level string
---@return dreamwork.sigil.Directive
local function notice( level )
    ---@param context dreamwork.sigil.Context
    ---@param file dreamwork.sigil.File
    ---@param parameters string
    return function( context, file, parameters )
        local logger = context.logger
        if logger then
            logger[ level ]( logger, "%s:%d: %s", file.name, file.line, parameters )
        end
    end
end

directives.info = notice( "info" )
directives.warn = notice( "warn" )
directives.warning = directives.warn
directives.debug = notice( "debug" )

---@param _ dreamwork.sigil.Context
---@param file dreamwork.sigil.File
---@param parameters string
function directives.error( _, file, parameters )
    file_error( parameters == "" and "#error" or parameters, file )
end

---@param file_path string
---@return string | nil content
local function read_file( file_path )
    if vfs_isFile( file_path ) then
        return vfs_readFile( file_path )
    end

    return nil
end

--- Checks that the code has a line starting with `#<directive>`, comments and strings can give false positives.
---
---@param code string
---@return boolean
local function has_directives( code )
    local position = 1

    ::directive_finder::

    local hash_position = string_find( code, "#", position, true )
    if hash_position == nil then
        return false
    end

    local line_start = hash_position - 1
    local byte = string_byte( code, line_start )

    while byte == 0x20 --[[ space ]] or byte == 0x09 --[[ \t ]] do
        line_start = line_start - 1
        byte = string_byte( code, line_start )
    end

    if byte == nil or byte == 0x0A --[[ \n ]] then
        local directive_name = string_match( code, "^[ \t]*([%a_][%w_]*)", hash_position + 1 )
        if directive_name ~= nil and is_directive( directive_name ) then
            return true
        end
    end

    position = hash_position + 1
    ---@diagnostic disable-next-line: missing-return
    goto directive_finder
end

--- Names of the visible macros checked with plain search, more of them are not checked at all.
local MACRO_SEARCH_LIMIT = 32

--- Checks that the code may use a macro, comments, strings and longer names can give false positives.
---
---@param context dreamwork.sigil.Context
---@param code string
---@return boolean
local function has_macros( context, code )
    local locals, checked = context.locals, 0

    for name, macro in raw_pairs( locals ) do
        if macro then
            checked = checked + 1

            if checked > MACRO_SEARCH_LIMIT or string_find( code, name, 1, true ) ~= nil then
                return true
            end
        end
    end

    for name in raw_pairs( sigil.globals ) do
        if locals[ name ] == nil then
            checked = checked + 1

            if checked > MACRO_SEARCH_LIMIT or string_find( code, name, 1, true ) ~= nil then
                return true
            end
        end
    end

    return string_find( code, "__LINE__", 1, true ) ~= nil or string_find( code, "__FILE__", 1, true ) ~= nil
end

local default_env = sigil.environment( lua_realm )

---@type dreamwork.sigil.Options
local default_options = {
    env = default_env,
    read = read_file,
    bit_operators = rbit_operators
}

--- [SHARED AND MENU]
---
--- Preprocesses lua code, executing directives and substituting variables.
---
---@param code string The lua code to preprocess.
---@param options dreamwork.sigil.Options? The preprocessor options.
---@return string result The preprocessed lua code.
function sigil.preprocess( code, options )
    ---@type table
    local environment

    ---@type dreamwork.std.console.Logger
    local logger

    ---@type boolean
    local comments

    ---@type boolean
    local sugar

    ---@type boolean
    local bit_operators

    if options == nil then
        options = default_options
        environment = default_env
        comments = true
        sugar = true
        bit_operators = rbit_operators
    else
        environment = options.env or default_env
        logger = options.logger
        comments = options.comments ~= false
        sugar = options.sugar ~= false

        bit_operators = options.bit_operators
        if bit_operators == nil then
            bit_operators = rbit_operators
        end
    end

    if logger == nil then
        logger = dreamwork.Logger or false
    end

    ---@type dreamwork.sigil.Context
    local context = {
        locals = {},
        env = environment,
        read = options.read or read_file,
        logger = logger,
        comments = comments,
        sugar = sugar,
        bit_operators = bit_operators,
        hide = {},
        included = {},
        including = {},
        once = {},
        types = {},
        values = {},
        count = 0
    }

    local defines = options.defines
    if defines ~= nil then
        for name, value in raw_pairs( defines ) do
            context.locals[ name ] = make_macro( name, nil, tostring( value ) )
        end
    end

    local name = options.name or options.path or "sigil"

    -- nothing to process: only the syntax sugar is left
    if comments and not has_directives( code ) and not has_macros( context, code ) then
        if sugar then
            return desugar_code( code, name, bit_operators )
        end

        return code
    end

    context.sandbox = setmetatable(
        {
            ---@param macro_name string
            ---@param value any
            define = function( macro_name, value )
                context.locals[ macro_name ] = make_macro( macro_name, nil, value == nil and "" or tostring( value ) )
            end,

            ---@param macro_name string
            undef = function( macro_name )
                context.locals[ macro_name ] = false
            end,

            ---@param macro_name string
            ---@return boolean
            defined = function( macro_name )
                return is_defined( context, macro_name )
            end
        },
        {
            __index = environment,
        }
    )

    local file_path = options.path
    if file_path ~= nil then
        context.included[ file_path ] = true
        context.including[ file_path ] = true
    end

    -- a failed expansion of the previous call leaves its frames
    frame_depth = 0

    process( context, code, name, file_path )

    local types, values, count = context.types, context.values, context.count

    if sugar and needs_desugar( types, values, count, bit_operators ) then
        return desugar_tokens( types, values, count, name, bit_operators )
    end

    return table_concat( values, "", 1, count )
end
