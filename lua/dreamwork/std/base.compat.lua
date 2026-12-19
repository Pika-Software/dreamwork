---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug

local raw = std.raw
local raw_type = raw.type

local error = std.error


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
