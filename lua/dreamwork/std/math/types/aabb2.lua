---@class dreamwork.std
local std = dreamwork.std
local class = std.class

local ffi = std.jit.ffi

local debug = std.debug
local debug_getmetatable = debug.getmetatable

local string = std.string
local string_format = string.format

local math = std.math
local math_min, math_max = math.min, math.max
local math_huge, math_tiny = math.huge, math.tiny

local setmetatable = std.setmetatable

local Vector2Class = std.Vector2


--[[

    AABB2 structure:

        minX, minY, maxX, maxY : number

    Bounds are flat numbers instead of two `Vector2` objects,
    so hot code ( BVH builds and traversals ) can read them without allocations.

    `AABB2()` is the empty box ( mins `+inf`, maxs `-inf` ), expanding it by
    the first point makes a box of zero size around that point.

    When `std.jit.ffi` is available, boxes are `struct { double minX, ..., maxY; }` cdata
    objects, otherwise they are plain tables with the same keys.

    NOTE: In FFI mode `AABB2` is used as the `ffi.metatype` metatable, LuaJIT
    forbids modifying it after boxes start being used, so all methods must be
    defined in this file and must not be added to it from other files.

    Naming convention:

        `box:name( ... )`    - modifies the box in place and returns it.
        `box:getName( ... )` - returns a new object, the original stays unchanged.

]]

--- [SHARED AND MENU]
---
--- A 2D axis-aligned bounding box, e.g. local bounds of a 2D mesh, a camera rectangle or a BVH node.
---
--- ```lua
--- local box = std.AABB2.fromPoints( { 0, 0, 1, 2 } )
--- print( box:getSize() ) -- 1 2
--- ```
---
---@class dreamwork.std.AABB2 : dreamwork.std.Object
---@field __class dreamwork.std.AABB2Class
---@field minX number The minimum X coordinate.
---@field minY number The minimum Y coordinate.
---@field maxX number The maximum X coordinate.
---@field maxY number The maximum Y coordinate.
local AABB2 = class.base( "AABB2", false )

--- [SHARED AND MENU]
---
--- The class used to create new `AABB2` instances.
---
--- ```lua
--- local empty = std.AABB2()
--- local unit = std.AABB2( 0, 0, 1, 1 )
--- ```
---
---@class dreamwork.std.AABB2Class : dreamwork.std.AABB2, dreamwork.std.Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `AABB2`.
---@field __base dreamwork.std.AABB2
---@overload fun( minX: number?, minY: number?, maxX: number?, maxY: number? ): dreamwork.std.AABB2
local AABB2Class = class.create( AABB2 )
std.AABB2 = AABB2Class

---@type fun( minX: number, minY: number, maxX: number, maxY: number ): dreamwork.std.AABB2
local AABB2_create

---@type fun( value: any ): is_aabb2: boolean
local isAABB2

if ffi == nil then

    ---@return dreamwork.std.AABB2
    function AABB2_create( minX, minY, maxX, maxY )
        return setmetatable( { minX = minX, minY = minY, maxX = maxX, maxY = maxY }, AABB2 )
    end

    --- [SHARED AND MENU]
    ---
    --- Returns `true` if the value is an `AABB2`.
    ---
    ---@param value any
    ---@return boolean is_aabb2
    ---@nodiscard
    function isAABB2( value )
        return debug_getmetatable( value ) == AABB2
    end

else

    local ffi_istype = ffi.istype

    local AABB2_ctype = ffi.metatype( "struct { double minX, minY, maxX, maxY; }", AABB2 )

    ---@return dreamwork.std.AABB2
    function AABB2_create( minX, minY, maxX, maxY )
        ---@diagnostic disable-next-line: return-type-mismatch
        return AABB2_ctype( minX, minY, maxX, maxY )
    end

    ---@param value any
    ---@return boolean is_aabb2
    ---@nodiscard
    function isAABB2( value )
        return ffi_istype( AABB2_ctype, value )
    end

