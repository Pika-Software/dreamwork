local error = error

local dreamwork = dreamwork
local dreamwork_engine = dreamwork.engine
local dreamwork_detour = dreamwork.detour

local engine_hook = dreamwork_engine.hook
local engine_mounts = dreamwork_engine.mounts

local engine_console = dreamwork_engine.console
local console_messageColored = engine_console.messageColored

---@class dreamwork.exceptions
local dreamwork_exceptions = dreamwork.exceptions
local exceptions_hide = dreamwork_exceptions.hide
local exceptions_Stack = dreamwork_exceptions.Stack
local exceptions_report = dreamwork_exceptions.report
local exceptions_isHiddenFrame = dreamwork_exceptions.isHiddenFrame

---@class dreamwork.std
local std = dreamwork.std

---@class dreamwork.std.dns
local dns = std.dns

---@class dreamwork.std.http
local http = std.http

local raw = std.raw
local raw_type = raw.type
local raw_select = raw.select

local math = std.math
local math_max = math.max

local debug = std.debug
local debug_getinfo = debug.getinfo
local debug_calledby = debug.calledby

local string = std.string
local string_sub = string.sub
local string_byte = string.byte
local string_find = string.find
local string_fnv1a = string.fnv1a
local string_match = string.match
local string_format = string.format

local coroutine = std.coroutine
local coroutine_running = coroutine.running

local pcall = std.pcall
local xpcall = std.xpcall

local unicode = std.codec.unicode

local time = std.time
local time_format = time.format
local time_elapsed = time.elapsed

local color = std.color
local color_Scheme = color.Scheme

local class = std.class

local type = std.type
local hash = std.hash
local tohex = std.tohex
local isType = std.isType
local isClass = std.isClass
local tostring = std.tostring
local represent = std.represent


local COLOR_WHITE_SMOKE = color_Scheme.white_smoke
local COLOR_SUVA_GRAY   = color_Scheme.suva_gray
local COLOR_SANDSTONE   = color_Scheme.sandstone
local COLOR_SPRAY       = color_Scheme.spray
local COLOR_MONA_LISA   = color_Scheme.mona_lisa
local COLOR_LIGHT_GRAY  = color_Scheme.light_gray
local REALM_COLOR       = color_Scheme.realm


---@type fun( error_value: any, stack_level: integer? )
local glua_error

---@type fun( stack: dreamwork.exceptions.Stack, skip: integer )
local capture_stack

do

    --- Level passed to the last `error` call, read by `capture_stack` only when
    --- the original `error` is the frame that raised the error.
    ---
    ---@type integer
    local pending_level = 1

    ---@param fn fun( value: any, stack_level: ( integer | nil ) )
    ---@param value any
    ---@param stack_level integer | nil
    dreamwork_detour.attach( function( fn, value, stack_level )
        pending_level = stack_level or 1
        return fn( value, stack_level )
    end, nil, "error" )

    glua_error = dreamwork_detour.shadow( error ) or error

    exceptions_hide(
    -- protected calls sit between two Lua frames and carry nothing useful
        pcall,
        xpcall,

        -- raisers are already skipped at the top of the stack, listed so they never show up anywhere else
        glua_error,
        raw.assert
    )

    --- Captures the call stack of an error into `stack`.
    ---
    --- The walk starts at the caller of `capture_stack` and skips leading C frames
    --- (the C function that raised the error: `error`, `assert`, `string.rep`, ...) and
    --- hidden frames (`std.error`, error handlers, ...), so the innermost frame is always
    --- the Lua code that raised the error, no matter how many handlers or tail calls sit in between.
    ---
    --- Then `skip` more frames are skipped to honour the error level, and everything from there
    --- to the bottom of the current thread is captured, except hidden frames (`pcall`, `xpcall`, ...),
    --- other C frames such as `table.sort` stay in the stack.
    ---
    ---@param stack dreamwork.exceptions.Stack
    ---@param skip integer
    function capture_stack( stack, skip )
        local level = 2

        ::frame_walker::

        local info = debug_getinfo( level, "Sf" )
        if info == nil then return end

        if info.func == glua_error then
            -- raised by a plain `error( value, level )`, so honour its level
            skip = math_max( 0, pending_level - 1 )
            pending_level = 1
        elseif not (info.what == "C" or exceptions_isHiddenFrame( info )) then
            goto level_skipper
        end

        level = level + 1
        goto frame_walker

        ::level_skipper::

        if skip > 0 then
            info = debug_getinfo( level + 1, "Sf" )

            if info ~= nil then
                level = level + 1

                if not exceptions_isHiddenFrame( info ) then
                    skip = skip - 1
                end

                goto level_skipper
            end
        end

        stack:capture( level )
        stack:filter( exceptions_isHiddenFrame )
    end

end

--- [SHARED AND MENU]
---
--- The base error object used throughout `dreamwork`.
---
--- An `Error` wraps a `dreamwork.exceptions.Stack` of call frames captured
--- at (or before) the point the error was raised, and provides helpers to
--- turn that stack into a human-readable string (`toString`/`__tostring`)
--- or print it directly to the console with colors (`display`).
---
--- ```lua
--- local err = std.Error( "disk full" )
---
--- err:capture()
--- print( tostring( err ) ) -- disk full
--- err:display()
--- ```
---
---@class dreamwork.std.Error : dreamwork.std.Object
---@field __class dreamwork.std.ErrorClass
---@field stack dreamwork.exceptions.Stack | nil The captured call stack this error carries.
---@field message string | nil The error message to display. Defaults to `"unknown error"` if omitted.
---@field protected __message fun( self: dreamwork.std.Error, error_message: ( string | nil ) ): string
---@field protected __head fun( self: dreamwork.std.Error, frame: ( dreamwork.exceptions.StackLevel | nil ) )
---@field protected __frame fun( self: dreamwork.std.Error, frame: dreamwork.exceptions.StackLevel )
---@field protected __tail fun( self: dreamwork.std.Error )
---@operator concat( any ): string
local Error = std.Error and std.Error.__base or class.base( "Error", false, nil )

---@param message string | nil
---@protected
function Error:__init( message )
    self.message = message
end

---@return integer size
---@protected
function Error:__len()
    local stack = self.stack
    if stack == nil then
        return 0
    end

    return stack.size
end

---@return string
---@protected
function Error:__tostring()
    local error_message = self.message

    local message_fn = self.__message
    if message_fn ~= nil then
        return message_fn( self, error_message )
    elseif error_message == nil then
        return "unknown error"
    end

    return error_message
end

---@return string
---@protected
function Error:__represent()
    return string_format( "%s: %p [%s]", type( self ), self, self.message )
end

---@return string
---@protected
function Error:__concat( other )
    return tostring( self ) .. tostring( other )
end

---@return integer hash
---@protected
function Error:__hash()
    local stack = self.stack
    if stack ~= nil then
        local frame = stack:peek()
        if frame ~= nil then
            return string_fnv1a( type( self ) .. "\0" .. tostring( self ) .. "\0" .. (frame.source or "=[C]") .. ":" .. (frame.currentline or -1) )
        end
    end

    return string_fnv1a( type( self ) .. "\0" .. tostring( self ) )
end

--- [SHARED AND MENU]
---
--- Checks whether the error's stack has no captured frames.
---
---@return boolean is_empty Returns `true` if no frames have been captured, otherwise `false`.
---@nodiscard
function Error:isEmpty()
    local stack = self.stack
    if stack == nil then
        return true
    end

    return stack.size == 0
end

--- [SHARED AND MENU]
---
--- Removes all entries from the stack, leaving it empty.
---
function Error:reset()
    self.stack = nil
end

