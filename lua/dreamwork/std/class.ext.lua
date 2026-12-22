---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug
local debug_getmetatable = debug.getmetatable

local raw = std.raw
local raw_select = raw.select

local class = std.class
local isInherited = class.isInherited

local isClass = std.isClass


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
