local dreamwork = dreamwork
local dreamwork_engine = dreamwork.engine
local dreamwork_Logger = dreamwork.Logger
local protobuf_findType = dreamwork.protobuf_findType

local dreamwork_sandbox = dreamwork.sandbox
local sandbox_owner = dreamwork_sandbox.owner
local sandbox_claim = dreamwork_sandbox.claim
local sandbox_prefix = dreamwork_sandbox.prefix

local engine_hook = dreamwork_engine.hook


local std = dreamwork.std

---@class dreamwork.std.net
local net = std.net

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local raw = std.raw
local raw_get = raw.get
local raw_equal = raw.equal
local raw_next = raw.next
local raw_type = raw.type
local raw_pairs = raw.pairs
local raw_index = raw.index

local debug = std.debug
local debug_getmetatable = debug.getmetatable

local string = std.string
local string_format = string.format

local table = std.table
local table_concat = table.concat

local class = std.class
local class_new = class.new

local protobuf = std.codec.protobuf
local protobuf_Type = protobuf.Type

local lua = std.lua
local lua_server = lua.server

local pcall = std.pcall
local isObject = std.isObject

local Emitter = std.Emitter
local Network = std.net.Message


--- The metatable of `protobuf.Type` objects.
local type_metatable = raw_get( protobuf_Type, "__base" )

--- The metatable of `protobuf.Enum` objects.
local enum_metatable = raw_get( protobuf.Enum, "__base" )


--[[

        Replica Protocol ( one `std.net.Message` message each, a `dreamwork.replica.Packet` )

        op, replica name
        |
        +-- SUBSCRIBE   client -> server
        +-- RESYNC      client -> server    asks for a new snapshot after a failed transfer
        +-- SNAPSHOT    server -> client    type name, writable, the whole message ( filtered )
        +-- DELTA       both ways           entries

        Entry

        path ( field numbers in messages, keys in maps ), value, remove

    The value of an entry is encoded as the message that holds it: a message with only that field,
    or the entry of the map ( `{ key, value }` ), so the types come from the schema.
    `remove` removes the key of a map.

        Synchronization

    Writes are collected per tick and only the changed paths are sent, with the current values,
    so a key written many times in one tick is sent once. Messages and maps are merged into the
    existing nodes, so assigning a whole table again only sends the keys that changed.
    Repeated fields and values of bound classes are sent whole.

    The server is the authority: a client sends its writes to the server, if the replica receives
    them the server checks them with `permit`, applies and broadcasts them ( back to the writer too, so everyone ends with the
    order of the server ). Denied writes are corrected by sending the server value to the writer.

--]]

local OP_SUBSCRIBE = 0
local OP_RESYNC = 1
local OP_SNAPSHOT = 2
local OP_DELTA = 3

local protocol = protobuf.parse( [[
    syntax = "proto3";
    package dreamwork.replica;

    message Key {
        oneof kind {
            uint32 field = 1;
            string text = 2;
            double number = 3;
            bool flag = 4;
        }
    }

    message Entry {
        repeated Key path = 1;
        bytes value = 2;
        bool remove = 3;
    }

    message Packet {
        uint32 op = 1;
        string name = 2;
        string type = 3;
        bool writable = 4;
        bytes snapshot = 5;
        repeated Entry entries = 6;
    }
]], "dreamwork/replica.proto" )

local Packet = protocol.types[ "dreamwork.replica.Packet" ]
---@cast Packet dreamwork.std.codec.protobuf.Type

--- [SHARED]
---
--- A protobuf message that is synchronized from the server to the clients, built on top of `std.net.Message`.
---
---@class dreamwork.std.net.Replica : dreamwork.std.Object
---@field __class dreamwork.std.net.ReplicaClass
---@field [string] any The fields of the message.
local Replica = class.base( "net.Replica", true )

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
--- local scores = std.net.Replica( "scores", "my_pkg.Scores" )
---
--- scores.round = 1
--- scores.teams = { red = { kills = 0 }, blue = { kills = 0 } }
---
--- scores.teams.red.kills = 5 -- sends only `teams.red.kills`
--- ```
---
--- Fields of messages without a bound class and `map` fields are nodes ( `Replica.Node` ),
--- they are merged and sent by the changed keys. Repeated fields and messages of bound classes
--- ( `std.Vector3`, ... ) are values, they are sent whole and compared by reference:
--- modifying them in place is not seen, assign them again to send them.
---
--- The server owns the data, it sends everything to the subscribed clients that pass `filter`.
--- Clients can only write if the server has created the replica with `can_receive`, like `std.net.Message`,
--- every write is accepted then, use `Replica:setPermit` to check them:
---
--- ```lua
--- local settings = std.net.Replica( "settings", "my_pkg.Settings", true )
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
---@class dreamwork.std.net.ReplicaClass : dreamwork.std.net.Replica, dreamwork.std.Class
---@field __base dreamwork.std.net.Replica
---@overload fun( name: string, type_name: string, can_receive: boolean? ): dreamwork.std.net.Replica
local ReplicaClass = class.create( Replica )
net.Replica = ReplicaClass

--- [SHARED]
---
--- A nested message or a map of a `Replica`, read and written like a table.
---
--- A node removed from its replica is detached, its values stay readable,
--- but writes to it are not synchronized anymore.
---
---@class dreamwork.std.net.Replica.Node : dreamwork.std.Object
---@field [dreamwork.std.net.Replica.Key] any The fields of the message or the values of the map.
local Node = class.base( "net.Replica.Node", true )

--- The keys of the nodes: field names of messages, keys of maps.
---
---@alias dreamwork.std.net.Replica.Key string | number | boolean

--- Called when a value is changed, by a local write or by the other side.
---
--- `path` is the list of keys from the replica to the value, `value` is a `Replica.Node` for messages and maps.
--- `sender` is the writing client for client writes on the server, `nil` otherwise,
--- `is_remote` is `true` if the change came from the other side.
---
---@alias dreamwork.std.net.Replica.ChangeFn fun( replica: dreamwork.std.net.Replica, path: dreamwork.std.net.Replica.Key[], value: any, old_value: any, sender: dreamwork.std.Client | nil, is_remote: boolean )

