---@meta _

--- [SHARED]
---
--- Small data sent over the unreliable channel, for state and events that are sent very often.
---
---@class Datagram : Object
---@field __class DatagramClass
local __Datagram = {}

--- [SHARED]
---
--- The class of `Datagram`, call it to create or get a datagram.
---
--- `Datagram:send` only buffers a record, the records of all datagrams are sent together
--- once per tick. Messages can be lost or arrive late, nothing is sent again:
--- use it for data that is replaced by the next update, and `Replica` or `Network`
--- for data that has to arrive.
---
--- ```lua
--- local positions = Datagram( "positions", "my_pkg.Position" )
---
--- if LUA_SERVER then
---     -- every tick, the key is the player, a newer value replaces the unsent one
---     positions:send( { x = x, y = y }, user_id )
--- else
---     positions:attach( function( data, user_id )
---         markers[ user_id ] = data
---     end )
--- end
--- ```
---
--- The records with a key are state: only the latest value of a key is sent, and a value
--- that arrives after a newer one is dropped. The records without a key are events, all of them are sent.
---
--- One message is up to 1000 bytes, and the datagrams use at most half of the `rate` of the receiver,
--- about 220 bytes per tick for `rate 30000`. If a tick has more, a part of the records is dropped,
--- a different part every tick.
---
--- Clients that are still loading receive nothing. The server ignores the records of the clients,
--- unless the datagram is created with `can_receive`.
---
---@class DatagramClass : Datagram, Class
---@field __base Datagram
---@overload fun( name: string, type_name: string, can_receive: boolean? ): Datagram
Datagram = {}

--- Called for every received record.
---
--- `key` is `nil` for the records without a key, `sender` is the client on the server and `nil` on the client.
---
---@alias Datagram.ReceiveFn fun( data: table, key: integer | nil, sender: Client | nil )

---@class Datagram.Record
---@field datagram Datagram
---@field key integer | nil
---@field data string The encoded message.

--- The unsent records of one datagram.
---
---@class Datagram.List
---@field keys table<integer, integer> The indices of the keyed records.
---@field [integer] Datagram.Record

---@alias Datagram.Buffer table<Datagram, Datagram.List>

--- The last received sequences of the keys of one datagram and sender.
---
---@class Datagram.Sequences
---@field values table<integer, integer>
---@field times table<integer, number>

--- [SHARED]
---
--- Buffers a record, it is sent at the end of the tick.
---
--- The data is encoded right away, so the table can be reused.
---
---@param data table The message of the datagram type.
---@param key integer? The key of the state the record replaces, `[0, 65535]`, `nil` for events.
---@param target ( Client | Client[] )? The receivers, everyone by default, ignored on the client.
function __Datagram:send(data, key, target) end

--- [SHARED]
---
--- Attaches a handler that is called for every received record.
---
--- If the handler is already attached, it will not be attached twice.
---
---@param handler Datagram.ReceiveFn | Hook | Event The callback or callable object.
function __Datagram:attach(handler) end

--- [SHARED]
---
--- Attaches a handler that automatically detaches
--- itself right before being invoked, so it only ever runs once.
---
---@param handler Datagram.ReceiveFn | Hook | Event The callback or callable object.
function __Datagram:once(handler) end

--- [SHARED]
---
--- Detaches a previously attached receive handler.
---
---@param handler Datagram.ReceiveFn | Hook | Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function __Datagram:detach(handler) end

--- [SHARED]
---
--- Removes every receive handler.
---
function __Datagram:clear() end

--- [SHARED]
---
--- Returns the name of the datagram.
---
---@return string name The name.
---@nodiscard
function __Datagram:getName() end

--- [SHARED]
---
--- Returns the message type of the datagram.
---
---@return protobuf.Type message_type The message type.
---@nodiscard
function __Datagram:getType() end

---@param name string The name of the datagram.
---@return Datagram | nil object The existing datagram with this name.
---@protected
function Datagram:__new(name) end

---@return string
---@protected
function __Datagram:__represent() end

---@param name string The name of the datagram, must be the same on the server and the client.
---@param type_name string The full name of the message type, e.g. `my_pkg.Position`, must be the same on the server and the client.
---@param can_receive boolean? `true` if the server accepts records from the clients, `false` by default, ignored on the client.
---@protected
function __Datagram:__init(name, type_name, can_receive) end

--- How much one receiver can be sent.
---
---@class Datagram.Pace
---@field credit number The bytes that can be sent, negative after a record larger than it.
---@field time number The uptime of the last refill.
---@field rotation integer Where the next message that can't hold everything starts.

--- The players that get the same message.
---
---@class Datagram.Group
---@field budget integer
---@field rotation integer
---@field players garrysmod.Player[]
---@field paces Datagram.Pace[]

---@class Datagram.Bucket
---@field messages number
---@field records number
---@field time number
