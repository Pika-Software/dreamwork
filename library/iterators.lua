---@meta _

--- [SHARED AND MENU]
---
--- If `t` has a metamethod `__pairs`, calls it with t as argument and returns the first three results from the call.
---
--- Otherwise, returns three values: the [next](command:extension.lua.doc?["en-us/54/manual.html/pdf-next"]) function, the table `t`, and `nil`, so that the construction
---
--- ```lua
---     for k,v in pairs(t) do body end
--- ```
---
--- will iterate over all key–value pairs of table `t`.
---
--- See function [next](command:extension.lua.doc?["en-us/54/manual.html/pdf-next"]) for the caveats of modifying the table during its traversal.
---
---@generic K, V
---@param tbl table<K, V>
---@param key K | nil
---@return K, V
---@nodiscard
function next(tbl, key) end

--- [SHARED AND MENU]
---
--- If `t` has a metamethod `__pairs`, calls it with t as argument and returns the first three results from the call.
---
--- Otherwise, returns three values: the [next](command:extension.lua.doc?["en-us/54/manual.html/pdf-next"]) function, the table `t`, and `nil`, so that the construction
--- ```lua
---     for k,v in pairs(t) do body end
--- ```
--- will iterate over all key–value pairs of table `t`.
---
--- See function [next](command:extension.lua.doc?["en-us/54/manual.html/pdf-next"]) for the caveats of modifying the table during its traversal.
---
---
--- [View documents](command:extension.lua.doc?["en-us/54/manual.html/pdf-pairs"])
---
---@generic K, V
---@param t table<K, V>
---@return fun( table: table<K, V>, index: ( K | nil ) ): K, V
---@return table<K, V>
---@nodiscard
function pairs(t) end

--- [SHARED AND MENU]
---
--- Returns the next value in the table `t`, with the given `index`.
---
---@param tbl table
---@param index integer
---@return integer | nil, any
---@nodiscard
function inext(tbl, index) end

--- [SHARED AND MENU]
---
--- Returns three values (an iterator function, the table `t`, and `0`) so that the construction
--- ```lua
---     for i,v in ipairs(t) do body end
--- ```
--- will iterate over the key–value pairs `(1,t[1]), (2,t[2]), ...`, up to the first absent index.
---
---
--- [View documents](command:extension.lua.doc?["en-us/51/manual.html/pdf-ipairs"])
---
---@generic V
---@param t V[]
---@return fun( table: V[], i: ( integer | nil ) ): integer, V
---@return V[]
---@return integer i
---@nodiscard
function ipairs(t) end

--- [SHARED AND MENU]
---
--- Returns the next non-integer key–value pair in the table `tbl`.
---
--- Integer keys (the array part) are skipped; only hash/map keys are yielded.
---
---@generic K, V
---@param tbl table<K, V>
---@param key K | nil
---@return K, V
---@nodiscard
function knext(tbl, key) end

--- [SHARED AND MENU]
---
--- Returns two values (an iterator function and the table `tbl`) so that the construction
--- ```lua
---     local t = { "a", "b", foo = 1, bar = 2 }
---
---     for k, v in kpairs( t ) do
---         print( k, v )
---     end
---
---     -- foo    1
---     -- bar    2
--- ```
--- will iterate over the non-integer key–value pairs of table `t` (the hash/map part).
---
--- Integer keys are skipped; use [ipairs](command:extension.lua.doc?["en-us/51/manual.html/pdf-ipairs"]) for the array part.
---
---@generic K, V
---@param tbl table<K, V>
---@return fun( table: table<K, V>, key: ( K | nil ) ): K, V
---@return table<K, V>
---@nodiscard
function kpairs(tbl) end

--- [SHARED AND MENU]
---
--- Creates a stateless numeric `for`-loop iterator that steps from `from` to `to`
--- (inclusive), incrementing (or decrementing) by `step` each iteration.
---
--- Intended to be used directly in a generic `for` loop,
--- e.g. `for i in range( 1, 10, 2 ) do ... end`.
---
---@param from integer The starting value of the range.
---@param to integer The ending value of the range (inclusive).
---@param step integer? The amount to step by each iteration. Defaults to `1`. Can be negative to count down.
---@return fun( break_point: integer, index: integer ): integer | nil iterator The iterator function to be used with a generic `for` loop.
---@return integer to The final value, passed through as the loop's invariant state.
---@return integer start The initial value, passed to the iterator on the first call.
---@nodiscard
function range(from, to, step) end
