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

local Vector3Class = std.Vector3


--[[

    AABB3 structure:

        minX, minY, minZ, maxX, maxY, maxZ : number

    Bounds are flat numbers instead of two `Vector3` objects,
    so hot code ( BVH builds and traversals ) can read them without allocations.

    `AABB3()` is the empty box ( mins `+inf`, maxs `-inf` ), expanding it by
    the first point makes a box of zero size around that point.

    When `std.jit.ffi` is available, boxes are `struct { double minX, ..., maxZ; }` cdata
    objects, otherwise they are plain tables with the same keys.

    NOTE: In FFI mode `AABB3` is used as the `ffi.metatype` metatable, LuaJIT
    forbids modifying it after boxes start being used, so all methods must be
    defined in this file and must not be added to it from other files.

    Naming convention:

        `box:name( ... )`    - modifies the box in place and returns it.
        `box:getName( ... )` - returns a new object, the original stays unchanged.

]]


--- [SHARED AND MENU]
---
--- A 3D axis-aligned bounding box, e.g. local bounds of a mesh or a BVH node.
---
--- ```lua
--- local box = std.AABB3.fromPoints( { 0, 0, 0, 1, 2, 3 } )
--- print( box:getSize() ) -- 1 2 3
--- ```
---
---@class dreamwork.std.AABB3 : dreamwork.std.Object
---@field __class dreamwork.std.AABB3Class
---@field minX number The minimum X coordinate.
---@field minY number The minimum Y coordinate.
---@field minZ number The minimum Z coordinate.
---@field maxX number The maximum X coordinate.
---@field maxY number The maximum Y coordinate.
---@field maxZ number The maximum Z coordinate.
local AABB3 = class.base( "AABB3", false )

--- [SHARED AND MENU]
---
--- The class used to create new `AABB3` instances.
---
--- ```lua
--- local empty = std.AABB3()
--- local unit = std.AABB3( 0, 0, 0, 1, 1, 1 )
--- ```
---
---@class dreamwork.std.AABB3Class : dreamwork.std.AABB3, dreamwork.std.Class
---@field is fun( value: any ): boolean Returns `true` if the value is a `AABB3`.
---@field __base dreamwork.std.AABB3
---@overload fun( minX: number?, minY: number?, minZ: number?, maxX: number?, maxY: number?, maxZ: number? ): dreamwork.std.AABB3
local AABB3Class = class.create( AABB3 )
std.AABB3 = AABB3Class

---@type fun( minX: number, minY: number, minZ: number, maxX: number, maxY: number, maxZ: number ): dreamwork.std.AABB3
local AABB3_create

---@type fun( value: any ): is_aabb3: boolean
local isAABB3

if ffi == nil then

    ---@return dreamwork.std.AABB3
    function AABB3_create( minX, minY, minZ, maxX, maxY, maxZ )
        return setmetatable( { minX = minX, minY = minY, minZ = minZ, maxX = maxX, maxY = maxY, maxZ = maxZ }, AABB3 )
    end

    --- [SHARED AND MENU]
    ---
    --- Returns `true` if the value is an `AABB3`.
    ---
    ---@param value any
    ---@return boolean is_aabb3
    ---@nodiscard
    function isAABB3( value )
        return debug_getmetatable( value ) == AABB3
    end

else

    local ffi_istype = ffi.istype

    local AABB3_ctype = ffi.metatype( "struct { double minX, minY, minZ, maxX, maxY, maxZ; }", AABB3 )

    ---@return dreamwork.std.AABB3
    function AABB3_create( minX, minY, minZ, maxX, maxY, maxZ )
        ---@diagnostic disable-next-line: return-type-mismatch
        return AABB3_ctype( minX, minY, minZ, maxX, maxY, maxZ )
    end

    ---@param value any
    ---@return boolean is_aabb3
    ---@nodiscard
    function isAABB3( value )
        return ffi_istype( AABB3_ctype, value )
    end

end

AABB3Class.is = isAABB3

