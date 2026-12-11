---@class dreamwork.std
local std = dreamwork.std

local class = std.class

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local raw = std.raw
local raw_index = raw.index
local raw_pairs = raw.pairs
local raw_tostring = raw.tostring
local raw_tonumber = raw.tonumber

local string = std.string
local string_byte = string.byte
local string_find = string.find
local string_format = string.format
local string_lower = string.lower
local string_match = string.match
local string_sub = string.sub
local string_upper = string.upper

local table = std.table
local table_concat = table.concat

local error = std.error
local pcall = std.pcall

local futures = std.futures
local futures_running = futures.running
local futures_pending = futures.pending
local futures_wakeup = futures.wakeup

local setTimeout = std.setTimeout
local clearTimeout = std.clearTimeout

local Emitter = std.Emitter
local Queue = std.Queue
local HTTPError = std.HTTPError

---@class dreamwork.std.http
local http = std.http

local Stream = http.Stream


--- Seconds before a reconnect when the server sent no `retry:` field.
local DEFAULT_RETRY = 3

--- Bytes of an error response body kept as the `HTTPError` message.
local ERROR_BODY_LIMIT = 4096

local STATUS_CONNECTING = 0
local STATUS_OPEN = 1
local STATUS_CLOSED = 2

---@alias dreamwork.std.http.EventSource.Status
---| "connecting" # Waiting for the response, also between reconnects.
---| "open" # The response arrived, events are received.
---| "closed" # Closed for good: by `:close`, a fatal response, or a lost connection without reconnecting.

---@type table<integer, dreamwork.std.http.EventSource.Status>
local status_names = {
    [ STATUS_CONNECTING ] = "connecting",
    [ STATUS_OPEN ] = "open",
    [ STATUS_CLOSED ] = "closed"
}

--- Per-source state.
---
---@class dreamwork.std.http.EventSource.State
---@field url string The requested address.
---@field options dreamwork.std.http.Stream.Options The request settings, `Last-Event-ID` is added on reconnects.
---@field reconnect boolean `true` if a lost connection is opened again.
---@field status integer The `STATUS_*` constant.
---@field stream dreamwork.std.http.Stream | nil The current connection.
---@field timeout integer | nil The pending reconnect timer.
---@field retry number Seconds before a reconnect.
---@field last_event_id string The id of the last dispatched event, sent back as `Last-Event-ID` on reconnects.
---@field error dreamwork.std.HTTPError | nil The fatal failure, thrown by `:read` once the received events are read.
---@field queue dreamwork.std.Queue<string[]> Received events not read yet, as `{ type, data, id }`.
---@field waiter thread | nil The coroutine suspended in `:read`.
---@field pending string Received bytes of the current, not finished line.
---@field skip_lf boolean `true` if the last line ended with `\r`, a `\n` right after it belongs to that line break.
---@field bom boolean `true` until the first bytes of the body were checked for a byte order mark.
---@field data string[] The `data:` lines of the current event.
---@field data_count integer
---@field event_type string The `event:` field of the current event, `""` if none.
---@field id_buffer string The last `id:` field, becomes `last_event_id` on the next dispatch.

---@type table<dreamwork.std.http.EventSource, dreamwork.std.http.EventSource.State>
local states = {}
gc_setTableRules( states, true, false )

--- Sources that are connecting, open or waiting for a reconnect.
---
--- Holds them strongly: a live source keeps receiving ( and its handlers alive ) until it closes.
---
---@type table<dreamwork.std.http.EventSource, boolean>
local live = {}

--- Per-source event listeners.
---
---@type dreamwork.std.Emitter
local events = Emitter( "http.EventSource" )

---@type table<dreamwork.std.http.EventSource.Event, boolean>
local event_names = {
    open = true,
    message = true,
    error = true,
    close = true
}

--- Throws unless `event` is a known event source event, the error points at the method's caller.
---
---@param event any
local function check_event( event )
    if not event_names[ event ] then
        error( string_format( "unknown http.EventSource event '%s'", raw_tostring( event ) ), 3 )
    end
end

--- Hands an event to the `"message"` listeners, or to the waiting reader, or queues it for `:read`.
---
---@param source dreamwork.std.http.EventSource
---@param state dreamwork.std.http.EventSource.State
---@param event_type string
---@param data string
---@param id string
local function deliver( source, state, event_type, data, id )
    if events:count( source, "message" ) ~= 0 then
        events:emit( source, "message", source, data, event_type, id )
        return
    end

    local waiter = state.waiter
    if waiter ~= nil then
        state.waiter = nil
        futures_wakeup( waiter, event_type, data, id )
        return
    end

    state.queue:push( { event_type, data, id } )
