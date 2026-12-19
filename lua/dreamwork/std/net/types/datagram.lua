local dreamwork = dreamwork
local dreamwork_engine = dreamwork.engine
local dreamwork_Logger = dreamwork.Logger

local dreamwork_getUpTime = dreamwork.getUpTime
local protobuf_findType = dreamwork.protobuf_findType

local engine_client = dreamwork_engine.client
local client_toEntity = engine_client.toEntity
local client_fromEntity = engine_client.fromEntity

local dreamwork_sandbox = dreamwork.sandbox
local sandbox_owner = dreamwork_sandbox.owner
local sandbox_claim = dreamwork_sandbox.claim
local sandbox_prefix = dreamwork_sandbox.prefix

local engine_hook = dreamwork_engine.hook

local engine_network = dreamwork_engine.network

local network_readUInt = engine_network.readUInt
local network_writeUInt = engine_network.writeUInt

local network_readData = engine_network.readData
local network_writeData = engine_network.writeData

local network_send = engine_network.send
local network_start = engine_network.start
local network_getId = engine_network.getId
local network_getName = engine_network.getName
local network_register = engine_network.register
local network_receiveById = engine_network.receiveById


local std = dreamwork.std

---@class dreamwork.std.net
local net = std.net

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local raw = std.raw
local raw_next = raw.next
local raw_pairs = raw.pairs

local math = std.math
local math_min = math.min
local math_huge = math.huge
local math_floor = math.floor

local string = std.string
local string_format = string.format

local table = std.table
local table_remove = table.remove

local class = std.class

local lua = std.lua
local lua_server = lua.server

local Client = std.Client
local Client_getLocal = Client.getLocal

local Emitter = std.Emitter
local isObject = std.isObject


--[[

        Datagram Protocol ( one unreliable message per tick and receiver, shared by all datagrams )

        sequence ( 16 bit ), section count ( 8 bit )
        |
        +-- section     datagram id ( 16 bit ), record count ( 8 bit )
            |
            +-- record  keyed ( 1 bit ), key ( 16 bit, only if keyed ), size ( 10 bit ), data

    The datagram id is the engine network string id of the datagram name, so both realms agree on it
    without a handshake. The names are never used to send messages, only the shared channel is,
    so a datagram that exists on one side only is skipped by the other one.

    Every record has its size, so the records of unknown datagrams can be read over.

    Every receiver gets a part of its `rate` per second, a message is as large as the unused part,
    up to the message limit. The first record of a message is always sent, even if it is larger,
    the next messages wait until it is paid off.

    Nothing is sent again and nothing waits for the next tick. The sequence grows once per tick,
    a keyed record that is older than the last received one of the same key is dropped.

--]]

--- The name of the shared channel.
---
--- NOTE: must not contain `\0`, the engine string table cuts names at it.
local channel_name = "\255\128\65datagram"

--- The prefix of the names that give the datagrams their ids.
local name_prefix = "\255\128\65:"

---
--- the unreliable data is sent along with the next packet, so a message has to stay small
---
--- in bytes
---
---@type integer
local message_budget = 1000

---
--- used while the `rate` of the receiver is not known
---
--- in bytes per second
---
---@type integer
local default_rate = 30000

---
--- the part of the receiver `rate` the datagrams can use, the rest is left for the engine
---
---@type number
local rate_share = 0.5

---
--- the sequence and the section count + one section header + one record header, rounded up
---
--- in bytes
---
---@type integer
local max_record_size = message_budget - 10

---
--- the limit of the buffer of one datagram and target, the record count has 8 bits
---
---@type integer
local max_records = 255

---
--- the sequence of a key is forgotten after it, so the wrapped sequence can't look older
---
--- in seconds
---
---@type number
local sequence_lifetime = 1.0

---
--- the messages per second one client can send
---
---@type number
local receive_rate = 128

---
--- the messages one client can send at once
---
---@type number
local receive_burst = 256

---
--- the records per second the server reads from one client
---
---@type number
local record_rate = 4096

---
--- the records of one client the server reads at once
---
---@type number
local record_burst = 8192

--- [SHARED]
---
--- Small data sent over the unreliable channel, for state and events that are sent very often.
---
---@class dreamwork.std.net.Datagram : dreamwork.std.Object
---@field __class dreamwork.std.net.DatagramClass
local Datagram = class.base( "net.Datagram", true )