--- Decides if the client receives the top-level field of the replica.
---
---@alias dreamwork.std.net.Replica.FilterFn fun( replica: dreamwork.std.net.Replica, client: dreamwork.std.Client, field: string ): boolean

--- Decides if the client can write the value at the path, `value` is a plain copy, messages are not nodes yet.
---
---@alias dreamwork.std.net.Replica.PermitFn fun( replica: dreamwork.std.net.Replica, client: dreamwork.std.Client, path: dreamwork.std.net.Replica.Key[], value: any ): boolean

--- How a field or map value is stored:
--- `value` as is, `list` as a copy, `message` and `map` as nodes.
---
---@alias dreamwork.std.net.Replica.SlotKind "value" | "list" | "message" | "map"

---@class dreamwork.std.net.Replica.Slot
---@field name string The field name.
---@field number integer The field number.
---@field kind dreamwork.std.net.Replica.SlotKind
---@field type dreamwork.std.codec.protobuf.Type | dreamwork.std.codec.protobuf.Enum | string The field type, the entry type of maps.
---@field value_kind dreamwork.std.net.Replica.SlotKind | nil The kind of the map values.
---@field value_schema dreamwork.std.net.Replica.Schema | nil The schema of the map values of `message` kind.
---@field enum dreamwork.std.codec.protobuf.Enum | nil The enum of the values ( the map values for maps ), names are stored as numbers.

---@class dreamwork.std.net.Replica.Schema
---@field type dreamwork.std.codec.protobuf.Type
---@field defaults table The decoded empty message, `nil` for fields with presence.
---@field by_name table<string, dreamwork.std.net.Replica.Slot>
---@field by_number table<integer, dreamwork.std.net.Replica.Slot>

--- The schemas of the message types.
---
---@type table<dreamwork.std.codec.protobuf.Type, dreamwork.std.net.Replica.Schema>
local schemas = {}
gc_setTableRules( schemas, true, false )

--- The values of the replicas and nodes.
---
---@type table<dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, table>
local node_values = {}
gc_setTableRules( node_values, true, false )

--- The schemas of the replicas and message nodes.
---
---@type table<dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, dreamwork.std.net.Replica.Schema>
local node_schemas = {}
gc_setTableRules( node_schemas, true, false )

--- The map fields of the map nodes.
---
---@type table<dreamwork.std.net.Replica.Node, dreamwork.std.net.Replica.Slot>
local node_maps = {}
gc_setTableRules( node_maps, true, false )

--- The parents of the nodes, `nil` for replicas and detached nodes.
---
---@type table<dreamwork.std.net.Replica.Node, dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node>
local node_parents = {}
gc_setTableRules( node_parents, true, false )

--- The keys of the nodes in their parents.
---
---@type table<dreamwork.std.net.Replica.Node, dreamwork.std.net.Replica.Key>
local node_keys = {}
gc_setTableRules( node_keys, true, false )

--- The replicas the nodes belong to, replicas belong to themselves, `nil` for detached nodes.
---
---@type table<dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, dreamwork.std.net.Replica>
local node_roots = {}
gc_setTableRules( node_roots, true, false )

--- The names of the replicas.
---
---@type table<dreamwork.std.net.Replica, string>
local names = {}

--- The replicas by their names.
---
---@type table<string, dreamwork.std.net.Replica>
local replicas = {}

--- The changed keys of every node since the last flush.
---
---@type table<dreamwork.std.net.Replica, table<dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, table<dreamwork.std.net.Replica.Key, boolean>>>
local dirty = {}

--- The nodes created since the last flush, they are sent whole with their parent key.
---
---@type table<dreamwork.std.net.Replica, table<dreamwork.std.net.Replica.Node, boolean>>
local fresh = {}

--- The replicas that have something to send.
---
---@type table<dreamwork.std.net.Replica, boolean>
local dirty_roots = {}

--- The finish callbacks of the transfers of the replicas.
---
---@type table<dreamwork.std.net.Replica, dreamwork.std.net.Message.FinishFn>
local finish_callbacks = {}

--- The `filter` functions of the replicas.
---
---@type table<dreamwork.std.net.Replica, dreamwork.std.net.Replica.FilterFn>
local filters = {}

--- `true` for the replicas that accept writes from the clients.
---
---@type table<dreamwork.std.net.Replica, boolean>
local receivers = {}

--- The `permit` functions of the replicas.
---
---@type table<dreamwork.std.net.Replica, dreamwork.std.net.Replica.PermitFn>
local permits = {}

--- The subscribed clients of the replicas.
---
---@type table<dreamwork.std.net.Replica, table<dreamwork.std.Client, boolean>>
local subscribers = {}

--- The clients waiting for a full snapshot.
---
---@type table<dreamwork.std.net.Replica, table<dreamwork.std.Client, boolean>>
local stale = {}

--- The denied writes to correct, per client.
---
---@type table<dreamwork.std.net.Replica, table<dreamwork.std.Client, table<dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, table<dreamwork.std.net.Replica.Key, boolean>>>>
local corrections = {}

--- The clients that subscribed to replicas the server has not created yet.
---
---@type table<string, table<dreamwork.std.Client, boolean>>
local pending = {}

--- `true` once the client has received the first snapshot.
---
---@type table<dreamwork.std.net.Replica, boolean>
local ready_states = {}

--- `true` if the server accepts writes from the client.
---
---@type table<dreamwork.std.net.Replica, boolean>
local writable_states = {}

--- Replica `"change"` and `"ready"` handlers.
local events = Emitter( "net.Replica" )

local network = Network( "dreamwork.replica", true )

if lua_server then
    network.limit = 4 * 1024 * 1024
end

---@param value any
---@return boolean
local function is_message_type( value )
    return raw_type( value ) == "table" and debug_getmetatable( value ) == type_metatable
end

---@param field_type any
---@return dreamwork.std.codec.protobuf.Enum | nil
local function enum_of( field_type )
    if raw_type( field_type ) == "table" and debug_getmetatable( field_type ) == enum_metatable then
        return field_type
    end

    return nil
