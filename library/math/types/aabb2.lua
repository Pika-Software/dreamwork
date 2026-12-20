---@meta _

--- [SHARED AND MENU]
---
--- A 2D axis-aligned bounding box, e.g. local bounds of a 2D mesh, a camera rectangle or a BVH node.
---
--- ```lua
--- local box = AABB2.fromPoints( { 0, 0, 1, 2 } )
--- print( box:getSize() ) -- 1 2
--- ```
---
---@class AABB2 : Object
---@field __class AABB2Class
---@field minX number The minimum X coordinate.
---@field minY number The minimum Y coordinate.
---@field maxX number The maximum X coordinate.
---@field maxY number The maximum Y coordinate.
local __AABB2 = {}

--- [SHARED AND MENU]
---
--- The class used to create new `AABB2` instances.
---
--- ```lua
--- local empty = AABB2()
--- local unit = AABB2( 0, 0, 1, 1 )
--- ```
---
---@class AABB2Class : AABB2, Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `AABB2`.
---@field __base AABB2
---@overload fun( minX: number?, minY: number?, maxX: number?, maxY: number? ): AABB2
AABB2 = {}

---@param value any
---@return boolean is_aabb2
---@nodiscard
function AABB2.is(value) end

---@param minX number?
---@param minY number?
---@param maxX number?
---@param maxY number?
---@return AABB2 box2d
---@protected
function AABB2:__new(minX, minY, maxX, maxY) end

---@return string str
---@protected
function __AABB2:__represent() end

---@return string str
---@protected
function __AABB2:__tostring() end

---@param other any
---@return boolean is_equal
---@protected
function __AABB2:__eq(other) end

--- [SHARED AND MENU]
---
--- Returns the bounds of the box.
---
---@return number minX, number minY, number maxX, number maxY
---@nodiscard
function __AABB2:unpack() end

--- [SHARED AND MENU]
---
--- Checks if the box is empty ( contains no points ), e.g. `AABB2()`.
---
---@return boolean is_empty `true` if any minimum is greater than its maximum.
---@nodiscard
function __AABB2:isEmpty() end

--- [SHARED AND MENU]
---
--- Grows the box to contain the point.
---
---@param x number The X coordinate of the point.
---@param y number The Y coordinate of the point.
---@return AABB2 box The same box.
function __AABB2:expandPoint(x, y) end

--- [SHARED AND MENU]
---
--- Grows the box to contain another box.
---
---@param box AABB2 The other box.
---@return AABB2 box The same box.
function __AABB2:expand(box) end

--- [SHARED AND MENU]
---
--- Checks if the point is inside the box, points on the edges count as inside.
---
---@param point Vector2 The point.
---@return boolean is_inside `true` if the box contains the point.
---@nodiscard
function __AABB2:containsPoint(point) end

--- [SHARED AND MENU]
---
--- Checks if two boxes overlap, touching boxes count as overlapping.
---
---@param box AABB2 The other box.
---@return boolean is_overlapping `true` if the boxes overlap.
---@nodiscard
function __AABB2:intersects(box) end

--- [SHARED AND MENU]
---
--- Finds where the ray `origin + direction * t` enters the box ( slab test ).
---
--- `t` is a fraction of `direction`, with a unit direction it is the distance.
--- A ray starting inside the box hits at `0`, rays along an edge count as hits.
---
---@param origin Vector2 The ray start.
---@param direction Vector2 The ray direction, doesn't have to be normalized.
---@param max_fraction number? The largest accepted `t`, defaults to `inf`.
---@return number | nil fraction The entry `t`, or `nil` if the ray misses.
---@nodiscard
function __AABB2:intersectRay(origin, direction, max_fraction) end

--- [SHARED AND MENU]
---
--- Returns the minimum corner of the box.
---
---@return Vector2 mins The new vector.
---@nodiscard
function __AABB2:getMins() end

--- [SHARED AND MENU]
---
--- Returns the maximum corner of the box.
---
---@return Vector2 maxs The new vector.
---@nodiscard
function __AABB2:getMaxs() end

--- [SHARED AND MENU]
---
--- Returns the center of the box.
---
---@return Vector2 center The new vector.
---@nodiscard
function __AABB2:getCenter() end

--- [SHARED AND MENU]
---
--- Returns the half-size of the box.
---
---@return Vector2 extents The new vector.
---@nodiscard
function __AABB2:getExtents() end

--- [SHARED AND MENU]
---
--- Returns the size of the box.
---
---@return Vector2 size The new vector.
---@nodiscard
function __AABB2:getSize() end

--- [SHARED AND MENU]
---
--- Calculates the area of the box.
---
---@return number area The area.
---@nodiscard
function __AABB2:getArea() end

--- [SHARED AND MENU]
---
--- Calculates the perimeter of the box, used as the 2D BVH split cost.
---
---@return number perimeter The perimeter.
---@nodiscard
function __AABB2:getPerimeter() end

--- [SHARED AND MENU]
---
--- Creates the smallest box containing all points of the flat positions array.
---
--- ```lua
--- local box = AABB2.fromPoints( { x1, y1, x2, y2 } )
--- ```
---
---@param positions number[] The flat array of `x, y` pairs.
---@return AABB2 box The new box, empty if there are no points.
---@nodiscard
function AABB2.fromPoints(positions) end
