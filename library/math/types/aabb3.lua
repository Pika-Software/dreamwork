---@meta _

--- [SHARED AND MENU]
---
--- A 3D axis-aligned bounding box, e.g. local bounds of a mesh or a BVH node.
---
--- ```lua
--- local box = AABB3.fromPoints( { 0, 0, 0, 1, 2, 3 } )
--- print( box:getSize() ) -- 1 2 3
--- ```
---
---@class AABB3 : Object
---@field __class AABB3Class
---@field minX number The minimum X coordinate.
---@field minY number The minimum Y coordinate.
---@field minZ number The minimum Z coordinate.
---@field maxX number The maximum X coordinate.
---@field maxY number The maximum Y coordinate.
---@field maxZ number The maximum Z coordinate.
local __AABB3 = {}

--- [SHARED AND MENU]
---
--- The class used to create new `AABB3` instances.
---
--- ```lua
--- local empty = AABB3()
--- local unit = AABB3( 0, 0, 0, 1, 1, 1 )
--- ```
---
---@class AABB3Class : AABB3, Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `AABB3`.
---@field __base AABB3
---@overload fun( minX: number?, minY: number?, minZ: number?, maxX: number?, maxY: number?, maxZ: number? ): AABB3
AABB3 = {}

---@param value any
---@return boolean is_aabb3
---@nodiscard
function AABB3.is(value) end

---@param minX number?
---@param minY number?
---@param minZ number?
---@param maxX number?
---@param maxY number?
---@param maxZ number?
---@return AABB3 box3d
---@protected
function AABB3:__new(minX, minY, minZ, maxX, maxY, maxZ) end

---@return string str
---@protected
function __AABB3:__represent() end

---@return string str
---@protected
function __AABB3:__tostring() end

---@param other any
---@return boolean is_equal
---@protected
function __AABB3:__eq(other) end

--- [SHARED AND MENU]
---
--- Returns the bounds of the box.
---
---@return number minX, number minY, number minZ, number maxX, number maxY, number maxZ
---@nodiscard
function __AABB3:unpack() end

--- [SHARED AND MENU]
---
--- Checks if the box is empty ( contains no points ), e.g. `AABB3()`.
---
---@return boolean is_empty `true` if any minimum is greater than its maximum.
---@nodiscard
function __AABB3:isEmpty() end

--- [SHARED AND MENU]
---
--- Grows the box to contain the point.
---
---@param x number The X coordinate of the point.
---@param y number The Y coordinate of the point.
---@param z number The Z coordinate of the point.
---@return AABB3 box The same box.
function __AABB3:expandPoint(x, y, z) end

--- [SHARED AND MENU]
---
--- Grows the box to contain another box.
---
---@param box AABB3 The other box.
---@return AABB3 box The same box.
function __AABB3:expand(box) end

--- [SHARED AND MENU]
---
--- Checks if the point is inside the box, points on the surface count as inside.
---
---@param point Vector3 The point.
---@return boolean is_inside `true` if the box contains the point.
---@nodiscard
function __AABB3:containsPoint(point) end

--- [SHARED AND MENU]
---
--- Checks if two boxes overlap, touching boxes count as overlapping.
---
---@param box AABB3 The other box.
---@return boolean is_overlapping `true` if the boxes overlap.
---@nodiscard
function __AABB3:intersects(box) end

--- [SHARED AND MENU]
---
--- Finds where the ray `origin + direction * t` enters the box ( slab test ).
---
--- `t` is a fraction of `direction`, with a unit direction it is the distance.
--- A ray starting inside the box hits at `0`, rays along a face count as hits.
---
---@param origin Vector3 The ray start.
---@param direction Vector3 The ray direction, doesn't have to be normalized.
---@param max_fraction number? The largest accepted `t`, defaults to `inf`.
---@return number | nil fraction The entry `t`, or `nil` if the ray misses.
---@nodiscard
function __AABB3:intersectRay(origin, direction, max_fraction) end

--- [SHARED AND MENU]
---
--- Returns the minimum corner of the box.
---
---@return Vector3 mins The new vector.
---@nodiscard
function __AABB3:getMins() end

--- [SHARED AND MENU]
---
--- Returns the maximum corner of the box.
---
---@return Vector3 maxs The new vector.
---@nodiscard
function __AABB3:getMaxs() end

--- [SHARED AND MENU]
---
--- Returns the center of the box.
---
---@return Vector3 center The new vector.
---@nodiscard
function __AABB3:getCenter() end

--- [SHARED AND MENU]
---
--- Returns the half-size of the box.
---
---@return Vector3 extents The new vector.
---@nodiscard
function __AABB3:getExtents() end

--- [SHARED AND MENU]
---
--- Returns the size of the box.
---
---@return Vector3 size The new vector.
---@nodiscard
function __AABB3:getSize() end

--- [SHARED AND MENU]
---
--- Calculates the surface area of the box, used as the BVH split cost.
---
---@return number area The surface area.
---@nodiscard
function __AABB3:getSurfaceArea() end

--- [SHARED AND MENU]
---
--- Creates the smallest box containing all points of the flat positions array.
---
--- ```lua
--- local box = AABB3.fromPoints( { x1, y1, z1, x2, y2, z2 } )
--- ```
---
---@param positions number[] The flat array of `x, y, z` triples.
---@return AABB3 box The new box, empty if there are no points.
---@nodiscard
function AABB3.fromPoints(positions) end