end

--- Messages of bound classes are values, the others are nodes.
---
---@param field_type dreamwork.std.codec.protobuf.Type | dreamwork.std.codec.protobuf.Enum | string
---@return dreamwork.std.net.Replica.SlotKind
local function single_kind( field_type )
    -- `special` marks the generated `protobuf.nullable` / `list` / `tree` types, their Lua values are not messages
    ---@diagnostic disable-next-line: invisible
    if is_message_type( field_type ) and field_type.class == nil and field_type.special == nil then
        return "message"
    end

    return "value"
end

---@type fun( message_type: dreamwork.std.codec.protobuf.Type ): dreamwork.std.net.Replica.Schema
local schema_of

---@param message_type dreamwork.std.codec.protobuf.Type
---@return dreamwork.std.net.Replica.Schema
function schema_of( message_type )
    local schema = schemas[ message_type ]
    if schema ~= nil then
        return schema
    end

    local by_name, by_number = {}, {}

    schema = { type = message_type, defaults = message_type:decode( "" ), by_name = by_name, by_number = by_number }
    schemas[ message_type ] = schema

    local descriptors = message_type:getFields()

    for index = 1, #descriptors, 1 do
        local descriptor = descriptors[ index ]
        local name = descriptor.name

        local field_type, field_kind = message_type:getFieldType( name )
        ---@cast field_type dreamwork.std.codec.protobuf.Type | dreamwork.std.codec.protobuf.Enum | string

        ---@type dreamwork.std.net.Replica.Slot
        local slot = { name = name, number = descriptor.number, kind = "value", type = field_type }

        if field_kind == "map" then
            ---@cast field_type dreamwork.std.codec.protobuf.Type
            slot.kind = "map"

            local value_type = field_type:getFieldType( "value" )
            ---@cast value_type dreamwork.std.codec.protobuf.Type | dreamwork.std.codec.protobuf.Enum | string

            local value_kind = single_kind( value_type )
            slot.value_kind = value_kind
            slot.enum = enum_of( value_type )

            if value_kind == "message" then
                ---@cast value_type dreamwork.std.codec.protobuf.Type
                slot.value_schema = schema_of( value_type )
            end
        elseif field_kind == "repeated" then
            slot.kind = "list"
            slot.enum = enum_of( field_type )
        else
            slot.kind = single_kind( field_type )
            slot.enum = enum_of( field_type )
        end

        by_name[ name ] = slot
        by_number[ slot.number ] = slot
    end

    return schema
end

--- Returns how the value of the key is stored in the node.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key any
---@return dreamwork.std.net.Replica.SlotKind | nil kind `nil` if the message has no such field.
---@return dreamwork.std.net.Replica.Schema | dreamwork.std.net.Replica.Slot | dreamwork.std.codec.protobuf.Enum | nil info The schema of `message` values, the map field of `map` values, the enum of `value` and `list` values.
local function slot_info( node, key )
    local map_slot = node_maps[ node ]
    if map_slot ~= nil then
        return map_slot.value_kind, map_slot.value_schema or map_slot.enum
    end

    local slot = node_schemas[ node ].by_name[ key ]
    if slot == nil then
        return nil, nil
    end

    local kind = slot.kind
    if kind == "message" then
        ---@diagnostic disable-next-line: param-type-mismatch
        return kind, schema_of( slot.type )
    elseif kind == "map" then
        return kind, slot
    end

    return kind, slot.enum
end

---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@return integer
local function node_depth( node )
    local depth = 0

    ::depth_counter::

    local parent = node_parents[ node ]
    if parent ~= nil then
        depth = depth + 1
        node = parent
        goto depth_counter
    end

    return depth
end

--- Returns the keys from the replica to the key of the node.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key dreamwork.std.net.Replica.Key
---@return dreamwork.std.net.Replica.Key[] path
---@return integer depth
local function node_path( node, key )
    local depth = node_depth( node ) + 1
    local path = { [ depth ] = key }

    for i = depth - 1, 1, -1 do
        path[ i ] = node_keys[ node ]
        node = node_parents[ node ]
    end

    return path, depth
end

--- Detaches the node and its children from their replica.
---
---@param node dreamwork.std.net.Replica.Node
local function node_detach( node )
    node_parents[ node ] = nil
    node_keys[ node ] = nil
    node_roots[ node ] = nil

    for _, value in raw_pairs( node_values[ node ] ) do
        if node_values[ value ] ~= nil then
            node_detach( value )
        end
    end
end

--- Returns a plain deep copy of the node.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@return table
local function node_copy( node )
    local copy = {}

    for key, value in raw_pairs( node_values[ node ] ) do
        if node_values[ value ] ~= nil then
            value = node_copy( value )
        end

        copy[ key ] = value
    end

    return copy
end

---@param value any
---@return any
local function plain_value( value )
    if node_values[ value ] ~= nil then
        return node_copy( value )
    end

    return value
end

---@param list table
---@param enum dreamwork.std.codec.protobuf.Enum | nil The enum of the values, names are copied as numbers.
---@return table
local function list_copy( list, enum )
    local copy = {}

    for i = 1, #list, 1 do
        local value = list[ i ]

        if enum ~= nil and raw_type( value ) == "string" then
            value = enum.values[ value ] or value
        end

        copy[ i ] = value
    end

    return copy
end

---@param a table | nil
---@param b table | nil
---@return boolean
local function list_equal( a, b )
    if a == nil or b == nil then
        return raw_equal( a, b )
    end

    local length = #a
    if length ~= #b then
        return false
    end

    for i = 1, length, 1 do
        if not raw_equal( a[ i ], b[ i ] ) then
            return false
        end
    end

    return true
end

---@type fun( node: dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, key: any, value: any, mark: boolean, sender: dreamwork.std.Client | nil, is_remote: boolean )
local node_store

---@type fun( node: dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, source: table, mark: boolean, sender: dreamwork.std.Client | nil, is_remote: boolean )
local node_merge

