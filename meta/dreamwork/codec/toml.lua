---@meta dreamwork.std.toml


--- A TOML scalar: string (date-times included), number or boolean.
---
---@alias dreamwork.std.toml.Primitive string | number | boolean

--- A TOML array, a list of TOML values.
---
---@alias dreamwork.std.toml.Array dreamwork.std.toml.Value[]

--- A TOML table, keys are always strings.
---
---@alias dreamwork.std.toml.Table table<string, dreamwork.std.toml.Value>

--- Any TOML value.
---
---@alias dreamwork.std.toml.Value dreamwork.std.toml.Primitive | dreamwork.std.toml.Array | dreamwork.std.toml.Table