---@param minX number?
---@param minY number?
---@param minZ number?
---@param maxX number?
---@param maxY number?
---@param maxZ number?
---@return dreamwork.std.AABB3 box3d
---@protected
function AABB3Class:__new( minX, minY, minZ, maxX, maxY, maxZ )
    return AABB3_create(
        minX or math_huge, minY or math_huge, minZ or math_huge,
        maxX or math_tiny, maxY or math_tiny, maxZ or math_tiny
    )
end

---@return string str
---@protected
function AABB3:__represent()
    return string_format( "AABB3: %p [%f %f %f, %f %f %f]", self, self.minX, self.minY, self.minZ, self.maxX, self.maxY, self.maxZ )
end

---@return string str
---@protected
function AABB3:__tostring()
    return string_format( "%f %f %f %f %f %f", self.minX, self.minY, self.minZ, self.maxX, self.maxY, self.maxZ )
end

---@param other any
---@return boolean is_equal
---@protected
function AABB3:__eq( other )
    return isAABB3( other ) and
        self.minX == other.minX and self.minY == other.minY and self.minZ == other.minZ and
        self.maxX == other.maxX and self.maxY == other.maxY and self.maxZ == other.maxZ
end

--- [SHARED AND MENU]
---
--- Returns the bounds of the box.
---
---@return number minX, number minY, number minZ, number maxX, number maxY, number maxZ
---@nodiscard
function AABB3:unpack()
    return self.minX, self.minY, self.minZ, self.maxX, self.maxY, self.maxZ
end

--- [SHARED AND MENU]
---
--- Checks if the box is empty ( contains no points ), e.g. `AABB3()`.
---
---@return boolean is_empty `true` if any minimum is greater than its maximum.
---@nodiscard
function AABB3:isEmpty()
    return self.minX > self.maxX or self.minY > self.maxY or self.minZ > self.maxZ
end

--- [SHARED AND MENU]
---
--- Grows the box to contain the point.
---
---@param x number The X coordinate of the point.
---@param y number The Y coordinate of the point.
---@param z number The Z coordinate of the point.
---@return dreamwork.std.AABB3 box The same box.
function AABB3:expandPoint( x, y, z )
    self.minX, self.minY, self.minZ = math_min( self.minX, x ), math_min( self.minY, y ), math_min( self.minZ, z )
    self.maxX, self.maxY, self.maxZ = math_max( self.maxX, x ), math_max( self.maxY, y ), math_max( self.maxZ, z )
    return self
end

--- [SHARED AND MENU]
---
--- Grows the box to contain another box.
---
---@param box dreamwork.std.AABB3 The other box.
---@return dreamwork.std.AABB3 box The same box.
function AABB3:expand( box )
    self.minX, self.minY, self.minZ = math_min( self.minX, box.minX ), math_min( self.minY, box.minY ), math_min( self.minZ, box.minZ )
    self.maxX, self.maxY, self.maxZ = math_max( self.maxX, box.maxX ), math_max( self.maxY, box.maxY ), math_max( self.maxZ, box.maxZ )
    return self
end

--- [SHARED AND MENU]
---
--- Checks if the point is inside the box, points on the surface count as inside.
---
---@param point dreamwork.std.Vector3 The point.
---@return boolean is_inside `true` if the box contains the point.
---@nodiscard
function AABB3:containsPoint( point )
    local x, y, z = point.x, point.y, point.z
    return x >= self.minX and x <= self.maxX and
        y >= self.minY and y <= self.maxY and
        z >= self.minZ and z <= self.maxZ
end

--- [SHARED AND MENU]
---
--- Checks if two boxes overlap, touching boxes count as overlapping.
---
---@param box dreamwork.std.AABB3 The other box.
---@return boolean is_overlapping `true` if the boxes overlap.
---@nodiscard
function AABB3:intersects( box )
    return self.minX <= box.maxX and self.maxX >= box.minX and
        self.minY <= box.maxY and self.maxY >= box.minY and
        self.minZ <= box.maxZ and self.maxZ >= box.minZ
end

