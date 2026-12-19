---@class dreamwork.std
local std = dreamwork.std

local class = std.class

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local raw = std.raw
local raw_index = raw.index
local raw_tostring = raw.tostring

local string = std.string
local string_format = string.format

local futures = std.futures
local futures_wakeup = futures.wakeup
local futures_running = futures.running
local futures_pending = futures.pending

local codec = std.codec

local base64 = codec.base64
local base64_encode = base64.encode
local base64_decode = base64.decode

local json = std.json
local json_encode = json.encode
local json_deserialize = json.deserialize

local error = std.error

local Queue = std.Queue
local Emitter = std.Emitter
local WebClient = std.web.Client

---@class dreamwork.std.http
local http = std.http
local http_Error = http.Error


--- Browser side: one `fetch` per stream id, body chunks cross the bridge as base64.
local JS_LIBRARY = string.unindentLines( [[
    function dw_hs_b64(bytes) {
        var str = '';

        for (var i = 0; i < bytes.length; i += 0x8000) {
            str += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
        }

        return btoa(str);
    }

    function dw_hs_bytes(str) {
        var raw = atob(str), bytes = new Uint8Array(raw.length);

        for (var i = 0; i < raw.length; i++) {
            bytes[i] = raw.charCodeAt(i);
        }

        return bytes;
    }

    var dw_hs_requests = {};

    function dw_hs_abort(id) {
        var controller = dw_hs_requests[id];
        if (controller) { delete dw_hs_requests[id]; controller.abort(); }
    }

    function dw_hs_open(id, url, options) {
        var controller = new AbortController();
        dw_hs_requests[id] = controller;

        var init = { cache: 'no-store', signal: controller.signal };
        if (options.method) { init.method = options.method; }
        if (options.headers) { init.headers = options.headers; }
        if (options.body !== undefined) { init.body = dw_hs_bytes(options.body); }

        fetch(url, init).then(function(response) {
            var headers = {};

            response.headers.forEach(function(value, name) { headers[name] = value; });

            dw_hs.response(id, response.status, JSON.stringify(headers));

            var reader = response.body.getReader();

            function pump() {
                return reader.read().then(function(result) {
                    if (result.done) { delete dw_hs_requests[id]; dw_hs.finish(id); return; }
                    dw_hs.data(id, dw_hs_b64(result.value));
                    return pump();
                });
            }

            return pump();
        }).catch(function(error) {
            if (dw_hs_requests[id] !== controller) { return; }
            delete dw_hs_requests[id];
            dw_hs.error(id, String(error && error.message || error));
        });
    }
]], 4 )


--- Per-stream state.
---
---@class dreamwork.std.http.Stream.State
---@field id integer The bridge id of the request.
---@field status integer | nil The response status, `nil` until the response arrived.
---@field headers table<string, string> | nil The response headers ( lowercase names ), `nil` until the response arrived.
---@field queue dreamwork.std.Queue<string> Received chunks not read yet.
---@field url string The requested address.
---@field ended boolean `true` once the body was received completely or the request failed.
---@field error dreamwork.std.http.Error | nil The failure, thrown by `:read` once the received chunks are read.
---@field waiter thread | nil The coroutine suspended in `:read`.

---@type table<dreamwork.std.http.Stream, dreamwork.std.http.Stream.State>
local states = {}
gc_setTableRules( states, true, false )

--- Requests still receiving, by bridge id.
---
--- Holds the stream strongly: a running request keeps its stream ( and handlers ) alive until it ends.
---
---@type table<integer, dreamwork.std.http.Stream>
local active = {}

--- Per-stream event listeners.
---
---@type dreamwork.std.Emitter
local events = Emitter( "http.Stream" )

---@type table<dreamwork.std.http.Stream.Event, boolean>
local event_names = {
    response = true,
    data = true,
    [ "end" ] = true,
    error = true
}

--- Throws unless `event` is a known stream event, the error points at the method's caller.
---
---@param event any
local function check_event( event )
    if not event_names[ event ] then
        error( string_format( "unknown http.Stream event '%s'", raw_tostring( event ) ), 3 )
    end
end

---@type integer
local last_id = 0

---@type dreamwork.std.web.Client | nil
local shared_client

--- Hands a chunk to the `"data"` listeners, or to the waiting reader, or queues it for `:read`.
---
---@param stream dreamwork.std.http.Stream
---@param state dreamwork.std.http.Stream.State
---@param chunk string
local function push( stream, state, chunk )
    if events:count( stream, "data" ) ~= 0 then
        events:emit( stream, "data", stream, chunk )
        return
    end

    local waiter = state.waiter
    if waiter ~= nil then
        state.waiter = nil
        futures_wakeup( waiter, chunk )
        return
    end

    state.queue:push( chunk )
end

--- Ends the body: fires `"end"`, or `"error"` with `err`, and releases a waiting reader with `nil`.
---
--- `:read` throws `err` once the queue is drained.
---
---@param stream dreamwork.std.http.Stream
---@param state dreamwork.std.http.Stream.State
---@param err dreamwork.std.http.Error?
local function close( stream, state, err )
    state.ended = true
    state.error = err
    active[ state.id ] = nil

    if err == nil then
        events:emit( stream, "end", stream )
    else
        events:emit( stream, "error", stream, err )
    end

    local waiter = state.waiter
    if waiter ~= nil then
        state.waiter = nil
        futures_wakeup( waiter, nil )
    end
