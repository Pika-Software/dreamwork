---@meta _

--- [SHARED AND MENU]
---
--- Prints the given arguments to the console.
---
---@param ... any The arguments to print.
function print(...) end

--- [SHARED AND MENU]
---
--- Prints a formatted string to the console.
---
--- Basically the same as `print( string.format( fmt, ... ) )`
---
---@param fmt string The format string.
---@param ... any The arguments to format/interpolate.
function printf(fmt, ...) end

--- [SHARED AND MENU]
---
--- Prints the contents of a table to the engine console as a colorized, indented,
--- pseudo-Lua literal, recursing into any nested tables.
---
--- String keys are printed as escaped bare keys, non-string keys are printed as `[ key ]`,
--- and values are rendered with `represent`.
---
--- Nested tables are expanded as `{ ... }` blocks and indented one level deeper for each
--- level of nesting; if a nested table has already been visited higher up the current
--- branch (a cycle back to an ancestor, including `tbl` itself), it is printed inline
--- followed by a `-- RECURSION` comment instead of being expanded again.
---
--- If expanding a nested table would exceed `max_depth`, it is likewise printed inline
--- followed by a `-- TOO DEEP` comment instead of being walked further.
---
---@param tbl table The table to print the contents of.
---@param max_depth integer | nil The maximum depth of nested tables to recurse into. Defaults to `8`.
function printTable(tbl, max_depth) end

--- [SHARED AND MENU]
---
--- Prints the difference between two strings to the console.
---
--- The difference is computed with `string.diff` and printed inline as a single
--- colored line, terminated with a newline:
--- - unchanged parts are printed in gray;
--- - parts inserted in `b` are printed in green;
--- - parts removed from `a` are printed in red.
---
---@param a string The source string.
---@param b string The target string.
---@param minimal boolean? If `true`, prints the raw minimal edit script without the readability cleanup. Defaults to `false`.
function printDiff(a, b, minimal) end
