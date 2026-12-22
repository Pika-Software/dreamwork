---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_type = raw.type

local ffi = std.jit.ffi

local debug = std.debug
local debug_getmetatable = debug.getmetatable

local string = std.string
local string_format = string.format

local math = std.math
local math_sqrt = math.sqrt

local class = std.class

local setmetatable = std.setmetatable


--[[

    Vector4 structure:

        x, y, z, w : number

    When `std.jit.ffi` is available, vectors are `struct { double x, y, z, w; }` cdata
    objects, otherwise they are plain tables with `x`, `y`, `z` and `w` keys.

    NOTE: In FFI mode `Vector4` is used as the `ffi.metatype` metatable, LuaJIT
    forbids modifying it after vectors start being used, so all methods must be
    defined in this file and must not be added to it from other files.

    Used by mesh streams: tangents ( `w` stores the bitangent handedness ) and bone weights.

]]

--- [SHARED AND MENU]
---
--- A 4D vector object, e.g. a mesh tangent with handedness or a set of bone weights.
---
--- ```lua
--- local tangent = std.Vector4( 1, 0, 0, -1 )
--- ```
---
---@class dreamwork.std.Vector4 : dreamwork.std.Object
---@field __class dreamwork.std.Vector4Class
---@operator add( dreamwork.std.Vector4 | number ): dreamwork.std.Vector4
---@operator sub( dreamwork.std.Vector4 | number ): dreamwork.std.Vector4
---@operator mul( dreamwork.std.Vector4 | number ): dreamwork.std.Vector4
---@operator div( dreamwork.std.Vector4 | number ): dreamwork.std.Vector4
---@operator unm: dreamwork.std.Vector4
---@field x number The X coordinate.
---@field y number The Y coordinate.
---@field z number The Z coordinate.
---@field w number The W coordinate.
local Vector4 = class.base( "Vector4", false )

--- [SHARED AND MENU]
---
--- The class used to create new `Vector4` instances.
---
---@class dreamwork.std.Vector4Class : dreamwork.std.Vector4, dreamwork.std.Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `Vector4`.
---@field __base dreamwork.std.Vector4
---@overload fun( x: number?, y: number?, z: number?, w: number? ): dreamwork.std.Vector4
local Vector4Class = class.create( Vector4 )
std.Vector4 = Vector4Class

---@type fun( x: number, y: number, z: number, w: number ): dreamwork.std.Vector4
local Vector4_create

---@type fun( value: any ): is_vector4: boolean
local isVector4

if ffi == nil then

    ---@param x number
    ---@param y number
    ---@param z number
    ---@param w number
    ---@return dreamwork.std.Vector4
    function Vector4_create( x, y, z, w )
        return setmetatable( { x = x, y = y, z = z, w = w }, Vector4 )
    end

    --- [SHARED AND MENU]
    ---
    --- Returns `true` if the value is a `Vector4`.
    ---
    ---@param value any
    ---@return boolean is_vector4
    ---@nodiscard
    function isVector4( value )
        return debug_getmetatable( value ) == Vector4
    end

else

    local ffi_istype = ffi.istype

    local Vector4_ctype = ffi.metatype( "struct { double x, y, z, w; }", Vector4 )

    ---@param x number
    ---@param y number
    ---@param z number
    ---@param w number
    ---@return dreamwork.std.Vector4
    function Vector4_create( x, y, z, w )
        ---@diagnostic disable-next-line: return-type-mismatch
        return Vector4_ctype( x, y, z, w )
    end

    ---@param value any
    ---@return boolean is_vector4
    ---@nodiscard
    function isVector4( value )
        return ffi_istype( Vector4_ctype, value )
    end

end

Vector4Class.is = isVector4

---@param x number?
---@param y number?
---@param z number?
---@param w number?
---@return dreamwork.std.Vector4 vec4
---@protected
function Vector4Class:__new( x, y, z, w )
    return Vector4_create( x or 0, y or 0, z or 0, w or 0 )
end

---@param other any
---@return boolean is_equal
---@protected
function Vector4:__eq( other )
    return isVector4( other ) and self.x == other.x and self.y == other.y and self.z == other.z and self.w == other.w
end

---@return string str
---@protected
function Vector4:__represent()
    return string_format( "Vector4: %p [%f, %f, %f, %f]", self, self.x, self.y, self.z, self.w )
end

---@return string str
---@protected
function Vector4:__tostring()
    return string_format( "%f %f %f %f", self.x, self.y, self.z, self.w )
end