end

--- Returns the shared headless client hosting every browser `fetch`, created on first use.
---
---@return dreamwork.std.web.Client
local function get_client()
    local client = shared_client
    if client ~= nil and not client:isClosed() then
        return client
    end

    client = WebClient()
    shared_client = client

    client:bind( "dw_hs.response", function( id, status, headers )
        local stream = active[ id ]
        if stream ~= nil then
            local state = states[ stream ]
            state.status = status
            ---@diagnostic disable-next-line: assign-type-mismatch
            state.headers = json_deserialize( headers )
            events:emit( stream, "response", stream, status, state.headers )
        end
    end )

    client:bind( "dw_hs.data", function( id, data )
        local stream = active[ id ]
        if stream ~= nil then
            push( stream, states[ stream ], base64_decode( data ) )
        end
    end )

    client:bind( "dw_hs.finish", function( id )
        local stream = active[ id ]
        if stream ~= nil then
            close( stream, states[ stream ] )
        end
    end )

    client:bind( "dw_hs.error", function( id, message )
        local stream = active[ id ]
        if stream ~= nil then
            local state = states[ stream ]
            close( stream, state, http_Error( nil, state.url, message ) )
        end
    end )

    client.html = "<script>" .. JS_LIBRARY .. "</script>"
    return client
end


--- [CLIENT AND MENU]
---
--- Request settings of an `http.Stream`.
---
--- Headers other than the CORS-safelisted ones ( `Accept`, `Content-Type` with a form or plain text value, ... )
--- and methods other than `GET`, `HEAD` and `POST` make the browser send a CORS preflight first.
---
---@class dreamwork.std.http.Stream.Options
---@field method string | nil The request method. Defaults to `"GET"`.
---@field headers table<string, string> | nil The request headers.
---@field body string | nil The request body, sent as raw bytes.

--- [CLIENT AND MENU]
---
--- An HTTP response body read in chunks while it downloads.
---
--- Runs the browser `fetch` in a shared headless `std.web.Client`, so the server must allow
--- cross-origin requests ( `Access-Control-Allow-Origin` ), the page origin is `asset://`.
---
---@class dreamwork.std.http.Stream : dreamwork.std.Object
---@field __class dreamwork.std.http.StreamClass
---@field status integer | nil The response status, `nil` until the `"response"` event.
---@field headers table<string, string> | nil The response headers with lowercase names, `nil` until the `"response"` event.
local Stream = class.base( "http.Stream", false, nil )

---@param key string
---@return any
---@protected
function Stream:__index( key )
    if key == "status" or key == "headers" then
        return states[ self ][ key ]
    end

    return raw_index( Stream, key )
end

---@param url string The address to request.
---@param options dreamwork.std.http.Stream.Options? The request settings.
---@protected
function Stream:__init( url, options )
    last_id = last_id + 1

    ---@type dreamwork.std.http.Stream.State
    local state = {
        id = last_id,
        url = url,
        queue = Queue(),
        ended = false
    }

    states[ self ] = state
    active[ last_id ] = self

    ---@type table<string, any>
    local init = {}

    if options ~= nil then
        init.method = options.method
        init.headers = options.headers

        local body = options.body
        if body ~= nil then
            init.body = base64_encode( body )
        end
    end

    get_client():run( string_format( "dw_hs_open(%d,%s,%s);", last_id, json_encode( url ), json_encode( init ) ) )
end

--- [CLIENT AND MENU]
---
--- Cancels the request: chunks not read yet are dropped, `"end"` fires and `:read` returns `nil` from now on,
--- a reader waiting in `:read` included. Does nothing once the body ended or the request failed.
---
function Stream:abort()
    local state = states[ self ]
    if state.ended then return end

    state.queue:clear()

    local id = state.id

    local client = shared_client
    if client ~= nil and not client:isClosed() then
        client:run( string_format( "dw_hs_abort(%d);", id ) )
    end

    close( self, state )
end

--- [CLIENT AND MENU]
---
--- Returns the next received chunk of the body, waiting for it if needed.
---
--- Throws the `http.Error` of a failed request ( connection, CORS, interrupted body )
--- after the chunks received before the failure were read, then again on every call.
---
---@return string | nil chunk The next chunk, or `nil` once the body ended.
---@async
function Stream:read()
    local state = states[ self ]

    local queue_chunk = state.queue:pop()
    if queue_chunk ~= nil then
        return queue_chunk
    end

    if state.ended then
        local err = state.error
        if err ~= nil then
            error( err, 2 )
        end

        return nil
    end

    state.waiter = futures_running()

    local chunk = futures_pending()
    if chunk == nil and state.error ~= nil then
        error( state.error, 2 )
    end

    return chunk
end