--- [SHARED AND MENU]
---
--- Captures the call stack of the calling function into the error, replacing the previous one.
---
--- Hidden frames are left out, the same way `std.error` captures them.
---
---@param stack_level integer? The level of the first captured frame, `1` (the caller) by default.
function Error:capture( stack_level )
    local stack = exceptions_Stack()
    self.stack = stack
    capture_stack( stack, math_max( 0, (stack_level or 1) - 1 ) )
end

do

    local realm_name = unicode.capitalize( std.lua.realm )

    --- Returns what the function was loaded from, read from its raw chunk name,
    --- the normalized `/game/...` path of a frame no longer has the addon or gamemode folder.
    ---
    ---@param func function | nil
    ---@return string | nil kind `"package"`, `"addon"`, `"gamemode"`, `"workshop"` or `"game"`.
    ---@return string | nil name
    local function get_origin( func )
        if func == nil then
            return nil, nil
        end

        local source = debug.getfsource( func )
        if source == nil then
            return nil, nil
        end

        local name = string_match( source, "^@/packages/([^/]+/[^/]+)/", 1 )
        if name ~= nil then
            return "package", name
        end

        name = string_match( source, "^@addons/([^/]+)/", 1 )
        if name ~= nil then
            return "addon", name
        end

        name = string_match( source, "^@gamemodes/([^/]+)/", 1 )
        if name ~= nil then
            return "gamemode", name
        end

        local relative_path = string_match( source, "^@(lua/.+)$", 1 )
        if relative_path == nil then
            return nil, nil
        end

        -- files of workshop addons are merged into 'lua/', `vfs` is loaded after this file
        local vfs = dreamwork.vfs
        if vfs ~= nil then
            local vfs_isFile = vfs.isFile
            local addon_list = engine_mounts.AddonList

            for index = 1, engine_mounts.AddonCount, 1 do
                local addon_info = addon_list[ index ]
                if vfs_isFile( "/addons/" .. addon_info.folder .. "/" .. relative_path ) then
                    return "workshop", string_format( "%s [%s]", addon_info.title, addon_info.wsid )
                end
            end
        end

        return "game", "garrysmod"
    end

    --- [SHARED AND MENU]
    ---
    --- Prints the error and its captured call stack directly to the console
    --- using `engine.consoleMessageColored`, with colored segments for the
    --- realm, error type, message, source locations and function references.
    ---
    --- This is a display-only counterpart to `toString`: it writes straight to
    --- the console instead of building and returning a string.
    ---
    function Error:display()
        console_messageColored( time_format( "\n┌─ #" .. tohex( self, 8 ) .. " ─> {hours}:{minutes}:{seconds}.{milliseconds} ({day}-{month}-{year})\n" ), COLOR_SUVA_GRAY )

        console_messageColored( "[", COLOR_WHITE_SMOKE )
        console_messageColored( realm_name, REALM_COLOR )
        console_messageColored( "/", COLOR_SUVA_GRAY )
        console_messageColored( type( self ), COLOR_MONA_LISA )
        console_messageColored( "] ", COLOR_WHITE_SMOKE )

        console_messageColored( tostring( self ) .. "\n", COLOR_MONA_LISA )

        local stack = self.stack
        if stack == nil then
            local head_fn = self.__head
            if head_fn ~= nil then
                head_fn( self, nil )
            end

            return
        end

        local stack_size = stack.size

        local top_frame = stack:peek()
        if top_frame ~= nil then
            ---@type string | nil
            local file_path = top_frame.source

            ---@type function | nil
            local func = top_frame.func
            if func ~= nil and file_path == nil then
                file_path = debug.getfsource( func )
            end

            console_messageColored( "  thrown at ", COLOR_SUVA_GRAY )
            console_messageColored( file_path or "=[C]", COLOR_SANDSTONE )

            console_messageColored( ":", COLOR_SUVA_GRAY )

            console_messageColored( tostring( top_frame.currentline or -1 ), COLOR_SPRAY )
            console_messageColored( "\n", COLOR_SUVA_GRAY )

            local origin_kind, origin_name = get_origin( func )
            if origin_kind ~= nil then
                console_messageColored( "         by ", COLOR_SUVA_GRAY )
                console_messageColored( origin_kind .. " ", COLOR_LIGHT_GRAY )
                console_messageColored( origin_name .. "\n", COLOR_SANDSTONE )
            end

            console_messageColored( "         in ", COLOR_SUVA_GRAY )

            local thread = top_frame.thread
            if thread == nil then
                console_messageColored( "main\n", COLOR_LIGHT_GRAY )
            else
                console_messageColored( represent( thread ) .. "\n", COLOR_SPRAY )
            end
        end

        local head_fn = self.__head
        if head_fn ~= nil then
            head_fn( self, top_frame )
        end

        if stack_size > 0 then
            console_messageColored( "\n  Call stack:\n", COLOR_SUVA_GRAY )
        end

        for index = 1, stack_size, 1 do
            console_messageColored( "  " .. index, COLOR_SANDSTONE )

            ---@type dreamwork.exceptions.StackLevel
            local frame = stack[ (stack_size - index) + 1 ]

            ---@type string | nil
            local name = frame.name

            ---@type string | nil
            local file_path = frame.source

            ---@type function | nil
            local func = frame.func
            if func ~= nil and file_path == nil then
                file_path = debug.getfsource( func )
            end

            console_messageColored( ". ", COLOR_SUVA_GRAY )

            if name == nil then
                console_messageColored( "<unknown>", COLOR_LIGHT_GRAY )
            else
                console_messageColored( name, COLOR_WHITE_SMOKE )
            end

            console_messageColored( " [", COLOR_SUVA_GRAY )

            if func == nil then
                console_messageColored( "=[C]", COLOR_SPRAY )
            else
                console_messageColored( tostring( func ), COLOR_SPRAY )
            end

            console_messageColored( "]:\n     file: ", COLOR_SUVA_GRAY )
            console_messageColored( file_path or "=[C]", COLOR_SANDSTONE )

            console_messageColored( ":", COLOR_SUVA_GRAY )
            console_messageColored( tostring( frame.currentline or -1 ) .. "\n", COLOR_SPRAY )

            console_messageColored( "     thread: ", COLOR_SUVA_GRAY )

            local thread = frame.thread
            if thread == nil then
                console_messageColored( "main\n", COLOR_LIGHT_GRAY )
            else
                console_messageColored( string_format( "%p\n", thread ), COLOR_SPRAY )
            end

            local frame_fn = self.__frame
            if frame_fn ~= nil then
                frame_fn( self, frame )
            end
        end

        local tail_fn = self.__tail
        if tail_fn ~= nil then
            tail_fn( self )
        end

        console_messageColored( "\n", COLOR_WHITE_SMOKE )
    end

end

--- [SHARED AND MENU]
---
--- The class used to create new `Error` instances.
---
--- ```lua
--- local err = std.Error( "disk full" )
--- err:capture()
--- ```
---
---@class dreamwork.std.ErrorClass : dreamwork.std.Error, dreamwork.std.Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `Error`.
---@field __base dreamwork.std.Error
---@overload fun( message: ( string | nil ) ): dreamwork.std.Error
local ErrorClass = std.Error or class.create( Error )
std.Error = ErrorClass


--- [SHARED AND MENU]
---
--- Returns whether the given value is an error.
---
---@param value any
---@return boolean is_error
---@nodiscard
local function isError( value )
    return isType( value, ErrorClass )
end

std.Error.is     = isError