--- [SHARED AND MENU]
---
--- Returns the x, y, z and w coordinates of the vector.
---
---@return number x The x coordinate of the vector.
---@return number y The y coordinate of the vector.
---@return number z The z coordinate of the vector.
---@return number w The w coordinate of the vector.
---@nodiscard
function Vector4:unpack()
    return self.x, self.y, self.z, self.w
end

--- [SHARED AND MENU]
---
--- Creates a new independent copy of the vector.
---
---@param self dreamwork.std.Vector4 The vector.
---@return dreamwork.std.Vector4 copy The new vector.
---@nodiscard
local function Vector4_copy( self )
    return Vector4_create( self.x, self.y, self.z, self.w )
end

Vector4.copy = Vector4_copy

--- [SHARED AND MENU]
---
--- Negates all coordinates of the vector.
---
---@return dreamwork.std.Vector4 vec4 The same vector, negated.
function Vector4:negate()
    self.x, self.y, self.z, self.w = -self.x, -self.y, -self.z, -self.w
    return self
end

--- `-vec4`
---
---@return dreamwork.std.Vector4 negated The new vector.
---@protected
function Vector4:__unm()
    return Vector4_create( -self.x, -self.y, -self.z, -self.w )
end

--- [SHARED AND MENU]
---
--- Adds to the vector another vector ( component-wise ) or a number ( used for every coordinate ).
---
---@param value dreamwork.std.Vector4 | number The other vector or a number.
---@return dreamwork.std.Vector4 vec4 The same vector, with the sum.
function Vector4:add( value )
    if raw_type( value ) == "number" then
        ---@cast value number
        self.x, self.y, self.z, self.w = self.x + value, self.y + value, self.z + value, self.w + value
    else
        ---@cast value dreamwork.std.Vector4
        self.x, self.y, self.z, self.w = self.x + value.x, self.y + value.y, self.z + value.z, self.w + value.w
    end

    return self
end

--- `vec4 + vec4` ( component-wise ), `vec4 + number` and `number + vec4`.
---
---@param a dreamwork.std.Vector4 | number
---@param b dreamwork.std.Vector4 | number
---@return dreamwork.std.Vector4 sum The new vector.
---@protected
function Vector4.__add( a, b )
    if raw_type( a ) == "number" then
        ---@cast a number
        return Vector4_create( a + b.x, a + b.y, a + b.z, a + b.w )
    elseif raw_type( b ) == "number" then
        ---@cast b number
        return Vector4_create( a.x + b, a.y + b, a.z + b, a.w + b )
    end

    return Vector4_create( a.x + b.x, a.y + b.y, a.z + b.z, a.w + b.w )
end

--- [SHARED AND MENU]
---
--- Subtracts from the vector another vector ( component-wise ) or a number ( used for every coordinate ).
---
---@param value dreamwork.std.Vector4 | number The other vector or a number.
---@return dreamwork.std.Vector4 vec4 The same vector, with the difference.
function Vector4:sub( value )
    if raw_type( value ) == "number" then
        ---@cast value number
        self.x, self.y, self.z, self.w = self.x - value, self.y - value, self.z - value, self.w - value
    else
        ---@cast value dreamwork.std.Vector4
        self.x, self.y, self.z, self.w = self.x - value.x, self.y - value.y, self.z - value.z, self.w - value.w
    end

    return self
end

--- `vec4 - vec4` ( component-wise ), `vec4 - number` and `number - vec4`.
---
---@param a dreamwork.std.Vector4 | number
---@param b dreamwork.std.Vector4 | number
---@return dreamwork.std.Vector4 difference The new vector.
---@protected
function Vector4.__sub( a, b )
    if raw_type( a ) == "number" then
        ---@cast a number
        return Vector4_create( a - b.x, a - b.y, a - b.z, a - b.w )
    elseif raw_type( b ) == "number" then
        ---@cast b number
        return Vector4_create( a.x - b, a.y - b, a.z - b, a.w - b )
    end

    return Vector4_create( a.x - b.x, a.y - b.y, a.z - b.z, a.w - b.w )
end

--- [SHARED AND MENU]
---
--- Multiplies the vector by another vector ( component-wise ) or a number ( used for every coordinate ).
---
---@param value dreamwork.std.Vector4 | number The other vector or a number.
---@return dreamwork.std.Vector4 vec4 The same vector, with the product.
function Vector4:mul( value )
    if raw_type( value ) == "number" then
        ---@cast value number
        self.x, self.y, self.z, self.w = self.x * value, self.y * value, self.z * value, self.w * value
    else
        ---@cast value dreamwork.std.Vector4
        self.x, self.y, self.z, self.w = self.x * value.x, self.y * value.y, self.z * value.z, self.w * value.w
    end

    return self
