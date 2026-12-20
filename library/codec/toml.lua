---@meta _

--- [SHARED AND MENU]
---
--- TOML is a minimal configuration file format that maps unambiguously to a hash table.
---
--- Follows [TOML 1.1.0](https://toml.io/en/v1.1.0).
---
---@class toml
toml = {}

--- [SHARED AND MENU]
---
--- Decodes a TOML document into a Lua table.
---
--- Tables and inline tables become tables with string keys, arrays and arrays of tables become sequences.
--- Integers and floats become numbers: integers beyond 2^53 are rounded to the nearest double, integers outside the 64-bit range are rejected.
---
--- Date-times have no Lua type and become RFC 3339 strings, normalized to a `T` separator, an upper-case `Z` and explicit seconds
--- (`1979-05-27 07:32Z` becomes `"1979-05-27T07:32:00Z"`), so offset and local date-times can be read with `time.fromISOString`.
--- Local dates stay `"1979-05-27"`, local times become `"07:32:00"`, fractional seconds keep their written digits.
---
--- A leading UTF-8 BOM is skipped, the document must be valid UTF-8, nesting of arrays and inline tables deeper than `max_depth` levels is rejected.
---
--- Raises a `DecodeError` (with the byte position of the problem) on malformed input, duplicate keys and redefined tables.
---
---@see toml.query for a single value.
---
---@param toml_str string The TOML string to decode.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return toml.Table toml_table The decoded table.
function toml.decode(toml_str, max_depth) end

--- [SHARED AND MENU]
---
--- Deserializes a TOML document into a Lua table, the same as `toml.decode` (a TOML document is always a table).
---
---@param toml_str string The TOML string to deserialize.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return toml.Table toml_table The deserialized table.
function toml.deserialize(toml_str, max_depth) end

--- [SHARED AND MENU]
---
--- Encodes a Lua table into a TOML document.
---
--- Pairs come first, then `[table]` and `[[array of tables]]` sections, keys are sorted (numbers first, then by their text).
--- Super-tables without own pairs stay implicit (`[a.b]` without `[a]`).
---
--- Tables with only sequential keys `1..n` become arrays, a non-empty array of non-empty mappings becomes an array of tables,
--- tables inside other arrays are written as inline tables, empty tables are written as `[]`.
--- Number and boolean keys are written as their text (`1 = "a"`).
---
--- Strings are written as basic strings (`"..."`), date-time strings stay strings since TOML date-times have no Lua type.
--- Integers up to 2^63 are written without a fraction, other numbers as floats (`inf`, `nan`, `-0.0`).
---
--- Tables with a metatable are converted by the first available metamethod: `__totoml` (must return a valid TOML value, written as is), `__tonumber` (number) or `__tostring` (string).
---
--- Raises an `EncodeError` for a root that is not a mapping, `nil`/`null` values (TOML has no null), functions and threads,
--- keys that collide after conversion, or nesting deeper than `max_depth` levels (circular references).
---
---@param tbl toml.Table The table to encode.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string toml_str The TOML string.
---@nodiscard
function toml.encode(tbl, max_depth) end

--- [SHARED AND MENU]
---
--- Serializes a Lua table into a TOML document, the same as `toml.encode`.
---
---@param tbl toml.Table The table to serialize.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string toml_str The TOML string.
---@nodiscard
function toml.serialize(tbl, max_depth) end

--- [SHARED AND MENU]
---
--- Decodes a TOML document and returns the value at `path`.
---
--- `path` is a jq-style path like in `json.query`: `.` (the root), `.name`, `["any key"]` and `[index]` steps, optionally prefixed with `.` (`.servers[0]`, `.["a b"].c`, `.[-1]`).
---
--- Indices are 0-based like in jq and only step into arrays, negative indices count from the end.
---
--- Returns `nil` if the path does not exist (missing key, index out of range, stepping into a scalar).
---
--- Unlike `json.query` the whole document is decoded and validated.
---
--- ```lua
--- print( toml.query( "[[players]]\nname = \"a\"\n[[players]]\nname = \"b\"\n", ".players[-1].name" ) ) -- b
--- ```
---
--- Raises a `DecodeError` on a malformed path or malformed TOML.
---
---@see toml.decode for the whole document.
---
---@param toml_str string The TOML string to query.
---@param path string The jq-style path, for example `.a.b[0]`.
---@return toml.Value | nil value The value at `path`, or `nil` if it does not exist.
function toml.query(toml_str, path) end
