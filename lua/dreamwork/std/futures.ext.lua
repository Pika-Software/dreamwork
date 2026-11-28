local dreamwork_getUpTime = dreamwork.getUpTime
local engine_nextTick = dreamwork.engine.nextTick

local std = dreamwork.std

local error = std.error

local coroutine = std.coroutine
local coroutine_resume = coroutine.resume
local coroutine_running = coroutine.running

local game = std.game

---@class dreamwork.std.futures
local futures = std.futures

local futures_pending = futures.pending

--- [SHARED AND MENU]
---
--- Puts the current coroutine to sleep until the next engine tick ( a frame in the menu ).
---
--- `futures.sleep( 0 )` is not a replacement: timers queued from a timer callback
--- ( every `setTimeout` wakeup ) run in the same frame.
---
---@async
local function futures_tick()
    local co = coroutine_running()
    if co == nil then
        error( "`futures.tick` cannot be called outside async context.", 2 )
    end

    local queued_at = game.tick_count

    local function resume()
        -- `nextTick` callbacks run before `game.tick_count` is updated: an unchanged count means
        -- it was queued earlier in the same tick than its `Tick` hook, wait for the next one
        if game.tick_count == queued_at then
            engine_nextTick( resume )
        else
            coroutine_resume( co )
        end
    end

    engine_nextTick( resume )
    return futures_pending()
end

futures.tick = futures_tick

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
function futures.pause( started, budget )
    if dreamwork_getUpTime() - started < budget then
        return started
    end

    futures_tick()
    return dreamwork_getUpTime()
end