end

--- Applies one line of the event stream.
---
---@param source dreamwork.std.http.EventSource
---@param state dreamwork.std.http.EventSource.State
---@param line string The line without its line break.
local function process_line( source, state, line )
    if line == "" then
        local id = state.id_buffer
        state.last_event_id = id

        local data_count = state.data_count
        if data_count == 0 then
            state.event_type = ""
            return
        end

        local data = table_concat( state.data, "\n", 1, data_count )
        state.data_count = 0

        local event_type = state.event_type
        state.event_type = ""

        if event_type == "" then
            event_type = "message"
        end

        deliver( source, state, event_type, data, id )
        return
    end

    local colon = string_find( line, ":", 1, true )
    if colon == 1 then
        return -- comment, servers send them as keep-alives
    end

    local name, value
    if colon == nil then
        name, value = line, ""
    else
        name = string_sub( line, 1, colon - 1 )

        if string_byte( line, colon + 1 ) == 0x20 --[[ " " ]] then
            value = string_sub( line, colon + 2 )
        else
            value = string_sub( line, colon + 1 )
        end
    end

    if name == "data" then
        local data_count = state.data_count + 1
        state.data_count = data_count
        state.data[ data_count ] = value
    elseif name == "event" then
        state.event_type = value
    elseif name == "id" then
        if string_find( value, "\0", 1, true ) == nil then
            state.id_buffer = value
        end
    elseif name == "retry" then
        if string_match( value, "^%d+$" ) ~= nil then
            state.retry = raw_tonumber( value, 10 ) / 1000
        end
    end
end

--- Splits received bytes into lines ( `\r\n`, `\n` or `\r` breaks ) and applies the finished ones.
---
---@param source dreamwork.std.http.EventSource
---@param state dreamwork.std.http.EventSource.State
---@param chunk string
local function feed( source, state, chunk )
    local buffer = state.pending .. chunk

    if state.bom then
        if #buffer < 3 and string_sub( "\239\187\191", 1, #buffer ) == buffer then
            state.pending = buffer
            return
        end

        state.bom = false

        if string_sub( buffer, 1, 3 ) == "\239\187\191" then
            buffer = string_sub( buffer, 4 )
        end
    end

    local position = 1

    if state.skip_lf then
        state.skip_lf = false

        if string_byte( buffer, 1 ) == 0x0A --[[ "\n" ]] then
            position = 2
        end
    end

    local length = #buffer

    ::line_splitter::

    local break_position = string_find( buffer, "[\r\n]", position )
    if break_position == nil then
        state.pending = string_sub( buffer, position )
        return
    end

    process_line( source, state, string_sub( buffer, position, break_position - 1 ) )

    -- the source may be closed by a handler of the line's event
    if state.status == STATUS_CLOSED then
        return
    end

    position = break_position + 1

    if string_byte( buffer, break_position ) == 0x0D --[[ "\r" ]] then
        if break_position == length then
            state.skip_lf = true
        elseif string_byte( buffer, position ) == 0x0A --[[ "\n" ]] then
            position = position + 1
        end
    end

    goto line_splitter
end

--- Forgets the unfinished line and event of the previous connection.
---
---@param state dreamwork.std.http.EventSource.State
local function reset_decoder( state )
    state.pending = ""
    state.skip_lf = false
    state.bom = true
    state.data_count = 0
    state.event_type = ""
end

--- Closes the source for good: fires `"close"` and releases a waiting reader with `nil`.
---
--- `:read` throws `err` once the queue is drained.
---
---@param source dreamwork.std.http.EventSource
---@param state dreamwork.std.http.EventSource.State
---@param err dreamwork.std.HTTPError?
local function close( source, state, err )
    if state.status == STATUS_CLOSED then return end

    state.status = STATUS_CLOSED
    state.error = err
    live[ source ] = nil

    local timeout = state.timeout
    if timeout ~= nil then
        state.timeout = nil
        clearTimeout( timeout )
    end

    local stream = state.stream
    if stream ~= nil then
        state.stream = nil
        stream:abort()
    end

    events:emit( source, "close", source )

    local waiter = state.waiter
    if waiter ~= nil then
        state.waiter = nil
        futures_wakeup( waiter, nil )
    end
end

local connect

