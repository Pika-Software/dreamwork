---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug
local debug_fempty = debug.fempty
local debug_getmetatable = debug.getmetatable

local raw = std.raw
local raw_get = raw.get
local raw_tonumber = raw.tonumber
local raw_type = raw.type

local math = std.math

local string = std.string
local string_format = string.format

local coroutine = std.coroutine

local ffi = std.jit.ffi

local error = std.error
local setmetatable = std.setmetatable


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

        local fn, err_msg = compiler( lua_code, chunk_name or "=(loadstring)", handle_error, env )
        if raw_type( fn ) == "function" then
            ---@cast fn function

            if not native_env then
                setfenv( fn, env )
            end

            return fn
        end

        ---@cast fn string | nil
        local message = err_msg or fn or "lua code compilation failed"

        -- error.lua is loaded after this function
        local CompileError = std.CompileError
        if CompileError == nil then
            error( message, 2 )
        end

        local chunk, line, reason = string.match( message, "^(.-):(%d+): (.*)$" )
        if chunk == nil then
            error( CompileError( message ), 2 )
        end

        ---@cast line string

        local failed_line = raw_tonumber( line, 10 ) or 1
        error( CompileError( reason, chunk, failed_line, CompileError.excerpt( lua_code, failed_line ) ), 2 )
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