end

AABB2Class.is = isAABB2

---@param minX number?
---@param minY number?
---@param maxX number?
---@param maxY number?
---@return dreamwork.std.AABB2 box2d
---@protected
function AABB2Class:__new( minX, minY, maxX, maxY )
    return AABB2_create(
        minX or math_huge, minY or math_huge,
        maxX or math_tiny, maxY or math_tiny
    )
end

---@return string str
---@protected
function AABB2:__represent()
    return string_format( "AABB2: %p [%f %f, %f %f]", self, self.minX, self.minY, self.maxX, self.maxY )
end

---@return string str
---@protected
function AABB2:__tostring()
    return string_format( "%f %f %f %f", self.minX, self.minY, self.maxX, self.maxY )
end

---@param other any
---@return boolean is_equal
---@protected
function AABB2:__eq( other )
    return isAABB2( other ) and
        self.minX == other.minX and self.minY == other.minY and
        self.maxX == other.maxX and self.maxY == other.maxY
end

--- [SHARED AND MENU]
---
--- Returns the bounds of the box.
---
---@return number minX, number minY, number maxX, number maxY
---@nodiscard
function AABB2:unpack()
    return self.minX, self.minY, self.maxX, self.maxY
end

--- [SHARED AND MENU]
---
--- Checks if the box is empty ( contains no points ), e.g. `AABB2()`.
---
---@return boolean is_empty `true` if any minimum is greater than its maximum.
---@nodiscard
function AABB2:isEmpty()
    return self.minX > self.maxX or self.minY > self.maxY
end

--- [SHARED AND MENU]
---
--- Grows the box to contain the point.
---
---@param x number The X coordinate of the point.
---@param y number The Y coordinate of the point.
---@return dreamwork.std.AABB2 box The same box.
function AABB2:expandPoint( x, y )
    self.minX, self.minY = math_min( self.minX, x ), math_min( self.minY, y )
    self.maxX, self.maxY = math_max( self.maxX, x ), math_max( self.maxY, y )
    return self
end

--- [SHARED AND MENU]
---
--- Grows the box to contain another box.
---
---@param box dreamwork.std.AABB2 The other box.
---@return dreamwork.std.AABB2 box The same box.
function AABB2:expand( box )
    self.minX, self.minY = math_min( self.minX, box.minX ), math_min( self.minY, box.minY )
    self.maxX, self.maxY = math_max( self.maxX, box.maxX ), math_max( self.maxY, box.maxY )
    return self
end

--- [SHARED AND MENU]
---
--- Checks if the point is inside the box, points on the edges count as inside.
---
---@param point dreamwork.std.Vector2 The point.
---@return boolean is_inside `true` if the box contains the point.
---@nodiscard
function AABB2:containsPoint( point )
    local x, y = point.x, point.y
    return x >= self.minX and x <= self.maxX and
        y >= self.minY and y <= self.maxY
end

--- [SHARED AND MENU]
---
--- Checks if two boxes overlap, touching boxes count as overlapping.
---
---@param box dreamwork.std.AABB2 The other box.
---@return boolean is_overlapping `true` if the boxes overlap.
---@nodiscard
function AABB2:intersects( box )
    return self.minX <= box.maxX and self.maxX >= box.minX and
        self.minY <= box.maxY and self.maxY >= box.minY
end

