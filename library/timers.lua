---@meta _

--- [SHARED AND MENU]
---
--- Calls the `fn` function after `delay` seconds.
---
--- **Usage example:**
---
--- ```lua
--- setTimeout( function()
---     print( "Hello, world!" )
--- end, 5 ) -- Calls the function after 5 seconds.
--- ```
---
---@param fn function The callback function.
---@param delay number? The delay in seconds, default is `0`.
---@param ... any Additional arguments to pass to the callback function.
---@return integer timeout_id The identifier of the timeout, used to cancel it with `clearTimeout`.
function setTimeout(fn, delay, ...) end

--- [SHARED AND MENU]
---
--- Cancels a timeout created by `setTimeout`, so its callback will not be called.
---
--- **Usage example:**
---
--- ```lua
--- local timeout_id = setTimeout( function()
---     print( "This will never be printed." )
--- end, 5 )
---
--- clearTimeout( timeout_id )
--- ```
---
---@param timeout_id integer The identifier of the timeout returned by `setTimeout`.
---@return boolean is_cleared Returns `true` if the timeout was found and cancelled, otherwise `false`.
function clearTimeout(timeout_id) end

--- [SHARED AND MENU]
---
--- Calls the `fn` function every `delay` seconds, until the interval is cancelled with `clearInterval`.
---
--- **Usage example:**
---
--- ```lua
--- local interval_id = setInterval( function()
---     print( "Hello, world!" )
--- end, 1 ) -- Calls the function every second.
---
--- setTimeout( function()
---     clearInterval( interval_id )
--- end, 5 ) -- Stops it after 5 seconds.
--- ```
---
---@param fn function The callback function.
---@param delay number? The delay between calls in seconds, default is `1`.
---@param ... any Additional arguments to pass to the callback function.
---@return integer interval_id The identifier of the interval, used to cancel it with `clearInterval`.
function setInterval(fn, delay, ...) end

--- [SHARED AND MENU]
---
--- Cancels an interval created by `setInterval`, so its callback will not be called anymore.
---
--- **Usage example:**
---
--- ```lua
--- local interval_id = setInterval( function()
---     print( "Hello, world!" )
--- end, 1 )
---
--- clearInterval( interval_id )
--- ```
---
---@param interval_id integer The identifier of the interval returned by `setInterval`.
---@return boolean is_cleared Returns `true` if the interval was found and cancelled, otherwise `false`.
function clearInterval(interval_id) end