--- [SHARED AND MENU]
---
--- The parent of errors that can show the code they come from.
---
--- `display` prints the code around the failed line, painted in red, when `developer` is not `0`.
--- The code is passed already cut down to these lines ( see `CodeError.excerpt` ),
--- without it the file of the frame that raised the error is read, and without a readable file the code is skipped.
---
--- ```lua
--- local lua_code, line_index = std.CodeError.excerpt( code, 12 )
--- local err = std.CodeError( "something went wrong", lua_code, line_index, 12 )
---
--- std.error( err )
--- ```
---
---@class dreamwork.std.CodeError : dreamwork.std.Error
---@field __class dreamwork.std.CodeErrorClass
---@field __parent dreamwork.std.Error
---@field lua_code string | nil The code around the failed line, not the entire chunk.
---@field line_index integer | nil The failed line in `lua_code`, `1` is its first line.
---@field line integer | nil The failed line in the chunk, the shown lines are numbered from it.
local CodeError = class.base( "CodeError", false, ErrorClass )

---@param message string | nil
---@param lua_code string | nil
---@param line_index integer | nil
---@param line integer | nil
---@protected
function CodeError:__init( message, lua_code, line_index, line )
    self.message = message
    self.lua_code = lua_code
    self.line_index = line_index
    self.line = line
end

--- [SHARED AND MENU]
---
--- The class used to create new `CodeError` instances.
---
--- ```lua
--- local lua_code, line_index = std.CodeError.excerpt( code, 12 )
--- std.error( std.CodeError( "something went wrong", lua_code, line_index, 12 ) )
--- ```
---
---@class dreamwork.std.CodeErrorClass : dreamwork.std.CodeError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.CodeError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( message: ( string | nil ), lua_code: ( string | nil ), line_index: ( integer | nil ), line: ( integer | nil ) ): dreamwork.std.CodeError
local CodeErrorClass = class.create( CodeError )
std.CodeError = CodeErrorClass

do

    local string_subLines = string.subLines

    --- [SHARED AND MENU]
    ---
    --- Cuts the failed line with one line above and below out of the code, for `CodeError` and its children.
    ---
    ---@param lua_code string The entire code.
    ---@param line integer The failed line in the code.
    ---@return string lua_code The failed line with the lines around it.
    ---@return integer line_index The failed line in the returned code.
    ---@nodiscard
    local function excerpt( lua_code, line )
        local first_line = math_max( 1, line - 1 )
        return string_subLines( lua_code, first_line, line + 1 ), line - first_line + 1
    end

    CodeErrorClass.excerpt = excerpt

    --- Reads the code around the line of the frame that raised the error.
    ---
    ---@param error_object dreamwork.std.CodeError
    ---@return string | nil lua_code
    ---@return integer | nil line_index
    ---@return integer | nil line
    local function read_frame_code( error_object )
        local stack = error_object.stack
        if stack == nil then
            return nil, nil, nil
        end

        local frame = stack:peek()
        if frame == nil then
            return nil, nil, nil
        end

        local source, line = frame.source, frame.currentline
        if source == nil or line == nil or line < 1 then
            return nil, nil, nil
        end

        -- `vfs` is loaded after this file
        local vfs = dreamwork.vfs
        if vfs == nil or not vfs.isFile( source ) then
            return nil, nil, nil
        end

        -- display runs inside error handlers, a failed read must not raise a second error
        local success, content = pcall( vfs.readFile, source, true )
        if not success or raw_type( content ) ~= "string" then
            return nil, nil, nil
        end

        local lua_code, line_index = excerpt( content, line )
        return lua_code, line_index, line
    end

    --- [SHARED AND MENU]
    ---
    --- Returns the lines of `lua_code`, numbered from `line` when it is known, otherwise from `1`.
    ---
    --- Without `lua_code`, the code is read from the file of the frame that raised the error and kept for later calls.
    ---
    ---@return dreamwork.std.CodeError.Line[] lines The lines in order, empty without code.
    ---@return integer line_count The line count, `0` without code.
    ---@nodiscard
    function CodeError:snippet()
        ---@type dreamwork.std.CodeError.Line[]
        local lines, line_count = {}, 0

        local lua_code, line_index, line = self.lua_code, self.line_index, self.line
        if lua_code == nil then
            lua_code, line_index, line = read_frame_code( self )
            if lua_code == nil then
                return lines, line_count
            end

            self.lua_code, self.line_index, self.line = lua_code, line_index, line
        end

        local first_number = 1
        if line ~= nil and line_index ~= nil then
            first_number = line - line_index + 1
        end

        local position = 1

        ::line_splitter::

        local line_end = string_find( lua_code, "\n", position, true )

        local text = string_sub( lua_code, position, (line_end or 0) - 1 )
        if string_byte( text, -1 ) == 0x0D --[[ \r ]] then
            text = string_sub( text, 1, -2 )
        end

        line_count = line_count + 1
        lines[ line_count ] = { number = first_number + line_count - 1, text = text, failed = line_count == line_index }

        if line_end ~= nil then
            position = line_end + 1
            goto line_splitter
        end

        return lines, line_count
    end

end

---@protected
function CodeError:__head()
    if not dreamwork.DEBUG then return end

    local lines, line_count = self:snippet()
    if line_count == 0 then return end

    console_messageColored( "\n  Lua code:\n", COLOR_SUVA_GRAY )

    local number_format = "%" .. #tostring( lines[ line_count ].number ) .. "d"

    for index = 1, line_count, 1 do
        local line = lines[ index ]

        if line.failed then
            console_messageColored( "  > ", COLOR_MONA_LISA )
            console_messageColored( string_format( number_format, line.number ), COLOR_MONA_LISA )
            console_messageColored( " | ", COLOR_SUVA_GRAY )
            console_messageColored( line.text .. "\n", COLOR_MONA_LISA )
        else
            console_messageColored( "    " .. string_format( number_format, line.number ), COLOR_SANDSTONE )
            console_messageColored( " | ", COLOR_SUVA_GRAY )
            console_messageColored( line.text .. "\n", COLOR_LIGHT_GRAY )
        end
    end
end

--- [SHARED AND MENU]
---
--- An error raised when Lua code fails to compile, `std.loadstring` and `std.loadfile` raise it.
---
--- ```lua
--- local lua_code, line_index = std.CodeError.excerpt( code, 12 )
--- local err = std.CompileError( "'=' expected near '<eof>'", "init.lua", 12, lua_code, line_index )
---
--- print( tostring( err ) ) -- init.lua:12: '=' expected near '<eof>'
--- std.error( err )
--- ```
---
---@class dreamwork.std.CompileError : dreamwork.std.CodeError
---@field __class dreamwork.std.CompileErrorClass
---@field __parent dreamwork.std.CodeError
---@field message string | nil The reason the code failed to compile.
---@field chunk_name string | nil The name of the chunk that failed to compile.
local CompileError = class.base( "CompileError", false, CodeErrorClass )

---@param message string | nil
---@param chunk_name string | nil
---@param line integer | nil
---@param lua_code string | nil
---@param line_index integer | nil
---@protected
function CompileError:__init( message, chunk_name, line, lua_code, line_index )
    CodeError.__init( self, message, lua_code, line_index, line )
    self.chunk_name = chunk_name
end

---@param error_message string | nil
---@return string
---@protected
function CompileError:__message( error_message )
    if error_message == nil then
        error_message = "unknown error"
    end

    local chunk_name = self.chunk_name
    if chunk_name == nil then
        return error_message
    end

    local line = self.line
    if line == nil then
        return string_format( "%s: %s", chunk_name, error_message )
    end

    return string_format( "%s:%d: %s", chunk_name, line, error_message )
end