--- [SHARED AND MENU]
---
--- Finds where the ray `origin + direction * t` enters the box ( slab test ).
---
--- `t` is a fraction of `direction`, with a unit direction it is the distance.
--- A ray starting inside the box hits at `0`, rays along an edge count as hits.
---
---@param origin dreamwork.std.Vector2 The ray start.
---@param direction dreamwork.std.Vector2 The ray direction, doesn't have to be normalized.
---@param max_fraction number? The largest accepted `t`, defaults to `inf`.
---@return number | nil fraction The entry `t`, or `nil` if the ray misses.
---@nodiscard
function AABB2:intersectRay( origin, direction, max_fraction )
    local t_min, t_max = 0, max_fraction or math_huge

    for axis = 1, 2 do
        local o, d, lo, hi

        if axis == 1 then
            o, d, lo, hi = origin.x, direction.x, self.minX, self.maxX
        else
            o, d, lo, hi = origin.y, direction.y, self.minY, self.maxY
        end

        if lo > hi then
            return nil -- empty box, `( inf - o ) / d` would make an unbounded slab
        end

        if d == 0 then
            -- parallel to the slab, `( lo - o ) / 0` would give `0 * inf = nan` on the edge
            if o < lo or o > hi then
                return nil
            end
        else
            local inverse = 1 / d
            local t1, t2 = (lo - o) * inverse, (hi - o) * inverse
            t_min, t_max = math_max( t_min, math_min( t1, t2 ) ), math_min( t_max, math_max( t1, t2 ) )

            if t_min > t_max then
                return nil
            end
        end
    end

    return t_min
end

--- [SHARED AND MENU]
---
--- Returns the minimum corner of the box.
---
---@return dreamwork.std.Vector2 mins The new vector.
---@nodiscard
function AABB2:getMins()
    return Vector2Class( self.minX, self.minY )
end

--- [SHARED AND MENU]
---
--- Returns the maximum corner of the box.
---
---@return dreamwork.std.Vector2 maxs The new vector.
---@nodiscard
function AABB2:getMaxs()
    return Vector2Class( self.maxX, self.maxY )
end

--- [SHARED AND MENU]
---
--- Returns the center of the box.
---
---@return dreamwork.std.Vector2 center The new vector.
---@nodiscard
function AABB2:getCenter()
    return Vector2Class( (self.minX + self.maxX) * 0.5, (self.minY + self.maxY) * 0.5 )
end

--- [SHARED AND MENU]
---
--- Returns the half-size of the box.
---
---@return dreamwork.std.Vector2 extents The new vector.
---@nodiscard
function AABB2:getExtents()
    return Vector2Class( (self.maxX - self.minX) * 0.5, (self.maxY - self.minY) * 0.5 )
end

--- [SHARED AND MENU]
---
--- Returns the size of the box.
---
---@return dreamwork.std.Vector2 size The new vector.
---@nodiscard
function AABB2:getSize()
    return Vector2Class( self.maxX - self.minX, self.maxY - self.minY )
end

--- [SHARED AND MENU]
---
--- Calculates the area of the box.
---
---@return number area The area.
---@nodiscard
function AABB2:getArea()
    return (self.maxX - self.minX) * (self.maxY - self.minY)
end

--- [SHARED AND MENU]
---
--- Calculates the perimeter of the box, used as the 2D BVH split cost.
---
---@return number perimeter The perimeter.
---@nodiscard
function AABB2:getPerimeter()
    return 2 * ((self.maxX - self.minX) + (self.maxY - self.minY))
end

--- [SHARED AND MENU]
---
--- Creates the smallest box containing all points of the flat positions array.
---
--- ```lua
--- local box = std.AABB2.fromPoints( { x1, y1, x2, y2 } )
--- ```
---
---@param positions number[] The flat array of `x, y` pairs.
---@return dreamwork.std.AABB2 box The new box, empty if there are no points.
---@nodiscard
function AABB2Class.fromPoints( positions )
    local min_x, min_y, max_x, max_y = math_huge, math_huge, math_tiny, math_tiny

    for i = 1, #positions, 2 do
        local x, y = positions[ i ], positions[ i + 1 ]
        min_x, min_y = math_min( min_x, x ), math_min( min_y, y )
        max_x, max_y = math_max( max_x, x ), math_max( max_y, y )
    end

    return AABB2_create( min_x, min_y, max_x, max_y )
end
