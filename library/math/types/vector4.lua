---@meta _

--- [SHARED AND MENU]
---
--- A 4D vector object, e.g. a mesh tangent with handedness or a set of bone weights.
---
--- ```lua
--- local tangent = Vector4( 1, 0, 0, -1 )
--- ```
---
---@class Vector4 : Object
---@field __class Vector4Class
---@operator add( Vector4 | number ): Vector4
---@operator sub( Vector4 | number ): Vector4
---@operator mul( Vector4 | number ): Vector4
---@operator div( Vector4 | number ): Vector4
---@operator unm: Vector4
---@field x number The X coordinate.
---@field y number The Y coordinate.
---@field z number The Z coordinate.
---@field w number The W coordinate.
local __Vector4 = {}

--- [SHARED AND MENU]
---
--- The class used to create new `Vector4` instances.
---
---@class Vector4Class : Vector4, Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `Vector4`.
---@field __base Vector4
---@overload fun( x: number?, y: number?, z: number?, w: number? ): Vector4
Vector4 = {}

---@param value any
---@return boolean is_vector4
---@nodiscard
function Vector4.is(value) end

---@param x number?
---@param y number?
---@param z number?
---@param w number?
---@return Vector4 vec4
---@protected
function Vector4:__new(x, y, z, w) end

---@param other any
---@return boolean is_equal
---@protected
function __Vector4:__eq(other) end

---@return string str
---@protected
function __Vector4:__represent() end

---@return string str
---@protected
function __Vector4:__tostring() end

--- [SHARED AND MENU]
---
--- Returns the x, y, z and w coordinates of the vector.
---
---@return number x The x coordinate of the vector.
---@return number y The y coordinate of the vector.
---@return number z The z coordinate of the vector.
---@return number w The w coordinate of the vector.
---@nodiscard
function __Vector4:unpack() end

--- [SHARED AND MENU]
---
--- Creates a new independent copy of the vector.
---
---@param self Vector4 The vector.
---@return Vector4 copy The new vector.
---@nodiscard
function __Vector4.copy(self) end

--- [SHARED AND MENU]
---
--- Negates all coordinates of the vector.
---
---@return Vector4 vec4 The same vector, negated.
function __Vector4:negate() end

--- `-vec4`
---
---@return Vector4 negated The new vector.
---@protected
function __Vector4:__unm() end

--- [SHARED AND MENU]
---
--- Adds to the vector another vector ( component-wise ) or a number ( used for every coordinate ).
---
---@param value Vector4 | number The other vector or a number.
---@return Vector4 vec4 The same vector, with the sum.
function __Vector4:add(value) end

--- `vec4 + vec4` ( component-wise ), `vec4 + number` and `number + vec4`.
---
---@param a Vector4 | number
---@param b Vector4 | number
---@return Vector4 sum The new vector.
---@protected
function __Vector4.__add(a, b) end

--- [SHARED AND MENU]
---
--- Subtracts from the vector another vector ( component-wise ) or a number ( used for every coordinate ).
---
---@param value Vector4 | number The other vector or a number.
---@return Vector4 vec4 The same vector, with the difference.
function __Vector4:sub(value) end

--- `vec4 - vec4` ( component-wise ), `vec4 - number` and `number - vec4`.
---
---@param a Vector4 | number
---@param b Vector4 | number
---@return Vector4 difference The new vector.
---@protected
function __Vector4.__sub(a, b) end

--- [SHARED AND MENU]
---
--- Multiplies the vector by another vector ( component-wise ) or a number ( used for every coordinate ).
---
---@param value Vector4 | number The other vector or a number.
---@return Vector4 vec4 The same vector, with the product.
function __Vector4:mul(value) end

--- `vec4 * vec4` ( component-wise ), `vec4 * number` and `number * vec4`.
---
---@param a Vector4 | number
---@param b Vector4 | number
---@return Vector4 product The new vector.
---@protected
function __Vector4.__mul(a, b) end

--- [SHARED AND MENU]
---
--- Divides the vector by another vector ( component-wise ) or a number ( used for every coordinate ).
---
---@param value Vector4 | number The other vector or a number.
---@return Vector4 vec4 The same vector, with the quotient.
function __Vector4:div(value) end

--- `vec4 / vec4` ( component-wise ), `vec4 / number` and `number / vec4`.
---
---@param a Vector4 | number
---@param b Vector4 | number
---@return Vector4 quotient The new vector.
---@protected
function __Vector4.__div(a, b) end

--- [SHARED AND MENU]
---
--- Calculates the dot product of two vectors.
---
---@param vector Vector4 The other vector.
---@return number dot_product The dot product of two vectors.
---@nodiscard
function __Vector4:dot(vector) end

--- [SHARED AND MENU]
---
--- Calculates the squared length of the vector.
---
--- Faster than `getLength`, use it to compare lengths.
---
---@param self Vector4 The vector.
---@return number length The squared length of the vector.
---@nodiscard
function __Vector4.getLengthSqr(self) end

--- [SHARED AND MENU]
---
--- Calculates the length of the vector.
---
---@param self Vector4 The vector.
---@return number length The length of the vector.
---@nodiscard
function __Vector4.getLength(self) end

--- [SHARED AND MENU]
---
--- Scales the vector to the length of `1`.
---
--- Zero vector stays unchanged.
---
---@param self Vector4 The vector.
---@return Vector4 vec4 The same vector, normalized.
function __Vector4.normalize(self) end

--- [SHARED AND MENU]
---
--- Returns a copy of the vector with the length of `1`.
---
--- Zero vector returns a zero copy.
---
---@return Vector4 normalized_vec4 The new vector.
---@nodiscard
function __Vector4:getNormalized() end
