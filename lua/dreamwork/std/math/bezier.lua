---@class dreamwork.std
local std = dreamwork.std

---@class dreamwork.std.math
local math = std.math
local math_abs, math_sqrt = math.abs, math.sqrt
local math_ceil, math_max = math.ceil, math.max

--- Leading coefficients below this are treated as zero ( the curve degree drops ).
local EPSILON = 1e-12

--- [SHARED AND MENU]
---
--- Bézier curve functions over plain numbers: every function takes the control values of one axis,
--- call it once per axis for 2D / 3D curves ( paths, glyphs, bone chains, easing ).
---
--- ```lua
--- local bezier = std.math.bezier
--- local x = bezier.cubic( 0.5, 0, 0, 100, 100 )
--- local y = bezier.cubic( 0.5, 0, 50, 50, 0 )
--- print( x, y ) -- 50 37.5
--- ```
---
---@class dreamwork.std.math.bezier
local bezier = {}
math.bezier = bezier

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
function bezier.quadratic( t, p0, p1, p2 )
    local s = 1 - t
    return s * s * p0 + 2 * s * t * p1 + t * t * p2
end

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
function bezier.cubic( t, p0, p1, p2, p3 )
    local s = 1 - t
    return s * s * s * p0 + 3 * s * s * t * p1 + 3 * s * t * t * p2 + t * t * t * p3
end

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
function bezier.quadraticDerivative( t, p0, p1, p2 )
    return 2 * ((1 - t) * (p1 - p0) + t * (p2 - p1))
end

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
function bezier.cubicDerivative( t, p0, p1, p2, p3 )
    local s = 1 - t
    return 3 * (s * s * (p1 - p0) + 2 * s * t * (p2 - p1) + t * t * (p3 - p2))
end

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
function bezier.splitQuadratic( t, p0, p1, p2 )
    local p01 = p0 + (p1 - p0) * t
    local p12 = p1 + (p2 - p1) * t
    local middle = p01 + (p12 - p01) * t
    return p0, p01, middle, middle, p12, p2
end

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
function bezier.splitCubic( t, p0, p1, p2, p3 )
    local p01 = p0 + (p1 - p0) * t
    local p12 = p1 + (p2 - p1) * t
    local p23 = p2 + (p3 - p2) * t
    local p012 = p01 + (p12 - p01) * t
    local p123 = p12 + (p23 - p12) * t
    local middle = p012 + (p123 - p012) * t
    return p0, p01, p012, middle, middle, p123, p23, p3
end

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
function bezier.quadraticExtremum( p0, p1, p2 )
    local divisor = p0 - 2 * p1 + p2
    if math_abs( divisor ) < EPSILON then
        return nil
    end

    local t = (p0 - p1) / divisor
    if t > 0 and t < 1 then
        return t
    end

    return nil
end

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
function bezier.cubicExtrema( p0, p1, p2, p3 )
    -- the derivative divided by 3: a t^2 + b t + c
    local d0, d1, d2 = p1 - p0, p2 - p1, p3 - p2
    local a, b, c = d0 - 2 * d1 + d2, 2 * (d1 - d0), d0

    local t1, t2

    if math_abs( a ) < EPSILON then
        if math_abs( b ) < EPSILON then
            return nil, nil
        end

        t1 = -c / b
    else
        local discriminant = b * b - 4 * a * c
        if discriminant < 0 then
            return nil, nil
        end

        -- the form without cancellation of nearly equal values
        local q = -0.5 * (b + (b < 0 and -math_sqrt( discriminant ) or math_sqrt( discriminant )))
        t1 = q / a

        if q ~= 0 then
            t2 = c / q
        end
    end

    if t2 ~= nil and t2 < t1 then
        t1, t2 = t2, t1
    end

    if t2 ~= nil and not (t2 > 0 and t2 < 1) then
        t2 = nil
    end

    if not (t1 > 0 and t1 < 1) then
        t1, t2 = t2, nil
    end

    return t1, t2
end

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
function bezier.flattenQuadratic( x0, y0, x1, y1, x2, y2, tolerance, out, count )
    -- Wang's formula, degree 2: n = sqrt( 2 * 1 / 8 * | p0 - 2 p1 + p2 | / tolerance )
    local dx, dy = x0 - 2 * x1 + x2, y0 - 2 * y1 + y2
    local segments = math_max( math_ceil( math_sqrt( 0.25 * math_sqrt( dx * dx + dy * dy ) / tolerance ) ), 1 )

    for i = 1, segments - 1, 1 do
        local t = i / segments
        local s = 1 - t
        local a, b, c = s * s, 2 * s * t, t * t

        out[ count + 1 ] = a * x0 + b * x1 + c * x2
        out[ count + 2 ] = a * y0 + b * y1 + c * y2
        count = count + 2
    end

    out[ count + 1 ], out[ count + 2 ] = x2, y2
    return count + 2
end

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
function bezier.flattenCubic( x0, y0, x1, y1, x2, y2, x3, y3, tolerance, out, count )
    -- Wang's formula, degree 3: n = sqrt( 3 * 2 / 8 * max | p( i ) - 2 p( i + 1 ) + p( i + 2 ) | / tolerance )
    local ax, ay = x0 - 2 * x1 + x2, y0 - 2 * y1 + y2
    local bx, by = x1 - 2 * x2 + x3, y1 - 2 * y2 + y3
    local bend = math_sqrt( math_max( ax * ax + ay * ay, bx * bx + by * by ) )
    local segments = math_max( math_ceil( math_sqrt( 0.75 * bend / tolerance ) ), 1 )

    for i = 1, segments - 1, 1 do
        local t = i / segments
        local s = 1 - t
        local a, b, c, d = s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t

        out[ count + 1 ] = a * x0 + b * x1 + c * x2 + d * x3
        out[ count + 2 ] = a * y0 + b * y1 + c * y2 + d * y3
        count = count + 2
    end

    out[ count + 1 ], out[ count + 2 ] = x3, y3
    return count + 2
end