--- [SHARED AND MENU]
---
--- The class used to create new `CompileError` instances.
---
--- ```lua
--- local err = std.CompileError( "'=' expected near '<eof>'", "init.lua", 12 )
--- std.error( err )
--- ```
---
---@class dreamwork.std.CompileErrorClass : dreamwork.std.CompileError, dreamwork.std.CodeErrorClass
---@field __base dreamwork.std.CompileError
---@field __parent dreamwork.std.CodeErrorClass
---@overload fun( message: ( string | nil ), chunk_name: ( string | nil ), line: ( integer | nil ), lua_code: ( string | nil ), line_index: ( integer | nil ) ): dreamwork.std.CompileError
std.CompileError        = class.create( CompileError )

--- [SHARED AND MENU]
---
--- An error raised for generic runtime failures that don't fall into
--- any more specific error category.
---
--- `display` shows the code around the line that raised it, read from its file.
---
--- ```lua
--- local err = std.RuntimeError( "future was cancelled" )
---
--- print( tostring( err ) ) -- future was cancelled
--- std.error( err )
--- ```
---
---@class dreamwork.std.RuntimeError : dreamwork.std.CodeError
---@field __class dreamwork.std.RuntimeErrorClass
---@field __parent dreamwork.std.CodeError
---@field message string | nil The error message to display.
local RuntimeError      = class.base( "RuntimeError", false, CodeErrorClass )

--- [SHARED AND MENU]
---
--- The class used to create new `RuntimeError` instances.
---
--- ```lua
--- local err = std.RuntimeError( "future was cancelled" )
--- std.error( err )
--- ```
---
---@class dreamwork.std.RuntimeErrorClass : dreamwork.std.RuntimeError, dreamwork.std.CodeErrorClass
---@field __base dreamwork.std.RuntimeError
---@field __parent dreamwork.std.CodeErrorClass
---@overload fun( message: ( string | nil ) ): dreamwork.std.RuntimeError
local RuntimeErrorClass = class.create( RuntimeError )
std.RuntimeError        = RuntimeErrorClass

--- [SHARED AND MENU]
---
--- Converts any error value into an `Error` and captures its call stack if it has none yet.
---
--- Can be passed to `xpcall` directly as a message handler.
---
---@param error_value any The error value to convert.
---@param error_class dreamwork.std.ErrorClass? The class used to wrap values that are not errors, called with the message only. Defaults to `RuntimeError`.
---@return dreamwork.std.Error error_object
---@nodiscard
local function to_error( error_value, error_class )
    ---@type dreamwork.std.Error
    local error_object

    if error_class == nil then
        ---@diagnostic disable-next-line: cast-local-type
        error_class = RuntimeErrorClass
    end

    if isError( error_value ) then
        ---@cast error_value dreamwork.std.Error
        error_object = error_value

        if not error_object:isEmpty() then
            return error_object
        end
    elseif error_value == nil then
        error_object = error_class( "unknown error" )
    elseif raw_type( error_value ) == "string" then
        ---@cast error_value string
        error_object = error_class( string_match( error_value, "^[^\n]-:%d+: (.*)$" ) or error_value )
    else
        error_object = error_class( tostring( error_value ) )
    end

    local stack = exceptions_Stack()
    error_object.stack = stack
    capture_stack( stack, 0 )

    return error_object
end

std.toError = to_error

do

    -- below gmod specific error output function, that get message/value from engine and return new message (possibly can be string only)
    local function engine_error_handler( error_value )
        if error_value == dreamwork_exceptions.Sentinel then
            return error_value
        end

        local result = exceptions_report( to_error( error_value ) )
        if raw_type( result ) == "string" then
            return result
        end

        return tostring( error_value )
    end

    exceptions_hide( engine_error_handler )
    std._R[ 1 ] = engine_error_handler

end

do

    --- Seconds an error stays quiet after it was displayed.
    local COOLDOWN = 5

    --- Errors remembered before everything is forgotten.
    local MAX_ERRORS = 256

    ---@type table<integer, number>
    local shown_at = {}

    ---@type table<integer, integer>
    local repeat_counts = {}

    local error_count = 0

    --- [SHARED AND MENU]
    ---
    --- Decides whether the error should be displayed, repeats of the same error ( see `std.hash` )
    --- are hidden for 5 seconds after it was displayed.
    ---
    ---@param error_object dreamwork.std.Error The error to check.
    ---@param current_time number? The current time in seconds, `std.time.elapsed()` by default.
    ---@return boolean show `true` if the error should be displayed.
    ---@return integer repeats The number of hidden repeats since the error was displayed last time.
    function dreamwork_exceptions.throttle( error_object, current_time )
        if current_time == nil then
            current_time = time_elapsed()
        end

        local error_hash = hash( error_object )

        local last_shown = shown_at[ error_hash ]
        if last_shown == nil then
            if error_count == MAX_ERRORS then
                shown_at, repeat_counts, error_count = {}, {}, 0
            end

            error_count = error_count + 1
            repeat_counts[ error_hash ] = 0
            shown_at[ error_hash ] = current_time
            return true, 0
        end

        local repeats = repeat_counts[ error_hash ]

        if (current_time - last_shown) < COOLDOWN then
            repeats = repeats + 1
            repeat_counts[ error_hash ] = repeats
            return false, repeats
        end

        shown_at[ error_hash ] = current_time
        repeat_counts[ error_hash ] = 0
        return true, repeats
    end

end

do

    local exceptions_tostring = dreamwork_exceptions.tostring
    local exceptions_throttle = dreamwork_exceptions.throttle

    local realm_name = unicode.capitalize( std.lua.realm )

    ---@param error_value any
    local function display_error( error_value )
        if not isError( error_value ) then
            error_value = to_error( error_value )
        end

        ---@cast error_value dreamwork.std.Error

        if exceptions_throttle( error_value ) then
            error_value:display()
            return
        end

        -- the same line every time, so the game console collapses repeats into one line with a counter
        console_messageColored( string_format( "[%s/%s #%s] repeated: %s\n", realm_name, type( error_value ), tohex( error_value, 8 ), tostring( error_value ) ), COLOR_SUVA_GRAY )
    end

    exceptions_hide( display_error )

    engine_hook.catch( "dreamwork.error.report", "error.display.console", function( error_value )
        -- this runs inside error handlers, where a second error would replace the original one,
        -- so the conversion is protected as well, not only the display
        local success, display_failure = pcall( display_error, error_value )
        if not success then
            raw.print( "[dreamwork] failed to display an error: " .. exceptions_tostring( display_failure ) )
            raw.print( "[dreamwork] original error: " .. exceptions_tostring( error_value ) )
        end

        return dreamwork_exceptions.Sentinel
    end, 1000 )

end

--- [SHARED AND MENU]
---
--- `xpcall` message handler for errors that are going to be rethrown.
---
--- Works like `toError`, but values that are neither errors nor strings
--- (signals like `ACTION_CANCEL`) are returned as is, so rethrowing them keeps their identity,
--- the same way `std.error` throws them.
---
---@param error_value any The error value to handle.
---@return dreamwork.std.Error | any error_object
---@nodiscard
function dreamwork_exceptions.catch( error_value )
    if error_value == nil or raw_type( error_value ) == "string" or isError( error_value ) then
        return to_error( error_value )
    end

    return error_value
end

--- [SHARED AND MENU]
---
--- `xpcall` message handler that converts the error into an `Error`, displays it and returns it.
---
---@param error_value any The error value to handle.
---@return dreamwork.std.Error error_object
local function error_handler( error_value )
    local error_object = to_error( error_value )
    exceptions_report( error_object )
    return error_object
end

dreamwork_exceptions.handler = error_handler

