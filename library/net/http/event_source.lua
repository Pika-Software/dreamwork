---@meta _

---@alias http.EventSource.Status
---| "connecting" # Waiting for the response, also between reconnects.
---| "open" # The response arrived, events are received.
---| "closed" # Closed for good: by `:close`, a fatal response, or a lost connection without reconnecting.

--- Per-source state.
---
---@class http.EventSource.State
---@field url string The requested address.
---@field options http.Stream.Options The request settings, `Last-Event-ID` is added on reconnects.
---@field reconnect boolean `true` if a lost connection is opened again.
---@field status integer The `STATUS_*` constant.
---@field stream http.Stream | nil The current connection.
---@field timeout integer | nil The pending reconnect timer.
---@field retry number Seconds before a reconnect.
---@field last_event_id string The id of the last dispatched event, sent back as `Last-Event-ID` on reconnects.
---@field error http.Error | nil The fatal failure, thrown by `:read` once the received events are read.
---@field queue Queue<string[]> Received events not read yet, as `{ type, data, id }`.
---@field waiter thread | nil The coroutine suspended in `:read`.
---@field pending string Received bytes of the current, not finished line.
---@field skip_lf boolean `true` if the last line ended with `\r`, a `\n` right after it belongs to that line break.
---@field bom boolean `true` until the first bytes of the body were checked for a byte order mark.
---@field data string[] The `data:` lines of the current event.
---@field data_count integer
---@field event_type string The `event:` field of the current event, `""` if none.
---@field id_buffer string The last `id:` field, becomes `last_event_id` on the next dispatch.

--- [CLIENT AND MENU]
---
--- Settings of an `http.EventSource`.
---
---@class http.EventSource.Options : http.Stream.Options
---@field reconnect boolean | nil Open the connection again after it ends or fails. Defaults to `true` for `GET` requests, `false` for any other method ( a `POST` would be sent again ).
---@field retry number | nil Seconds before a reconnect, until the server sends a `retry:` field. Defaults to `3`.
---@field last_event_id string | nil The `Last-Event-ID` of the first request, to resume a stream from an earlier session.