--- Creates a node with the values of the plain table or node.
---
---@param root dreamwork.std.net.Replica | nil
---@param parent dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key dreamwork.std.net.Replica.Key
---@param kind "message" | "map"
---@param info dreamwork.std.net.Replica.Schema | dreamwork.std.net.Replica.Slot
---@param source table
---@param mark boolean
---@return dreamwork.std.net.Replica.Node
local function node_build( root, parent, key, kind, info, source, mark )
    ---@type dreamwork.std.net.Replica.Node
    local node = class_new( Node )

    node_values[ node ] = {}
    node_parents[ node ] = parent
    node_keys[ node ] = key
    node_roots[ node ] = root

    if kind == "map" then
        ---@cast info dreamwork.std.net.Replica.Slot
        node_maps[ node ] = info
    else
        ---@cast info dreamwork.std.net.Replica.Schema
        node_schemas[ node ] = info
    end

    if mark and root ~= nil then
        fresh[ root ][ node ] = true
    end

    -- the node is fresh, its values are sent with it
    node_merge( node, source, false, nil, false )
    return node
end

---@param root dreamwork.std.net.Replica
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key dreamwork.std.net.Replica.Key
local function mark_dirty( root, node, key )
    local nodes = dirty[ root ]

    local keys = nodes[ node ]
    if keys == nil then
        keys = {}
        nodes[ node ] = keys
    end

    keys[ key ] = true
    dirty_roots[ root ] = true
end

--- Stores the value, messages and maps are merged into the existing node.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key any
---@param value any
---@param mark boolean `true` to send the change.
---@param sender dreamwork.std.Client | nil
---@param is_remote boolean
function node_store( node, key, value, mark, sender, is_remote )
    local kind, info = slot_info( node, key )
    if kind == nil then
        error( string_format( "message '%s' has no field '%s'", node_schemas[ node ].type.name, key ), 0 )
    end

    -- fields of messages are never missing, `nil` is the default ( still `nil` for fields with presence )
    if value == nil and node_maps[ node ] == nil then
        value = node_schemas[ node ].defaults[ key ]
    end

    local values = node_values[ node ]
    local old = values[ key ]
    local root = node_roots[ node ]

    if value ~= nil and (kind == "message" or kind == "map") then
        ---@cast info dreamwork.std.net.Replica.Schema | dreamwork.std.net.Replica.Slot

        local source = node_values[ value ]
        if node_values[ old ] ~= nil then
            if source ~= nil then
                if value == old then return end

                -- the source can be the parent or a child of the target
                value = node_copy( value )
            end

            node_merge( old, value, mark, sender, is_remote )
            return
        end

        ---@cast kind "message" | "map"
        value = node_build( root, node, key, kind, info, source or value, mark )
    elseif kind == "list" then
        if value ~= nil then
            ---@cast info dreamwork.std.codec.protobuf.Enum | nil
            value = list_copy( value, info )
        end

        if list_equal( old, value ) then return end
    else
        -- enum names are stored as numbers, like the other side decodes them
        if info ~= nil and raw_type( value ) == "string" then
            ---@cast info dreamwork.std.codec.protobuf.Enum
            value = info.values[ value ] or value
        end

        if raw_equal( old, value ) then return end
    end

    if node_values[ old ] ~= nil then
        node_detach( old )
    end

    values[ key ] = value

    if root == nil then return end

    if mark then
        mark_dirty( root, node, key )
    end

    if events:count( root, "change" ) ~= 0 then
        events:emit( root, "change", root, (node_path( node, key )), value, old, sender, is_remote )
    end
end

function node_merge( node, source, mark, sender, is_remote )
    local values = node_values[ node ]

    -- the source replaces the node: maps lose the keys that are missing, messages reset the fields to their defaults
    local schema = node_schemas[ node ]
    if schema ~= nil then
        for name in raw_pairs( schema.by_name ) do
            if source[ name ] == nil then
                node_store( node, name, nil, mark, sender, is_remote )
            end
        end
    else
        ---@type dreamwork.std.net.Replica.Key[] | nil
        local removed
        local removed_count = 0

        for key in raw_pairs( values ) do
            if source[ key ] == nil then
                removed_count = removed_count + 1

                if removed == nil then
                    removed = { key }
                else
                    removed[ removed_count ] = key
                end
            end
        end

        for i = 1, removed_count, 1 do
            ---@diagnostic disable-next-line: need-check-nil
            node_store( node, removed[ i ], nil, mark, sender, is_remote )
        end
    end

    for key, item in raw_pairs( source ) do
        node_store( node, key, item, mark, sender, is_remote )
    end
end

--- Stores a local write.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key any
---@param value any
local function local_set( node, key, value )
    local root = node_roots[ node ]

    if root ~= nil and not lua_server then
        if not ready_states[ root ] then
            error( string_format( "Replica '%s' is not synchronized yet, wait for `Replica:ready`.", names[ root ] ), 3 )
        elseif not writable_states[ root ] then
            error( string_format( "Replica '%s' is read-only on the client, the server doesn't receive writes for it.", names[ root ] ), 3 )
        end
    end

    local success, message = pcall( node_store, node, key, value, true, nil, false )
    if not success then
        error( message, 3 )
    end
end

---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key dreamwork.std.net.Replica.Key | nil
---@return dreamwork.std.net.Replica.Key | nil
---@return any
local function node_next( node, key )
    return raw_next( node_values[ node ], key )
end

---@param key any
---@protected
function Node:__index( key )
    return node_values[ self ][ key ]
end

---@param key any
---@param value any
---@protected
function Node:__newindex( key, value )
    local_set( self, key, value )
end

---@return integer
---@protected
function Node:__len()
    return #node_values[ self ]
end

---@protected
function Node:__pairs()
    return node_next
end

---@return string
---@protected
function Node:__represent()
    local root = node_roots[ self ]
    if root == nil then
        return string_format( "Replica.Node: %p [detached]", self )
    end

    return string_format( "Replica.Node: %p [%s]", self, names[ root ] )
end

