---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug
local debug_getmetavalue = debug.getmetavalue

local string = std.string
local string_format = string.format

local type = std.type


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
