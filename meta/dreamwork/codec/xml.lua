---@meta dreamwork.std.xml


--- The attributes of an element: the names in document order in the array part and the values by name.
---
--- ```lua
--- { "id", "class", id = "main", class = "wide" }
--- ```
---
---@class dreamwork.std.xml.Attributes
---@field [integer] string The attribute names in document order.
---@field [string] string The attribute values by name.

--- A child of an element, text or an element.
---
---@alias dreamwork.std.xml.Node string | dreamwork.std.xml.Element

--- An XML element: the name, the attributes and the children in document order in the array part.
---
--- ```lua
--- { name = "p", attributes = { "class", class = "note" }, "Hello ", { name = "b", "big" }, " world" }
--- ```
---
---@class dreamwork.std.xml.Element
---@field name string The element name, with the namespace prefix if there is one (`svg:rect`).
---@field attributes dreamwork.std.xml.Attributes | nil The attributes, `nil` if there are none.
---@field [integer] dreamwork.std.xml.Node The children in document order.

--- The options of `xml.decode`.
---
---@class dreamwork.std.xml.DecodeOptions
---@field keep_whitespace boolean? Whether to keep all whitespace in text, default is `false`.
---@field max_depth integer? The maximum nesting depth of elements, default is `512`.
---@field max_expansion integer? The maximum number of bytes DOCTYPE entities may produce in one document, default is `1048576`.