--- Returns the wire key of the key in the node.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key dreamwork.std.net.Replica.Key
---@return table
local function wire_key( node, key )
    if node_maps[ node ] == nil then
        return {
            field = node_schemas[ node ].by_name[ key ].number,
        }
    end

    local key_type = raw_type( key )
    if key_type == "string" then
        return {
            text = key,
        }
    elseif key_type == "boolean" then
        return {
            flag = key,
        }
    end

    return {
        number = key,
    }
end

--- Returns the key in the node of the wire key, `nil` if it is not valid.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key table
---@return dreamwork.std.net.Replica.Key | nil
local function read_key( node, key )
    if node_maps[ node ] == nil then
        local number = key.field
        if number == nil then
            return nil
        end

        local slot = node_schemas[ node ].by_number[ number ]
        return slot and slot.name
    end

    local value = key.text
    if value == nil then
        value = key.number

        if value == nil then
            value = key.flag
        end
    end

    return value
end

--- Builds the entry of the key of the node with its current value.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@param key dreamwork.std.net.Replica.Key
---@return table entry
---@return string top_key The top-level field of the entry.
local function entry_build( node, key )
    local depth = node_depth( node ) + 1
    local path = {
        [ depth ] = wire_key( node, key ),
    }

    local top_key = key
    local current = node

    for i = depth - 1, 1, -1 do
        top_key = node_keys[ current ]

        local parent = node_parents[ current ]
        path[ i ] = wire_key( parent, top_key )
        current = parent
    end

    local value = node_values[ node ][ key ]

    local map_slot = node_maps[ node ]
    if map_slot ~= nil then
        if value == nil then
            return {
                path = path,
                remove = true,
            }, top_key
        end

        return {
            path = path,
            value = map_slot.type:encode( {
                key = key,
                value = plain_value( value ),
            } ),
        }, top_key
    end

    return { path = path, value = node_schemas[ node ].type:encode( { [ key ] = plain_value( value ) } ) }, top_key
end

--- Finds the node and key of the entry and decodes its value.
---
---@param root dreamwork.std.net.Replica
---@param entry table
---@return dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node | nil node `nil` if the path does not exist.
---@return dreamwork.std.net.Replica.Key[] path
---@return any value
local function entry_read( root, entry )
    local wire_path = entry.path
    local depth = #wire_path

    ---@type dreamwork.std.net.Replica.Key[]
    local path = {}

    ---@type dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
    local node = root

    for i = 1, depth, 1 do
        local key = read_key( node, wire_path[ i ] )
        if key == nil then
            return nil, path, nil
        end

        path[ i ] = key

        if i ~= depth then
            local child = node_values[ node ][ key ]
            if node_values[ child ] == nil then
                return nil, path, nil
            end

            node = child
        end
    end

    if depth == 0 then
        return nil, path, nil
    end

    if entry.remove then
        return node, path, nil
    end

    local map_slot = node_maps[ node ]
    if map_slot ~= nil then
        return node, path, map_slot.type:decode( entry.value ).value
    end

    return node, path, node_schemas[ node ].type:decode( entry.value )[ path[ depth ] ]
end

--- Builds the entries of the changed keys.
---
---@param root dreamwork.std.net.Replica
---@param nodes table<dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, table<dreamwork.std.net.Replica.Key, boolean>>
---@return table[] entries
---@return string[] top_keys
---@return integer count
local function encode_dirty( root, nodes )
    local fresh_nodes = fresh[ root ]
    local entries, top_keys, count = {}, {}, 0

    for node, keys in raw_pairs( nodes ) do
        -- detached nodes are gone, fresh ones are sent whole by their parent
        if node_roots[ node ] == root and not fresh_nodes[ node ] then
            for key in raw_pairs( keys ) do
                count = count + 1
                entries[ count ], top_keys[ count ] = entry_build( node, key )
            end
        end
    end

    return entries, top_keys, count
end

---@param packet table
---@param target ( dreamwork.std.Client | dreamwork.std.Client[] )?
---@param callback dreamwork.std.net.Message.FinishFn?
local function packet_send( packet, target, callback )
    network:send( Packet:encode( packet ), target, callback )
end

---@param op integer
---@param name string
local function send_control( op, name )
    packet_send( { op = op, name = name } )
end

---@type fun( root: dreamwork.std.net.Replica )
local flush

--- Initializes the realm specific state of a new replica.
---
---@type fun( root: dreamwork.std.net.Replica, name: string )
local init_realm

