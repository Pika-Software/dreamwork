local dreamwork_getUpTime = dreamwork.getUpTime
local engine_hook = dreamwork.engine.hook

local std = dreamwork.std

local error = std.error

local coroutine = std.coroutine
local coroutine_resume = coroutine.resume
local coroutine_running = coroutine.running

local game = std.game

local lua = std.lua

---@class dreamwork.std.futures
local futures = std.futures
local futures_pending = futures.pending


--- Creates a queue of coroutines that sleep until `game[ counter_name ]` reaches their target,
--- checked by an engine hook handler that runs after `std.game` updates the counter ( priority `1000` ).
---
---@param event_name string The engine event the counter is updated in.
---@param identifier string The identifier of the engine hook handler.
---@param counter_name "tick_count" | "frame_count" The `std.game` counter to wait on.
---@param function_name string The public name, used in errors.
---@return fun( count: integer? ) wait
local function waiting_queue( event_name, identifier, counter_name, function_name )
    ---@type thread[]
    local threads, targets, length = {}, {}, 0

    ---@type thread[]
    local spare_threads, spare_targets = {}, {}

    engine_hook.catch( event_name, identifier, function()
        if length == 0 then return end

        local current = game[ counter_name ]

        -- swap the arrays, so the coroutines queued again from `coroutine_resume` land in the new ones
        local due_threads, due_targets, due_length = threads, targets, length
        threads, targets, length = spare_threads, spare_targets, 0

        for i = 1, due_length, 1 do
            local co, target = due_threads[ i ], due_targets[ i ]
            due_threads[ i ], due_targets[ i ] = nil, nil

            if current < target then
                length = length + 1
                threads[ length ], targets[ length ] = co, target
            else
                coroutine_resume( co )
            end
        end

        spare_threads, spare_targets = due_threads, due_targets
    end )

    return function( count )
        local co = coroutine_running()
        if co == nil then
            error( "`" .. function_name .. "` cannot be called outside async context.", 2 )
        end

        length = length + 1
        threads[ length ], targets[ length ] = co, game[ counter_name ] + (count or 1)

        return futures_pending()
    end
end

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
local futures_tick = waiting_queue( "Tick", "std.futures.tick", "tick_count", "futures.tick" )
futures.tick = futures_tick

if lua.client or lua.menu then

    --- [CLIENT AND MENU]
    ---
    --- Puts the current coroutine to sleep for `count` rendered frames.
    ---
    --- The coroutine is resumed in the `PreRender` engine event ( `DrawOverlay` in the menu ),
    --- after `game.frame_count` is updated.
    ---
    ---@async
    futures.frame = waiting_queue( lua.client and "PreRender" or "DrawOverlay", "std.futures.frame", "frame_count", "futures.frame" )

end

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