--- [SHARED AND MENU]
---
--- Calls the function in protected mode, errors are displayed and do not propagate.
---
--- Same as `xpcall( fn, dreamwork.exceptions.handler, ... )`, use it for callbacks
--- whose errors must not break the caller (hooks, timers, network receivers, ...).
---
---@param fn function The function to call.
---@param ... any The arguments to pass to the function.
---@return boolean success `true` if the function did not raise an error.
---@return any ... The function results on success, the displayed `Error` otherwise.
function dreamwork_exceptions.call( fn, ... )
    return xpcall( fn, error_handler, ... )
end

--- [SHARED AND MENU]
---
--- Converts any error value into an error of this class, see `std.toError`.
---
--- Values that already are an `Error` are returned as is, keeping their own class.
---
---@param value any The error value to convert.
---@return dreamwork.std.Error error_object
---@nodiscard
function Error:from( value )
    return to_error( value, self.__class )
end

--- [SHARED AND MENU]
---
--- Calls the function in protected mode, converting a raised error into an `Error`.
---
--- Unlike `pcall`, the error value is always an `Error` with the call stack of the place it was raised,
--- signals like `ACTION_CANCEL` are converted too, use `xpcall` with `dreamwork.exceptions.catch` to keep them.
---
---@param fn function The function to call.
---@param ... any The arguments to pass to the function.
---@return boolean success `true` if the function did not raise an error.
---@return any ... The function results on success, the `Error` otherwise.
function std.try( fn, ... )
    return xpcall( fn, to_error, ... )
end

local std_error
do

    --- Converts the value into an `Error` and makes sure it carries a call stack.
    ---
    --- An `Error` without frames gets the current stack, one captured in another
    --- thread (e.g. inside a resumed coroutine) gets the frames leading here added below it.
    ---
    ---@param value any
    ---@param stack_level integer | nil
    ---@return dreamwork.std.Error error_object
    local function prepare_error( value, stack_level )
        ---@type dreamwork.std.Error
        local error_object

        if isError( value ) then
            ---@cast value dreamwork.std.Error
            error_object = value
        elseif value == nil then
            error_object = RuntimeErrorClass( "unknown error" )
        elseif raw_type( value ) == "string" then
            ---@cast value string
            error_object = RuntimeErrorClass( value )
        else
            error_object = RuntimeErrorClass( tostring( value ) )
        end

        local skip = math_max( 0, (stack_level or 1) - 1 )

        local stack = error_object.stack
        if stack == nil then
            stack = exceptions_Stack()
            error_object.stack = stack
            capture_stack( stack, skip )
        elseif stack.size == 0 then
            capture_stack( stack, skip )
        elseif stack[ 1 ].thread ~= coroutine_running() then
            local outer_stack = exceptions_Stack()
            capture_stack( outer_stack, skip )

            for i = 1, stack.size, 1 do
                outer_stack:push( stack[ i ] )
            end

            error_object.stack = outer_stack
        end

        return error_object
    end

    exceptions_hide( prepare_error )

    --- [SHARED AND MENU]
    ---
    --- Displays the error with its call stack without throwing it, the current code keeps running.
    ---
    ---@param value any? The error value to display.
    ---@param stack_level integer? The stack level the error is blamed on.
    ---@return dreamwork.std.Error error_object The displayed error.
    function std.warn( value, stack_level )
        local error_object = prepare_error( value, stack_level )
        exceptions_report( error_object )
        return error_object
    end

    --- [SHARED AND MENU]
    ---
    --- Throws an error with the specified message and level.
    ---
    --- An `Error` that already has a call stack is rethrown as is; if it was captured in another
    --- thread (e.g. inside a resumed coroutine) the frames leading here are added below it.
    --- Call `Error:reset` before throwing the same object again to capture a fresh stack.
    ---
    --- Values that are neither errors nor strings (signals like `ACTION_CANCEL`) are thrown as is
    --- inside protected calls and coroutines, so they keep their identity.
    ---
    ---@param value any? The error value to throw.
    ---@param stack_level integer? The stack level to throw the error.
    function std_error( value, stack_level )
        local is_protected = coroutine_running() ~= nil or debug_calledby( 2, pcall, xpcall )

        if is_protected and not (value == nil or raw_type( value ) == "string" or isError( value )) then
            return glua_error( value, 0 )
        end

        local error_object = prepare_error( value, stack_level )

        if is_protected then
            return glua_error( error_object, 0 )
        end

        exceptions_report( error_object )
        return glua_error( dreamwork_exceptions.Sentinel, 0 )
    end

    std.error = std_error

end

--- [SHARED AND MENU]
---
--- Throws an error with a formatted message, blamed on the caller of the function that calls `errorf`.
---
--- Use `std.error( string.format( fmt, ... ), stack_level )` to pick another level.
---
---@param fmt string The error message format.
---@param ... any The error message arguments to format/interpolate.
function std.errorf( fmt, ... )
    return std_error( string_format( fmt, ... ), 2 )
end

--- [SHARED AND MENU]
---
--- Throws an error if the value is `false` or `nil`, otherwise returns all its arguments, like `assert`.
---
--- The message can be:
--- * `nil`, which throws `"assertion failed!"`;
--- * a string, formatted with the remaining arguments when there are any;
--- * an `Error`, which is thrown as is;
--- * an error class, created with the string formatted from the remaining arguments.
---
--- ```lua
--- local file = std.assert( open( path ), "cannot open '%s'", path )
--- std.assert( size >= 0, ValueError, "size must be positive, got %d", size )
--- ```
---
---@generic T
---@param value T The value to check.
---@param message ( string | dreamwork.std.Error | dreamwork.std.ErrorClass )? The error message, error object or error class.
---@param ... any The message format arguments.
---@return T value
---@return any ...
function std.assert( value, message, ... )
    if value then
        return value, message, ...
    end

    if message == nil then
        return std_error( "assertion failed!", 1 )
    elseif raw_type( message ) == "string" then
        ---@cast message string

        if raw_select( "#", ... ) == 0 then
            return std_error( message, 1 )
        end

        return std_error( string_format( message, ... ), 1 )
    elseif isClass( message ) then
        ---@cast message dreamwork.std.ErrorClass

        if raw_select( "#", ... ) == 0 then
            return std_error( message(), 1 )
        end

        return std_error( message( string_format( ... ) ), 1 )
    end

    return std_error( message, 1 )
end

exceptions_hide(
-- std functions
    to_error,
    std_error,

    std.try,
    std.warn,
    std.errorf,
    std.assert,

    -- error class methods
    Error.from,
    Error.capture,

    -- exceptions functions
    dreamwork_exceptions.call,
    dreamwork_exceptions.catch,
    error_handler
)


--- [SHARED AND MENU]
---
--- An error raised when a called feature, method, or function
--- has not been implemented yet.
---
--- ```lua
--- local err = std.NotImplementedError( "vfs is missing" )
---
--- print( tostring( err ) ) -- This feature is not implemented, because vfs is missing.
--- std.error( err )
--- ```
---
---@class dreamwork.std.NotImplementedError : dreamwork.std.Error
---@field __class dreamwork.std.NotImplementedErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The error message to display.
local NotImplementedError = class.base( "NotImplementedError", false, ErrorClass )

---@param error_message string | nil
---@return string
---@protected
function NotImplementedError:__message( error_message )
    local stack = self.stack
    if stack ~= nil then
        local top_frame = stack:peek()
        if top_frame ~= nil then
            ---@type string | nil
            local name = top_frame.name
            if name ~= nil then
                if error_message == nil then
                    return string_format( "`%s` is not implemented.", name )
                end

                return string_format( "`%s` is not implemented, because %s.", name, error_message )
            end
        end
    end

    if error_message == nil then
        return "This feature is not implemented."
    end

    return string_format( "This feature is not implemented, because %s.", error_message )
end

