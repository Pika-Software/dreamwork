---@class dreamwork.std
local std = dreamwork.std
local class = std.class

local ffi = std.jit.ffi

local debug = std.debug
local debug_getmetatable = debug.getmetatable

local string = std.string
local string_format = string.format

local setmetatable = std.setmetatable

local isVector3 = std.Vector3.is
local Vector3Class = std.Vector3

--[[

    Matrix3 structure ( row-major ):

        m11 m12 m13 - row 1
        m21 m22 m23 - row 2
        m31 m32 m33 - row 3

    Vectors are column vectors, so `A * B` means "transform by `B`, then by `A`",
    same as `VMatrix`.

    Used for rotations without translation and for inertia tensors.

    When `std.jit.ffi` is available, matrices are `struct { double m11, ..., m33; }` cdata
    objects, otherwise they are plain tables with `m11` ... `m33` keys.

    NOTE: In FFI mode `Matrix3` is used as the `ffi.metatype` metatable, LuaJIT
    forbids modifying it after matrices start being used, so all methods must be
    defined in this file and must not be added to it from other files.

    Naming convention:

        `matrix:name( ... )`    - modifies the matrix in place and returns it.
        `matrix:getName( ... )` - returns a new object, the original stays unchanged.
        operators              - always return a new matrix ( or vector for `matrix * vec3` ).

]]

--- [SHARED AND MENU]
---
--- A 3x3 matrix object, e.g. a rotation or an inertia tensor.
---
--- Operators:
--- * `matrix * matrix` - matrix product, `a * b` transforms by `b` first, then by `a`.
--- * `matrix * vec3` - transforms the vector, returns a new `Vector3`.
---
--- There is no division operator, use `getInverse` explicitly, it can fail for singular matrices.
---
--- ```lua
--- local scale = std.Matrix3( 2, 0, 0, 0, 2, 0, 0, 0, 2 )
--- print( scale * std.Vector3( 1, 2, 3 ) ) -- 2 4 6
--- ```
---
---@class dreamwork.std.Matrix3 : dreamwork.std.Object
---@field __class dreamwork.std.Matrix3Class
---@operator mul( dreamwork.std.Vector3 ): dreamwork.std.Vector3
---@operator mul( dreamwork.std.Matrix3 ): dreamwork.std.Matrix3
---@field m11 number Row 1, column 1.
---@field m12 number Row 1, column 2.
---@field m13 number Row 1, column 3.
---@field m21 number Row 2, column 1.
---@field m22 number Row 2, column 2.
---@field m23 number Row 2, column 3.
---@field m31 number Row 3, column 1.
---@field m32 number Row 3, column 2.
---@field m33 number Row 3, column 3.
local Matrix3 = class.base( "Matrix3", false )

--- [SHARED AND MENU]
---
--- The class used to create new `Matrix3` instances.
---
--- ```lua
--- local identity = std.Matrix3()
--- ```
---
---@class dreamwork.std.Matrix3Class : dreamwork.std.Matrix3, dreamwork.std.Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `Matrix3`.
---@field __base dreamwork.std.Matrix3
---@overload fun( ...: number? ): dreamwork.std.Matrix3
local Matrix3Class = class.create( Matrix3 )
std.Matrix3 = Matrix3Class

--- Creates a new matrix without any checks, all 9 arguments ( row by row ) must be numbers.
---
---@type fun( m11: number, m12: number, m13: number, m21: number, m22: number, m23: number, m31: number, m32: number, m33: number ): dreamwork.std.Matrix3
local Matrix3_create

--- [SHARED AND MENU]
---
--- Returns `true` if the value is a `Matrix3`.
---
--- In FFI mode only `Matrix3` cdata objects are accepted.
---
---@type fun( value: any ): ( is_matrix3: boolean )
local isMatrix3

if ffi == nil then

    ---@return dreamwork.std.Matrix3
    function Matrix3_create( m11, m12, m13, m21, m22, m23, m31, m32, m33 )
        return setmetatable( {
            m11 = m11,
            m12 = m12,
            m13 = m13,
            m21 = m21,
            m22 = m22,
            m23 = m23,
            m31 = m31,
            m32 = m32,
            m33 = m33
        }, Matrix3 )
    end

    ---@param value any
    ---@return boolean is_matrix3
    ---@nodiscard
    function isMatrix3( value )
        return debug_getmetatable( value ) == Matrix3
    end

else

    local ffi_istype = ffi.istype

    local Matrix3_ctype = ffi.metatype( "struct { double m11, m12, m13, m21, m22, m23, m31, m32, m33; }", Matrix3 )

    ---@return dreamwork.std.Matrix3
    function Matrix3_create( m11, m12, m13, m21, m22, m23, m31, m32, m33 )
        ---@diagnostic disable-next-line: return-type-mismatch
        return Matrix3_ctype( m11, m12, m13, m21, m22, m23, m31, m32, m33 )
    end

    ---@param value any
    ---@return boolean is_matrix3
    ---@nodiscard
    function isMatrix3( value )
        return ffi_istype( Matrix3_ctype, value )
    end

