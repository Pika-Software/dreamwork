local vfs = dreamwork.vfs

---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_type = raw.type
local raw_pairs = raw.pairs
local raw_tonumber = raw.tonumber

local string = std.string
local string_match = string.match
local string_format = string.format

local futures = std.futures
local vdf = std.codec.vdf

local color_lib = std.color

local color_scheme = color_lib.Scheme

local Scheme = std.getmetatable( color_scheme ) or {}
setmetatable( color_scheme, Scheme )

---@return string
---@protected
function Scheme:__tostring()
    return string_format( "ColorScheme: %p", self )
end

local color_fromRGBA = color_lib.fromRGBA
local color_fromRGB = color_lib.fromRGB

futures.run( function( ... )
    local content = vfs.readFile( "/game/resource/ClientScheme.res" )
    if #content == 0 then return end

    local scheme = vdf.deserialize( content, false, false )

    local colors = scheme.colors
    if colors == nil then return end

    for name, color_str in raw_pairs( colors ) do
        local r, g, b, a = string_match( color_str, "^%s*(%d*)%s*(%d*)%s*(%d*)%s*(%d*)" )
        Scheme[ name ] = color_fromRGBA(
            raw_tonumber( r or 0, 10 ) or 0,
            raw_tonumber( g or 0, 10 ) or 0,
            raw_tonumber( b or 0, 10 ) or 0,
            raw_tonumber( a or 255, 10 ) or 255
        )
    end
end )

---@param name string | integer
---@protected
function Scheme:__index( name )
    local color

    if raw_type( name ) == "string" then
        ---@cast name string
        error( string_format( "color '%s' does not exists", name ), 3 )
    elseif raw_type( name ) == "number" then
        ---@cast name integer
        color = color_fromRGB( name, name, name )
    else
        error( "color name must be string or integer to resolve color.", 3 )
    end

    self[ name ] = color
    return color
end
