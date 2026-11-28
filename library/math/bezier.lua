---@meta _

--- [SHARED AND MENU]
---
--- Bézier curve functions over plain numbers: every function takes the control values of one axis,
--- call it once per axis for 2D / 3D curves ( paths, glyphs, bone chains, easing ).
---
--- ```lua
--- local bezier = math.bezier
--- local x = bezier.cubic( 0.5, 0, 0, 100, 100 )
--- local y = bezier.cubic( 0.5, 0, 50, 50, 0 )
--- print( x, y ) -- 50 37.5
--- ```
---
---@class math.bezier
math.bezier = {}

--- [SHARED AND MENU]
---
--- Returns the value of a quadratic Bézier curve.
---
---@param t number The curve parameter, `0` is `p0`, `1` is `p2`.
---@param p0 number The start value.
---@param p1 number The control value.
---@param p2 number The end value.
---@return number value The value at `t`.
---@nodiscard
function math.bezier.quadratic(t, p0, p1, p2) end

--- [SHARED AND MENU]
---
--- Returns the value of a cubic Bézier curve.
---
---@param t number The curve parameter, `0` is `p0`, `1` is `p3`.
---@param p0 number The start value.
---@param p1 number The first control value.
---@param p2 number The second control value.
---@param p3 number The end value.
---@return number value The value at `t`.
---@nodiscard
function math.bezier.cubic(t, p0, p1, p2, p3) end

--- [SHARED AND MENU]
---
--- Returns the derivative ( tangent ) of a quadratic Bézier curve: the change of the value per unit of `t`.
---
---@param t number The curve parameter, from `0` to `1`.
---@param p0 number The start value.
---@param p1 number The control value.
---@param p2 number The end value.
---@return number derivative The derivative at `t`.
---@nodiscard
function math.bezier.quadraticDerivative(t, p0, p1, p2) end

--- [SHARED AND MENU]
---
--- Returns the derivative ( tangent ) of a cubic Bézier curve: the change of the value per unit of `t`.
---
---@param t number The curve parameter, from `0` to `1`.
---@param p0 number The start value.
---@param p1 number The first control value.
---@param p2 number The second control value.
---@param p3 number The end value.
---@return number derivative The derivative at `t`.
---@nodiscard
function math.bezier.cubicDerivative(t, p0, p1, p2, p3) end

--- [SHARED AND MENU]
---
--- Splits a quadratic Bézier curve at `t` into two curves that trace the same values ( de Casteljau ).
---
---@param t number The curve parameter of the split, from `0` to `1`.
---@param p0 number The start value.
---@param p1 number The control value.
---@param p2 number The end value.
---@return number a0 The start value of the first part, `p0`.
---@return number a1 The control value of the first part.
---@return number a2 The end value of the first part, the value at `t`.
---@return number b0 The start value of the second part, the value at `t`.
---@return number b1 The control value of the second part.
---@return number b2 The end value of the second part, `p2`.
---@nodiscard
function math.bezier.splitQuadratic(t, p0, p1, p2) end

--- [SHARED AND MENU]
---
--- Splits a cubic Bézier curve at `t` into two curves that trace the same values ( de Casteljau ).
---
---@param t number The curve parameter of the split, from `0` to `1`.
---@param p0 number The start value.
---@param p1 number The first control value.
---@param p2 number The second control value.
---@param p3 number The end value.
---@return number a0 The start value of the first part, `p0`.
---@return number a1 The first control value of the first part.
---@return number a2 The second control value of the first part.
---@return number a3 The end value of the first part, the value at `t`.
---@return number b0 The start value of the second part, the value at `t`.
---@return number b1 The first control value of the second part.
---@return number b2 The second control value of the second part.
---@return number b3 The end value of the second part, `p3`.
---@nodiscard
function math.bezier.splitCubic(t, p0, p1, p2, p3) end

--- [SHARED AND MENU]
---
--- Returns the curve parameter where a quadratic Bézier curve turns back ( its derivative is `0` ),
--- `nil` if the curve is monotonic between its ends. Use it for exact bounds, once per axis.
---
---@param p0 number The start value.
---@param p1 number The control value.
---@param p2 number The end value.
---@return number | nil t The parameter, between `0` and `1` ( both excluded ).
---@nodiscard
function math.bezier.quadraticExtremum(p0, p1, p2) end

--- [SHARED AND MENU]
---
--- Returns the curve parameters where a cubic Bézier curve turns back ( its derivative is `0` ), in ascending order,
--- `nil` for missing ones. Use them for exact bounds, once per axis.
---
---@param p0 number The start value.
---@param p1 number The first control value.
---@param p2 number The second control value.
---@param p3 number The end value.
---@return number | nil t1 The first parameter, between `0` and `1` ( both excluded ).
---@return number | nil t2 The second parameter, between `t1` and `1` ( both excluded ).
---@nodiscard
function math.bezier.cubicExtrema(p0, p1, p2, p3) end

--- [SHARED AND MENU]
---
--- Appends a 2D quadratic Bézier curve as straight segments to a flat `x, y` array,
--- no point of the curve is farther than `tolerance` from them.
---
--- The start point is not appended ( segments of a path share it ), the last point is exactly `x2, y2`.
--- The segment count comes from Wang's formula, the points are spread evenly over `t`.
---
---@param x0 number The x of the start point.
---@param y0 number The y of the start point.
---@param x1 number The x of the control point.
---@param y1 number The y of the control point.
---@param x2 number The x of the end point.
---@param y2 number The y of the end point.
---@param tolerance number The largest allowed distance between the curve and the segments, e.g. `0.25` pixels.
---@param out number[] The array to append the points to.
---@param count integer The number of values already in `out`.
---@return integer count The number of values in `out` after the points.
function math.bezier.flattenQuadratic(x0, y0, x1, y1, x2, y2, tolerance, out, count) end

--- [SHARED AND MENU]
---
--- Appends a 2D cubic Bézier curve as straight segments to a flat `x, y` array,
--- no point of the curve is farther than `tolerance` from them.
---
--- The start point is not appended ( segments of a path share it ), the last point is exactly `x3, y3`.
--- The segment count comes from Wang's formula, the points are spread evenly over `t`.
---
---@param x0 number The x of the start point.
---@param y0 number The y of the start point.
---@param x1 number The x of the first control point.
---@param y1 number The y of the first control point.
---@param x2 number The x of the second control point.
---@param y2 number The y of the second control point.
---@param x3 number The x of the end point.
---@param y3 number The y of the end point.
---@param tolerance number The largest allowed distance between the curve and the segments, e.g. `0.25` pixels.
---@param out number[] The array to append the points to.
---@param count integer The number of values already in `out`.
---@return integer count The number of values in `out` after the points.
function math.bezier.flattenCubic(x0, y0, x1, y1, x2, y2, x3, y3, tolerance, out, count) end
