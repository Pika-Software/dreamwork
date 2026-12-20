---@meta _

--- Per-stream state.
---
---@class http.Stream.State
---@field id integer The bridge id of the request.
---@field status integer | nil The response status, `nil` until the response arrived.
---@field headers table<string, string> | nil The response headers ( lowercase names ), `nil` until the response arrived.
---@field queue Queue<string> Received chunks not read yet.
---@field url string The requested address.
---@field ended boolean `true` once the body was received completely or the request failed.
---@field error http.Error | nil The failure, thrown by `:read` once the received chunks are read.
---@field waiter thread | nil The coroutine suspended in `:read`.

--- [CLIENT AND MENU]
---
--- Request settings of an `http.Stream`.
---
--- Headers other than the CORS-safelisted ones ( `Accept`, `Content-Type` with a form or plain text value, ... )
--- and methods other than `GET`, `HEAD` and `POST` make the browser send a CORS preflight first.
---
---@class http.Stream.Options
---@field method string | nil The request method. Defaults to `"GET"`.
---@field headers table<string, string> | nil The request headers.
---@field body string | nil The request body, sent as raw bytes.

--- [CLIENT AND MENU]
---
--- An HTTP response body read in chunks while it downloads.
---
--- Runs the browser `fetch` in a shared headless `web.Client`, so the server must allow
--- cross-origin requests ( `Access-Control-Allow-Origin` ), the page origin is `asset://`.
---
---@class http.Stream : Object
---@field __class http.StreamClass
---@field status integer | nil The response status, `nil` until the `"response"` event.
---@field headers table<string, string> | nil The response headers with lowercase names, `nil` until the `"response"` event.
local Stream = {}

---@param key string
---@return any
---@protected
function Stream:__index(key) end

---@param url string The address to request.
---@param options http.Stream.Options? The request settings.
---@protected
function Stream:__init(url, options) end

--- [CLIENT AND MENU]
---
--- Cancels the request: chunks not read yet are dropped, `"end"` fires and `:read` returns `nil` from now on,
--- a reader waiting in `:read` included. Does nothing once the body ended or the request failed.
---
function Stream:abort() end

--- [CLIENT AND MENU]
---
--- Returns the next received chunk of the body, waiting for it if needed.
---
--- Throws the `http.Error` of a failed request ( connection, CORS, interrupted body )
--- after the chunks received before the failure were read, then again on every call.
---
---@return string | nil chunk The next chunk, or `nil` once the body ended.
---@async
function Stream:read() end

---@alias http.Stream.Event
---| "response" # Status and headers arrived, the body follows.
---| "data" # A body chunk arrived; while any `"data"` handler is attached chunks go to handlers only, not to `:read`.
---| "end" # The body ended ( complete or aborted ).
---| "error" # The request failed ( connection, CORS, interrupted body ).

---@alias http.Stream.ResponseHandler fun( stream: http.Stream, status: integer, headers: table<string, string> )
---@alias http.Stream.DataHandler fun( stream: http.Stream, chunk: string )
---@alias http.Stream.EndHandler fun( stream: http.Stream )
---@alias http.Stream.ErrorHandler fun( stream: http.Stream, err: http.Error )

--- [CLIENT AND MENU]
---
--- Attaches a handler for the given event.
---
---@param event http.Stream.Event
---@param handler function
---
---@overload fun( self: http.Stream, event: "response", handler: http.Stream.ResponseHandler )
---@overload fun( self: http.Stream, event: "data", handler: http.Stream.DataHandler )
---@overload fun( self: http.Stream, event: "end", handler: http.Stream.EndHandler )
---@overload fun( self: http.Stream, event: "error", handler: http.Stream.ErrorHandler )
function Stream:attach(event, handler) end

--- [CLIENT AND MENU]
---
--- Attaches a one-shot handler for the given event.
---
---@param event http.Stream.Event
---@param handler function
---
---@overload fun( self: http.Stream, event: "response", handler: http.Stream.ResponseHandler )
---@overload fun( self: http.Stream, event: "data", handler: http.Stream.DataHandler )
---@overload fun( self: http.Stream, event: "end", handler: http.Stream.EndHandler )
---@overload fun( self: http.Stream, event: "error", handler: http.Stream.ErrorHandler )
function Stream:once(event, handler) end

--- [CLIENT AND MENU]
---
--- Detaches a previously attached handler from the given event.
---
---@param event http.Stream.Event
---@param handler function
---
---@overload fun( self: http.Stream, event: "response", handler: http.Stream.ResponseHandler )
---@overload fun( self: http.Stream, event: "data", handler: http.Stream.DataHandler )
---@overload fun( self: http.Stream, event: "end", handler: http.Stream.EndHandler )
---@overload fun( self: http.Stream, event: "error", handler: http.Stream.ErrorHandler )
function Stream:detach(event, handler) end

--- [CLIENT AND MENU]
---
--- Removes every handler for `event`, or every handler of every event when omitted.
---
---@param event http.Stream.Event?
function Stream:clear(event) end

--- [CLIENT AND MENU]
---
--- Waits until the given event fires, then resumes with that event's arguments.
---
--- Past events return immediately: `"response"` once the response arrived, `"end"` once the body ended,
--- `"error"` once the request failed. Awaiting any other event throws the request's `http.Error` when it fails first.
---
---@param event http.Stream.Event
---@return any ...
---@async
---
---@overload fun( self: http.Stream, event: "response" ): http.Stream, integer, table<string, string>
---@overload fun( self: http.Stream, event: "data" ): http.Stream, string
---@overload fun( self: http.Stream, event: "end" ): http.Stream
---@overload fun( self: http.Stream, event: "error" ): http.Stream, http.Error
function Stream:await(event) end

--- [CLIENT AND MENU]
---
--- The class used to create new `http.Stream` instances.
---
--- ```lua
--- local stream = http.Stream( "https://example.com/file.bin" )
---
--- while true do
---     local chunk = stream:read()
---     if chunk == nil then break end
---     print( #chunk )
--- end
--- ```
---
---@class http.StreamClass : http.Stream, Class
---@field __base http.Stream
---@overload fun( url: string, options: http.Stream.Options? ): http.Stream
http.Stream = {}
