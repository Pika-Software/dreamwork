---@meta _


--- A TOML scalar: string (date-times included), number or boolean.
---
---@alias toml.Primitive string | number | boolean

--- A TOML array, a list of TOML values.
---
---@alias toml.Array toml.Value[]

--- A TOML table, keys are always strings.
---
---@alias toml.Table table<string, toml.Value>

--- Any TOML value.
---
---@alias toml.Value toml.Primitive | toml.Array | toml.Table