if lua_server then

    --- Returns the top-level fields the client can see, `nil` for all of them.
    ---
    ---@param root dreamwork.std.net.Replica
    ---@param client dreamwork.std.Client
    ---@param cache table<string, boolean>
    ---@param key string
    ---@return boolean
    local function filter_check( root, client, cache, key )
        local verdict = cache[ key ]
        if verdict == nil then
            local success, result = pcall( filters[ root ], root, client, key )
            if not success then
                dreamwork_Logger:error( "Filter of Replica '%s' failed: %s", names[ root ], result )
            end

            verdict = success and result == true
            cache[ key ] = verdict
        end

        return verdict
    end

    --- Sends the entries to the clients, grouped by what `filter` lets them see.
    ---
    ---@param root dreamwork.std.net.Replica
    ---@param entries table[]
    ---@param top_keys string[]
    ---@param count integer
    ---@param clients dreamwork.std.Client[]
    ---@param client_count integer
    local function send_delta( root, entries, top_keys, count, clients, client_count )
        if count == 0 then return end

        local name = names[ root ]
        local callback = finish_callbacks[ root ]

        if filters[ root ] == nil then
            packet_send( { op = OP_DELTA, name = name, entries = entries }, clients, callback )
            return
        end

        ---@type table<string, { entries: table[], clients: dreamwork.std.Client[] }>
        local groups = {}

        for i = 1, client_count, 1 do
            local client = clients[ i ]
            local cache = {}

            local indices, selected = {}, 0

            for index = 1, count, 1 do
                if filter_check( root, client, cache, top_keys[ index ] ) then
                    selected = selected + 1
                    indices[ selected ] = index
                end
            end

            if selected ~= 0 then
                local signature = table_concat( indices, ",", 1, selected )

                local group = groups[ signature ]
                if group == nil then
                    local selected_entries = {}

                    for j = 1, selected, 1 do
                        selected_entries[ j ] = entries[ indices[ j ] ]
                    end

                    groups[ signature ] = { entries = selected_entries, clients = { client } }
                else
                    local group_clients = group.clients
                    group_clients[ #group_clients + 1 ] = client
                end
            end
        end

        for _, group in raw_pairs( groups ) do
            packet_send( { op = OP_DELTA, name = name, entries = group.entries }, group.clients, callback )
        end
    end

    --- Sends the whole message to the clients, without the fields `filter` hides from them.
    ---
    ---@param root dreamwork.std.net.Replica
    ---@param clients dreamwork.std.Client[]
    ---@param client_count integer
    local function send_snapshot( root, clients, client_count )
        local schema = node_schemas[ root ]
        local message_type = schema.type

        local packet = {
            op = OP_SNAPSHOT,
            name = names[ root ],
            type = message_type.name,
            writable = receivers[ root ]
        }

        local callback = finish_callbacks[ root ]
        local copy = node_copy( root )

        if filters[ root ] == nil then
            packet.snapshot = message_type:encode( copy )
            packet_send( packet, clients, callback )
            return
        end

        for i = 1, client_count, 1 do
            local client = clients[ i ]
            local cache = {}

            local visible = {}

            for key, value in raw_pairs( copy ) do
                if filter_check( root, client, cache, key ) then
                    visible[ key ] = value
                end
            end

            packet.snapshot = message_type:encode( visible )
            packet_send( packet, client, callback )
        end
    end

    function flush( root )
        local nodes = dirty[ root ]
        dirty[ root ] = {}

        local stale_clients = stale[ root ]
        stale[ root ] = {}

        local client_corrections = corrections[ root ]
        corrections[ root ] = {}

        local clients = subscribers[ root ]

        local delta_clients, delta_count = {}, 0
        local snapshot_clients, snapshot_count = {}, 0

        for client in raw_pairs( clients ) do
            if not client.is_connected then
                clients[ client ] = nil
            elseif stale_clients[ client ] then
                snapshot_count = snapshot_count + 1
                snapshot_clients[ snapshot_count ] = client
            else
                delta_count = delta_count + 1
                delta_clients[ delta_count ] = client
            end
        end

        if delta_count ~= 0 and raw_next( nodes ) ~= nil then
            local entries, top_keys, count = encode_dirty( root, nodes )
            send_delta( root, entries, top_keys, count, delta_clients, delta_count )
        end

        for client, correction_nodes in raw_pairs( client_corrections ) do
            if clients[ client ] and not stale_clients[ client ] and client.is_connected then
                local entries, top_keys, count = encode_dirty( root, correction_nodes )
                send_delta( root, entries, top_keys, count, { client }, 1 )
            end
        end

        fresh[ root ] = {}

        if snapshot_count ~= 0 then
            send_snapshot( root, snapshot_clients, snapshot_count )
        end
    end

    ---@param root dreamwork.std.net.Replica
    ---@param client dreamwork.std.Client
    local function subscribe( root, client )
        subscribers[ root ][ client ] = true
        stale[ root ][ client ] = true
        dirty_roots[ root ] = true
    end

    --- Sends the server value back to the client.
    ---
    ---@param root dreamwork.std.net.Replica
    ---@param client dreamwork.std.Client
    ---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
    ---@param key dreamwork.std.net.Replica.Key
    local function correct( root, client, node, key )
        local client_corrections = corrections[ root ]

        local nodes = client_corrections[ client ]
        if nodes == nil then
            nodes = {}
            client_corrections[ client ] = nodes
        end

        local keys = nodes[ node ]
        if keys == nil then
            keys = {}
            nodes[ node ] = keys
        end

        keys[ key ] = true
        dirty_roots[ root ] = true
    end

    ---@param reader dreamwork.std.BinaryReader
    ---@param sender dreamwork.std.Client
    local function receive( reader, sender )
        local packet = Packet:decode( reader:read() )
        local op = packet.op
        local name = packet.name
        local root = replicas[ name ]

        if op == OP_SUBSCRIBE then
            if root ~= nil then
                subscribe( root, sender )
                return
            end

            local clients = pending[ name ]
            if clients == nil then
                clients = {}
                gc_setTableRules( clients, true, false )
                pending[ name ] = clients
            end

            clients[ sender ] = true
            return
        end

        if root == nil or not subscribers[ root ][ sender ] then return end

        if op == OP_RESYNC then
            stale[ root ][ sender ] = true
            dirty_roots[ root ] = true
            return
        elseif op ~= OP_DELTA then
            return
        end

        if not receivers[ root ] then
            dreamwork_Logger:debug( "%s [%d] tried to write to the read-only Replica '%s'.", sender.name or "unknown", sender.user_id, name )
            return
        end

        local permit = permits[ root ]
        local entries = packet.entries

        for index = 1, #entries, 1 do
            local node, path, value = entry_read( root, entries[ index ] )
            local depth = #path

            local allowed = node ~= nil and permit == nil

            if node ~= nil and permit ~= nil then
                local success, result = pcall( permit, root, sender, path, value )
                if success then
                    allowed = result == true
                else
                    dreamwork_Logger:error( "Permit of Replica '%s' failed: %s", name, result )
                end
            end

            if allowed then
                ---@cast node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
                node_store( node, path[ depth ], value, true, sender, true )
            elseif depth ~= 0 then
                -- the deepest existing node is corrected, the whole value the client has wrong
                local target, target_depth = root, 1

                for i = 1, depth - 1, 1 do
                    local child = node_values[ target ][ path[ i ] ]
                    if node_values[ child ] == nil then break end

                    target = child
                    target_depth = i + 1
                end

                if path[ target_depth ] ~= nil then
                    correct( root, sender, target, path[ target_depth ] )
                end
            end
        end
    end

    network:clear()

    network:attach( function( _, reader, sender )
        ---@cast sender dreamwork.std.Client
        local success, message = pcall( receive, reader, sender )

        if not success then
            dreamwork_Logger:warn( "Malformed Replica message from %s [%d]: %s", sender.name or "unknown", sender.user_id, message )
        end
    end )

    ---@param root dreamwork.std.net.Replica
    ---@return dreamwork.std.net.Message.FinishFn
    local function finish_callback( root )
        return function( _, success, peer )
            if not success and peer ~= nil and peer.is_connected and subscribers[ root ][ peer ] then
                stale[ root ][ peer ] = true
                dirty_roots[ root ] = true
            end
        end
    end

    function init_realm( root, name )
        subscribers[ root ] = {}
        stale[ root ] = {}
        corrections[ root ] = {}
        finish_callbacks[ root ] = finish_callback( root )

        local clients = pending[ name ]
        if clients == nil then return end

        pending[ name ] = nil

        for client in raw_pairs( clients ) do
            if client.is_connected then
                subscribe( root, client )
            end
        end
    end

else

    function flush( root )
        local nodes = dirty[ root ]
        dirty[ root ] = {}

        local entries, _, count = encode_dirty( root, nodes )
        fresh[ root ] = {}

        if count ~= 0 then
            packet_send( { op = OP_DELTA, name = names[ root ], entries = entries }, nil, finish_callbacks[ root ] )
        end
    end

    ---@param reader dreamwork.std.BinaryReader
    local function receive( reader )
        local packet = Packet:decode( reader:read() )

        local root = replicas[ packet.name ]
        if root == nil then return end

        local op = packet.op

        if op == OP_SNAPSHOT then
            local message_type = node_schemas[ root ].type
            if packet.type ~= message_type.name then
                dreamwork_Logger:error( "Replica '%s' is '%s' on the server, but '%s' on the client.", names[ root ], packet.type, message_type.name )
                return
            end

            writable_states[ root ] = packet.writable
            node_merge( root, message_type:decode( packet.snapshot ), false, nil, true )

            if not ready_states[ root ] then
                ready_states[ root ] = true
                events:emit( root, "ready", root )
            end
        elseif op == OP_DELTA then
            local nodes = dirty[ root ]
            local fresh_nodes = fresh[ root ]
            local entries = packet.entries

            for index = 1, #entries, 1 do
                local node, path, value = entry_read( root, entries[ index ] )

                -- unsent local writes win, the server gets them next and sends them back
                if node ~= nil and not fresh_nodes[ node ] then
                    local key = path[ #path ]

                    local keys = nodes[ node ]
                    if keys == nil or not keys[ key ] then
                        node_store( node, key, value, false, nil, true )
                    end
                end
            end
        end
    end

    network:clear()

    network:attach( function( _, reader )
        local success, message = pcall( receive, reader )

        if not success then
            dreamwork_Logger:warn( "Malformed Replica message from the server: %s", message )
        end
    end )

    ---@param root dreamwork.std.net.Replica
    ---@return dreamwork.std.net.Message.FinishFn
    local function finish_callback( root )
        return function( _, success )
            if not success then
                -- the writes are lost, the server state replaces them
                send_control( OP_RESYNC, names[ root ] )
            end
        end
    end

    function init_realm( root, name )
        ready_states[ root ] = false
        writable_states[ root ] = false
        finish_callbacks[ root ] = finish_callback( root )
        send_control( OP_SUBSCRIBE, name )
    end

end

do

    ---@type dreamwork.std.net.Replica[]
    local flush_list = {}

    engine_hook.catch( "Tick", "net.replica.class", function()
        local count = 0

        for root in raw_pairs( dirty_roots ) do
            dirty_roots[ root ] = nil
            count = count + 1
            flush_list[ count ] = root
        end

        for i = 1, count, 1 do
            local root = flush_list[ i ]
            flush_list[ i ] = nil

            local success, message = pcall( flush, root )
            if not success then
                dreamwork_Logger:error( "Synchronization of Replica '%s' failed: %s", names[ root ], message )
            end
        end
    end )

end


do

    ---@param name string The name of the replica.
    ---@return dreamwork.std.net.Replica | nil object The existing replica with this name.
    ---@protected
    function ReplicaClass:__new( name )
        local owner = sandbox_owner( 2 )
        if owner ~= nil then
            name = sandbox_prefix( owner, name )
        end

        return replicas[ name ]
    end

    ---@return string
    ---@protected
    function Replica:__represent()
        return string_format( "net.Replica: %p [%s]", self, names[ self ] )
    end

    ---@param name string The name of the replica, must be the same on the server and the client.
    ---@param type_name string The full name of the message type, e.g. `my_pkg.Scores`, must be the same on the server and the client.
    ---@param can_receive boolean? `true` if the server accepts writes from the clients, `false` by default, ignored on the client.
    ---@protected
    function Replica:__init( name, type_name, can_receive )
        local owner = sandbox_owner( 2 )

        local message_type = protobuf_findType( owner, type_name )
        if message_type == nil then
            -- level 4 is the caller of `std.net.Replica`, above `class.init` and `__call`
            error( string_format( "message type '%s' was not found", type_name ), 4 )
        end

        if owner ~= nil then
            name = sandbox_prefix( owner, name )
            sandbox_claim( owner, self, Replica.clear )
        end

        names[ self ] = name
        replicas[ name ] = self
        receivers[ self ] = can_receive == true

        local schema = schema_of( message_type )

        node_values[ self ] = {}
        node_schemas[ self ] = schema
        node_roots[ self ] = self

        dirty[ self ] = {}
        fresh[ self ] = {}

        -- the defaults of the fields, nothing is sent for them
        node_merge( self, message_type:decode( "" ), false, nil, false )

        init_realm( self, name )
    end

    ---@param key any
    ---@protected
    function Replica:__index( key )
        local method = raw_index( Replica, key )
        if method ~= nil then
            return method
        end

        return node_values[ self ][ key ]
    end

    ---@param key any
    ---@param value any
    ---@protected
    function Replica:__newindex( key, value )
        local_set( self, key, value )
    end

    ---@return integer
    ---@protected
    function Replica:__len()
        return #node_values[ self ]
    end

    ---@protected
    function Replica:__pairs()
        return node_next
    end

end

--- [SHARED]
---
--- Returns the value of the field, for fields that are shadowed by methods.
---
---@param key string The field name.
---@return any value The value, a `Replica.Node` for messages and maps.
---@nodiscard
function Replica:get( key )
    return node_values[ self ][ key ]
end

--- [SHARED]
---
--- Sets the value of the field, for fields that are shadowed by methods.
---
---@param key string The field name.
---@param value any The value, `nil` resets it.
function Replica:set( key, value )
    local_set( self, key, value )
end

--- [SHARED]
---
--- Returns the name of the replica.
---
---@return string name The name.
---@nodiscard
function Replica:getName()
    return names[ self ]
end

--- [SHARED]
---
--- Returns the message type of the replica.
---
---@return dreamwork.std.codec.protobuf.Type message_type The message type.
---@nodiscard
function Replica:getType()
    return node_schemas[ self ].type
end

--- [SHARED]
---
--- Checks if the replica has received the first snapshot, always `true` on the server.
---
---@return boolean is_ready `true` if the replica is synchronized.
---@nodiscard
function Replica:isReady()
    return lua_server or ready_states[ self ]
end

--- [SHARED]
---
--- Checks if the replica can be written, always `true` on the server.
---
---@return boolean is_writable `true` if the server accepts writes from this client.
---@nodiscard
function Replica:isWritable()
    return lua_server or (ready_states[ self ] and writable_states[ self ])
end

--- [SHARED]
---
--- Calls the handler once the replica has received the first snapshot,
--- right away if it already has and always on the server.
---
---@param handler fun( replica: dreamwork.std.net.Replica ) | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Replica:ready( handler )
    if lua_server or ready_states[ self ] then
        handler( self )
    else
        events:once( self, "ready", handler )
    end
end

--- [SHARED]
---
--- Attaches a handler that is called when a value is changed, locally or by the other side.
---
--- Messages and maps merged into existing ones call it for every changed key.
---
--- If the handler is already attached, it will not be attached twice.
---
---@param handler dreamwork.std.net.Replica.ChangeFn | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Replica:attach( handler )
    events:attach( self, "change", handler )
end

--- [SHARED]
---
--- Attaches a change handler that automatically detaches
--- itself right before being invoked, so it only ever runs once.
---
---@param handler dreamwork.std.net.Replica.ChangeFn | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Replica:once( handler )
    events:once( self, "change", handler )
end

--- [SHARED]
---
--- Detaches a previously attached change handler.
---
---@param handler dreamwork.std.net.Replica.ChangeFn | dreamwork.std.Hook | dreamwork.std.Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function Replica:detach( handler )
    return events:detach( self, "change", handler )
end

--- [SHARED]
---
--- Removes every change handler.
---
function Replica:clear()
    events:clear( self, "change" )
end

--- [SHARED]
---
--- Waits for the next change.
---
---@return dreamwork.std.net.Replica replica The replica.
---@return dreamwork.std.net.Replica.Key[] path The keys from the replica to the value.
---@return any value The new value.
---@return any old_value The old value.
---@return dreamwork.std.Client | nil sender The writing client for client writes on the server.
---@return boolean is_remote `true` if the change came from the other side.
---@async
function Replica:await()
    return events:await( self, "change" )
end

if lua_server then

    --- [SERVER]
    ---
    --- Sends the full replica to the clients again, for example when the result of `filter` has changed for them.
    ---
    ---@param target ( dreamwork.std.Client | dreamwork.std.Client[] )? The client(s), all subscribed clients by default.
    function Replica:sync( target )
        local clients = subscribers[ self ]
        local stale_clients = stale[ self ]

        if target == nil then
            for client in raw_pairs( clients ) do
                stale_clients[ client ] = true
            end
        elseif not isObject( target ) then
            ---@cast target dreamwork.std.Client[]
            for i = 1, #target, 1 do
                local client = target[ i ]
                if clients[ client ] then
                    stale_clients[ client ] = true
                end
            end
        elseif clients[ target ] then
            stale_clients[ target ] = true
        end

        dirty_roots[ self ] = true
    end

    --- [SERVER]
    ---
    --- Sets the function that decides which top-level fields a client receives, everything by default.
    ---
    --- The function is called once per client and changed field, the replica is synchronized again after the change.
    --- If the result changes for other reasons, call `Replica:sync` for the affected clients.
    ---
    ---@param fn dreamwork.std.net.Replica.FilterFn | nil The filter, `nil` to send everything.
    function Replica:setFilter( fn )
        filters[ self ] = fn
        self:sync()
    end

    --- [SERVER]
    ---
    --- Sets the function that decides if a client can write a value, every write is accepted without it.
    ---
    --- Only used if the replica was created with `can_receive`. Denied writes are reverted on the writing client.
    ---
    ---@param fn dreamwork.std.net.Replica.PermitFn | nil The permit, `nil` to accept every write.
    function Replica:setPermit( fn )
        permits[ self ] = fn
    end

end

--- [SHARED]
---
--- Returns the iterator over the values of the replica or node, like `pairs`.
---
--- ```lua
--- for key, value in std.net.Replica.pairs( scores.teams ) do
---     print( key, value )
--- end
--- ```
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node The replica or node.
---@return fun( node: dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node, key: dreamwork.std.net.Replica.Key | nil ): dreamwork.std.net.Replica.Key | nil, any
---@return dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node
---@nodiscard
function ReplicaClass.pairs( node )
    return node_next, node
end

--- [SHARED]
---
--- Returns a plain deep copy of the replica or node, it can be encoded with the message type.
---
---@param node dreamwork.std.net.Replica | dreamwork.std.net.Replica.Node The replica or node.
---@return table copy The copy.
---@nodiscard
function ReplicaClass.toTable( node )
    return node_copy( node )
end

--- [SHARED]
---
--- Checks if the value is a `Replica` or a `Replica.Node`.
---
---@param value any The value.
---@return boolean is_node `true` if the value is a replica or node.
---@nodiscard
function ReplicaClass.isNode( value )
    return node_values[ value ] ~= nil
end