end

Matrix3Class.is = isMatrix3

---@param m11 number?
---@param m12 number?
---@param m13 number?
---@param m21 number?
---@param m22 number?
---@param m23 number?
---@param m31 number?
---@param m32 number?
---@param m33 number?
---@return dreamwork.std.Matrix3 matrix
---@protected
function Matrix3Class:__new( m11, m12, m13, m21, m22, m23, m31, m32, m33 )
    if m11 == nil and m12 == nil and m13 == nil and m21 == nil and m22 == nil and m23 == nil and m31 == nil and m32 == nil and m33 == nil then
        return Matrix3_create( 1, 0, 0, 0, 1, 0, 0, 0, 1 )
    end

    return Matrix3_create(
        m11 or 0, m12 or 0, m13 or 0,
        m21 or 0, m22 or 0, m23 or 0,
        m31 or 0, m32 or 0, m33 or 0
    )
end

---@return string str
---@protected
function Matrix3:__represent()
    return string_format( "Matrix3: %p\n[\n%.2f %.2f %.2f,\n%.2f %.2f %.2f,\n%.2f %.2f %.2f\n]", self,
        self.m11, self.m12, self.m13,
        self.m21, self.m22, self.m23,
        self.m31, self.m32, self.m33
    )
end

---@return string str
---@protected
function Matrix3:__tostring()
    return string_format( "%f %f %f\n%f %f %f\n%f %f %f",
        self.m11, self.m12, self.m13,
        self.m21, self.m22, self.m23,
        self.m31, self.m32, self.m33
    )
end

---@param other any
---@return boolean is_equal
---@protected
function Matrix3:__eq( other )
    return isMatrix3( other ) and
        self.m11 == other.m11 and self.m12 == other.m12 and self.m13 == other.m13 and
        self.m21 == other.m21 and self.m22 == other.m22 and self.m23 == other.m23 and
        self.m31 == other.m31 and self.m32 == other.m32 and self.m33 == other.m33
end

--- [SHARED AND MENU]
---
--- Returns all 9 values of the matrix ( row by row ).
---
---@param self dreamwork.std.Matrix3 The matrix.
---@return number m11, number m12, number m13, number m21, number m22, number m23, number m31, number m32, number m33
---@nodiscard
local function Matrix3_unpack( self )
    return self.m11, self.m12, self.m13,
        self.m21, self.m22, self.m23,
        self.m31, self.m32, self.m33
end

Matrix3.unpack = Matrix3_unpack

--- [SHARED AND MENU]
---
--- Transforms the vector by the matrix, same as `matrix * vec3`.
---
---@param self dreamwork.std.Matrix3 The matrix.
---@param vector dreamwork.std.Vector3 The vector.
---@return dreamwork.std.Vector3 vec3 The new transformed vector.
---@nodiscard
local function Matrix3_transform( self, vector )
    local x, y, z = vector.x, vector.y, vector.z
    return Vector3Class(
        self.m11 * x + self.m12 * y + self.m13 * z,
        self.m21 * x + self.m22 * y + self.m23 * z,
        self.m31 * x + self.m32 * y + self.m33 * z
    )
end

Matrix3.transform = Matrix3_transform

--- [SHARED AND MENU]
---
--- Sets all 9 values of the matrix ( row by row ).
---
---@param self dreamwork.std.Matrix3 The matrix.
---@return dreamwork.std.Matrix3 matrix The same matrix.
local function Matrix3_setUnpacked( self, m11, m12, m13, m21, m22, m23, m31, m32, m33 )
    self.m11, self.m12, self.m13 = m11, m12, m13
    self.m21, self.m22, self.m23 = m21, m22, m23
    self.m31, self.m32, self.m33 = m31, m32, m33
    return self
end

Matrix3.setUnpacked = Matrix3_setUnpacked

--- [SHARED AND MENU]
---
--- Creates a new independent copy of the matrix.
---
---@param self dreamwork.std.Matrix3 The matrix.
---@return dreamwork.std.Matrix3 copy The new matrix.
---@nodiscard
local function Matrix3_copy( self )
    return Matrix3_create( Matrix3_unpack( self ) )
end

Matrix3.copy = Matrix3_copy

--- Stores `a * b` into `result`, any of the matrices can be the same object.
---
---@param result dreamwork.std.Matrix3
---@param a dreamwork.std.Matrix3
---@param b dreamwork.std.Matrix3
---@return dreamwork.std.Matrix3
local function multiply( result, a, b )
    local a11, a12, a13, a21, a22, a23, a31, a32, a33 = Matrix3_unpack( a )
    local b11, b12, b13, b21, b22, b23, b31, b32, b33 = Matrix3_unpack( b )

    return Matrix3_setUnpacked( result,
        a11 * b11 + a12 * b21 + a13 * b31,
        a11 * b12 + a12 * b22 + a13 * b32,
        a11 * b13 + a12 * b23 + a13 * b33,

        a21 * b11 + a22 * b21 + a23 * b31,
        a21 * b12 + a22 * b22 + a23 * b32,
        a21 * b13 + a22 * b23 + a23 * b33,

        a31 * b11 + a32 * b21 + a33 * b31,
        a31 * b12 + a32 * b22 + a33 * b32,
        a31 * b13 + a32 * b23 + a33 * b33
    )