--- [SHARED AND MENU]
---
--- The class used to create new `NotImplementedError` instances.
---
--- ```lua
--- local err = std.NotImplementedError( "vfs is missing" )
--- std.error( err )
--- ```
---
---@class dreamwork.std.NotImplementedErrorClass : dreamwork.std.NotImplementedError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.NotImplementedError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( message: ( string | nil ) ): dreamwork.std.NotImplementedError
std.NotImplementedError = class.create( NotImplementedError )

--- [SHARED AND MENU]
---
--- An error raised during asynchronous/coroutine execution, whose
--- traceback additionally reports the thread it occurred in.
---
--- ```lua
--- local err = std.AsyncError( "thread failed" )
---
--- print( tostring( err ) ) -- thread failed
--- std.error( err )
--- ```
---
---@class dreamwork.std.AsyncError : dreamwork.std.Error
---@field __class dreamwork.std.AsyncErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The error message to display.
local AsyncError = class.base( "AsyncError", false, ErrorClass )

--- [SHARED AND MENU]
---
--- The class used to create new `AsyncError` instances.
---
--- ```lua
--- local err = std.AsyncError( "thread failed" )
--- std.error( err )
--- ```
---
---@class dreamwork.std.AsyncErrorClass : dreamwork.std.AsyncError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.AsyncError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( message: ( string | nil ) ): dreamwork.std.AsyncError
std.AsyncError = class.create( AsyncError )

--- [SHARED AND MENU]
---
--- An error raised when a value does not match the type
--- expected by an operation, function argument, or field.
---
--- ```lua
--- local err = std.TypeError( 1, 5, "string", "path", "read" )
---
--- print( tostring( err ) ) -- bad argument #1 to `read` (`string` expected, got `integer`)
--- std.error( err )
--- ```
---
---@class dreamwork.std.TypeError : dreamwork.std.Error
---@field __class dreamwork.std.TypeErrorClass
---@field __parent dreamwork.std.Error
---@field index integer
---@field value any
---@field value_name string | nil
---@field function_name string | nil
---@field expected_type string The type that was expected.
---@field received_type string The type that was actually received.
local TypeError = class.base( "TypeError", false, ErrorClass )

---@param index integer
---@param value any
---@param value_name string | nil
---@param expected_type string
---@param function_name string
---@protected
function TypeError:__init( index, value, expected_type, value_name, function_name )
    self.index = index
    self.value = value
    self.expected_type = expected_type

    self.value_name = value_name
    self.function_name = function_name or "<unknown>"

    self.received_type = type( value )
end

---@protected
function TypeError:__head()
    console_messageColored( "  value info:\n", COLOR_SUVA_GRAY )

    console_messageColored( "    index: ", COLOR_SUVA_GRAY )
    console_messageColored( self.index .. "\n", COLOR_LIGHT_GRAY )

    console_messageColored( "    type: ", COLOR_SUVA_GRAY )
    console_messageColored( "\"" .. self.received_type .. "\"\n", COLOR_SANDSTONE )

    console_messageColored( "    name: ", COLOR_SUVA_GRAY )

    local value_name = self.value_name
    if value_name == nil then
        console_messageColored( "<unknown>\n", COLOR_LIGHT_GRAY )
    else
        console_messageColored( "\"" .. value_name .. "\"\n", COLOR_SANDSTONE )
    end

    console_messageColored( "    value: ", COLOR_SUVA_GRAY )
    console_messageColored( represent( self.value ) .. "\n", COLOR_SPRAY )
end

---@return string
---@protected
function TypeError:__message()
    return string_format(
        "bad argument #%d to `%s` (`%s` expected, got `%s`)",
        self.index or 0,
        self.function_name,
        self.expected_type,
        self.received_type
    )
end

--- [SHARED AND MENU]
---
--- The class used to create new `TypeError` instances.
---
--- ```lua
--- local err = std.TypeError( 1, 5, "string", "path", "read" )
--- std.error( err )
--- ```
---
---@class dreamwork.std.TypeErrorClass : dreamwork.std.TypeError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.TypeError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( index: integer, value: any, expected_type: string, value_name: ( string | nil ), function_name: ( string | nil ) ): dreamwork.std.TypeError
std.TypeError = class.create( TypeError )

--- [SHARED AND MENU]
---
--- An error raised when a value has the correct type but is
--- otherwise invalid or out of the accepted range for an operation.
---
--- ```lua
--- local err = std.ValueError( -1, "size must be positive" )
---
--- std.error( err )
--- ```
---
---@class dreamwork.std.ValueError : dreamwork.std.Error
---@field __class dreamwork.std.ValueErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil Optional explanation of why the value is invalid.
---@field value any The invalid value.
local ValueError = class.base( "ValueError", false, ErrorClass )

---@param value any
---@param message string | nil
---@protected
function ValueError:__init( value, message )
    self.value = value
    Error.__init( self, message )
end

---@param error_message string | nil
---@return string
---@protected
function ValueError:__message( error_message )
    if self.value ~= nil then
        if error_message == nil then
            return string_format( "invalid value `%s`", represent( self.value ) )
        end

        return string_format( "invalid value `%s`: %s", represent( self.value ), error_message )
    end

    return "an invalid value was provided"
end

--- [SHARED AND MENU]
---
--- The class used to create new `ValueError` instances.
---
--- ```lua
--- local err = std.ValueError( -1, "size must be positive" )
--- std.error( err )
--- ```
---
---@class dreamwork.std.ValueErrorClass : dreamwork.std.ValueError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.ValueError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( value: any, message: ( string | nil ) ): dreamwork.std.ValueError
std.ValueError = class.create( ValueError )

--- [SHARED AND MENU]
---
--- An error raised when a read operation unexpectedly reaches
--- the end of a stream, file, or buffer before completing.
---
--- ```lua
--- local err = std.EndOfFileError( 8, 1 )
---
--- print( tostring( err ) ) -- unexpected end of data at byte 8 (expected 1 more byte)
--- std.error( err )
--- ```
---
---@class dreamwork.std.EndOfFileError : dreamwork.std.Error
---@field __class dreamwork.std.EndOfFileErrorClass
---@field __parent dreamwork.std.Error
---@field position integer | nil Byte offset at which EOF was hit.
---@field expected integer | nil Number of bytes that were expected to be read.
local EndOfFileError = class.base( "EndOfFileError", false, ErrorClass )

---@param position integer | nil
---@param expected integer | nil
---@protected
function EndOfFileError:__init( position, expected )
    self.position = position
    self.expected = expected
end

---@return string
---@protected
function EndOfFileError:__message()
    if self.position ~= nil and self.expected ~= nil then
        return string_format( "unexpected end of data at byte %d (expected %d more byte%s)",
            self.position, self.expected, self.expected == 1 and "" or "s" )
    elseif self.position ~= nil then
        return string_format( "unexpected end of data at byte %d", self.position )
    end

    return "unexpected end of data"
end

--- [SHARED AND MENU]
---
--- The class used to create new `EndOfFileError` instances.
---
--- ```lua
--- local err = std.EndOfFileError( 8, 1 )
--- std.error( err )
--- ```
---
---@class dreamwork.std.EndOfFileErrorClass : dreamwork.std.EndOfFileError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.EndOfFileError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( position: ( integer | nil ), expected: ( integer | nil ) ): dreamwork.std.EndOfFileError
std.EndOfFileError = class.create( EndOfFileError )

