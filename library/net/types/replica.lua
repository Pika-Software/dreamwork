---@meta _

--- [SHARED]
---
--- A protobuf message that is synchronized from the server to the clients, built on top of `Network`.
---
---@class Replica : Object
---@field __class ReplicaClass
---@field [string] any The fields of the message.
local __Replica = {}

--- [SHARED]
---
--- The class of `Replica`, call it to create or get a replica.
---
--- The schema is the full name of a message type, usually loaded by the package with `protobuf.load`,
--- the types of the calling package are searched first, then the global ones.
---
--- The fields are read and written like table fields, writes are collected and only the changed paths
--- are sent once per tick:
---
--- ```proto
--- syntax = "proto3";
--- package my_pkg;
---
--- message Team { uint32 kills = 1; }
---
--- message Scores {
---     uint32 round = 1;
---     map<string, Team> teams = 2;
--- }
--- ```
---
--- ```lua
--- protobuf.load( "proto/scores.proto" )
---
--- local scores = Replica( "scores", "my_pkg.Scores" )
---
--- scores.round = 1
--- scores.teams = { red = { kills = 0 }, blue = { kills = 0 } }
---
--- scores.teams.red.kills = 5 -- sends only `teams.red.kills`
--- ```
---
--- Fields of messages without a bound class and `map` fields are nodes ( `Replica.Node` ),
--- they are merged and sent by the changed keys. Repeated fields and messages of bound classes
--- ( `Vector3`, ... ) are values, they are sent whole and compared by reference:
--- modifying them in place is not seen, assign them again to send them.
---
--- The server owns the data, it sends everything to the subscribed clients that pass `filter`.
--- Clients can only write if the server has created the replica with `can_receive`, like `Network`,
--- every write is accepted then, use `Replica:setPermit` to check them:
---
--- ```lua
--- local settings = Replica( "settings", "my_pkg.Settings", true )
---
--- settings:setPermit( function( _, client )
---     return client.is_admin
--- end )
--- ```
---
--- The client replica has the default values and is read-only until the first snapshot arrives, see `Replica:ready`.
---
--- Methods take priority over the fields, use `Replica:get` and `Replica:set` for fields like `ready`.
---
---@class ReplicaClass : Replica, Class
---@field __base Replica
---@overload fun( name: string, type_name: string, can_receive: boolean? ): Replica
Replica = {}

--- [SHARED]
---
--- A nested message or a map of a `Replica`, read and written like a table.
---
--- A node removed from its replica is detached, its values stay readable,
--- but writes to it are not synchronized anymore.
---
---@class Replica.Node : Object
---@field [Replica.Key] any The fields of the message or the values of the map.
local Node = {}

--- The keys of the nodes: field names of messages, keys of maps.
---
---@alias Replica.Key string | number | boolean

--- Called when a value is changed, by a local write or by the other side.
---
--- `path` is the list of keys from the replica to the value, `value` is a `Replica.Node` for messages and maps.
--- `sender` is the writing client for client writes on the server, `nil` otherwise,
--- `is_remote` is `true` if the change came from the other side.
---
---@alias Replica.ChangeFn fun( replica: Replica, path: Replica.Key[], value: any, old_value: any, sender: Client | nil, is_remote: boolean )

--- Decides if the client receives the top-level field of the replica.
---
---@alias Replica.FilterFn fun( replica: Replica, client: Client, field: string ): boolean

--- Decides if the client can write the value at the path, `value` is a plain copy, messages are not nodes yet.
---
---@alias Replica.PermitFn fun( replica: Replica, client: Client, path: Replica.Key[], value: any ): boolean

--- How a field or map value is stored:
--- `value` as is, `list` as a copy, `message` and `map` as nodes.
---
---@alias Replica.SlotKind "value" | "list" | "message" | "map"

---@class Replica.Slot
---@field name string The field name.
---@field number integer The field number.
---@field kind Replica.SlotKind
---@field type protobuf.Type | protobuf.Enum | string The field type, the entry type of maps.
---@field value_kind Replica.SlotKind | nil The kind of the map values.
---@field value_schema Replica.Schema | nil The schema of the map values of `message` kind.
---@field enum protobuf.Enum | nil The enum of the values ( the map values for maps ), names are stored as numbers.

---@class Replica.Schema
---@field type protobuf.Type
---@field defaults table The decoded empty message, `nil` for fields with presence.
---@field by_name table<string, Replica.Slot>
---@field by_number table<integer, Replica.Slot>

---@param key any
---@protected
function Node:__index(key) end

---@param key any
---@param value any
---@protected
function Node:__newindex(key, value) end

---@return integer
---@protected
function Node:__len() end

---@protected
function Node:__pairs() end

---@return string
---@protected
function Node:__represent() end

---@param name string The name of the replica.
---@return Replica | nil object The existing replica with this name.
---@protected
function Replica:__new(name) end

---@return string
---@protected
function __Replica:__represent() end

