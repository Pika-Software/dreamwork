---@meta _

--- [SHARED AND MENU]
---
--- The YAML format is a human-friendly data serialization language.
---
--- Follows [YAML 1.2.2](https://yaml.org/spec/1.2.2/) with the core schema.
---
---@class yaml
yaml = {}

--- [SHARED AND MENU]
---
--- Decodes a single YAML document into a Lua value.
---
--- Plain scalars are resolved with the core schema: `null`/`~`/empty become `null` (never `nil`), `true`/`false`, decimal, octal (`0o`) and hex (`0x`) integers, floats and `.inf`/`.nan` become numbers,
--- everything else stays a string. Quoted and block scalars are always strings.
---
--- Mappings and sequences become plain tables, keys keep their type (a `1:` key is the number `1`, complex keys are tables),
--- aliases share the anchored value, so a table can appear more than once in the result.
---
--- The core tags (`!!str`, `!!int`, `!!float`, `!!bool`, `!!null`) convert scalars, all other tags are accepted and ignored.
---
--- A leading UTF-8 BOM is skipped, nesting deeper than `max_depth` levels is rejected.
---
--- Raises a `DecodeError` (with the byte position of the problem) on malformed input or a stream with more than one document.
---
---@see yaml.decodeAll for multi-document streams.
---@see yaml.deserialize for mappings and sequences only.
---
---@param yaml_str string The YAML string to decode.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return yaml.Value | nil value The decoded value, `nil` for a stream without documents.
function yaml.decode(yaml_str, max_depth) end

--- [SHARED AND MENU]
---
--- Decodes every document of a YAML stream, documents are separated by `---` and `...` markers.
---
--- Values are converted like in `yaml.decode`, anchors and `%TAG` handles are scoped to their document.
---
--- Raises a `DecodeError` (with the byte position of the problem) on malformed input.
---
---@see yaml.decode for a single document.
---
---@param yaml_str string The YAML stream to decode.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return yaml.Value[] documents The decoded documents.
---@return integer document_count The number of documents.
function yaml.decodeAll(yaml_str, max_depth) end

--- [SHARED AND MENU]
---
--- Deserializes a single YAML document into a Lua table, the root must be a mapping or a sequence.
---
--- Values are converted like in `yaml.decode`.
---
--- Raises a `DecodeError` (with the byte position of the problem) on malformed input, more than one document or a non-table root.
---
---@see yaml.decode for any YAML value.
---
---@param yaml_str string The YAML string to deserialize.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return yaml.Table yaml_table The deserialized table.
function yaml.deserialize(yaml_str, max_depth) end

--- [SHARED AND MENU]
---
--- Encodes a Lua value into a YAML document, the root can be any value.
---
--- Block style (the default) ends with a line break, flow style is a single line like `{a: [1, 2]}`.
---
--- Tables with only sequential keys `1..n` (and empty tables, written as `[]`) become sequences, all other tables become mappings.
--- Mapping keys are sorted (numbers, strings, booleans, then the rest), keys keep their type (`1: a`), table keys become complex keys (`? `).
---
--- `nil` and `null` are written as `null`, numbers support `.inf` and `.nan`.
--- Strings are written plain when they read back as the same string, multi-line strings as literal blocks (`|`), everything else double-quoted.
---
--- Tables with a metatable are converted by the first available metamethod: `__toyaml` (must return a valid single-line YAML node, written as is), `__tonumber` (number) or `__tostring` (string).
---
--- Raises an `EncodeError` for any other value (functions, threads), keys that collide after conversion, or nesting deeper than `max_depth` levels (circular references).
---
---@see yaml.serialize for sequences and mappings only.
---
---@param value yaml.Value | nil The value to encode.
---@param flow boolean? Whether to write a single-line flow document, default is `false`.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string yaml_str The YAML string.
---@nodiscard
function yaml.encode(value, flow, max_depth) end

--- [SHARED AND MENU]
---
--- Serializes a Lua table into a YAML document, the root must be a sequence or a mapping.
---
--- Values are converted like in `yaml.encode`.
---
---@see yaml.encode for any value.
---
---@param tbl yaml.Table The table to serialize.
---@param flow boolean? Whether to write a single-line flow document, default is `false`.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string yaml_str The YAML string.
---@nodiscard
function yaml.serialize(tbl, flow, max_depth) end

--- [SHARED AND MENU]
---
--- Decodes a single YAML document and returns the value at `path`.
---
--- `path` is a jq-style path like in `json.query`: `.` (the root), `.name`, `["any key"]` and `[index]` steps, optionally prefixed with `.` (`.items[0]`, `.["a b"].c`, `.[-1]`).
---
--- Indices are 0-based like in jq, negative indices count from the end. A quoted step also matches a number key (`.["80"]` finds `80: http`).
---
--- Returns `nil` if the path does not exist (missing key, index out of range, stepping into a scalar), YAML `null` becomes `null`.
---
--- Unlike `json.query` the whole document is decoded and validated.
---
--- ```lua
--- print( yaml.query( "players:\n  - name: a\n  - name: b\n", ".players[-1].name" ) ) -- b
--- ```
---
--- Raises a `DecodeError` on a malformed path or malformed YAML.
---
---@see yaml.decode for the whole document.
---
---@param yaml_str string The YAML string to query.
---@param path string The jq-style path, for example `.a.b[0]`.
---@return yaml.Value | nil value The value at `path`, or `nil` if it does not exist.
function yaml.query(yaml_str, path) end