--- [SHARED AND MENU]
---
--- An error raised when encoded data (JSON, VDF, ...) cannot be decoded
--- because it is malformed.
---
--- ```lua
--- local err = std.DecodeError( "unterminated string", 12 )
---
--- print( tostring( err ) ) -- unterminated string at position 12
--- std.error( err )
--- ```
---
---@class dreamwork.std.DecodeError : dreamwork.std.Error
---@field __class dreamwork.std.DecodeErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The reason the data could not be decoded.
---@field position integer | nil Byte offset in the input where decoding failed.
local DecodeError = class.base( "DecodeError", false, ErrorClass )

---@param message string | nil
---@param position integer | nil
---@protected
function DecodeError:__init( message, position )
    self.message = message
    self.position = position
end

---@param error_message string | nil
---@return string
---@protected
function DecodeError:__message( error_message )
    if error_message == nil then
        error_message = "malformed data"
    end

    if self.position == nil then
        return error_message
    end

    return string_format( "%s at position %d", error_message, self.position )
end

--- [SHARED AND MENU]
---
--- The class used to create new `DecodeError` instances.
---
--- ```lua
--- local err = std.DecodeError( "unterminated string", 12 )
--- std.error( err )
--- ```
---
---@class dreamwork.std.DecodeErrorClass : dreamwork.std.DecodeError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.DecodeError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( message: ( string | nil ), position: ( integer | nil ) ): dreamwork.std.DecodeError
std.DecodeError = class.create( DecodeError )

--- [SHARED AND MENU]
---
--- An error raised when a value cannot be encoded into a data format
--- (JSON, VDF, ...) because the format cannot represent it.
---
--- ```lua
--- local err = std.EncodeError( "unable to serialize non-finite number", 1 / 0 )
---
--- print( tostring( err ) ) -- unable to serialize non-finite number
--- std.error( err )
--- ```
---
---@class dreamwork.std.EncodeError : dreamwork.std.Error
---@field __class dreamwork.std.EncodeErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The reason the value could not be encoded.
---@field value any The value that could not be encoded.
local EncodeError = class.base( "EncodeError", false, ErrorClass )

---@param message string | nil
---@param value any
---@protected
function EncodeError:__init( message, value )
    self.message = message
    self.value = value
end

---@param error_message string | nil
---@return string
---@protected
function EncodeError:__message( error_message )
    if error_message == nil then
        return string_format( "unable to encode `%s`", represent( self.value ) )
    end

    return error_message
end

--- [SHARED AND MENU]
---
--- The class used to create new `EncodeError` instances.
---
--- ```lua
--- local err = std.EncodeError( "unable to serialize non-finite number", 1 / 0 )
--- std.error( err )
--- ```
---
---@class dreamwork.std.EncodeErrorClass : dreamwork.std.EncodeError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.EncodeError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( message: ( string | nil ), value: any ): dreamwork.std.EncodeError
std.EncodeError = class.create( EncodeError )


--- [SHARED AND MENU]
---
--- An error raised when an asynchronous file system operation fails.
---
--- ```lua
--- local err = std.AsyncFileSystemError( -1 )
---
--- print( tostring( err ) ) -- reading failed, file could not be opened (bad path, not exist, etc)
--- std.error( err )
--- ```
---
---@class dreamwork.std.AsyncFileSystemError : dreamwork.std.Error
---@field __class dreamwork.std.AsyncFileSystemErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The error message to display.
---@field Messages table<integer, string> The error message lookup table.
local AsyncFileSystemError = class.base( "AsyncFileSystemError", false, ErrorClass )

do

    ---@type table<integer, string>
    local status_messages = {
        [ -16 ] = "failed, unknown error",
        [ -8 ]  = "failed, file name is not part of the file system; please try another one",
        [ -7 ]  = "failed, please retry later. (network problems, etc)",
        [ -6 ]  = "failed, read parameters are invalid for unbuffered I/O",
        [ -5 ]  = "failed, hard subsystem failure",
        [ -4 ]  = "failed, read error on file",
        [ -3 ]  = "failed, not enough memory",
        [ -2 ]  = "failed, identifier provided by caller is not recognized",
        [ -1 ]  = "failed, file could not be opened (bad path, not exist, etc)",
        [ 0 ]   = "was successfully completed",
        [ 1 ]   = "has been properly queued and awaiting for service",
        [ 2 ]   = "is being accessed",
        [ 3 ]   = "has been interrupted by caller",
        [ 4 ]   = "has not yet been queued"
    }

    AsyncFileSystemError.Messages = status_messages

    ---@param error_id integer
    ---@param is_writing boolean?
    ---@protected
    function AsyncFileSystemError:__init( error_id, is_writing )
        self.message = (is_writing and "writing " or "reading ") .. (status_messages[ error_id ] or status_messages[ -16 ])
    end

end

--- [SHARED AND MENU]
---
--- The class used to create new `AsyncFileSystemError` instances.
---
--- ```lua
--- local err = std.AsyncFileSystemError( -1, true )
--- std.error( err )
--- ```
---
---@class dreamwork.std.AsyncFileSystemErrorClass : dreamwork.std.AsyncFileSystemError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.AsyncFileSystemError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( error_id: integer, is_writing: ( boolean | nil ) ): dreamwork.std.AsyncFileSystemError
std.AsyncFileSystemError = class.create( AsyncFileSystemError )

--- [SHARED AND MENU]
---
--- An error raised when an HTTP request fails or its response has an unexpected status code.
---
--- `status` is `nil` when no response was received (connection, TLS, timeout, ...).
---
--- ```lua
--- std.http.Error( 404, "https://example.com/a" ) -- "HTTP 404 Not Found - Resource not found (url: https://example.com/a)"
--- std.http.Error( nil, "https://example.com/a", "Timeout was reached" ) -- "HTTP request failed: Timeout was reached (url: https://example.com/a)"
--- std.http.Error.Messages[ 429 ] -- "Too Many Requests - Rate limit exceeded"
--- ```
---
---@class dreamwork.std.http.Error : dreamwork.std.Error
---@field __class dreamwork.std.http.ErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The reason of the failure, or extra details about the status code.
---@field status integer | nil The response status code, `nil` if no response was received.
---@field url string | nil The URL of the request.
---@field Messages table<integer, string> The status code description lookup table.
local HTTPError = class.base( "HTTPError", false, ErrorClass )