---@alias dreamwork.std.http.Stream.Event
---| "response" # Status and headers arrived, the body follows.
---| "data" # A body chunk arrived; while any `"data"` handler is attached chunks go to handlers only, not to `:read`.
---| "end" # The body ended ( complete or aborted ).
---| "error" # The request failed ( connection, CORS, interrupted body ).

---@alias dreamwork.std.http.Stream.ResponseHandler fun( stream: dreamwork.std.http.Stream, status: integer, headers: table<string, string> )
---@alias dreamwork.std.http.Stream.DataHandler fun( stream: dreamwork.std.http.Stream, chunk: string )
---@alias dreamwork.std.http.Stream.EndHandler fun( stream: dreamwork.std.http.Stream )
---@alias dreamwork.std.http.Stream.ErrorHandler fun( stream: dreamwork.std.http.Stream, err: dreamwork.std.http.Error )

--- [CLIENT AND MENU]
---
--- Attaches a handler for the given event.
---
---@param event dreamwork.std.http.Stream.Event
---@param handler function
---
---@overload fun( self: dreamwork.std.http.Stream, event: "response", handler: dreamwork.std.http.Stream.ResponseHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "data", handler: dreamwork.std.http.Stream.DataHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "end", handler: dreamwork.std.http.Stream.EndHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "error", handler: dreamwork.std.http.Stream.ErrorHandler )
function Stream:attach( event, handler )
    check_event( event )
    events:attach( self, event, handler )
end

--- [CLIENT AND MENU]
---
--- Attaches a one-shot handler for the given event.
---
---@param event dreamwork.std.http.Stream.Event
---@param handler function
---
---@overload fun( self: dreamwork.std.http.Stream, event: "response", handler: dreamwork.std.http.Stream.ResponseHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "data", handler: dreamwork.std.http.Stream.DataHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "end", handler: dreamwork.std.http.Stream.EndHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "error", handler: dreamwork.std.http.Stream.ErrorHandler )
function Stream:once( event, handler )
    check_event( event )
    events:once( self, event, handler )
end

--- [CLIENT AND MENU]
---
--- Detaches a previously attached handler from the given event.
---
---@param event dreamwork.std.http.Stream.Event
---@param handler function
---
---@overload fun( self: dreamwork.std.http.Stream, event: "response", handler: dreamwork.std.http.Stream.ResponseHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "data", handler: dreamwork.std.http.Stream.DataHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "end", handler: dreamwork.std.http.Stream.EndHandler )
---@overload fun( self: dreamwork.std.http.Stream, event: "error", handler: dreamwork.std.http.Stream.ErrorHandler )
function Stream:detach( event, handler )
    check_event( event )
    events:detach( self, event, handler )
end

--- [CLIENT AND MENU]
---
--- Removes every handler for `event`, or every handler of every event when omitted.
---
---@param event dreamwork.std.http.Stream.Event?
function Stream:clear( event )
    if event ~= nil then
        check_event( event )
    end

    events:clear( self, event )
end

--- [CLIENT AND MENU]
---
--- Waits until the given event fires, then resumes with that event's arguments.
---
--- Past events return immediately: `"response"` once the response arrived, `"end"` once the body ended,
--- `"error"` once the request failed. Awaiting any other event throws the request's `http.Error` when it fails first.
---
---@param event dreamwork.std.http.Stream.Event
---@return any ...
---@async
---
---@overload fun( self: dreamwork.std.http.Stream, event: "response" ): dreamwork.std.http.Stream, integer, table<string, string>
---@overload fun( self: dreamwork.std.http.Stream, event: "data" ): dreamwork.std.http.Stream, string
---@overload fun( self: dreamwork.std.http.Stream, event: "end" ): dreamwork.std.http.Stream
---@overload fun( self: dreamwork.std.http.Stream, event: "error" ): dreamwork.std.http.Stream, dreamwork.std.http.Error
function Stream:await( event )
    check_event( event )

    local state = states[ self ]

    if event == "response" then
        if state.status ~= nil then
            return self, state.status, state.headers
        end

        if state.error ~= nil then
            error( state.error, 2 )
        end
    elseif state.ended then
        if event == "error" and state.error ~= nil then
            return self, state.error
        elseif event == "end" then
            if state.error ~= nil then
                error( state.error, 2 )
            end

            return self
        end
    end

    if event == "error" then
        return events:await( self, "error" )
    end

    -- the abort only throws a message, rethrow the request's error object instead
    local ok, stream, status, headers = pcall( events.await, events, self, event, "error" )
    if not ok then
        error( state.error or stream, 2 )
    end

    return stream, status, headers
end

--- [CLIENT AND MENU]
---
--- The class used to create new `http.Stream` instances.
---
--- ```lua
--- local stream = std.http.Stream( "https://example.com/file.bin" )
---
--- while true do
---     local chunk = stream:read()
---     if chunk == nil then break end
---     print( #chunk )
--- end
--- ```
---
---@class dreamwork.std.http.StreamClass : dreamwork.std.http.Stream, dreamwork.std.Class
---@field __base dreamwork.std.http.Stream
---@overload fun( url: string, options: dreamwork.std.http.Stream.Options? ): dreamwork.std.http.Stream
http.Stream = class.create( Stream )