--- [CLIENT AND MENU]
---
--- A [server-sent events](https://html.spec.whatwg.org/multipage/server-sent-events.html) client: receives the
--- `text/event-stream` events of an HTTP response while it downloads, and reconnects with `Last-Event-ID` when the
--- connection is lost.
---
--- Runs on `http.Stream`, so unlike the browser `EventSource` any method, headers and body can be sent:
--- streaming HTTP APIs that answer a `POST` with events work too. The server must allow cross-origin requests
--- ( `Access-Control-Allow-Origin` ), and `Access-Control-Allow-Headers: Last-Event-ID` to resume after reconnects.
---
--- A response other than `200` with `text/event-stream` closes the source with an `http.Error` ( the body is its message ),
--- `204` closes it without an error. A source stays alive while it is connecting, open or waiting for a reconnect,
--- even without references to it, call `close` to release it.
---
---@class http.EventSource : Object
---@field __class http.EventSourceClass
---@field url string The requested address. **Read-only.**
---@field last_event_id string The id of the last received event, `""` if none. **Read-only.**
---@field retry number Seconds before a reconnect, changed by the server's `retry:` field. **Read-only.**
local EventSource = {}

---@param key string
---@return any
---@protected
function EventSource:__index(key) end

---@return string
---@protected
function EventSource:__represent() end

---@param url string The address to request.
---@param options http.EventSource.Options? The request and reconnect settings.
---@protected
function EventSource:__init(url, options) end

--- [CLIENT AND MENU]
---
--- Returns the connection status.
---
---@return http.EventSource.Status status `"connecting"`, `"open"` or `"closed"`.
---@nodiscard
function EventSource:getStatus() end

--- [CLIENT AND MENU]
---
--- Closes the connection and stops reconnecting: `"close"` fires, `:read` returns the events received
--- before and `nil` after them, a reader waiting in `:read` included. Does nothing on a closed source.
---
function EventSource:close() end

--- [CLIENT AND MENU]
---
--- Returns the next received event, waiting for it if needed.
---
--- Throws the `http.Error` that closed the source ( unexpected status or content type, a lost connection
--- without reconnecting ) after the events received before it were read, then again on every call.
---
---@return string | nil event_type The `event:` field, `"message"` if the event has none; `nil` once the source is closed.
---@return string | nil data The `data:` lines joined with `\n`.
---@return string | nil id The last event id, `""` if the server never sent one.
---@async
function EventSource:read() end

---@alias http.EventSource.Event
---| "open" # A connection received its response, events follow; fires again after every reconnect.
---| "message" # An event arrived; while any `"message"` handler is attached events go to handlers only, not to `:read`.
---| "error" # A connection failed ( connection lost, CORS ); a reconnect follows unless the source closes.
---| "close" # The source closed for good.

---@alias http.EventSource.OpenHandler fun( source: http.EventSource, status: integer, headers: table<string, string> )
---@alias http.EventSource.MessageHandler fun( source: http.EventSource, data: string, event_type: string, id: string )
---@alias http.EventSource.ErrorHandler fun( source: http.EventSource, err: http.Error )
---@alias http.EventSource.CloseHandler fun( source: http.EventSource )

--- [CLIENT AND MENU]
---
--- Attaches a handler for the given event.
---
---@param event http.EventSource.Event
---@param handler function
---
---@overload fun( self: http.EventSource, event: "open", handler: http.EventSource.OpenHandler )
---@overload fun( self: http.EventSource, event: "message", handler: http.EventSource.MessageHandler )
---@overload fun( self: http.EventSource, event: "error", handler: http.EventSource.ErrorHandler )
---@overload fun( self: http.EventSource, event: "close", handler: http.EventSource.CloseHandler )
function EventSource:attach(event, handler) end

--- [CLIENT AND MENU]
---
--- Attaches a one-shot handler for the given event.
---
---@param event http.EventSource.Event
---@param handler function
---
---@overload fun( self: http.EventSource, event: "open", handler: http.EventSource.OpenHandler )
---@overload fun( self: http.EventSource, event: "message", handler: http.EventSource.MessageHandler )
---@overload fun( self: http.EventSource, event: "error", handler: http.EventSource.ErrorHandler )
---@overload fun( self: http.EventSource, event: "close", handler: http.EventSource.CloseHandler )
function EventSource:once(event, handler) end

--- [CLIENT AND MENU]
---
--- Detaches a previously attached handler from the given event.
---
---@param event http.EventSource.Event
---@param handler function
---
---@overload fun( self: http.EventSource, event: "open", handler: http.EventSource.OpenHandler )
---@overload fun( self: http.EventSource, event: "message", handler: http.EventSource.MessageHandler )
---@overload fun( self: http.EventSource, event: "error", handler: http.EventSource.ErrorHandler )
---@overload fun( self: http.EventSource, event: "close", handler: http.EventSource.CloseHandler )
function EventSource:detach(event, handler) end

--- [CLIENT AND MENU]
---
--- Removes every handler for `event`, or every handler of every event when omitted.
---
---@param event http.EventSource.Event?
function EventSource:clear(event) end

--- [CLIENT AND MENU]
---
--- Waits until the given event fires, then resumes with that event's arguments.
---
--- `"close"` returns immediately on a closed source. Awaiting any other event throws the source's
--- `http.Error` if it closes first, or a plain error when it was closed without one.
---
---@param event http.EventSource.Event
---@return any ...
---@async
---
---@overload fun( self: http.EventSource, event: "open" ): http.EventSource, integer, table<string, string>
---@overload fun( self: http.EventSource, event: "message" ): http.EventSource, string, string, string
---@overload fun( self: http.EventSource, event: "error" ): http.EventSource, http.Error
---@overload fun( self: http.EventSource, event: "close" ): http.EventSource
function EventSource:await(event) end

--- [CLIENT AND MENU]
---
--- The class used to create new `http.EventSource` instances.
---
--- ```lua
--- local source = http.EventSource( "https://example.com/events" )
---
--- source:attach( "message", function( source, data, event_type, id )
---     print( event_type, data )
--- end )
---
--- -- a streaming API answering a POST with events, read in a coroutine
--- local completion = http.EventSource( "https://api.example.com/v1/stream", {
---     method = "POST",
---     headers = { [ "Content-Type" ] = "application/json", Authorization = "Bearer ..." },
---     body = json.encode( { prompt = "hello" } )
--- } )
---
--- while true do
---     local event_type, data = completion:read()
---     if event_type == nil then break end
---     print( event_type, data )
--- end
--- ```
---
---@class http.EventSourceClass : http.EventSource, Class
---@field __base http.EventSource
---@overload fun( url: string, options: http.EventSource.Options? ): http.EventSource
http.EventSource = {}