--- Handles the end of a connection: reconnects after `retry` seconds, or closes the source.
---
---@param source dreamwork.std.http.EventSource
---@param state dreamwork.std.http.EventSource.State
---@param err dreamwork.std.HTTPError? The connection failure, `nil` if the body just ended.
local function disconnect( source, state, err )
    state.stream = nil

    if err ~= nil then
        events:emit( source, "error", source, err )
    end

    -- an `"error"` handler may have closed the source
    if state.status == STATUS_CLOSED then return end

    if not state.reconnect then
        close( source, state )
        return
    end

    state.status = STATUS_CONNECTING

    state.timeout = setTimeout( function()
        state.timeout = nil

        if state.status ~= STATUS_CLOSED then
            connect( source, state )
        end
    end, state.retry )
end

--- Opens a connection for the source.
---
---@param source dreamwork.std.http.EventSource
---@param state dreamwork.std.http.EventSource.State
function connect( source, state )
    reset_decoder( state )

    local options = state.options

    local last_event_id = state.last_event_id
    if last_event_id ~= "" then
        options.headers[ "Last-Event-ID" ] = last_event_id
    end

    local stream = Stream( state.url, options )
    state.stream = stream

    ---@type string[] | nil
    local error_body

    ---@type integer
    local error_body_length = 0

    stream:attach( "response", function( _, status, headers )
        if state.stream ~= stream then return end

        if status ~= 200 then
            if status == 204 then
                close( source, state ) -- the server asks not to reconnect
            else
                error_body = {}
            end

            return
        end

        local content_type = headers[ "content-type" ]
        if content_type == nil or string_match( string_lower( content_type ), "^%s*text/event%-stream%s*[;]?" ) == nil then
            close( source, state, HTTPError( status, state.url, "unexpected content type '" .. raw_tostring( content_type ) .. "', expected 'text/event-stream'" ) )
            return
        end

        state.status = STATUS_OPEN
        events:emit( source, "open", source, status, headers )
    end )

    stream:attach( "data", function( _, chunk )
        if state.stream ~= stream then return end

        if error_body == nil then
            feed( source, state, chunk )
        elseif error_body_length < ERROR_BODY_LIMIT then
            error_body[ #error_body + 1 ] = chunk
            error_body_length = error_body_length + #chunk
        end
    end )

    stream:attach( "end", function()
        if state.stream ~= stream then return end

        if error_body ~= nil then
            local message = string_sub( table_concat( error_body ), 1, ERROR_BODY_LIMIT )
            close( source, state, HTTPError( stream.status, state.url, message ~= "" and message or nil ) )
            return
        end

        disconnect( source, state )
    end )

    stream:attach( "error", function( _, err )
        if state.stream ~= stream then return end

        if error_body ~= nil then
            close( source, state, HTTPError( stream.status, state.url, err.message ) )
            return
        end

        disconnect( source, state, err )
    end )
end


--- [CLIENT AND MENU]
---
--- Settings of an `http.EventSource`.
---
---@class dreamwork.std.http.EventSource.Options : dreamwork.std.http.Stream.Options
---@field reconnect boolean | nil Open the connection again after it ends or fails. Defaults to `true` for `GET` requests, `false` for any other method ( a `POST` would be sent again ).
---@field retry number | nil Seconds before a reconnect, until the server sends a `retry:` field. Defaults to `3`.
---@field last_event_id string | nil The `Last-Event-ID` of the first request, to resume a stream from an earlier session.


--- [CLIENT AND MENU]
---
--- A [server-sent events](https://html.spec.whatwg.org/multipage/server-sent-events.html) client: receives the
--- `text/event-stream` events of an HTTP response while it downloads, and reconnects with `Last-Event-ID` when the
--- connection is lost.
---
--- Runs on `std.http.Stream`, so unlike the browser `EventSource` any method, headers and body can be sent:
--- streaming HTTP APIs that answer a `POST` with events work too. The server must allow cross-origin requests
--- ( `Access-Control-Allow-Origin` ), and `Access-Control-Allow-Headers: Last-Event-ID` to resume after reconnects.
---
--- A response other than `200` with `text/event-stream` closes the source with an `HTTPError` ( the body is its message ),
--- `204` closes it without an error. A source stays alive while it is connecting, open or waiting for a reconnect,
--- even without references to it, call `close` to release it.
---
---@class dreamwork.std.http.EventSource : dreamwork.std.Object
---@field __class dreamwork.std.http.EventSourceClass
---@field url string The requested address. **Read-only.**
---@field last_event_id string The id of the last received event, `""` if none. **Read-only.**
---@field retry number Seconds before a reconnect, changed by the server's `retry:` field. **Read-only.**
local EventSource = class.base( "http.EventSource", false, nil )

---@param key string
---@return any
---@protected
function EventSource:__index( key )
    if key == "url" or key == "last_event_id" or key == "retry" then
        return states[ self ][ key ]
    end

    return raw_index( EventSource, key )
end

---@return string
---@protected
function EventSource:__represent()
    local state = states[ self ]
    return string_format( "http.EventSource: %p [%s][%s]", self, state.url, status_names[ state.status ] )
end

---@param url string The address to request.
---@param options dreamwork.std.http.EventSource.Options? The request and reconnect settings.
---@protected
function EventSource:__init( url, options )
    ---@type table<string, string>
    local headers = { Accept = "text/event-stream" }

    ---@type dreamwork.std.http.Stream.Options
    local request = { headers = headers }

    local reconnect, retry, last_event_id

    if options ~= nil then
        request.method = options.method
        request.body = options.body

        local option_headers = options.headers
        if option_headers ~= nil then
            for name, value in raw_pairs( option_headers ) do
                headers[ name ] = value
            end
        end

        reconnect = options.reconnect
        retry = options.retry
        last_event_id = options.last_event_id
    end

    if reconnect == nil then
        local method = request.method
        reconnect = method == nil or string_upper( method ) == "GET"
    end

    ---@type dreamwork.std.http.EventSource.State
    local state = {
        url = url,
        options = request,
        reconnect = reconnect,
        status = STATUS_CONNECTING,
        retry = retry or DEFAULT_RETRY,
        last_event_id = last_event_id or "",
        queue = Queue(),
        pending = "",
        skip_lf = false,
        bom = true,
        data = {},
        data_count = 0,
        event_type = "",
        id_buffer = last_event_id or ""
    }

    states[ self ] = state
    live[ self ] = true

    connect( self, state )
end

--- [CLIENT AND MENU]
---
--- Returns the connection status.
---
---@return dreamwork.std.http.EventSource.Status status `"connecting"`, `"open"` or `"closed"`.
---@nodiscard
function EventSource:getStatus()
    return status_names[ states[ self ].status ]
end

--- [CLIENT AND MENU]
---
--- Closes the connection and stops reconnecting: `"close"` fires, `:read` returns the events received
--- before and `nil` after them, a reader waiting in `:read` included. Does nothing on a closed source.
---
function EventSource:close()
    close( self, states[ self ] )
end

--- [CLIENT AND MENU]
---
--- Returns the next received event, waiting for it if needed.
---
--- Throws the `HTTPError` that closed the source ( unexpected status or content type, a lost connection
--- without reconnecting ) after the events received before it were read, then again on every call.
---
---@return string | nil event_type The `event:` field, `"message"` if the event has none; `nil` once the source is closed.
---@return string | nil data The `data:` lines joined with `\n`.
---@return string | nil id The last event id, `""` if the server never sent one.
---@async
function EventSource:read()
    local state = states[ self ]

    local event = state.queue:pop()
    if event ~= nil then
        return event[ 1 ], event[ 2 ], event[ 3 ]
    end

    if state.status == STATUS_CLOSED then
        local err = state.error
        if err ~= nil then
            error( err, 2 )
        end

        return nil
    end

    state.waiter = futures_running()

    local event_type, data, id = futures_pending()
    if event_type == nil and state.error ~= nil then
        error( state.error, 2 )
    end

    return event_type, data, id
end

---@alias dreamwork.std.http.EventSource.Event
---| "open" # A connection received its response, events follow; fires again after every reconnect.
---| "message" # An event arrived; while any `"message"` handler is attached events go to handlers only, not to `:read`.
---| "error" # A connection failed ( connection lost, CORS ); a reconnect follows unless the source closes.
---| "close" # The source closed for good.

---@alias dreamwork.std.http.EventSource.OpenHandler fun( source: dreamwork.std.http.EventSource, status: integer, headers: table<string, string> )
---@alias dreamwork.std.http.EventSource.MessageHandler fun( source: dreamwork.std.http.EventSource, data: string, event_type: string, id: string )
---@alias dreamwork.std.http.EventSource.ErrorHandler fun( source: dreamwork.std.http.EventSource, err: dreamwork.std.HTTPError )
---@alias dreamwork.std.http.EventSource.CloseHandler fun( source: dreamwork.std.http.EventSource )

--- [CLIENT AND MENU]
---
--- Attaches a handler for the given event.
---
---@param event dreamwork.std.http.EventSource.Event
---@param handler function
---
---@overload fun( self: dreamwork.std.http.EventSource, event: "open", handler: dreamwork.std.http.EventSource.OpenHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "message", handler: dreamwork.std.http.EventSource.MessageHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "error", handler: dreamwork.std.http.EventSource.ErrorHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "close", handler: dreamwork.std.http.EventSource.CloseHandler )
function EventSource:attach( event, handler )
    check_event( event )
    events:attach( self, event, handler )
end

--- [CLIENT AND MENU]
---
--- Attaches a one-shot handler for the given event.
---
---@param event dreamwork.std.http.EventSource.Event
---@param handler function
---
---@overload fun( self: dreamwork.std.http.EventSource, event: "open", handler: dreamwork.std.http.EventSource.OpenHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "message", handler: dreamwork.std.http.EventSource.MessageHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "error", handler: dreamwork.std.http.EventSource.ErrorHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "close", handler: dreamwork.std.http.EventSource.CloseHandler )
function EventSource:once( event, handler )
    check_event( event )
    events:once( self, event, handler )
end

--- [CLIENT AND MENU]
---
--- Detaches a previously attached handler from the given event.
---
---@param event dreamwork.std.http.EventSource.Event
---@param handler function
---
---@overload fun( self: dreamwork.std.http.EventSource, event: "open", handler: dreamwork.std.http.EventSource.OpenHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "message", handler: dreamwork.std.http.EventSource.MessageHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "error", handler: dreamwork.std.http.EventSource.ErrorHandler )
---@overload fun( self: dreamwork.std.http.EventSource, event: "close", handler: dreamwork.std.http.EventSource.CloseHandler )
function EventSource:detach( event, handler )
    check_event( event )
    events:detach( self, event, handler )
end

--- [CLIENT AND MENU]
---
--- Removes every handler for `event`, or every handler of every event when omitted.
---
---@param event dreamwork.std.http.EventSource.Event?
function EventSource:clear( event )
    if event ~= nil then
        check_event( event )
    end

    events:clear( self, event )
end

--- [CLIENT AND MENU]
---
--- Waits until the given event fires, then resumes with that event's arguments.
---
--- `"close"` returns immediately on a closed source. Awaiting any other event throws the source's
--- `HTTPError` if it closes first, or a plain error when it was closed without one.
---
---@param event dreamwork.std.http.EventSource.Event
---@return any ...
---@async
---
---@overload fun( self: dreamwork.std.http.EventSource, event: "open" ): dreamwork.std.http.EventSource, integer, table<string, string>
---@overload fun( self: dreamwork.std.http.EventSource, event: "message" ): dreamwork.std.http.EventSource, string, string, string
---@overload fun( self: dreamwork.std.http.EventSource, event: "error" ): dreamwork.std.http.EventSource, dreamwork.std.HTTPError
---@overload fun( self: dreamwork.std.http.EventSource, event: "close" ): dreamwork.std.http.EventSource
function EventSource:await( event )
    check_event( event )

    local state = states[ self ]

    if event == "close" then
        if state.status == STATUS_CLOSED then
            return self
        end

        return events:await( self, "close" )
    end

    if state.status == STATUS_CLOSED then
        error( state.error or string_format( "cannot await '%s' on a closed http.EventSource", event ), 2 )
    end

    -- the abort only throws a message, rethrow the source's error object instead
    local ok, source, a, b, c = pcall( events.await, events, self, event, "close", string_format( "http.EventSource was closed while awaiting '%s'", event ) )
    if not ok then
        error( state.error or source, 2 )
    end

    return source, a, b, c
end

--- [CLIENT AND MENU]
---
--- The class used to create new `http.EventSource` instances.
---
--- ```lua
--- local source = std.http.EventSource( "https://example.com/events" )
---
--- source:attach( "message", function( source, data, event_type, id )
---     print( event_type, data )
--- end )
---
--- -- a streaming API answering a POST with events, read in a coroutine
--- local completion = std.http.EventSource( "https://api.example.com/v1/stream", {
---     method = "POST",
---     headers = { [ "Content-Type" ] = "application/json", Authorization = "Bearer ..." },
---     body = std.json.encode( { prompt = "hello" } )
--- } )
---
--- while true do
---     local event_type, data = completion:read()
---     if event_type == nil then break end
---     print( event_type, data )
--- end
--- ```
---
---@class dreamwork.std.http.EventSourceClass : dreamwork.std.http.EventSource, dreamwork.std.Class
---@field __base dreamwork.std.http.EventSource
---@overload fun( url: string, options: dreamwork.std.http.EventSource.Options? ): dreamwork.std.http.EventSource
http.EventSource = class.create( EventSource )