---@param name string The name of the replica, must be the same on the server and the client.
---@param type_name string The full name of the message type, e.g. `my_pkg.Scores`, must be the same on the server and the client.
---@param can_receive boolean? `true` if the server accepts writes from the clients, `false` by default, ignored on the client.
---@protected
function __Replica:__init(name, type_name, can_receive) end

---@param key any
---@protected
function __Replica:__index(key) end

---@param key any
---@param value any
---@protected
function __Replica:__newindex(key, value) end

---@return integer
---@protected
function __Replica:__len() end

---@protected
function __Replica:__pairs() end

--- [SHARED]
---
--- Returns the value of the field, for fields that are shadowed by methods.
---
---@param key string The field name.
---@return any value The value, a `Replica.Node` for messages and maps.
---@nodiscard
function __Replica:get(key) end

--- [SHARED]
---
--- Sets the value of the field, for fields that are shadowed by methods.
---
---@param key string The field name.
---@param value any The value, `nil` resets it.
function __Replica:set(key, value) end

--- [SHARED]
---
--- Returns the name of the replica.
---
---@return string name The name.
---@nodiscard
function __Replica:getName() end

--- [SHARED]
---
--- Returns the message type of the replica.
---
---@return protobuf.Type message_type The message type.
---@nodiscard
function __Replica:getType() end

--- [SHARED]
---
--- Checks if the replica has received the first snapshot, always `true` on the server.
---
---@return boolean is_ready `true` if the replica is synchronized.
---@nodiscard
function __Replica:isReady() end

--- [SHARED]
---
--- Checks if the replica can be written, always `true` on the server.
---
---@return boolean is_writable `true` if the server accepts writes from this client.
---@nodiscard
function __Replica:isWritable() end

--- [SHARED]
---
--- Calls the handler once the replica has received the first snapshot,
--- right away if it already has and always on the server.
---
---@param handler fun( replica: Replica ) | Hook | Event The callback or callable object.
function __Replica:ready(handler) end

--- [SHARED]
---
--- Attaches a handler that is called when a value is changed, locally or by the other side.
---
--- Messages and maps merged into existing ones call it for every changed key.
---
--- If the handler is already attached, it will not be attached twice.
---
---@param handler Replica.ChangeFn | Hook | Event The callback or callable object.
function __Replica:attach(handler) end

--- [SHARED]
---
--- Attaches a change handler that automatically detaches
--- itself right before being invoked, so it only ever runs once.
---
---@param handler Replica.ChangeFn | Hook | Event The callback or callable object.
function __Replica:once(handler) end

--- [SHARED]
---
--- Detaches a previously attached change handler.
---
---@param handler Replica.ChangeFn | Hook | Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function __Replica:detach(handler) end

--- [SHARED]
---
--- Removes every change handler.
---
function __Replica:clear() end

--- [SHARED]
---
--- Waits for the next change.
---
---@return Replica replica The replica.
---@return Replica.Key[] path The keys from the replica to the value.
---@return any value The new value.
---@return any old_value The old value.
---@return Client | nil sender The writing client for client writes on the server.
---@return boolean is_remote `true` if the change came from the other side.
---@async
function __Replica:await() end

--- [SERVER]
---
--- Sends the full replica to the clients again, for example when the result of `filter` has changed for them.
---
---@param target ( Client | Client[] )? The client(s), all subscribed clients by default.
function __Replica:sync(target) end

--- [SERVER]
---
--- Sets the function that decides which top-level fields a client receives, everything by default.
---
--- The function is called once per client and changed field, the replica is synchronized again after the change.
--- If the result changes for other reasons, call `Replica:sync` for the affected clients.
---
---@param fn Replica.FilterFn | nil The filter, `nil` to send everything.
function __Replica:setFilter(fn) end

--- [SERVER]
---
--- Sets the function that decides if a client can write a value, every write is accepted without it.
---
--- Only used if the replica was created with `can_receive`. Denied writes are reverted on the writing client.
---
---@param fn Replica.PermitFn | nil The permit, `nil` to accept every write.
function __Replica:setPermit(fn) end

--- [SHARED]
---
--- Returns the iterator over the values of the replica or node, like `pairs`.
---
--- ```lua
--- for key, value in Replica.pairs( scores.teams ) do
---     print( key, value )
--- end
--- ```
---
---@param node Replica | Replica.Node The replica or node.
---@return fun( node: Replica | Replica.Node, key: Replica.Key | nil ): Replica.Key | nil, any
---@return Replica | Replica.Node
---@nodiscard
function Replica.pairs(node) end

--- [SHARED]
---
--- Returns a plain deep copy of the replica or node, it can be encoded with the message type.
---
---@param node Replica | Replica.Node The replica or node.
---@return table copy The copy.
---@nodiscard
function Replica.toTable(node) end

--- [SHARED]
---
--- Checks if the value is a `Replica` or a `Replica.Node`.
---
---@param value any The value.
---@return boolean is_node `true` if the value is a replica or node.
---@nodiscard
function Replica.isNode(value) end