--- [SHARED AND MENU]
---
--- Finds where the ray `origin + direction * t` enters the box ( slab test ).
---
--- `t` is a fraction of `direction`, with a unit direction it is the distance.
--- A ray starting inside the box hits at `0`, rays along a face count as hits.
---
---@param origin dreamwork.std.Vector3 The ray start.
---@param direction dreamwork.std.Vector3 The ray direction, doesn't have to be normalized.
---@param max_fraction number? The largest accepted `t`, defaults to `inf`.
---@return number | nil fraction The entry `t`, or `nil` if the ray misses.
---@nodiscard
function AABB3:intersectRay( origin, direction, max_fraction )
    local t_min, t_max = 0, max_fraction or math_huge

    for axis = 1, 3 do
        local o, d, lo, hi

        if axis == 1 then
            o, d, lo, hi = origin.x, direction.x, self.minX, self.maxX
        elseif axis == 2 then
            o, d, lo, hi = origin.y, direction.y, self.minY, self.maxY
        else
            o, d, lo, hi = origin.z, direction.z, self.minZ, self.maxZ
        end

        if lo > hi then
            return nil -- empty box, `( inf - o ) / d` would make an unbounded slab
        end

        if d == 0 then
            -- parallel to the slab, `( lo - o ) / 0` would give `0 * inf = nan` on the surface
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
---@return dreamwork.std.Vector3 mins The new vector.
---@nodiscard
function AABB3:getMins()
    return Vector3Class( self.minX, self.minY, self.minZ )
end

--- [SHARED AND MENU]
---
--- Returns the maximum corner of the box.
---
---@return dreamwork.std.Vector3 maxs The new vector.
---@nodiscard
function AABB3:getMaxs()
    return Vector3Class( self.maxX, self.maxY, self.maxZ )
end

--- [SHARED AND MENU]
---
--- Returns the center of the box.
---
---@return dreamwork.std.Vector3 center The new vector.
---@nodiscard
function AABB3:getCenter()
    return Vector3Class( (self.minX + self.maxX) * 0.5, (self.minY + self.maxY) * 0.5, (self.minZ + self.maxZ) * 0.5 )
end

--- [SHARED AND MENU]
---
--- Returns the half-size of the box.
---
---@return dreamwork.std.Vector3 extents The new vector.
---@nodiscard
function AABB3:getExtents()
    return Vector3Class( (self.maxX - self.minX) * 0.5, (self.maxY - self.minY) * 0.5, (self.maxZ - self.minZ) * 0.5 )
end

--- [SHARED AND MENU]
---
--- Returns the size of the box.
---
---@return dreamwork.std.Vector3 size The new vector.
---@nodiscard
function AABB3:getSize()
    return Vector3Class( self.maxX - self.minX, self.maxY - self.minY, self.maxZ - self.minZ )
end

--- [SHARED AND MENU]
---
--- Calculates the surface area of the box, used as the BVH split cost.
---
---@return number area The surface area.
---@nodiscard
function AABB3:getSurfaceArea()
    local x, y, z = self.maxX - self.minX, self.maxY - self.minY, self.maxZ - self.minZ
    return 2 * (x * y + y * z + x * z)
end

--- [SHARED AND MENU]
---
--- Creates the smallest box containing all points of the flat positions array.
---
--- ```lua
--- local box = std.AABB3.fromPoints( { x1, y1, z1, x2, y2, z2 } )
--- ```
---
---@param positions number[] The flat array of `x, y, z` triples.
---@return dreamwork.std.AABB3 box The new box, empty if there are no points.
---@nodiscard
function AABB3Class.fromPoints( positions )
    local min_x, min_y, min_z = math_huge, math_huge, math_huge
    local max_x, max_y, max_z = math_tiny, math_tiny, math_tiny

    for i = 1, #positions, 3 do
        local x, y, z = positions[ i ], positions[ i + 1 ], positions[ i + 2 ]
        min_x, min_y, min_z = math_min( min_x, x ), math_min( min_y, y ), math_min( min_z, z )
        max_x, max_y, max_z = math_max( max_x, x ), math_max( max_y, y ), math_max( max_z, z )
    end

    return AABB3_create( min_x, min_y, min_z, max_x, max_y, max_z )
end
