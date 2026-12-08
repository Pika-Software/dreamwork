---@meta _

--- [SHARED AND MENU]
---
--- Puts the current coroutine to sleep for `count` engine ticks.
---
--- The coroutine is resumed in the `Tick` engine event, after `game.tick_count` is updated.
---
--- The menu imitates `Tick` once per frame while `game.tick_count` keeps counting engine ticks,
--- so there it resumes on the first frame after `count` engine ticks passed, use `futures.frame` to count frames.
---
--- `futures.sleep( 0 )` is not a replacement: timers queued from a timer callback
--- ( every `setTimeout` wakeup ) run in the same frame.
---
---@async
futures.tick = nil

--- [CLIENT AND MENU]
---
--- Puts the current coroutine to sleep for `count` rendered frames.
---
--- The coroutine is resumed in the `PreRender` engine event ( `DrawOverlay` in the menu ),
--- after `game.frame_count` is updated.
---
---@async
futures.frame = nil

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
