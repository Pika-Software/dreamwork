---@meta _

--- [SHARED AND MENU]
---
--- Returns the current environment in use by the function.
---
---@param location integer | function Can be a Lua `function` or a `number` that specifies the function at that stack level.
---@return table fenv Specified function environment.
---@nodiscard
function getfenv(location) end

--- [SHARED AND MENU]
---
--- Sets the environment of the specified function.
---
---@generic F: function
---@param location integer | F Can be a Lua `function` or a `number` that specifies the function at that stack level.
---@param env table The environment table to set.
---@return F location The function with the updated environment.
function setfenv(location, env) end

--- [SHARED AND MENU]
---
--- Checks whether the value is a `table`.
---
---@param value any The value to check.
---@return boolean is_table `true` if the value is a `table`, `false` otherwise.
---@nodiscard
function isTable(value) end
