---@meta dreamwork.std.yaml


--- A YAML scalar: string, number, boolean or `null`.
---
---@alias dreamwork.std.yaml.Primitive string | number | boolean | dreamwork.std.null

--- A YAML sequence, a list of YAML values.
---
---@alias dreamwork.std.yaml.Sequence dreamwork.std.yaml.Value[]

--- A YAML mapping, keys keep their type (strings, numbers, booleans, `null` or tables for complex keys).
---
---@alias dreamwork.std.yaml.Mapping table<dreamwork.std.yaml.Value, dreamwork.std.yaml.Value>

--- Any YAML value.
---
---@alias dreamwork.std.yaml.Value dreamwork.std.yaml.Primitive | dreamwork.std.yaml.Sequence | dreamwork.std.yaml.Mapping

--- A YAML document root, a mapping or a sequence.
---
---@alias dreamwork.std.yaml.Table dreamwork.std.yaml.Mapping | dreamwork.std.yaml.Sequence
