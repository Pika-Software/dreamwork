---@meta _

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
--- local scale = Matrix3( 2, 0, 0, 0, 2, 0, 0, 0, 2 )
--- print( scale * Vector3( 1, 2, 3 ) ) -- 2 4 6
--- ```
---
---@class Matrix3 : Object
---@field __class Matrix3Class
---@operator mul( Vector3 ): Vector3
---@operator mul( Matrix3 ): Matrix3
---@field m11 number Row 1, column 1.
---@field m12 number Row 1, column 2.
---@field m13 number Row 1, column 3.
---@field m21 number Row 2, column 1.
---@field m22 number Row 2, column 2.
---@field m23 number Row 2, column 3.
---@field m31 number Row 3, column 1.
---@field m32 number Row 3, column 2.
---@field m33 number Row 3, column 3.
local __Matrix3 = {}

--- [SHARED AND MENU]
---
--- The class used to create new `Matrix3` instances.
---
--- ```lua
--- local identity = Matrix3()
--- ```
---
---@class Matrix3Class : Matrix3, Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `Matrix3`.
---@field __base Matrix3
---@overload fun( ...: number? ): Matrix3
Matrix3 = {}

---@param value any
---@return boolean is_matrix3
---@nodiscard
function Matrix3.is(value) end

---@param m11 number?
---@param m12 number?
---@param m13 number?
---@param m21 number?
---@param m22 number?
---@param m23 number?
---@param m31 number?
---@param m32 number?
---@param m33 number?
---@return Matrix3 matrix
---@protected
function Matrix3:__new(m11, m12, m13, m21, m22, m23, m31, m32, m33) end

---@return string str
---@protected
function __Matrix3:__represent() end

---@return string str
---@protected
function __Matrix3:__tostring() end

---@param other any
---@return boolean is_equal
---@protected
function __Matrix3:__eq(other) end

--- [SHARED AND MENU]
---
--- Returns all 9 values of the matrix ( row by row ).
---
---@param self Matrix3 The matrix.
---@return number m11, number m12, number m13, number m21, number m22, number m23, number m31, number m32, number m33
---@nodiscard
function __Matrix3.unpack(self) end

--- [SHARED AND MENU]
---
--- Transforms the vector by the matrix, same as `matrix * vec3`.
---
---@param self Matrix3 The matrix.
---@param vector Vector3 The vector.
---@return Vector3 vec3 The new transformed vector.
---@nodiscard
function __Matrix3.transform(self, vector) end

--- [SHARED AND MENU]
---
--- Sets all 9 values of the matrix ( row by row ).
---
---@param self Matrix3 The matrix.
---@return Matrix3 matrix The same matrix.
function __Matrix3.setUnpacked(self, m11, m12, m13, m21, m22, m23, m31, m32, m33) end

--- [SHARED AND MENU]
---
--- Creates a new independent copy of the matrix.
---
---@param self Matrix3 The matrix.
---@return Matrix3 copy The new matrix.
---@nodiscard
function __Matrix3.copy(self) end

--- [SHARED AND MENU]
---
--- Multiplies the matrix by another matrix ( `self = self * matrix` ), `matrix` is applied first.
---
---@param matrix Matrix3 The other matrix.
---@return Matrix3 matrix The same matrix, with the product.
function __Matrix3:mul(matrix) end

--- [SHARED AND MENU]
---
--- Multiplies another matrix by the matrix ( `self = matrix * self` ), `matrix` is applied last.
---
---@param matrix Matrix3 The other matrix.
---@return Matrix3 matrix The same matrix, with the product.
function __Matrix3:premul(matrix) end

--- `matrix * matrix` ( matrix product ) and `matrix * vec3` ( transforms the vector ).
---
---@param a Matrix3
---@param b Matrix3 | Vector3
---@return Matrix3 | Vector3 product The new matrix, or the new vector for `matrix * vec3`.
---@nodiscard
---@protected
function __Matrix3.__mul(a, b) end

--- [SHARED AND MENU]
---
--- Transposes the matrix ( swaps rows and columns ).
---
--- For pure rotation matrices the transpose is the inverse.
---
---@param self Matrix3 The matrix.
---@return Matrix3 matrix The same matrix, transposed.
function __Matrix3.transpose(self) end

--- [SHARED AND MENU]
---
--- Returns a transposed copy of the matrix.
---
---@return Matrix3 transposed_matrix The new matrix.
---@nodiscard
function __Matrix3:getTransposed() end

--- [SHARED AND MENU]
---
--- Calculates the determinant of the matrix.
---
--- `1` for rotation matrices, `0` for singular ( non-invertible ) matrices, negative if the matrix mirrors.
---
---@return number determinant The determinant.
---@nodiscard
function __Matrix3:getDeterminant() end

--- [SHARED AND MENU]
---
--- Inverts the matrix, the matrix stays unchanged if it can't be inverted.
---
---@param self Matrix3 The matrix.
---@return boolean success `true` if the matrix was inverted, `false` if the matrix is singular.
function __Matrix3.invert(self) end

--- [SHARED AND MENU]
---
--- Returns the inverse of the matrix.
---
---@return Matrix3 | nil inverted_matrix The new matrix, or `nil` if the matrix is singular.
---@nodiscard
function __Matrix3:getInverse() end