do

    ---@type table<integer, string>
    local status_messages = {
        [ 100 ] = "Continue - Request headers received, send the body",
        [ 101 ] = "Switching Protocols - Server is switching to the protocol from the Upgrade header",
        [ 102 ] = "Processing - Request received and is still being processed (WebDAV)",
        [ 103 ] = "Early Hints - Preload hints sent before the final response",

        [ 200 ] = "OK - Request succeeded",
        [ 201 ] = "Created - Resource successfully created",
        [ 202 ] = "Accepted - Request accepted but not completed",
        [ 203 ] = "Non-Authoritative Information - Metadata comes from a third party copy",
        [ 204 ] = "No Content - No content to send for this request",
        [ 205 ] = "Reset Content - Client should reset the document view",
        [ 206 ] = "Partial Content - Only part of the resource was returned",
        [ 207 ] = "Multi-Status - Multiple status codes in the body (WebDAV)",
        [ 208 ] = "Already Reported - Members were already listed in a previous reply (WebDAV)",
        [ 226 ] = "IM Used - Instance manipulations applied to the resource",

        [ 300 ] = "Multiple Choices - Multiple options available",
        [ 301 ] = "Moved Permanently - Resource has been permanently moved",
        [ 302 ] = "Found - Resource temporarily moved",
        [ 303 ] = "See Other - See another URI using GET",
        [ 304 ] = "Not Modified - Resource not modified since last request",
        [ 305 ] = "Use Proxy - Deprecated, resource must be accessed through a proxy",
        [ 307 ] = "Temporary Redirect - Resource temporarily moved, use original method",
        [ 308 ] = "Permanent Redirect - Resource moved permanently, use original method",

        [ 400 ] = "Bad Request - Malformed syntax or invalid request",
        [ 401 ] = "Unauthorized - Authentication required",
        [ 402 ] = "Payment Required - Payment is needed to access the resource",
        [ 403 ] = "Forbidden - Server understood the request but refuses to authorize it",
        [ 404 ] = "Not Found - Resource not found",
        [ 405 ] = "Method Not Allowed - HTTP method not allowed",
        [ 406 ] = "Not Acceptable - No acceptable representation available",
        [ 407 ] = "Proxy Authentication Required - Authentication with the proxy required",
        [ 408 ] = "Request Timeout - Client took too long",
        [ 409 ] = "Conflict - Request conflicts with current state",
        [ 410 ] = "Gone - Resource permanently unavailable",
        [ 411 ] = "Length Required - Content-Length header required",
        [ 412 ] = "Precondition Failed - Request preconditions not met",
        [ 413 ] = "Content Too Large - Request body exceeds the server limit",
        [ 414 ] = "URI Too Long - Request URI exceeds the server limit",
        [ 415 ] = "Unsupported Media Type - Content type not supported",
        [ 416 ] = "Range Not Satisfiable - Requested range is outside the resource",
        [ 417 ] = "Expectation Failed - Expect header cannot be met",
        [ 418 ] = "I'm a teapot - Server refuses to brew coffee with a teapot (RFC 2324)",
        [ 421 ] = "Misdirected Request - Server cannot respond for this host",
        [ 422 ] = "Unprocessable Content - Request is well-formed but has semantic errors",
        [ 423 ] = "Locked - Resource is locked (WebDAV)",
        [ 424 ] = "Failed Dependency - A previous request failed (WebDAV)",
        [ 425 ] = "Too Early - Request might be replayed",
        [ 426 ] = "Upgrade Required - Switch to another protocol",
        [ 428 ] = "Precondition Required - Request must be conditional",
        [ 429 ] = "Too Many Requests - Rate limit exceeded",
        [ 431 ] = "Request Header Fields Too Large - Headers exceed the server limit",
        [ 451 ] = "Unavailable For Legal Reasons - Resource blocked for legal reasons",

        [ 500 ] = "Internal Server Error - Generic server error",
        [ 501 ] = "Not Implemented - Server doesn't support requested feature",
        [ 502 ] = "Bad Gateway - Invalid response from upstream server",
        [ 503 ] = "Service Unavailable - Server temporarily overloaded or down",
        [ 504 ] = "Gateway Timeout - Upstream server failed to respond in time",
        [ 505 ] = "HTTP Version Not Supported - Unsupported HTTP version",
        [ 506 ] = "Variant Also Negotiates - Server content negotiation misconfigured",
        [ 507 ] = "Insufficient Storage - Server cannot store the representation (WebDAV)",
        [ 508 ] = "Loop Detected - Infinite loop detected while processing (WebDAV)",
        [ 510 ] = "Not Extended - Further extensions to the request are required",
        [ 511 ] = "Network Authentication Required - Authentication to access the network required"
    }

    HTTPError.Messages = status_messages

    ---@param status integer | nil
    ---@param url string | nil
    ---@param message string | nil
    ---@protected
    function HTTPError:__init( status, url, message )
        self.status = status
        self.url = url
        self.message = message
    end

    ---@param error_message string | nil
    ---@return string
    ---@protected
    function HTTPError:__message( error_message )
        ---@type string
        local message

        local status = self.status
        if status == nil then
            message = "HTTP request failed: " .. (error_message or "no response received")
        else
            message = string_format( "HTTP %d %s", status, status_messages[ status ] or "Unknown Status" )
            if error_message ~= nil then
                message = message .. ": " .. error_message
            end
        end

        local url = self.url
        if url == nil then
            return message
        end

        return string_format( "%s (url: %s)", message, url )
    end

end

--- [SHARED AND MENU]
---
--- The class used to create new `http.Error` instances.
---
--- ```lua
--- local err = std.http.Error( 404, "https://example.com/a" )
--- std.error( err )
--- ```
---
---@class dreamwork.std.http.ErrorClass : dreamwork.std.http.Error, dreamwork.std.ErrorClass
---@field __base dreamwork.std.http.Error
---@field __parent dreamwork.std.ErrorClass
---@overload fun( status: ( integer | nil ), url: ( string | nil ), message: ( string | nil ) ): dreamwork.std.http.Error
http.Error = class.create( HTTPError )

--- [SHARED AND MENU]
---
--- An error raised when a DNS lookup fails.
---
--- `rcode` is the DNS response code, `nil` when the response was missing or malformed.
---
--- ```lua
--- std.dns.Error( 3, "example.test" ) -- "DNS NXDOMAIN - Name does not exist (name: example.test)"
--- std.dns.Error( nil, "example.test", "Truncated DNS response" ) -- "DNS lookup failed: Truncated DNS response (name: example.test)"
--- std.dns.Error.Messages[ 2 ] -- "SERVFAIL - Server failed to complete the request"
--- ```
---
---@class dreamwork.std.dns.Error : dreamwork.std.Error
---@field __class dreamwork.std.dns.ErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The reason of the failure, or extra details about the response code.
---@field rcode integer | nil The DNS response code, `nil` if no valid response was received.
---@field name string | nil The queried name.
---@field Messages table<integer, string> The response code description lookup table.
local DNSError = class.base( "DNSError", false, ErrorClass )

do

    ---@type table<integer, string>
    local rcode_messages = {
        [ 1 ] = "FORMERR - Server could not interpret the query",
        [ 2 ] = "SERVFAIL - Server failed to complete the request",
        [ 3 ] = "NXDOMAIN - Name does not exist",
        [ 4 ] = "NOTIMP - Server does not support the query",
        [ 5 ] = "REFUSED - Server refused the query",
        [ 6 ] = "YXDOMAIN - Name exists when it should not",
        [ 7 ] = "YXRRSET - Record set exists when it should not",
        [ 8 ] = "NXRRSET - Record set does not exist",
        [ 9 ] = "NOTAUTH - Server is not authoritative for the zone",
        [ 10 ] = "NOTZONE - Name is not within the zone"
    }

    DNSError.Messages = rcode_messages

    ---@param rcode integer | nil
    ---@param name string | nil
    ---@param message string | nil
    ---@protected
    function DNSError:__init( rcode, name, message )
        self.rcode = rcode
        self.name = name
        self.message = message
    end

    ---@param error_message string | nil
    ---@return string
    ---@protected
    function DNSError:__message( error_message )
        ---@type string
        local message

        local rcode = self.rcode
        if rcode == nil then
            message = "DNS lookup failed: " .. (error_message or "no valid response received")
        else
            message = "DNS " .. (rcode_messages[ rcode ] or string_format( "RCODE %d - Unknown response code", rcode ))
            if error_message ~= nil then
                message = message .. ": " .. error_message
            end
        end

        local name = self.name
        if name == nil then
            return message
        end

        return string_format( "%s (name: %s)", message, name )
    end

end

--- [SHARED AND MENU]
---
--- The class used to create new `dns.Error` instances.
---
--- ```lua
--- local err = std.dns.Error( 3, "example.test" )
--- std.error( err )
--- ```
---
---@class dreamwork.std.dns.ErrorClass : dreamwork.std.dns.Error, dreamwork.std.ErrorClass
---@field __base dreamwork.std.dns.Error
---@field __parent dreamwork.std.ErrorClass
---@overload fun( rcode: ( integer | nil ), name: ( string | nil ), message: ( string | nil ) ): dreamwork.std.dns.Error
dns.Error = class.create( DNSError )
