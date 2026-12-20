---@meta _

--- [SHARED AND MENU]
---
--- The Fletcher-16 checksum calculation object.
---
--- ```lua
--- print( checksum.Fletcher16():update( "hi" ):digest() ) -- 15057
--- ```
---
---@class checksum.Fletcher16 : Object
---@field __class checksum.Fletcher16Class
---@field DigestSize integer The size of the checksum in bytes.
---@field protected a integer The first part of the checksum.
---@field protected b integer The second part of the checksum.
local Fletcher16 = {}

Fletcher16.DigestSize = 2

---@protected
function Fletcher16:__init() end

--- [SHARED AND MENU]
---
--- Resets checksum to the initial value.
---
---@return checksum.Fletcher16 self
function Fletcher16:reset() end

--- [SHARED AND MENU]
---
--- Updates checksum with the specified string.
---
---@param raw_str string The string is used to update checksum.
---@return checksum.Fletcher16 self
function Fletcher16:update(raw_str) end

--- [SHARED AND MENU]
---
--- Finalizes checksum calculation and returns the resulting checksum.
---
---@return integer checksum The final checksum value, which is greater or equal to 0, and less than 2^16 (0x10000).
---@nodiscard
function Fletcher16:digest() end

--- [SHARED AND MENU]
---
--- The class used to create new Fletcher-16 checksum calculation instances.
---
--- See [Fletcher's checksum](https://en.wikipedia.org/wiki/Fletcher%27s_checksum) for the definition of the Fletcher-16 checksum.
---
--- [Fletcher Online](https://www.convertcase.com/hashing/fletcher-checksum)
---
--- ```lua
--- print( checksum.Fletcher16.digest( "hi" ) ) -- 15057
--- ```
---
---@class checksum.Fletcher16Class : checksum.Fletcher16, Class
---@field __base checksum.Fletcher16
---@overload fun(): checksum.Fletcher16
checksum.Fletcher16 = {}

--- [SHARED AND MENU]
---
--- Calculates the Fletcher-16 checksum of the specified string.
---
---@param raw_str string The string is used to calculate checksum.
---@return integer checksum The checksum value, which is greater or equal to 0, and less than 2^16 (0x10000).
---@nodiscard
function checksum.Fletcher16.digest(raw_str) end

--- [SHARED AND MENU]
---
--- The Fletcher-32 checksum calculation object.
---
--- ```lua
--- print( checksum.Fletcher32():update( "hi" ):digest() ) -- 1768450408
--- ```
---
---@class checksum.Fletcher32 : checksum.Fletcher16
---@field __parent checksum.Fletcher16
---@field __class checksum.Fletcher32Class
---@field protected pending integer | nil The trailing byte of an odd-length update, waiting for its pair.
local Fletcher32 = {}

Fletcher32.DigestSize = 4

---@protected
function Fletcher32:__init() end

--- [SHARED AND MENU]
---
--- Resets checksum to the initial value.
---
---@return checksum.Fletcher32 self
function Fletcher32:reset() end

--- [SHARED AND MENU]
---
--- Updates checksum with the specified string.
---
--- The data is processed as little-endian 16-bit words.
---
---@param raw_str string The string is used to update checksum.
---@return checksum.Fletcher32 self
function Fletcher32:update(raw_str) end

--- [SHARED AND MENU]
---
--- Finalizes checksum calculation and returns the resulting checksum.
---
--- A trailing odd byte is padded with zero.
---
---@return integer checksum The final checksum value, which is greater or equal to 0, and less than 2^32 (0x100000000).
---@nodiscard
function Fletcher32:digest() end

--- [SHARED AND MENU]
---
--- The class used to create new Fletcher-32 checksum calculation instances.
---
--- See [Fletcher's checksum](https://en.wikipedia.org/wiki/Fletcher%27s_checksum) for the definition of the Fletcher-32 checksum.
---
--- [Fletcher Online](https://www.convertcase.com/hashing/fletcher-checksum)
---
--- ```lua
--- print( checksum.Fletcher32.digest( "hi" ) ) -- 1768450408
--- ```
---
---@class checksum.Fletcher32Class : checksum.Fletcher32, checksum.Fletcher16Class
---@field __parent checksum.Fletcher16Class
---@field __base checksum.Fletcher32
---@overload fun(): checksum.Fletcher32
checksum.Fletcher32 = {}

--- [SHARED AND MENU]
---
--- Calculates the Fletcher-32 checksum of the specified string.
---
---@param raw_str string The string is used to calculate checksum.
---@return integer checksum The checksum value, which is greater or equal to 0, and less than 2^32 (0x100000000).
---@nodiscard
function checksum.Fletcher32.digest(raw_str) end