end

--- [SHARED AND MENU]
---
--- Multiplies the matrix by another matrix ( `self = self * matrix` ), `matrix` is applied first.
---
---@param matrix dreamwork.std.Matrix3 The other matrix.
---@return dreamwork.std.Matrix3 matrix The same matrix, with the product.
function Matrix3:mul( matrix )
    return multiply( self, self, matrix )
end

--- [SHARED AND MENU]
---
--- Multiplies another matrix by the matrix ( `self = matrix * self` ), `matrix` is applied last.
---
---@param matrix dreamwork.std.Matrix3 The other matrix.
---@return dreamwork.std.Matrix3 matrix The same matrix, with the product.
function Matrix3:premul( matrix )
    return multiply( self, matrix, self )
end

--- `matrix * matrix` ( matrix product ) and `matrix * vec3` ( transforms the vector ).
---
---@param a dreamwork.std.Matrix3
---@param b dreamwork.std.Matrix3 | dreamwork.std.Vector3
---@return dreamwork.std.Matrix3 | dreamwork.std.Vector3 product The new matrix, or the new vector for `matrix * vec3`.
---@nodiscard
---@protected
function Matrix3.__mul( a, b )
    if isVector3( b ) then
        ---@cast b dreamwork.std.Vector3
        return Matrix3_transform( a, b )
    end

    ---@cast b dreamwork.std.Matrix3
    return multiply( Matrix3_create( 0, 0, 0, 0, 0, 0, 0, 0, 0 ), a, b )
end

--- [SHARED AND MENU]
---
--- Transposes the matrix ( swaps rows and columns ).
---
--- For pure rotation matrices the transpose is the inverse.
---
---@param self dreamwork.std.Matrix3 The matrix.
---@return dreamwork.std.Matrix3 matrix The same matrix, transposed.
local function Matrix3_transpose( self )
    local m11, m12, m13, m21, m22, m23, m31, m32, m33 = Matrix3_unpack( self )
    return Matrix3_setUnpacked( self, m11, m21, m31, m12, m22, m32, m13, m23, m33 )
end

Matrix3.transpose = Matrix3_transpose

--- [SHARED AND MENU]
---
--- Returns a transposed copy of the matrix.
---
---@return dreamwork.std.Matrix3 transposed_matrix The new matrix.
---@nodiscard
function Matrix3:getTransposed()
    return Matrix3_transpose( Matrix3_copy( self ) )
end

--- [SHARED AND MENU]
---
--- Calculates the determinant of the matrix.
---
--- `1` for rotation matrices, `0` for singular ( non-invertible ) matrices, negative if the matrix mirrors.
---
---@return number determinant The determinant.
---@nodiscard
function Matrix3:getDeterminant()
    local m11, m12, m13, m21, m22, m23, m31, m32, m33 = Matrix3_unpack( self )
    return m11 * (m22 * m33 - m23 * m32) - m12 * (m21 * m33 - m23 * m31) + m13 * (m21 * m32 - m22 * m31)
end

--- [SHARED AND MENU]
---
--- Inverts the matrix, the matrix stays unchanged if it can't be inverted.
---
---@param self dreamwork.std.Matrix3 The matrix.
---@return boolean success `true` if the matrix was inverted, `false` if the matrix is singular.
local function Matrix3_invert( self )
    local m11, m12, m13, m21, m22, m23, m31, m32, m33 = Matrix3_unpack( self )

    -- cofactors of the first row
    local c11 = m22 * m33 - m23 * m32
    local c12 = m23 * m31 - m21 * m33
    local c13 = m21 * m32 - m22 * m31

    local determinant = m11 * c11 + m12 * c12 + m13 * c13
    if determinant == 0 or determinant ~= determinant then
        return false
    end

    local d = 1 / determinant

    -- adjugate ( transposed cofactors ) divided by the determinant
    Matrix3_setUnpacked( self,
        c11 * d, (m13 * m32 - m12 * m33) * d, (m12 * m23 - m13 * m22) * d,
        c12 * d, (m11 * m33 - m13 * m31) * d, (m13 * m21 - m11 * m23) * d,
        c13 * d, (m12 * m31 - m11 * m32) * d, (m11 * m22 - m12 * m21) * d
    )

    return true
end

Matrix3.invert = Matrix3_invert

--- [SHARED AND MENU]
---
--- Returns the inverse of the matrix.
---
---@return dreamwork.std.Matrix3 | nil inverted_matrix The new matrix, or `nil` if the matrix is singular.
---@nodiscard
function Matrix3:getInverse()
    local matrix = Matrix3_copy( self )
    if Matrix3_invert( matrix ) then
        return matrix
    end

    return nil
end
