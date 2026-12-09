---@class dreamwork.engine
---@field chttp_pump function | nil The original callback of the CHTTP timer.
local dreamwork_engine = dreamwork.engine
local engine_nextTick = dreamwork_engine.nextTick

local engine_timer = dreamwork_engine.timer
local engine_hook = dreamwork_engine.hook

local exceptions_call = dreamwork.exceptions.call
local dreamwork_Logger = dreamwork.Logger

local std = dreamwork.std
local debug_fempty = std.debug.fempty

local raw = std.raw
local raw_type = raw.type

local loadbinary = std.loadbinary

---@class garrysmod.timer
local glua_timer = dreamwork_engine.requireLibrary( "timer" )


--- [SHARED AND MENU]
---
--- HTTP request engine, wraps the best available client:
--- `reqwest`, `chttp` or the built-in `HTTP` function (in that order of priority).
---
--- Requests made before the first tick are queued and sent on the next tick.
---
---@class dreamwork.engine.http
---@field ClientName "reqwest" | "chttp" | "garrysmod" | "" The name of the loaded HTTP client, empty if none was found.
---@field UserAgent string The default `User-Agent` header value, applied by `std.http.client` to requests that don't set one.
local http = {
    UserAgent = "DreamWork/" .. dreamwork.Version .. " - Garry's Mod/" .. std.GAME_VERSION
}

dreamwork_engine.http = http

--- The name of the loaded HTTP client, empty if none was found.
---
---@type "reqwest" | "chttp" | "garrysmod" | ""
local client_name = ""

--- Sends a request using the loaded client, returns `false` if sending failed.
---
---@type fun( options: ( garrysmod.http.Request | gm_chttp.Request | gm_reqwest.Request ) ): boolean
local client_fn

if loadbinary( "reqwest" ) then
    local reqwest = reqwest

    --- Sends the request through `reqwest`, which returns nothing.
    ---
    ---@param options gm_reqwest.Request
    ---@return boolean success Always `true`, `reqwest` reports errors via `options.failed`.
    function client_fn( options )
        reqwest( options )
        return true
    end

    client_name = "reqwest"
elseif loadbinary( "chttp" ) then
    client_fn = CHTTP
    client_name = "chttp"

    -- CHTTP pumps from `__chttpThinkTimer`. Keep the timer (Exists stays true so
    -- CHTTP does not recreate it), swap its fn for `debug.fempty`, and run the
    -- real pump on Tick (menu imitates Tick every frame) under exceptions_call.
    local CHTTP_TIMER = "__chttpThinkTimer"

    -- kept in `dreamwork.engine`, which survives reloads: after the first load
    -- the timer's callback is `debug.fempty`, not the pump
    local pump = dreamwork_engine.chttp_pump or engine_timer.getNativeCallback( CHTTP_TIMER )
    dreamwork_engine.chttp_pump = pump

    if pump ~= nil then
        glua_timer.Adjust( CHTTP_TIMER, 30, 0, debug_fempty )

        engine_hook.catch( "Tick", "dreamwork.engine.http.chttp", function()
            exceptions_call( pump )
        end )

        dreamwork_Logger:debug( "CHTTP `%s` redirected to Tick.", CHTTP_TIMER )
    end
elseif raw_type( HTTP ) == "function" then
    client_fn = HTTP
    client_name = "garrysmod"
end

http.ClientName = client_name

if client_fn == nil then
    if client_name == "" then
        dreamwork_Logger:error( "HTTP client is missing, sending requests is not possible." )
    else
        dreamwork_Logger:error( "HTTP client '%s' loading failed, sending requests is not possible.", client_name )
    end

    function client_fn() return false end
else
    dreamwork_Logger:info( "'%s' was loaded & connected as HTTP client.", client_name )
end

do

    --- Requests waiting for the first tick, `[ 0 ]` holds the queue size.
    ---
    ---@type garrysmod.http.Request[]
    local request_queue = { [ 0 ] = 0 }

    --- Queues the request until the first tick, then replaced by the client function.
    ---
    ---@param options garrysmod.http.Request
    ---@return boolean success
    local function make_request( options )
        local queue_size = request_queue[ 0 ] + 1
        request_queue[ queue_size ] = options
        request_queue[ 0 ] = queue_size
        return true
    end

    engine_nextTick( function()
        make_request = client_fn

        for i = 1, request_queue[ 0 ], 1 do
            local options = request_queue[ i ]
            request_queue[ i ] = nil

            local success, result = exceptions_call( client_fn, options )
            if success and not result then
                options.failed( "failed to connect to '" .. client_name .. "' http client" )
            end
        end
    end )

    --- [SHARED AND MENU]
    ---
    --- Sends an HTTP request using the loaded client.
    ---
    --- If the client fails to accept the request, `options.failed` is called with an error message.
    ---
    ---@param options garrysmod.http.Request The request options.
    ---@return boolean success `true` if the request was sent or queued, `false` if no client is available.
    function http.request( options )
        return make_request( options )
    end

end
