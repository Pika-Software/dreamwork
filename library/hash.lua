---@meta _

--- [SHARED AND MENU]
---
--- Returns the hash of the given value.
---
---@param value any The value to get the hash of.
---@return integer hash The hash of the given value.
---@nodiscard
function hash(value) end

--- [SHARED AND MENU]
---
--- Returns a hexadecimal string identifying the given value.
---
--- If `value`'s metatable defines a `__hash` metamethod, that function is called on `value`
--- and its integer result is formatted as hex. Otherwise the value's raw memory address is
--- used (via `%p`), which is stable for the lifetime of the value but has no meaning beyond
--- identifying it — this is mainly useful for tables, functions, threads, and userdata.
---
--- If `desired_length` is given, the resulting string is padded with leading zeros to reach
--- that length, or truncated from the left if it's already longer.
---
---@param value any The value to get a hexadecimal identifier for.
---@param desired_length integer? The exact length the returned string should be. If omitted, the natural length is used.
---@return string hex_str The hexadecimal identifier of `value`, optionally padded or truncated to `desired_length`.
---@nodiscard
function tohex(value, desired_length) end
