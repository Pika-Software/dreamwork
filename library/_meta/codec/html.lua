---@meta _


--- The attributes of an element: the names in document order in the array part and the values by name.
---
--- Boolean attributes have an empty value.
---
--- ```lua
--- { "type", "disabled", type = "checkbox", disabled = "" }
--- ```
---
---@class html.Attributes
---@field [integer] string The attribute names in document order.
---@field [string] string The attribute values by name.

--- Trusted markup created by `html.raw`, written by `html.encode` as is.
---
---@class html.Raw
---@field markup string The markup.

--- A child of a node: text, an element or `html.raw` markup.
---
---@alias html.Child string | html.Node | html.Raw

--- The options of `html.parse`.
---
---@class html.ParseOptions
---@field collapse_whitespace boolean? Whether to collapse whitespace like a browser renders it and drop indentation (not in `pre` and `textarea`), default is `false`.
---@field max_depth integer? The maximum nesting depth of elements, deeper elements get their content next to them, default is `512`.
