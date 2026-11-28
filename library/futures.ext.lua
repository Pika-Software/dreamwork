---@meta _

--- [SHARED AND MENU]
---
--- Puts the current coroutine to sleep until the next engine tick ( a frame in the menu ).
---
--- `futures.sleep( 0 )` is not a replacement: timers queued from a timer callback
--- ( every `setTimeout` wakeup ) run in the same frame.
---
---@async
function futures.tick() end

--- [SHARED AND MENU]
---
--- Yields to the next engine tick once `budget` seconds of work passed since `started`,
--- for long work in steps that must not freeze the game.
---
--- ```lua
--- local started = dreamwork.getUpTime()
---
--- for i = 1, #items, 1 do
---     process( items[ i ] )
---     started = futures.pause( started, 0.004 )
--- end
--- ```
---
---@param started number The `dreamwork.getUpTime()` the work started at, or the result of the last call.
---@param budget number Seconds of work allowed between yields.
---@return number started `started` if the budget is not spent, the time after the yield otherwise.
---@async
function futures.pause(started, budget) end
