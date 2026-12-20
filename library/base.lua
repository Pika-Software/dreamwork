---@meta _

raw.getmetatable = debug.getmetatable

raw.setmetatable = debug.setmetatable

--- [SHARED AND MENU]
---
--- Returns the value of the given key in the metatable of the given value.
---
--- Returns `nil` if not found.
---
---@param value any The value to get the metatable from.
---@param key string The searchable key.
---@return any | nil value The value of the given key.
---@nodiscard
function debug.getmetavalue(value, key, allow_index) end

--- [SHARED AND MENU]
---
--- Receives a value of any type and converts it to a string in a human-readable format.
---
--- If the metatable of `v` has a `__tostring` field, then `tostring` calls the corresponding value with `v` as argument, and uses the result of the call as its result.
---
--- Otherwise, if the metatable of `v` has a `__name` field with a string value, `tostring` may use that string in its final result.
---
--- For complete control of how numbers are converted, use [string.format](http://www.lua.org/manual/5.4/manual.html#pdf-string.format).
---
---
--- [View documents](http://www.lua.org/manual/5.4/manual.html#pdf-tostring)
---
---@param value any The value to convert to a string.
---@return string str The string representation of `value`.
---@nodiscard
function tostring(value) end

--- [SHARED AND MENU]
---
--- Returns the length of the given value.
---
---@param value any The value to get the length of.
---@return number length The length of the given value.
---@nodiscard
function len(value) end

--- [SHARED AND MENU]
---
--- Compares two values for equality.
---
--- Unlike Lua's `==` operator, this function invokes the `__eq` metamethod
--- from either operand if one is available. If neither operand defines
--- `__eq`, it falls back to the built-in equality operator.
---
---@param a any The first value to compare.
---@param b any The second value to compare.
---@return boolean is_equal `true` if the values are considered equal; otherwise `false`.
---@nodiscard
function equal(a, b) end

--- [SHARED AND MENU]
---
--- Compares two values, returning whether the first is less than the second.
---
--- Unlike Lua's `<` operator, this function invokes the `__lt` metamethod
--- from either operand if one is available. If neither operand defines
--- `__lt`, it falls back to the built-in less-than operator.
---
---@param a any The first value to compare.
---@param b any The second value to compare.
---@return boolean is_less_than `true` if `a` is less than `b`; otherwise `false`.
---@nodiscard
function lessThan(a, b) end

--- [SHARED AND MENU]
---
--- Compares two values, returning whether the first is less than or equal to the second.
---
--- Unlike Lua's `<=` operator, this function invokes the `__le` metamethod
--- from either operand if one is available. If neither operand defines
--- `__le`, it falls back to the built-in less-than-or-equal operator.
---
---@param a any The first value to compare.
---@param b any The second value to compare.
---@return boolean is_less_equal `true` if `a` is less than or equal to `b`; otherwise `false`.
---@nodiscard
function lessEqual(a, b) end

--- [SHARED AND MENU]
---
--- Returns binary size of the `value` as integer of bit/bytes.
---
---@param value any The value to get the size of.
---@param as_bytes boolean? Whether return size as bytes. By default: `false`
---@return integer | nil size The size of the `value`.
---@nodiscard
function sizeof(value, as_bytes) end

--- [SHARED AND MENU]
---
--- Returns the copy of the `value`.
---
---@generic T
---@param value T The value to copy.
---@return T copy The copy of the `value`.
---@nodiscard
function copy(value) end

--- [SHARED AND MENU]
---
--- If `e` has a metamethod `__tonumber`, calls it with `e` and `base` as arguments and returns its result.
---
--- When called with no `base`, `tonumber` tries to convert its argument to a number. If the argument is already a number or a string convertible to a number, then `tonumber` returns this number; otherwise, it returns `fail`.
---
--- The conversion of strings can result in integers or floats, according to the lexical conventions of Lua (see [§3.1](command:extension.lua.doc?["en-us/51/manual.html/3.1"])). The string may have leading and trailing spaces and a sign.
---
---
--- [View documents](command:extension.lua.doc?["en-us/51/manual.html/pdf-tonumber"])
---
---@param e any The value to convert to a number.
---@param base numberbase? The number base, default is `10`.
---@return number | nil x The number value of `e`, or `nil` if `e` cannot be converted to a number.
---@nodiscard
function tonumber(e, base) end

--- [SHARED AND MENU]
---
--- If `e` has a metamethod `__toboolean`, calls it with `e` as argument and returns its result.
---
--- Otherwise, returns `nil`.
---
---@param e any The value to convert to a `boolean`.
---@return boolean | nil bool The boolean value of `e`, or `nil` if `e` cannot be converted to a boolean.
---@nodiscard
function toboolean(e) end

tobool = toboolean

--- [SHARED AND MENU]
---
--- If `value` has a metamethod `__tocolor`, calls it with `value` as argument and returns its result.
---
--- Otherwise, returns `nil`.
---
---@param value any The value to convert to a `color`.
---@return Color | nil clr The color value of `value`, or `nil` if `value` cannot be converted to a color.
---@nodiscard
function tocolor(value) end

--- [SHARED AND MENU]
---
--- Checks if the value is valid.
---
---@param value any The value to check for validity.
---@return boolean is_valid `true` if object is still valid and should be kept alive, `false` otherwise.
---@nodiscard
function isValid(value) end
