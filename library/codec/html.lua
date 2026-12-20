---@meta _

--- [SHARED AND MENU]
---
--- The HTML format, the markup language of web pages.
---
--- Parsing follows the [WHATWG HTML](https://html.spec.whatwg.org/multipage/parsing.html) tokenizer and tree construction:
--- it never fails, optional end tags, misnested formatting elements, tables and `svg`/`math` content are handled like in a browser.
---
--- Pages are built with `html.h` and written with `html.encode`, which escapes all text and refuses output that would parse differently.
---
--- ```lua
--- local h = html.h
---
--- local page = html.document( "Players",
---     h( "h1", nil, "Online players" ),
---     h( "ul", { class = "players" }, names ) -- arrays are appended, strings are always escaped
--- )
---
--- print( html.encode( page, true ) )
---
--- local document = html.parse( [[<ul id="list"><li>One<li class="active">Two</ul>]] )
--- print( document:querySelector( "#list > li.active" ):getText() ) -- Two
--- ```
---@class html
html = {}

--- [SHARED AND MENU]
---
--- A HTML node: an element, or the document itself with the name `#document`.
---
--- Children (text, elements and `html.raw` markup) are kept in the array part in document order, like `xml` elements,
--- so `#node` is the number of children and `node[ 1 ]` the first one.
---
---@class html.Node : Object
---@field __class html.NodeClass
---@field name string The tag name, lowercase for HTML elements, as written for `svg` and `math` content, `#document` for documents.
---@field attributes html.Attributes | nil The attributes in document order, or `nil` when there are none.
---@field parent html.Node | nil The parent node.
---@field doctype string | nil The DOCTYPE of a document, e.g. `html`.
---@field [integer] html.Child
local Node = {}

--- [SHARED AND MENU]
---
--- The HTML node class, `html.Node( name, attributes, ... )` works like `html.h`.
---
---@class html.NodeClass : html.Node, Class
---@field __base html.Node
---@overload fun( name: string, attributes: ( table | html.Child )?, ...: any ): html.Node
local NodeClass = {}

html.Node = NodeClass

--- [SHARED AND MENU]
---
--- Checks whether the value is a `html.Node`.
---
---@param value any
---@return boolean is_node
---@nodiscard
function NodeClass.is(value) end

--- [SHARED AND MENU]
---
--- Marks trusted markup that `html.encode` writes as is, e.g. a snippet from a template.
---
--- Never pass user input here, it is not escaped or checked.
---
---@param markup string The markup.
---@return html.Raw raw
---@nodiscard
function html.raw(markup) end

--- [SHARED AND MENU]
---
--- Escapes the string for HTML text, or for a double-quoted attribute value.
---
---@param str string The string to escape.
---@param is_attribute boolean? Whether the string is an attribute value, defaults to `false`.
---@return string escaped The escaped string.
---@nodiscard
function html.escape(str, is_attribute) end

---@param name string
---@param attributes ( table | html.Child )?
---@param ... any
---@protected
function Node:__init(name, attributes, ...) end

--- [SHARED AND MENU]
---
--- Creates an element, the page builder.
---
--- Attributes are a plain table: `true` makes a boolean attribute, `false` and `nil` leave it out, arrays are joined with spaces (`class = { "a", "b" }`).
--- Names listed in the array part keep that order (`{ "type", "name", type = "text", name = "q" }`), the others are sorted.
---
--- Children are text (always escaped), nodes, `html.raw` markup, numbers and plain arrays of children; `nil`, `false` and `true` are skipped,
--- so `is_admin and h( "a", ... )` works. Pass `nil` attributes before a children array, a plain table there is attributes.
---
--- ```lua
--- local h = html.h
---
--- local list = h( "ul", { id = "list" },
---     h( "li", nil, "One" ),
---     h( "li", { class = { "item", active and "active" } }, "Two" ),
---     items -- { h( "li", nil, "Three" ), ... }
--- )
---
--- print( list ) -- <ul id="list"><li>One</li><li class="item active">Two</li>...</ul>
--- ```
---
---@param name string The tag name.
---@param attributes ( table | html.Child )? The attributes, or the first child when it is not a plain table.
---@param ... any The children.
---@return html.Node element The new element.
---@nodiscard
function html.h(name, attributes, ...) end

--- [SHARED AND MENU]
---
--- Creates a HTML5 document: `<!DOCTYPE html>`, `html`, `head` with the UTF-8 charset and the title, and `body` with the given children.
---
---@param title string? The title of the document.
---@param ... any The children of `body`, see `html.h`.
---@return html.Node document The document node.
---@nodiscard
function html.document(title, ...) end

--- [SHARED AND MENU]
---
--- Checks whether the node is a void element, which has no end tag and no children, like `br` or `img`.
---
---@return boolean is_void
---@nodiscard
function Node:isVoid() end

--- [SHARED AND MENU]
---
--- Checks whether the node is a document.
---
---@return boolean is_document
---@nodiscard
function Node:isDocument() end

--- [SHARED AND MENU]
---
--- Checks whether the node has no children.
---
---@return boolean is_empty
---@nodiscard
function Node:isEmpty() end

--- [SHARED AND MENU]
---
--- Returns the value of the attribute with the given name or `nil` if not found.
---
---@param name string The name of the attribute to get.
---@return nil | string value The value of the attribute or `nil` if not found.
---@nodiscard
function Node:getAttribute(name) end

--- [SHARED AND MENU]
---
--- Sets the value of the attribute, new attributes are added last.
---
--- `true` sets a boolean attribute, `nil` or `false` removes it, arrays are joined with spaces.
---
---@param name string The name of the attribute to set.
---@param value any The value of the attribute.
---@return html.Node self The node itself, for chaining.
function Node:setAttribute(name, value) end

--- [SHARED AND MENU]
---
--- Checks whether the node has the attribute with the given name.
---
---@param name string The name of the attribute.
---@return boolean has_attribute
---@nodiscard
function Node:hasAttribute(name) end

--- [SHARED AND MENU]
---
--- Removes the attribute with the given name.
---
---@param name string The name of the attribute to remove.
---@return html.Node self The node itself, for chaining.
function Node:removeAttribute(name) end

--- [SHARED AND MENU]
---
--- Checks whether the node has the given class in its `class` attribute.
---
---@param name string The class name.
---@return boolean has_class
---@nodiscard
function Node:hasClass(name) end

--- [SHARED AND MENU]
---
--- Adds the class to the `class` attribute of the node.
---
---@param name string The class name.
---@return html.Node self The node itself, for chaining.
function Node:addClass(name) end

--- [SHARED AND MENU]
---
--- Removes the class from the `class` attribute of the node, the attribute is removed when no classes are left.
---
---@param name string The class name.
---@return html.Node self The node itself, for chaining.
function Node:removeClass(name) end

--- [SHARED AND MENU]
---
--- Appends children, see `html.h` for the accepted values; nodes are moved from their old parent.
---
---@param ... any The children to append.
---@return html.Node self The node itself, for chaining.
function Node:append(...) end

--- [SHARED AND MENU]
---
--- Inserts a child at the given index, nodes are moved from their old parent first.
---
---@param index integer The index to insert at, clamped to the children range, negative indices count from the end (`-1` appends).
---@param value html.Child | any The child, values other than nodes and `html.raw` markup are converted to text.
---@return html.Node self The node itself, for chaining.
function Node:insert(index, value) end

--- [SHARED AND MENU]
---
--- Removes the node from its parent.
---
---@return html.Node self The node itself, for chaining.
function Node:detach() end

--- [SHARED AND MENU]
---
--- Removes the child at the given index or the given child node.
---
---@param child integer | html.Node The index of the child, negative indices count from the end, or the child node.
---@return html.Child | nil removed The removed child, or `nil` if not found.
function Node:remove(child) end

--- [SHARED AND MENU]
---
--- Removes all children of the node.
---
---@return html.Node self The node itself, for chaining.
function Node:clear() end

--- [SHARED AND MENU]
---
--- Returns the text of the node and all its descendants, like `textContent` in the browser DOM, `html.raw` markup is skipped.
---
---@return string text
---@nodiscard
function Node:getText() end

--- [SHARED AND MENU]
---
--- Replaces all children of the node with the given text.
---
---@param text string | any The text, other values are converted to strings.
---@return html.Node self The node itself, for chaining.
function Node:setText(text) end

--- [SHARED AND MENU]
---
--- Returns the first child element of the node, skipping text.
---
---@return html.Node | nil element
---@nodiscard
function Node:getFirstElement() end

--- [SHARED AND MENU]
---
--- Returns the child elements of the node, skipping text.
---
---@return html.Node[] elements
---@return integer count
---@nodiscard
function Node:getElements() end

---@alias html.Selector html.SelectorCompound[][]

---@class html.SelectorAttribute
---@field name string The name as written.
---@field lower string The lowercase name, HTML attribute names are case-insensitive.
---@field operator string | nil
---@field value string
---@field insensitive boolean

---@class html.SelectorPseudo
---@field name string
---@field a integer
---@field b integer
---@field group html.Selector | nil

---@class html.SelectorCompound
---@field combinator nil | string The relation to the compound on the left: `" "`, `">"`, `"+"` or `"~"`.
---@field tag nil | string
---@field id nil | string
---@field classes nil | string[]
---@field attributes nil | html.SelectorAttribute[]
---@field pseudos nil | html.SelectorPseudo[]

--- [SHARED AND MENU]
---
--- Returns the first descendant element with the given `id`, or `nil` if not found.
---
---@param id string The id of the element.
---@return html.Node | nil element
---@nodiscard
function Node:getElementById(id) end

--- [SHARED AND MENU]
---
--- Returns all descendant elements with the given tag name, `*` matches all elements.
---
---@param name string The tag name, case-insensitive.
---@return html.Node[] elements
---@return integer count
---@nodiscard
function Node:getElementsByTagName(name) end

--- [SHARED AND MENU]
---
--- Returns all descendant elements that have all of the given whitespace-separated classes.
---
---@param names string The class names, separated by whitespace.
---@return html.Node[] elements
---@return integer count
---@nodiscard
function Node:getElementsByClassName(names) end

--- [SHARED AND MENU]
---
--- Returns the first descendant element matching the CSS selector, or `nil` if not found.
---
--- Supported: type, `*`, `#id`, `.class`, attributes `[a]`, `[a=v]`, `[a~=v]`, `[a|=v]`, `[a^=v]`, `[a$=v]`, `[a*=v]` with optional `i` flag,
--- combinators ` `, `>`, `+`, `~`, selector lists `,`,
--- pseudo-classes `:first-child`, `:last-child`, `:only-child`, `:nth-child()`, `:nth-last-child()`, the `-of-type` variants, `:empty`, `:root` and `:not()`.
---
--- Invalid selectors raise a `DecodeError` with the position in the selector.
---
---@param selector string The CSS selector.
---@return html.Node | nil element
---@nodiscard
function Node:querySelector(selector) end

--- [SHARED AND MENU]
---
--- Returns all descendant elements matching the CSS selector in document order, see `:querySelector()` for the supported syntax.
---
---@param selector string The CSS selector.
---@return html.Node[] elements
---@return integer count
---@nodiscard
function Node:querySelectorAll(selector) end

--- [SHARED AND MENU]
---
--- Checks whether the node matches the CSS selector, see `:querySelector()` for the supported syntax.
---
---@param selector string The CSS selector.
---@return boolean is_matching
---@nodiscard
function Node:matches(selector) end

--- [SHARED AND MENU]
---
--- Returns the closest element matching the CSS selector, starting with the node itself and going up through its ancestors.
---
---@param selector string The CSS selector.
---@return html.Node | nil element
---@nodiscard
function Node:closest(selector) end

--- [SHARED AND MENU]
---
--- Writes the node as HTML, like `outerHTML` in the browser DOM, documents start with their DOCTYPE.
---
--- Text and attribute values are escaped, empty `svg` and `math` elements are self-closed.
---
--- Raises an `EncodeError` instead of writing output that a browser would parse differently:
--- invalid tag or attribute names, `</script` inside `script` (also `style` and the other raw text elements),
--- elements inside raw text elements, children of void elements and nesting deeper than `max_depth` (circular references).
---
--- Pretty output puts the children of elements that contain only elements (not `span`, `a` and other inline ones) on separate lines,
--- text is never changed.
---
---@param node html.Node The node to write.
---@param pretty boolean? Whether to indent elements, defaults to `false`.
---@param max_depth integer? The maximum nesting depth, defaults to `512`.
---@return string markup The HTML.
---@nodiscard
function html.encode(node, pretty, max_depth) end

--- [SHARED AND MENU]
---
--- Returns the HTML of this node, see `html.encode`.
---
---@param pretty boolean? Whether to indent elements, defaults to `false`.
---@return string markup The HTML.
---@nodiscard
function Node:toString(pretty) end

--- [SHARED AND MENU]
---
--- Returns the HTML of the children of this node, like `innerHTML` in the browser DOM.
---
---@return string markup The HTML of the children.
---@nodiscard
function Node:getInnerHTML() end

---@return string
---@protected
function Node:__tostring() end

---@return string
---@protected
function Node:__represent() end

--- [SHARED AND MENU]
---
--- Parses HTML into a document node.
---
--- The parser is lenient like a browser and never fails: names are case-insensitive, attribute values may be unquoted or missing,
--- optional end tags (`p`, `li`, `td`, ...) are closed implicitly, misnested formatting elements are fixed (`<b>1<i>2</b>3</i>`),
--- `tbody` and `tr` are added in tables and misplaced table content is moved in front of the table.
--- Character references are decoded with the full WHATWG table, including the legacy ones without `;` (`&copy 2024`).
---
--- Not like a browser: missing `html`, `head` and `body` elements are not created, table parts outside of tables are kept,
--- comments and processing instructions are dropped, `script` content in `<!--` escapes is not special,
--- and `svg`/`math` tag and attribute names keep the case they are written in.
---
--- Elements deeper than `max_depth` are inserted, but their content goes next to them, like in browsers.
---
---@param html_str string The HTML to parse.
---@param options html.ParseOptions? The parse options.
---@return html.Node document The document node.
---@nodiscard
function html.parse(html_str, options) end

--- [SHARED AND MENU]
---
--- Replaces the children of the node with the parsed markup, like `innerHTML` in the browser DOM.
---
--- The markup is parsed in the context of the node, e.g. raw text in `script` or rows in `tbody`.
---
---@param markup string The HTML.
---@return html.Node self The node itself, for chaining.
function Node:setInnerHTML(markup) end