end

--- `vec4 * vec4` ( component-wise ), `vec4 * number` and `number * vec4`.
---
---@param a dreamwork.std.Vector4 | number
---@param b dreamwork.std.Vector4 | number
---@return dreamwork.std.Vector4 product The new vector.
---@protected
function Vector4.__mul( a, b )
    if raw_type( a ) == "number" then
        ---@cast a number
        return Vector4_create( a * b.x, a * b.y, a * b.z, a * b.w )
    elseif raw_type( b ) == "number" then
        ---@cast b number
        return Vector4_create( a.x * b, a.y * b, a.z * b, a.w * b )
    end

    return Vector4_create( a.x * b.x, a.y * b.y, a.z * b.z, a.w * b.w )
end

--- [SHARED AND MENU]
---
--- Divides the vector by another vector ( component-wise ) or a number ( used for every coordinate ).
---
---@param value dreamwork.std.Vector4 | number The other vector or a number.
---@return dreamwork.std.Vector4 vec4 The same vector, with the quotient.
function Vector4:div( value )
    if raw_type( value ) == "number" then
        ---@cast value number
        self.x, self.y, self.z, self.w = self.x / value, self.y / value, self.z / value, self.w / value
    else
        ---@cast value dreamwork.std.Vector4
        self.x, self.y, self.z, self.w = self.x / value.x, self.y / value.y, self.z / value.z, self.w / value.w
    end

    return self
end

--- `vec4 / vec4` ( component-wise ), `vec4 / number` and `number / vec4`.
---
---@param a dreamwork.std.Vector4 | number
---@param b dreamwork.std.Vector4 | number
---@return dreamwork.std.Vector4 quotient The new vector.
---@protected
function Vector4.__div( a, b )
    if raw_type( a ) == "number" then
        ---@cast a number
        return Vector4_create( a / b.x, a / b.y, a / b.z, a / b.w )
    elseif raw_type( b ) == "number" then
        ---@cast b number
        return Vector4_create( a.x / b, a.y / b, a.z / b, a.w / b )
    end

    return Vector4_create( a.x / b.x, a.y / b.y, a.z / b.z, a.w / b.w )
end

--- [SHARED AND MENU]
---
--- Calculates the dot product of two vectors.
---
---@param vector dreamwork.std.Vector4 The other vector.
---@return number dot_product The dot product of two vectors.
---@nodiscard
function Vector4:dot( vector )
    return self.x * vector.x + self.y * vector.y + self.z * vector.z + self.w * vector.w
end

--- [SHARED AND MENU]
---
--- Calculates the squared length of the vector.
---
--- Faster than `getLength`, use it to compare lengths.
---
---@param self dreamwork.std.Vector4 The vector.
---@return number length The squared length of the vector.
---@nodiscard
local function Vector4_getLengthSqr( self )
    local x, y, z, w = self.x, self.y, self.z, self.w
    return x * x + y * y + z * z + w * w
end

Vector4.getLengthSqr = Vector4_getLengthSqr

--- [SHARED AND MENU]
---
--- Calculates the length of the vector.
---
---@param self dreamwork.std.Vector4 The vector.
---@return number length The length of the vector.
---@nodiscard
local function Vector4_getLength( self )
    return math_sqrt( Vector4_getLengthSqr( self ) )
end

Vector4.getLength = Vector4_getLength

--- [SHARED AND MENU]
---
--- Scales the vector to the length of `1`.
---
--- Zero vector stays unchanged.
---
---@param self dreamwork.std.Vector4 The vector.
---@return dreamwork.std.Vector4 vec4 The same vector, normalized.
local function Vector4_normalize( self )
    local length = Vector4_getLength( self )
    if length == 0 then
        return self
    end

    local scale = 1 / length
    self.x, self.y, self.z, self.w = self.x * scale, self.y * scale, self.z * scale, self.w * scale
    return self
end

Vector4.normalize = Vector4_normalize

--- [SHARED AND MENU]
---
--- Returns a copy of the vector with the length of `1`.
---
--- Zero vector returns a zero copy.
---
---@return dreamwork.std.Vector4 normalized_vec4 The new vector.
---@nodiscard
function Vector4:getNormalized()
    return Vector4_normalize( Vector4_copy( self ) )
end
