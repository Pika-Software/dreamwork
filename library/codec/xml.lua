---@meta _

--- [SHARED AND MENU]
---
--- The XML format, a markup language for documents and data.
---
--- Follows [XML 1.0 (Fifth Edition)](https://www.w3.org/TR/xml/) as a non-validating processor: documents must be well-formed,
--- the internal DOCTYPE subset is read (general entities and attribute defaults), external entities are never loaded.
---
--- Elements are plain tables: `name`, `attributes` (or `nil`) and the children (strings and elements) in document order in the array part.
---
--- ```lua
--- local root = xml.decode( '<p class="note">Hello <b>big</b> world</p>' )
--- -- { name = "p", attributes = { "class", class = "note" }, "Hello ", { name = "b", "big" }, " world" }
---
--- print( xml.encode( root ) ) -- <p class="note">Hello <b>big</b> world</p>
--- ```
---@class xml
xml = {}

--- The internal DOCTYPE subset of a document.
---
---@class xml.DTD
---@field entities table<string, string> The replacement text of internal general entities.
---@field external table<string, "external" | "unparsed"> The external general entities.
---@field defaults table<string, xml.Attributes> The default attributes by element name.
---@field expanded table<string, string> The expanded replacement text by entity name.
---@field expanding table<string, boolean> The entities being expanded, to detect recursion.
---@field used integer The number of bytes produced by entity references so far.
---@field limit integer The maximum of `used`.
---@field lenient boolean Whether undeclared entities are kept, they can be declared in parts that are never read.

--- [SHARED AND MENU]
---
--- Decodes an XML document into its root element.
---
--- Elements are plain tables: `name`, `attributes` (`nil` without attributes, names in document order in the array part)
--- and the children in document order in the array part, text is merged into strings, CDATA sections become text.
---
--- By default the text of text-only elements is trimmed, in mixed content only indentation (whitespace with line breaks) is removed
--- and whitespace-only text is skipped. With `keep_whitespace` or `xml:space="preserve"` all text is kept exactly as written.
---
--- Comments, processing instructions and the DOCTYPE are not part of the result.
---
--- Raises a `DecodeError` (with the byte position of the problem) on documents that are not well-formed.
---
---@param xml_str string The XML document.
---@param options xml.DecodeOptions? The decoding options.
---@return xml.Element root The root element.
function xml.decode(xml_str, options) end

--- [SHARED AND MENU]
---
--- Encodes an element into an XML string, without the XML declaration.
---
--- Attributes are written in the order of the names in the array part of `attributes`, other names follow sorted.
---
--- Children that are not elements are written as text (numbers via `tostring`), adjacent strings are not separated.
---
--- Pretty output indents only element content, text and mixed content are written as they are, so decoding gives the same tree.
---
--- Raises an `EncodeError` for invalid element or attribute names, characters XML 1.0 can not represent,
--- or nesting deeper than `max_depth` levels (circular references).
---
---@param element xml.Element The root element.
---@param pretty boolean? Whether to indent element content, default is `false`.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string xml_str The XML string.
---@nodiscard
function xml.encode(element, pretty, max_depth) end

--- [SHARED AND MENU]
---
--- Returns the element or attribute value at `path` relative to `element`.
---
--- `path` is a list of `/`-separated steps: an element name or `*` for any element, optionally with a 1-based index
--- among the matching children (`child[2]`), and an optional last `@name` step for an attribute value.
---
--- An empty path returns `element` itself.
---
--- ```lua
--- local root = xml.decode( '<list><item id="a"/><item id="b"><name>B</name></item></list>' )
---
--- print( xml.query( root, "item[2]/@id" ) ) -- b
--- print( xml.text( xml.query( root, "item[2]/name" ) ) ) -- B
--- ```
---
--- Raises a `DecodeError` (with the position in `path`) on a malformed path.
---
---@param element xml.Element The element to start from.
---@param path string The path, for example `child[2]/title` or `child/@id`.
---@return xml.Element | string | nil value The element or attribute value, or `nil` if there is none.
---@nodiscard
function xml.query(element, path) end

--- [SHARED AND MENU]
---
--- Returns the text of the element and all its descendants in document order, like `textContent` in the DOM.
---
---@param element xml.Element The element.
---@return string text The text, empty if there is none.
---@nodiscard
function xml.text(element) end

--- [SHARED AND MENU]
---
--- Returns a simplified, lossy table of the element, handy for data documents.
---
--- Child elements are stored by name, elements without child elements become their text,
--- children with the same name become a list in document order, the direct text of the element is stored in `[1]`.
---
--- Attributes, the positions of text and the order of differently named children are not included.
---
--- ```lua
--- local config = xml.simplify( xml.decode( "<config><name>srv</name><port>27015</port><port>27016</port></config>" ) )
---
--- print( config.name, config.port[ 2 ] ) -- srv 27016
--- ```
---
---@param element xml.Element The element.
---@return table result The simplified table.
---@nodiscard
function xml.simplify(element) end
