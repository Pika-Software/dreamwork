---@meta _


--- A YAML scalar: string, number, boolean or `null`.
---
---@alias yaml.Primitive string | number | boolean | null

--- A YAML sequence, a list of YAML values.
---
---@alias yaml.Sequence yaml.Value[]

--- A YAML mapping, keys keep their type (strings, numbers, booleans, `null` or tables for complex keys).
---
---@alias yaml.Mapping table<yaml.Value, yaml.Value>

--- Any YAML value.
---
---@alias yaml.Value yaml.Primitive | yaml.Sequence | yaml.Mapping

--- A YAML document root, a mapping or a sequence.
---
---@alias yaml.Table yaml.Mapping | yaml.Sequence