--- [SHARED]
---
--- The class of `Datagram`, call it to create or get a datagram.
---
--- `Datagram:send` only buffers a record, the records of all datagrams are sent together
--- once per tick. Messages can be lost or arrive late, nothing is sent again:
--- use it for data that is replaced by the next update, and `std.net.Replica` or `std.net.Message`
--- for data that has to arrive.
---
--- ```lua
--- local positions = std.net.Datagram( "positions", "my_pkg.Position" )
---
--- if std.lua.server then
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
---@class dreamwork.std.net.DatagramClass : dreamwork.std.net.Datagram, dreamwork.std.Class
---@field __base dreamwork.std.net.Datagram
---@overload fun( name: string, type_name: string, can_receive: boolean? ): dreamwork.std.net.Datagram
local DatagramClass = class.create( Datagram )
net.Datagram = DatagramClass

--- Called for every received record.
---
--- `key` is `nil` for the records without a key, `sender` is the client on the server and `nil` on the client.
---
---@alias dreamwork.std.net.Datagram.ReceiveFn fun( data: table, key: integer | nil, sender: dreamwork.std.Client | nil )

---@class dreamwork.std.net.Datagram.Record
---@field datagram dreamwork.std.net.Datagram
---@field key integer | nil
---@field data string The encoded message.

--- The unsent records of one datagram.
---
---@class dreamwork.std.net.Datagram.List
---@field keys table<integer, integer> The indices of the keyed records.
---@field [integer] dreamwork.std.net.Datagram.Record

---@alias dreamwork.std.net.Datagram.Buffer table<dreamwork.std.net.Datagram, dreamwork.std.net.Datagram.List>

--- The last received sequences of the keys of one datagram and sender.
---
---@class dreamwork.std.net.Datagram.Sequences
---@field values table<integer, integer>
---@field times table<integer, number>

--- The datagrams in the order of their creation.
---
---@type dreamwork.std.net.Datagram[]
local datagrams = {}

---@type integer
local datagram_count = 0

---@type table<string, dreamwork.std.net.Datagram>
local datagrams_by_name = {}

--- The datagrams by their network string names.
---
---@type table<string, dreamwork.std.net.Datagram>
local datagrams_by_wire = {}

--- The datagrams by their ids, filled as they are seen.
---
---@type table<integer, dreamwork.std.net.Datagram>
local datagrams_by_id = {}

---@type table<dreamwork.std.net.Datagram, string>
local names = {}

---@type table<dreamwork.std.net.Datagram, string>
local wire_names = {}

---@type table<dreamwork.std.net.Datagram, dreamwork.std.codec.protobuf.Type>
local types = {}

--- `true` for the datagrams that accept records from the clients.
---
---@type table<dreamwork.std.net.Datagram, boolean>
local receivers = {}

--- The received sequences, per datagram and sender.
---
---@type table<dreamwork.std.net.Datagram, table<dreamwork.std.Client | string, dreamwork.std.net.Datagram.Sequences>>
local sequences = {}

--- Datagram `"receive"` handlers.
local events = Emitter( "net.Datagram" )

--- The unsent records for everyone, on the client for the server.
---
---@type dreamwork.std.net.Datagram.Buffer
local shared_buffer = {}

--- The unsent records of single clients.
---
---@type table<dreamwork.std.Client, dreamwork.std.net.Datagram.Buffer>
local client_buffers = {}

---@param buffer dreamwork.std.net.Datagram.Buffer
---@param record dreamwork.std.net.Datagram.Record
local function buffer_add( buffer, record )
    local datagram = record.datagram

    local list = buffer[ datagram ]
    if list == nil then
        list = { keys = {} }
        buffer[ datagram ] = list
    end

    local keys = list.keys
    local key = record.key

    if key ~= nil then
        local index = keys[ key ]
        if index ~= nil then
            list[ index ] = record
            return
        end
    end

    local length = #list

    if length == max_records then
        local oldest = table_remove( list, 1 )
        if oldest.key ~= nil then
            keys[ oldest.key ] = nil
        end

        for other_key, index in raw_pairs( keys ) do
            keys[ other_key ] = index - 1
        end

        length = length - 1
    end

    list[ length + 1 ] = record

    if key ~= nil then
        keys[ key ] = length + 1
    end
end

--- [SHARED]
---
--- Buffers a record, it is sent at the end of the tick.
---
--- The data is encoded right away, so the table can be reused.
---
---@param data table The message of the datagram type.
---@param key integer? The key of the state the record replaces, `[0, 65535]`, `nil` for events.
---@param target ( dreamwork.std.Client | dreamwork.std.Client[] )? The receivers, everyone by default, ignored on the client.
function Datagram:send( data, key, target )
    local encoded = types[ self ]:encode( data )
    if #encoded > max_record_size then
        error( string_format( "record of %d bytes is too large for Datagram '%s', the limit is %d bytes", #encoded, names[ self ], max_record_size ), 2 )
    end

    ---@type dreamwork.std.net.Datagram.Record
    local record = { datagram = self, key = key, data = encoded }

    if target == nil or not lua_server then
        buffer_add( shared_buffer, record )
        return
    end

    ---@type dreamwork.std.Client[]
    local clients

    if isObject( target ) then
        ---@cast target dreamwork.std.Client
        clients = { target }
    else
        ---@cast target dreamwork.std.Client[]
        clients = target
    end

    for i = 1, #clients, 1 do
        local client = clients[ i ]

        local buffer = client_buffers[ client ]
        if buffer == nil then
            buffer = {}
            client_buffers[ client ] = buffer
        end

        buffer_add( buffer, record )
    end
end

--- [SHARED]
---
--- Attaches a handler that is called for every received record.
---
--- If the handler is already attached, it will not be attached twice.
---
---@param handler dreamwork.std.net.Datagram.ReceiveFn | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Datagram:attach( handler )
    events:attach( self, "receive", handler )
end

--- [SHARED]
---
--- Attaches a handler that automatically detaches
--- itself right before being invoked, so it only ever runs once.
---
---@param handler dreamwork.std.net.Datagram.ReceiveFn | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Datagram:once( handler )
    events:once( self, "receive", handler )
end

--- [SHARED]
---
--- Detaches a previously attached receive handler.
---
---@param handler dreamwork.std.net.Datagram.ReceiveFn | dreamwork.std.Hook | dreamwork.std.Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function Datagram:detach( handler )
    return events:detach( self, "receive", handler )
end

--- [SHARED]
---
--- Removes every receive handler.
---
function Datagram:clear()
    events:clear( self, "receive" )
end

--- [SHARED]
---
--- Returns the name of the datagram.
---
---@return string name The name.
---@nodiscard
function Datagram:getName()
    return names[ self ]
end

--- [SHARED]
---
--- Returns the message type of the datagram.
---
---@return dreamwork.std.codec.protobuf.Type message_type The message type.
---@nodiscard
function Datagram:getType()
    return types[ self ]
end

do

    ---@param name string The name of the datagram.
    ---@return dreamwork.std.net.Datagram | nil object The existing datagram with this name.
    ---@protected
    function DatagramClass:__new( name )
        local owner = sandbox_owner( 2 )
        if owner ~= nil then
            name = sandbox_prefix( owner, name )
        end

        return datagrams_by_name[ name ]
    end

    ---@return string
    ---@protected
    function Datagram:__represent()
        return string_format( "net.Datagram: %p [%s]", self, names[ self ] )
    end

    ---@param name string The name of the datagram, must be the same on the server and the client.
    ---@param type_name string The full name of the message type, e.g. `my_pkg.Position`, must be the same on the server and the client.
    ---@param can_receive boolean? `true` if the server accepts records from the clients, `false` by default, ignored on the client.
    ---@protected
    function Datagram:__init( name, type_name, can_receive )
        local owner = sandbox_owner( 2 )

        local message_type = protobuf_findType( owner, type_name )
        if message_type == nil then
            -- level 4 is the caller of `std.net.Datagram`, above `class.init` and `__call`
            error( string_format( "message type '%s' was not found", type_name ), 4 )
        end

        if owner ~= nil then
            name = sandbox_prefix( owner, name )
            sandbox_claim( owner, self, Datagram.clear )
        end

        local wire_name = name_prefix .. name

        if lua_server then
            network_register( wire_name )
        end

        names[ self ] = name
        wire_names[ self ] = wire_name
        types[ self ] = message_type
        receivers[ self ] = can_receive == true

        local sender_sequences = {}
        gc_setTableRules( sender_sequences, true, false )
        sequences[ self ] = sender_sequences

        datagrams_by_name[ name ] = self
        datagrams_by_wire[ wire_name ] = self

        datagram_count = datagram_count + 1
        datagrams[ datagram_count ] = self
    end

end

--- The key of the server in `sequences` on the client.
local server_key = "server"

--- Checks if the record is newer than the last received one of its key.
---
---@param datagram dreamwork.std.net.Datagram
---@param source dreamwork.std.Client | string
---@param key integer
---@param sequence integer
---@return boolean
local function sequence_accept( datagram, source, key, sequence )
    local sender_sequences = sequences[ datagram ]

    local state = sender_sequences[ source ]
    if state == nil then
        state = { values = {}, times = {} }
        sender_sequences[ source ] = state
    end

    local now = dreamwork_getUpTime()
    local previous = state.values[ key ]

    if previous ~= nil and (now - state.times[ key ]) < sequence_lifetime and (sequence - previous) % 0x10000 >= 0x8000 then
        return false
    end

    state.values[ key ] = sequence
    state.times[ key ] = now
    return true
end

--- Reads a message, stops at the first part that doesn't fit into it.
---
---@param remaining_bits integer
---@param sender dreamwork.std.Client | nil
---@param record_limit number The number of records to read at most.
---@return integer read The number of read records.
local function message_read( remaining_bits, sender, record_limit )
    local read = 0
    if remaining_bits < 24 then return read end

    local sequence = network_readUInt( 16 )
    local section_count = network_readUInt( 8 )
    remaining_bits = remaining_bits - 24

    local source = sender or server_key

    for _ = 1, section_count, 1 do
        if remaining_bits < 24 then return read end

        local id = network_readUInt( 16 )
        local record_count = network_readUInt( 8 )
        remaining_bits = remaining_bits - 24

        local datagram = datagrams_by_id[ id ]
        if datagram == nil then
            local wire_name = network_getName( id )
            if wire_name ~= nil then
                datagram = datagrams_by_wire[ wire_name ]
                datagrams_by_id[ id ] = datagram
            end
        end

        local accepted = datagram ~= nil and (not lua_server or receivers[ datagram ])

        for _ = 1, record_count, 1 do
            if remaining_bits < 11 or read + 1 > record_limit then return read end

            read = read + 1

            ---@type integer | nil
            local key

            if network_readUInt( 1 ) == 1 then
                if remaining_bits < 27 then return read end

                key = network_readUInt( 16 )
                remaining_bits = remaining_bits - 16
            end

            local size = network_readUInt( 10 )
            remaining_bits = remaining_bits - 11 - size * 8
            if remaining_bits < 0 then return read end

            local data = (size == 0) and "" or network_readData( size )

            if accepted then
                ---@cast datagram dreamwork.std.net.Datagram
                if (key == nil or sequence_accept( datagram, source, key, sequence )) and events:count( datagram, "receive" ) ~= 0 then
                    local success, message = pcall( types[ datagram ].decode, types[ datagram ], data )
                    if success then
                        events:emit( datagram, "receive", message, key, sender )
                    else
                        dreamwork_Logger:debug( "Datagram '%s' received a malformed record: %s", names[ datagram ], message )
                    end
                end
            end
        end
    end

    return read
end

--- Appends the records of the datagram that can be sent.
---
---@param records dreamwork.std.net.Datagram.Record[]
---@param count integer
---@param buffer dreamwork.std.net.Datagram.Buffer | nil
---@param datagram dreamwork.std.net.Datagram
---@return integer count
local function records_append( records, count, buffer, datagram )
    if buffer == nil then
        return count
    end

    local list = buffer[ datagram ]
    if list == nil then
        return count
    end

    for i = 1, #list, 1 do
        count = count + 1
        records[ count ] = list[ i ]
    end

    return count
end

---@type number
local dropped_warning_time = 0

--- Writes the records of the buffers into a new message, as many as fit.
---
---@param buffer dreamwork.std.net.Datagram.Buffer | nil The records of a single client, after the shared ones.
---@param sequence integer
---@param budget integer The size of the message in bytes, the first record is written even if it is larger.
---@param rotation integer Where to start if not everything fits, so every record gets its turn.
---@return integer | nil size The size of the message to send in bytes, `nil` if there is nothing to send.
---@return integer next_rotation
local function message_write( buffer, sequence, budget, rotation )
    ---@type dreamwork.std.net.Datagram.Record[]
    local records, count = {}, 0

    ---@type table<dreamwork.std.net.Datagram, integer>
    local ids = {}

    for i = 1, datagram_count, 1 do
        local datagram = datagrams[ i ]

        -- the client can't send before the server has registered the name
        local id = network_getId( wire_names[ datagram ] )
        if id ~= nil then
            ids[ datagram ] = id
            count = records_append( records, count, shared_buffer, datagram )
            count = records_append( records, count, buffer, datagram )
        end
    end

    if count == 0 then
        return nil, rotation
    end

    local total = 0

    for i = 1, count, 1 do
        total = total + #records[ i ].data + 4
    end

    local first = 0

    -- a section header for every record is assumed, so the selected ones always fit
    if total + count * 3 + 3 > budget or count > max_records then
        first = rotation % count
    end

    ---@type dreamwork.std.net.Datagram.Record[][]
    local sections, section_count = {}, 0

    ---@type dreamwork.std.net.Datagram | nil
    local current = nil

    local size, taken = 3, 0

    for i = 0, count - 1, 1 do
        local record = records[ (first + i) % count + 1 ]
        local datagram = record.datagram

        local cost = #record.data + 4
        local new_section = datagram ~= current or #sections[ section_count ] == max_records
        if new_section then
            cost = cost + 3
        end

        if (taken ~= 0 and size + cost > budget) or (new_section and section_count == 255) then
            break
        end

        if new_section then
            current = datagram
            section_count = section_count + 1
            sections[ section_count ] = {}
        end

        local section = sections[ section_count ]
        section[ #section + 1 ] = record

        size = size + cost
        taken = taken + 1
    end

    if taken ~= count then
        rotation = first + taken

        local now = dreamwork_getUpTime()
        if now - dropped_warning_time > 10 then
            dropped_warning_time = now
            dreamwork_Logger:warn( "Datagram records don't fit into a message of %d bytes, %d of %d were dropped this tick.", budget, count - taken, count )
        end
    end

    network_start( channel_name, true )
    network_writeUInt( sequence, 16 )
    network_writeUInt( section_count, 8 )

    for i = 1, section_count, 1 do
        local section = sections[ i ]
        local length = #section

        network_writeUInt( ids[ section[ 1 ].datagram ], 16 )
        network_writeUInt( length, 8 )

        for j = 1, length, 1 do
            local record = section[ j ]
            local key = record.key

            if key == nil then
                network_writeUInt( 0, 1 )
            else
                network_writeUInt( 1, 1 )
                network_writeUInt( key, 16 )
            end

            local data = record.data
            local data_size = math_min( #data, max_record_size )

            network_writeUInt( data_size, 10 )

            if data_size ~= 0 then
                network_writeData( data, data_size )
            end
        end
    end

    return size, rotation
end

--- How much one receiver can be sent.
---
---@class dreamwork.std.net.Datagram.Pace
---@field credit number The bytes that can be sent, negative after a record larger than it.
---@field time number The uptime of the last refill.
---@field rotation integer Where the next message that can't hold everything starts.

---@return dreamwork.std.net.Datagram.Pace
local function pace_new()
    return {
        credit = message_budget,
        time = dreamwork_getUpTime(),
        rotation = 0,
    }
end

--- Refills the credit of the receiver.
---
---@param pace dreamwork.std.net.Datagram.Pace
---@param rate number The `rate` of the receiver, in bytes per second.
---@return integer budget The size of the next message, nothing can be sent if it is not positive.
local function pace_refill( pace, rate )
    local now = dreamwork_getUpTime()

    pace.credit = math_min( pace.credit + (now - pace.time) * rate * rate_share, message_budget )
    pace.time = now

    return math_floor( pace.credit )
end

---@type integer
local tick_sequence = 0

---@type fun( sequence: integer )
local flush

if lua_server then

    ---@type table<dreamwork.std.Client, dreamwork.std.net.Datagram.Pace>
    local paces = {}
    gc_setTableRules( paces, true, false )

    --- The players that get the same message.
    ---
    ---@class dreamwork.std.net.Datagram.Group
    ---@field budget integer
    ---@field rotation integer
    ---@field players garrysmod.Player[]
    ---@field paces dreamwork.std.net.Datagram.Pace[]

    function flush( sequence )
        local clients, client_count = Client.getAll( true )

        --- the clients without own records, by their budget and rotation
        ---
        ---@type table<integer, dreamwork.std.net.Datagram.Group>
        local groups = {}

        for i = 1, client_count, 1 do
            local client = clients[ i ]

            if client.is_initialized then
                local pl = client_toEntity( client )
                if pl ~= nil then
                    local pace = paces[ client ]
                    if pace == nil then
                        pace = pace_new()
                        paces[ client ] = pace
                    end

                    local budget = pace_refill( pace, client.rate or default_rate )
                    if budget > 0 then
                        local buffer = client_buffers[ client ]
                        if buffer == nil then
                            local group_key = budget * 0x10000 + pace.rotation

                            local group = groups[ group_key ]
                            if group == nil then
                                groups[ group_key ] = { budget = budget, rotation = pace.rotation, players = { pl }, paces = { pace } }
                            else
                                local index = #group.players + 1
                                group.players[ index ] = pl
                                group.paces[ index ] = pace
                            end
                        else
                            local size, rotation = message_write( buffer, sequence, budget, pace.rotation )
                            if size ~= nil then
                                pace.credit = pace.credit - size
                                pace.rotation = rotation

                                ---@diagnostic disable-next-line: param-type-mismatch
                                network_send( pl )
                            end
                        end
                    end
                end
            end
        end

        for _, group in raw_pairs( groups ) do
            local size, rotation = message_write( nil, sequence, group.budget, group.rotation )
            if size ~= nil then
                local group_paces = group.paces

                for i = 1, #group_paces, 1 do
                    local pace = group_paces[ i ]
                    pace.credit = pace.credit - size
                    pace.rotation = rotation
                end

                ---@diagnostic disable-next-line: param-type-mismatch
                network_send( group.players )
            end
        end
    end

    ---@class dreamwork.std.net.Datagram.Bucket
    ---@field messages number
    ---@field records number
    ---@field time number

    ---@type table<dreamwork.std.Client, dreamwork.std.net.Datagram.Bucket>
    local buckets = {}
    gc_setTableRules( buckets, true, false )

    local channel_id = network_register( channel_name )

    ---@param remaining_bits integer
    ---@param pl garrysmod.Player
    network_receiveById( channel_id, function( remaining_bits, pl )
        -- a client never sends more, reading it would only cost time
        if remaining_bits > message_budget * 8 then return end

        local sender = client_fromEntity( pl )
        if sender == nil then return end

        local now = dreamwork_getUpTime()

        local bucket = buckets[ sender ]
        if bucket == nil then
            bucket = { messages = receive_burst, records = record_burst, time = now }
            buckets[ sender ] = bucket
        else
            local elapsed = now - bucket.time
            bucket.messages = math_min( bucket.messages + elapsed * receive_rate, receive_burst )
            bucket.records = math_min( bucket.records + elapsed * record_rate, record_burst )
            bucket.time = now
        end

        if bucket.messages < 1 then return end

        bucket.messages = bucket.messages - 1

        bucket.records = bucket.records - message_read( remaining_bits, sender, bucket.records )
    end )

else

    local pace = pace_new()

    function flush( sequence )
        local client = Client_getLocal()

        local budget = pace_refill( pace, client and client.rate or default_rate )
        if budget <= 0 then return end

        local size, rotation = message_write( nil, sequence, budget, pace.rotation )
        if size ~= nil then
            pace.credit = pace.credit - size
            pace.rotation = rotation
            network_send()
        end
    end

    local channel_id = network_getId( channel_name )
    if channel_id == nil then
        dreamwork_Logger:error( "Datagram channel is not registered on the server." )
    else
        network_receiveById( channel_id, function( remaining_bits )
            message_read( remaining_bits, nil, math_huge )
        end )
    end

end

engine_hook.catch( "Tick", "net.datagram.class", function()
    if raw_next( shared_buffer ) == nil and raw_next( client_buffers ) == nil then return end

    tick_sequence = (tick_sequence + 1) % 0x10000

    local success, message = pcall( flush, tick_sequence )
    if not success then
        dreamwork_Logger:error( "Datagram flush failed: %s", message )
    end

    -- nothing waits for the next tick
    client_buffers = {}
    shared_buffer = {}
end )
