local dreamwork_engine = dreamwork.engine
local dreamwork_Logger = dreamwork.Logger

local engine_client = dreamwork_engine.client
local client_toEntity = engine_client.toEntity
local client_fromEntity = engine_client.fromEntity

local dreamwork_getUpTime = dreamwork.getUpTime
local exceptions_call = dreamwork.exceptions.call

local dreamwork_sandbox = dreamwork.sandbox
local sandbox_owner = dreamwork_sandbox.owner
local sandbox_claim = dreamwork_sandbox.claim
local sandbox_prefix = dreamwork_sandbox.prefix

local engine_hook = dreamwork_engine.hook

local Entity_IsValid = dreamwork_engine.Entity.IsValid

local engine_network = dreamwork_engine.network

local network_readUInt = engine_network.readUInt
local network_writeUInt = engine_network.writeUInt

local network_readData = engine_network.readData
local network_writeData = engine_network.writeData

local network_getId = engine_network.getId
local network_start = engine_network.start
local network_register = engine_network.register
local network_receiveById = engine_network.receiveById

---@class dreamwork.std
local std = dreamwork.std

---@class dreamwork.std.net
local net = std.net

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local raw = std.raw
local raw_pairs = raw.pairs
local raw_index = raw.index
local raw_tonumber = raw.tonumber

local math = std.math
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local string = std.string
local string_format = string.format
local string_sub = string.sub

local table = std.table
local table_concat = table.concat
local table_remove = table.remove

local class = std.class

local CRC32 = std.checksum.CRC32
local crc32_digest = CRC32.digest

local isObject = std.isObject

local Emitter = std.Emitter
local BinaryReader = std.BinaryReader
local BinaryWriter = std.BinaryWriter

local LUA_SERVER = std.lua.server


--[[

        Message Layout ( after the engine header )

        opcode ( 3 bit )
        |
        +-- SINGLE  ( reliable )    data
        +-- BEGIN   ( reliable )    transfer id ( 8 bit ), size ( 32 bit ), crc32 ( 32 bit ), segment size ( 16 bit )
        +-- SEGMENT ( unreliable )  transfer id ( 8 bit ), index ( 24 bit ), data
        +-- CANCEL  ( reliable )    transfer id ( 8 bit )
        +-- ACCEPT  ( reliable )    transfer id ( 8 bit )
        +-- ACK     ( unreliable )  transfer id ( 8 bit ), first missing index ( 24 bit ), word count ( 4 bit ), words ( 32 bit each )
        +-- FINISH  ( reliable )    transfer id ( 8 bit )
        +-- REJECT  ( reliable )    transfer id ( 8 bit )

        Transmission Loop

  Sender                    Receiver
    |                           |
    | - - - - BEGIN - - - - - > |   size + crc32 of the whole data
    | < - - - ACCEPT  - - - - - |   or REJECT if the receiver doesn't want it
    |                           |
    | - - - - SEGMENT - - - - > |   up to `window` segments in flight, paced over the rtt
    | - - - - SEGMENT - - - - > |
    | < - - - ACK - - - - - - - |   one per tick: everything before the first missing segment
    | - - - - SEGMENT - - - - > |   is received, plus a bitmap of the received segments after it,
    | < - - - ACK - - - - - - - |   so a lost ack is covered by the next one
    |           ...             |
    |                           |   segments that are not acknowledged in time are sent again,
    |                           |   holes behind newer acknowledged segments are sent again sooner
    |           ...             |
    | < - - - FINISH  - - - - - |   all segments received and crc32 matches
    |                           |

    Small data ( fits in one message ) is sent as a single reliable SINGLE message.

    Transfers to the same peer are queued, one runs at a time.

--]]

local OP_SINGLE = 0
local OP_BEGIN = 1
local OP_SEGMENT = 2
local OP_CANCEL = 3
local OP_ACCEPT = 4
local OP_ACK = 5
local OP_FINISH = 6
local OP_REJECT = 7

---
--- in bits
---
---@type integer
local opcode_size = 3

---
--- in bits
---
---@type integer
local transfer_id_size = 8

---
--- 24 bit with 1 kb segment ~= 16gb, but the size field limits it to 4gb anyway
---
--- in bits
---
---@type integer
local segment_index_size = 24

---
--- in bits
---
---@type integer
local ack_words_size = 4

---
--- 8 words, 256 segments after the first missing one
---
---@type integer
local max_ack_words = 8

---
--- unknown magical byte + engine header ( network id + unreliable ) + opcode
---
--- in bits
---
---@type integer
local message_header_size = 8 + engine_network.HeaderSize + opcode_size

---
--- in bytes
---
---@type integer
local single_capacity = math_floor( (((64 * 1024) - 1) * 8 - message_header_size) / 8 )

---
--- in bits
---
---@type integer
local segment_size_size = 16

---
--- the default segment size, fits into 1 kb message
---
--- in bytes
---
---@type integer
local default_segment_size = math_floor( (((1 * 1024) - 1) * 8 - message_header_size - transfer_id_size - segment_index_size) / 8 )

---
--- in bytes
---
---@type integer
local min_segment_size = 256

---
--- the segment message must fit into the message limit
---
--- in bytes
---
---@type integer
local max_segment_size = math_min( single_capacity - math_ceil( (transfer_id_size + segment_index_size) / 8 ), 0xFFFF )

---
--- the fallback data rate if the client has no `rate` info
---
--- in bytes per second
---
---@type integer
local default_rate = 30000

---
--- in seconds
---
---@type number
local ack_refresh_interval = 0.1

---
--- the reliable stream is slow ( ~77 kb/s measured over steam p2p, the segmented path did ~800 kb/s )
--- and blocks the control messages behind it, so only small data is sent as a single message
---
--- in bytes
---
---@type integer
local single_threshold = 8 * 1024

---
--- singles share the reliable channel buffer, a burst over it disconnects the peer
--- ( 8 x 60 kb in one tick were enough ), so singles are limited by a token bucket per peer,
--- data that doesn't fit is segmented and queued instead
---
--- in bytes
---
---@type integer
local single_burst = 64 * 1024

---
--- the part of the peer data rate that refills the single bucket
---
---@type number
local single_refill_share = 0.25

---
--- the refill is capped near the measured reliable stream speed
---
--- in bytes per second
---
---@type integer
local single_refill_limit = 48 * 1024

---
--- how much faster than `window / srtt` the segments are paced,
--- so the window can still grow
---
---@type number
local pacing_gain = 1.25

---
--- in bytes
---
---@type integer
local max_transfer_size = 0xFFFFFFFF

---
--- The prefix that makes network names unique enough.
---
--- NOTE: must not contain `\0`, the engine string table cuts names at it.
---
---@type string
local name_prefix = "\255\128\64"

--- [SHARED]
---
--- A named two-way channel between the server and the clients
--- built on top of the engine `net` library, without its 64 KiB message limit.
---
--- Data up to 8 KiB is usually sent as a single reliable message, larger data is split
--- into segments and streamed over the unreliable channel with acknowledgements,
--- retransmission, congestion control and a CRC32 check of the whole data.
---
--- Transfers to the same peer are queued, one runs at a time per network.
---
--- On the server, transmissions to a connected client that is not initialized yet
--- wait for it ( `dreamwork.client.initialized` ) and are sent in order then,
--- they fail if the client disconnects first.
---
--- The network must be created on the server first, the client can only
--- open networks the server has registered. Creating a network with
--- the name of an existing one returns the existing object.
---
--- On the server, every client is limited in strikes, concurrent transfers
--- and bytes, protocol violations accumulate strikes and kick the client.
---
---@class dreamwork.std.net.Message : dreamwork.std.Object
---@field __class dreamwork.std.net.MessageClass
---@field id integer The engine ID of the network, read-only.
---@field name string The name of the network without the internal prefix, read-only.
---@field receiver boolean `true` if the network accepts incoming messages, `false` by default.
---@field timeout number The number of seconds without any progress after which a transfer is aborted, `15` by default, at least `1`.
---@field window integer The maximum number of segments in flight, `64` by default, clamped to `[1, 256]`.
---@field segment integer The size of outgoing segments in bytes, by default fits into a 1 KiB message, at least `256` and at most what fits into one message.
---@field limit integer The maximum size of an incoming message in bytes, `64` MiB by default, `0` rejects everything.
local Message = class.base( "net.Message", true )

--- [SHARED]
---
--- The class of `Message`, call it to create or get a network.
---
---@class dreamwork.std.net.MessageClass : dreamwork.std.net.Message, dreamwork.std.Class
---@field __base dreamwork.std.net.Message
---@overload fun( name: string, can_receive: boolean? ): dreamwork.std.net.Message
local MessageClass = class.create( Message )
net.Message = MessageClass

--- Called when a message is fully received and its checksum matches.
---
--- `sender` is the client on the server and `nil` on the client.
---
---@alias dreamwork.std.net.Message.ReceiveFn fun( network: dreamwork.std.net.Message, reader: dreamwork.std.BinaryReader, sender: ( dreamwork.std.Client | nil ) )

--- Called on every transfer progress, both incoming and outgoing.
---
--- `peer` is the other side, the client on the server and `nil` on the client,
--- `is_outgoing` is `true` for sent data, `done_bytes` counts the received
--- or acknowledged bytes out of `total_bytes`.
---
---@alias dreamwork.std.net.Message.ProgressFn fun( network: dreamwork.std.net.Message, peer: ( dreamwork.std.Client | nil ), is_outgoing: boolean, done_bytes: integer, total_bytes: integer )

--- Called for every chunk of incoming data in order, while it arrives.
---
--- `chunk` is the data at the zero-based byte `offset` out of `total` bytes.
--- The last call has `chunk = nil` and `success`, `offset` is the number of delivered bytes then.
---
---@alias dreamwork.std.net.Message.StreamFn fun( network: dreamwork.std.net.Message, sender: ( dreamwork.std.Client | nil ), chunk: ( string | nil ), offset: integer, total: integer, success: ( boolean | nil ) )

--- Called when an outgoing transmission is finished.
---
--- `success` is `false` if it was rejected, cancelled, timed out or the peer left.
---
---@alias dreamwork.std.net.Message.FinishFn fun( network: dreamwork.std.net.Message, success: boolean, peer: ( dreamwork.std.Client | nil ) )

--- The prefixed names the engine knows the networks by.
---
---@type table<dreamwork.std.net.Message, string>
local network_identifiers = {}

--- The engine IDs of the networks.
---
---@type table<dreamwork.std.net.Message, integer>
local network_ids = {}

--- The user facing names of the networks, without the prefix.
---
---@type table<dreamwork.std.net.Message, string>
local network_names = {}

--- The `receiver` values of the networks.
---
---@type table<dreamwork.std.net.Message, boolean>
local receive_allowed = {}

--- The `timeout` values of the networks, in seconds.
---
---@type table<dreamwork.std.net.Message, number>
local timeouts = {}

--- The `window` values of the networks, in segments.
---
---@type table<dreamwork.std.net.Message, integer>
local windows = {}

--- The `limit` values of the networks, in bytes.
---
---@type table<dreamwork.std.net.Message, integer>
local limits = {}

--- The `segment` values of the networks, in bytes.
---
---@type table<dreamwork.std.net.Message, integer>
local segment_sizes = {}

--- Message `"receive"`, `"stream"` and `"progress"` handlers.
local events = Emitter( "net.Message" )

--- The networks by their user facing names.
---
---@type table<string, dreamwork.std.net.Message>
local networks = {}

do

    local network_getName = engine_network.getName
    local network_getNetworks = engine_network.getNetworks

    local name_prefix_length = #name_prefix

    --- Returns the registered network name of the message name, with the prefix of the package that calls.
    ---
    ---@param name string
    ---@return string
    local function wire_name( name )
        local owner = sandbox_owner( 3 )
        if owner ~= nil then
            name = sandbox_prefix( owner, name )
        end

        return name_prefix .. name
    end

    --- Returns the message name of the registered network name, `nil` for networks that are not messages.
    ---
    ---@param network_name string | nil
    ---@return string | nil
    local function message_name( network_name )
        if network_name ~= nil and string_sub( network_name, 1, name_prefix_length ) == name_prefix then
            return string_sub( network_name, name_prefix_length + 1 )
        end

        return nil
    end

    --- [SHARED]
    ---
    --- Checks if a message with the name is registered by the server, it may be created on the client only then.
    ---
    --- The name gets the `{id}::` prefix of the package that calls, like in `net.Message`.
    ---
    ---@param name string The name of the message.
    ---@return boolean exists `true` if the message exists, `false` otherwise.
    ---@nodiscard
    function net.exists( name )
        return network_getId( wire_name( name ) ) ~= nil
    end

    --- [SHARED]
    ---
    --- Returns the network ID of the message, the same on the server and every client.
    ---
    --- The name gets the `{id}::` prefix of the package that calls, like in `net.Message`.
    ---
    ---@param name string The name of the message.
    ---@return integer | nil id The ID of the message, `nil` if it is not registered.
    ---@nodiscard
    function net.getId( name )
        return network_getId( wire_name( name ) )
    end

    --- [SHARED]
    ---
    --- Returns the full name of the message with the network ID, with the `{id}::` prefix of its package.
    ---
    ---@param id integer The ID of the message.
    ---@return string | nil name The name of the message, `nil` if there is no message with the ID.
    ---@nodiscard
    function net.getName( id )
        return message_name( network_getName( id ) )
    end

    --- [SHARED]
    ---
    --- Returns the full names of all registered messages, with the `{id}::` prefixes of their packages.
    ---
    ---@return string[] names The names of the messages.
    ---@return integer count The number of the messages.
    ---@nodiscard
    function net.getNames()
        local network_names, network_count = network_getNetworks()

        ---@type string[]
        local names = {}
        local count = 0

        for i = 1, network_count, 1 do
            local name = message_name( network_names[ i ] )
            if name ~= nil then
                count = count + 1
                names[ count ] = name
            end
        end

        return names, count
    end

end

--- Parses an incoming engine message of the network and dispatches it by opcode.
---
---@type fun( network: dreamwork.std.net.Message, remaining_bits: integer, sender: ( dreamwork.std.Client | nil ) )
local network_receive

--- [SHARED]
---
--- Attaches a handler that is called when a message is fully received.
---
--- If the handler is already attached, it will not be attached twice.
---
---@param handler dreamwork.std.net.Message.ReceiveFn | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Message:attach( handler )
    events:attach( self, "receive", handler )
end

--- [SHARED]
---
--- Attaches a handler that automatically detaches
--- itself right before being invoked, so it only ever runs once.
---
---@param handler dreamwork.std.net.Message.ReceiveFn | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Message:once( handler )
    events:once( self, "receive", handler )
end

--- [SHARED]
---
--- Detaches a previously attached receive handler.
---
---@param handler dreamwork.std.net.Message.ReceiveFn | dreamwork.std.Hook | dreamwork.std.Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function Message:detach( handler )
    return events:detach( self, "receive", handler )
end

--- [SHARED]
---
--- Removes every receive handler.
---
function Message:clear()
    events:clear( self, "receive" )
end

--- [SHARED]
---
--- Returns a future of the same wait as `Message:await`, resolved with its values packed into a table.
---
---@return dreamwork.std.Future<any[]> future
---@nodiscard
function Message:future()
    return events:future( self, "receive" )
end

--- [SHARED]
---
--- Waits for the next fully received message.
---
---@return dreamwork.std.net.Message network The network.
---@return dreamwork.std.BinaryReader reader The reader of the message.
---@return dreamwork.std.Client | nil sender The sender, `nil` on the client.
---@async
function Message:await()
    return events:await( self, "receive" )
end

--- [SHARED]
---
--- Attaches a handler that receives incoming data in order, chunk by chunk, while it arrives.
---
--- `chunk` is the data starting at the zero-based byte `offset`,
--- after the last chunk the handler is called once more with `chunk = nil` and `success`,
--- `success` is `false` if the transfer failed ( timed out, cancelled or checksum mismatch ),
--- the chunks received before it should be discarded then.
---
--- If a network has only stream handlers, the received data is not kept in memory.
---
---@param handler dreamwork.std.net.Message.StreamFn | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Message:stream( handler )
    events:attach( self, "stream", handler )
end

--- [SHARED]
---
--- Detaches a previously attached stream handler.
---
---@param handler dreamwork.std.net.Message.StreamFn | dreamwork.std.Hook | dreamwork.std.Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function Message:unstream( handler )
    return events:detach( self, "stream", handler )
end

--- [SHARED]
---
--- Attaches a handler that is called on every transfer progress, both incoming and outgoing.
---
---@param handler dreamwork.std.net.Message.ProgressFn | dreamwork.std.Hook | dreamwork.std.Event The callback or callable object.
function Message:watch( handler )
    events:attach( self, "progress", handler )
end

--- [SHARED]
---
--- Detaches a previously attached progress handler.
---
---@param handler dreamwork.std.net.Message.ProgressFn | dreamwork.std.Hook | dreamwork.std.Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function Message:unwatch( handler )
    return events:detach( self, "progress", handler )
end

---@param network dreamwork.std.net.Message
---@param data string
---@param sender dreamwork.std.Client | nil
local function perform_callbacks( network, data, sender )
    if events:count( network, "receive" ) == 0 then
        if events:count( network, "stream" ) ~= 0 then return end

        dreamwork_Logger:warn( "Message '%s' received %d bytes, but has no handlers attached.", network_names[ network ], #data )
        return
    end

    events:emit( network, "receive", network, BinaryReader( data ), sender )
end

---@param network dreamwork.std.net.Message
---@param peer dreamwork.std.Client | nil
---@param is_outgoing boolean
---@param done_bytes integer
---@param total_bytes integer
local function perform_progress( network, peer, is_outgoing, done_bytes, total_bytes )
    events:emit( network, "progress", network, peer, is_outgoing, done_bytes, total_bytes )
end

--- The key of the server in the per-peer tables on the client.
local server_key = "server"

---@param peer dreamwork.std.Client | nil
---@return string
local function peer_tostring( peer )
    if peer == nil then
        return "server"
    end

    return string_format( "%s [%d]", peer.name or "unknown", peer.user_id )
end

--- Checks if the peer can receive messages, the server always can, a client needs a valid player entity.
---
---@param peer dreamwork.std.Client | nil
---@return boolean
local function peer_valid( peer )
    if peer == nil then
        return true
    end

    local pl = client_toEntity( peer )
    return pl ~= nil and Entity_IsValid( pl )
end

---@type fun( peer: ( dreamwork.std.Client | nil ) )
local message_send

--- Returns the data rate of the channel to the peer.
---
---@type fun( peer: ( dreamwork.std.Client | nil ) ): integer
local peer_rate

--- Returns the round trip time the acks see ( the engine latency + one tick ), `nil` if unknown.
---
---@type fun( peer: ( dreamwork.std.Client | nil ) ): number | nil
local peer_latency

--- Returns the number of bytes written to the reliable stream of the peer in the current tick, `0` if unknown.
---
---@type fun( peer: ( dreamwork.std.Client | nil ) ): integer
local peer_reliable_written

--- Returns `true` if the channel to the peer is choking.
---
---@type fun( peer: ( dreamwork.std.Client | nil ) ): boolean
local peer_choked

if LUA_SERVER then

    ---@param peer dreamwork.std.Client
    ---@return integer
    function peer_rate( peer )
        return peer.rate or default_rate
    end

    -- HolyLib `gameserver` module, gives access to the net channels of the clients
    ---@diagnostic disable-next-line: undefined-global
    local glua_gameserver = gameserver

    if glua_gameserver == nil or glua_gameserver.GetClient == nil then

        function peer_latency()
            return nil
        end

        function peer_reliable_written()
            return 0
        end

        function peer_choked()
            return false
        end

    else

        local gameserver_GetTickInterval = glua_gameserver.GetTickInterval
        local gameserver_GetClient = glua_gameserver.GetClient

        local FLOW_OUTGOING = glua_gameserver.FLOW_OUTGOING

        --- The cached HolyLib net channel access of a client.
        ---
        ---@class dreamwork.std.net.Message.GameClient
        ---@field client holylib.CGameClient The HolyLib `GameClient`.
        ---@field reliable holylib.bf_write The reliable stream ( `bf_write` ) of the client.

        ---@type table<dreamwork.std.Client, dreamwork.std.net.Message.GameClient>
        local game_clients = {}
        gc_setTableRules( game_clients, true, false )

        ---@param peer dreamwork.std.Client
        ---@return dreamwork.std.net.Message.GameClient | nil
        local function game_client( peer )
            local entry = game_clients[ peer ]
            if entry ~= nil and entry.client:IsValid() then
                return entry
            end

            -- bots have no net channel, its accessors throw
            local entity_id = peer.entity_id
            if entity_id == nil or peer.is_bot then
                return nil
            end

            local client = gameserver_GetClient( entity_id - 1 )
            if client == nil or not client:IsValid() then
                return nil
            end

            entry = {
                client = client,
                reliable = client:GetStreamReliable()
            }

            game_clients[ peer ] = entry
            return entry
        end

        ---@param peer dreamwork.std.Client
        ---@return number | nil
        function peer_latency( peer )
            local entry = game_client( peer )
            if entry == nil then
                return nil
            end

            local latency = entry.client:GetAvgLatency( FLOW_OUTGOING )
            if latency == nil or latency <= 0 then
                return nil
            end

            return latency + gameserver_GetTickInterval()
        end

        ---@param peer dreamwork.std.Client
        ---@return integer
        function peer_reliable_written( peer )
            local entry = game_client( peer )
            if entry == nil then
                return 0
            end

            return entry.reliable:GetNumBytesWritten()
        end

        ---@param peer dreamwork.std.Client
        ---@return boolean
        function peer_choked( peer )
            local entry = game_client( peer )
            return entry ~= nil and entry.client:GetChokedPackets() ~= 0
        end

    end

else

    local Client_getLocal = std.Client.getLocal

    ---@return integer
    function peer_rate()
        local client = Client_getLocal()
        return client and client.rate or default_rate
    end

    function peer_latency()
        return nil
    end

    function peer_reliable_written()
        return 0
    end

    function peer_choked()
        return false
    end

end

if LUA_SERVER then

    local network_send = engine_network.send

    ---@param peer dreamwork.std.Client
    function message_send( peer )
        ---@diagnostic disable-next-line: param-type-mismatch
        network_send( client_toEntity( peer ) )
    end

else

    local network_send = engine_network.send

    function message_send()
        network_send()
    end

end

--- The token bucket that limits single messages to one peer.
---
---@class dreamwork.std.net.Message.Bucket
---@field tokens number The number of bytes that can be sent as singles right now.
---@field time number The uptime of the last refill.

--- The single buckets, keyed by the client on the server and `server_key` on the client.
---
---@type table<dreamwork.std.Client | string, dreamwork.std.net.Message.Bucket>
local single_buckets = {}
gc_setTableRules( single_buckets, true, false )

---@param peer dreamwork.std.Client | nil
---@param key dreamwork.std.Client | string
---@param size integer
---@return boolean allowed `true` if the data can be sent as a single message right now.
local function single_allowed( peer, key, size )
    local now = dreamwork_getUpTime()

    local bucket = single_buckets[ key ]
    if bucket == nil then
        bucket = { tokens = single_burst, time = now }
        single_buckets[ key ] = bucket
    else
        bucket.tokens = math_min( bucket.tokens + (now - bucket.time) * math_min( peer_rate( peer ) * single_refill_share, single_refill_limit ), single_burst )
        bucket.time = now
    end

    if bucket.tokens < size then
        return false
    end

    bucket.tokens = bucket.tokens - size
    return true
end

--- Logs a protocol violation of the peer, on the server it adds `weight` strikes and kicks the client over the limit.
---
--- `reason` is a format string for `...`.
---
---@type fun( network: dreamwork.std.net.Message, peer: ( dreamwork.std.Client | nil ), weight: integer, reason: string, ...: any )
local violation

--- Reserves a new incoming transfer of `size` bytes for the peer, returns the reason if it is not allowed.
---
---@type fun( peer: ( dreamwork.std.Client | nil ), size: integer ): string | nil
local client_admit

--- Releases an incoming transfer of `size` bytes reserved by `client_admit`.
---
---@type fun( peer: ( dreamwork.std.Client | nil ), size: integer )
local client_release

if LUA_SERVER then

    ---
    --- strikes over it kick the client
    ---
    ---@type integer
    local max_strikes = 32

    ---
    --- strikes forgiven per second
    ---
    ---@type number
    local strike_decay = 2

    ---
    --- incoming transfers from one client over all networks
    ---
    ---@type integer
    local max_client_transfers = 16

    ---
    --- incoming bytes from one client over all networks
    ---
    ---@type integer
    local max_client_bytes = 256 * 1024 * 1024

    ---
    --- new transfers per second from one client
    ---
    ---@type number
    local begin_rate = 32

    ---
    --- new transfers one client can start at once
    ---
    ---@type integer
    local begin_burst = 64

    --- The limits of one client over all networks.
    ---
    ---@class dreamwork.std.net.Message.Client
    ---@field strikes number The protocol violation strikes, decaying over time.
    ---@field strike_time number The uptime of the last strike update.
    ---@field transfers integer The number of incoming transfers in progress.
    ---@field bytes integer The total size of incoming transfers in progress, in bytes.
    ---@field begins number The token bucket of new transfers.
    ---@field begin_time number The uptime of the last `begins` refill.

    ---@type table<dreamwork.std.Client, dreamwork.std.net.Message.Client>
    local clients = {}
    gc_setTableRules( clients, true, false )

    ---@param peer dreamwork.std.Client
    ---@return dreamwork.std.net.Message.Client
    local function client_get( peer )
        local client = clients[ peer ]
        if client == nil then
            local now = dreamwork_getUpTime()

            client = {
                strikes = 0,
                strike_time = now,
                transfers = 0,
                bytes = 0,
                begins = begin_burst,
                begin_time = now
            }

            clients[ peer ] = client
        end

        return client
    end

    function violation( network, peer, weight, reason, ... )
        if peer == nil then return end

        local client = client_get( peer )
        local now = dreamwork_getUpTime()

        local strikes = math_max( client.strikes - (now - client.strike_time) * strike_decay, 0 ) + weight
        client.strikes = strikes
        client.strike_time = now

        local message = string_format( reason, ... )
        dreamwork_Logger:warn( "%s violated the protocol of network '%s': %s [%.0f/%d strikes]", peer_tostring( peer ), network_names[ network ], message, strikes, max_strikes )

        if strikes > max_strikes and peer:disconnect( string_format( "Message protocol violation: %s", message ) ) then
            clients[ peer ] = nil
        end
    end

    function client_admit( peer, size )
        ---@cast peer dreamwork.std.Client
        local client = client_get( peer )
        local now = dreamwork_getUpTime()

        local begins = math_min( client.begins + (now - client.begin_time) * begin_rate, begin_burst )
        client.begin_time = now

        if begins < 1 then
            client.begins = begins
            return "too many new transfers"
        end

        client.begins = begins - 1

        if client.transfers >= max_client_transfers then
            return string_format( "too many transfers at once, the limit is %d", max_client_transfers )
        end

        if client.bytes + size > max_client_bytes then
            return string_format( "too many bytes at once, the limit is %d bytes", max_client_bytes )
        end

        client.transfers = client.transfers + 1
        client.bytes = client.bytes + size
        return nil
    end

    function client_release( peer, size )
        local client = clients[ peer ]
        if client == nil then return end

        client.transfers = math_max( client.transfers - 1, 0 )
        client.bytes = math_max( client.bytes - size, 0 )
    end

else

    function violation( network, _, _, reason, ... )
        dreamwork_Logger:warn( "The server violated the protocol of network '%s': %s", network_names[ network ], string_format( reason, ... ) )
    end

    function client_admit()
        return nil
    end

    function client_release()
    end

end

---@param network dreamwork.std.net.Message
---@param opcode integer
---@param unreliable boolean
local function message_start( network, opcode, unreliable )
    network_start( network_identifiers[ network ], unreliable )
    network_writeUInt( opcode, opcode_size )
end

--- Writes 32-bit unsigned integers in two halves, `WriteUInt` casts through a signed integer on some builds.
---
---@param value integer
local function write_uint32( value )
    network_writeUInt( math_floor( value / 0x10000 ), 16 )
    network_writeUInt( value % 0x10000, 16 )
end

---@return integer
local function read_uint32()
    return network_readUInt( 16 ) * 0x10000 + network_readUInt( 16 )
end

---@param network dreamwork.std.net.Message
---@param opcode integer
---@param transfer_id integer
---@param peer dreamwork.std.Client | nil
local function send_control( network, opcode, transfer_id, peer )
    message_start( network, opcode, false )
    network_writeUInt( transfer_id, transfer_id_size )
    message_send( peer )
end

--- The sender side state of a segmented transfer.
---
---@class dreamwork.std.net.Message.Outgoing
---@field network dreamwork.std.net.Message The network of the transfer.
---@field peer dreamwork.std.Client | nil The receiver, `nil` on the client.
---@field key dreamwork.std.Client | string The key of the peer in the per-peer tables.
---@field id integer The transfer ID, `[0, 255]`.
---@field data string The whole data.
---@field size integer The size of the data in bytes.
---@field segment_size integer The size of every segment except the last one, in bytes.
---@field count integer The number of segments.
---@field acked boolean[] The acknowledged segments.
---@field sent_at number[] The uptime of the last send of every segment.
---@field resent boolean[] The segments that were sent more than once, excluded from rtt samples.
---@field resent_count integer The number of resends, for the log.
---@field acked_count integer The number of acknowledged segments.
---@field acked_bytes integer The number of acknowledged bytes.
---@field base integer The first unacknowledged segment.
---@field highest integer The highest acknowledged segment.
---@field window number The congestion window, in segments.
---@field slow_start boolean `true` until the first loss, the window grows by one per ack instead of one per window.
---@field srtt number | nil The smoothed round trip time in seconds, `nil` until accepted.
---@field srtt_seeded boolean | nil `true` while `srtt` is the handshake sample.
---@field rto number The retransmission timeout in seconds.
---@field loss_time number The uptime of the last window cut.
---@field credit number The number of segments that can be sent right now, refilled by pacing.
---@field pump_time number The uptime of the last pump, the base of the pacing refill.
---@field accepted boolean `true` once the receiver has accepted the transfer.
---@field activity number The uptime of the last progress, for the timeout.
---@field start_time number The uptime of the start.
---@field callback dreamwork.std.net.Message.FinishFn | nil The finish callback of `Message:send`.

--- The receiver side state of a segmented transfer.
---
---@class dreamwork.std.net.Message.Incoming
---@field network dreamwork.std.net.Message The network of the transfer.
---@field peer dreamwork.std.Client | nil The sender, `nil` on the client.
---@field key dreamwork.std.Client | string The key of the peer in the per-peer tables.
---@field id integer The transfer ID, `[0, 255]`.
---@field size integer The size of the data in bytes.
---@field segment_size integer The size of every segment except the last one, in bytes.
---@field count integer The number of segments.
---@field checksum integer The CRC32 of the whole data announced by the sender.
---@field buffered boolean `true` if the segments are kept for the receive handlers.
---@field crc dreamwork.std.checksum.CRC32 | nil The running checksum of the delivered data, if not buffered.
---@field segments string[] The received segments, the delivered ones are dropped if not buffered.
---@field received_flags boolean[] The received segments.
---@field received integer The number of received segments.
---@field received_bytes integer The number of received bytes.
---@field base integer The first missing segment, everything before it is delivered.
---@field highest integer The highest received segment.
---@field ack_pending boolean `true` if a segment arrived since the last ack.
---@field ack_time number The uptime of the last ack.
---@field activity number The uptime of the last received segment, for the timeout.
---@field start_time number The uptime of the start.

--- A transmission waiting for the running one to the same peer.
---
---@class dreamwork.std.net.Message.Queued
---@field data string The data to send.
---@field callback dreamwork.std.net.Message.FinishFn | nil The finish callback of `Message:send`.

--- The running outgoing transfer of every network, keyed by the peer.
---
---@type table<dreamwork.std.net.Message, table<dreamwork.std.Client | string, dreamwork.std.net.Message.Outgoing>>
local outgoing = {}

--- The running incoming transfer of every network, keyed by the peer.
---
---@type table<dreamwork.std.net.Message, table<dreamwork.std.Client | string, dreamwork.std.net.Message.Incoming>>
local incoming = {}

--- The transmissions waiting behind the running outgoing one, keyed by the peer.
---
---@type table<dreamwork.std.net.Message, table<dreamwork.std.Client | string, dreamwork.std.net.Message.Queued[]>>
local queues = {}

--- All running outgoing transfers, walked every tick.
---
---@type table<dreamwork.std.net.Message.Outgoing, boolean>
local active_outgoing = {}

--- All running incoming transfers, walked every tick.
---
---@type table<dreamwork.std.net.Message.Incoming, boolean>
local active_incoming = {}

--- The ID of the last started transfer, wraps at 256.
---
---@type integer
local transfer_counter = 0

do

    ---@param name string The name of the network.
    ---@return dreamwork.std.net.Message | nil object The existing network with this name.
    ---@protected
    function MessageClass:__new( name )
        local owner = sandbox_owner( 2 )
        if owner ~= nil then
            name = sandbox_prefix( owner, name )
        end

        return networks[ name ]
    end

    ---@return string
    ---@protected
    function Message:__represent()
        return string_format( "net.Message: %p [%d][%s]", self, network_ids[ self ], network_names[ self ] )
    end

    ---@param name string The name of the network, must be unique.
    ---@param can_receive boolean? `true` if the network accepts incoming messages, `false` by default.
    ---@protected
    function Message:__init( name, can_receive )
        local owner = sandbox_owner( 2 )
        if owner ~= nil then
            name = sandbox_prefix( owner, name )
            sandbox_claim( owner, self, Message.clear )
        end

        local network_name = name_prefix .. name

        ---@type integer | nil
        local network_id

        if LUA_SERVER then
            network_id = network_register( network_name )
        else
            network_id = network_getId( network_name )
        end

        if network_id == nil then
            error( string_format( "Message '%s' is not registered on the server, create it on the server first.", name ), 3 )
        end

        network_identifiers[ self ] = network_name
        network_ids[ self ] = network_id
        network_names[ self ] = name
        networks[ name ] = self

        receive_allowed[ self ] = can_receive == true
        timeouts[ self ] = 15.0
        windows[ self ] = 64
        limits[ self ] = 64 * 1024 * 1024
        segment_sizes[ self ] = default_segment_size

        local outgoing_states = {}
        gc_setTableRules( outgoing_states, true, false )
        outgoing[ self ] = outgoing_states

        local incoming_states = {}
        gc_setTableRules( incoming_states, true, false )
        incoming[ self ] = incoming_states

        local queue_lists = {}
        gc_setTableRules( queue_lists, true, false )
        queues[ self ] = queue_lists

        ---@param remaining_bits integer
        ---@param pl garrysmod.Player | nil
        network_receiveById( network_id, function( remaining_bits, pl )
            if not LUA_SERVER then
                network_receive( self, remaining_bits, nil )
                return
            end

            ---@cast pl garrysmod.Player

            ---@type dreamwork.std.Client | nil
            local sender

            if pl ~= nil then
                sender = client_fromEntity( pl )
            end

            if sender == nil then
                dreamwork_Logger:debug( "Message '%s' dropped a message from an unknown client.", name )
                return
            end

            network_receive( self, remaining_bits, sender )
        end )
    end

    ---@type table<string, table<dreamwork.std.net.Message, any>>
    local key_to_table = {
        name = network_names,
        id = network_ids,
        receiver = receive_allowed,
        timeout = timeouts,
        window = windows,
        limit = limits,
        segment = segment_sizes
    }

    ---@param key string
    ---@protected
    function Message:__index( key )
        local tbl = key_to_table[ key ]
        if tbl ~= nil then
            return tbl[ self ]
        end

        return raw_index( Message, key )
    end

    ---@param key string
    ---@param value any
    ---@protected
    function Message:__newindex( key, value )
        if key == "receiver" then
            receive_allowed[ self ] = value == true
        elseif key == "timeout" then
            timeouts[ self ] = math_max( raw_tonumber( value, 10 ) or 15.0, 1.0 )
        elseif key == "window" then
            windows[ self ] = math_max( math_min( math_floor( raw_tonumber( value, 10 ) or 64 ), 256 ), 1 )
        elseif key == "limit" then
            limits[ self ] = math_max( math_min( math_floor( raw_tonumber( value, 10 ) or 0 ), max_transfer_size ), 0 )
        elseif key == "segment" then
            segment_sizes[ self ] = math_max( math_min( math_floor( raw_tonumber( value, 10 ) or default_segment_size ), max_segment_size ), min_segment_size )
        else
            error( "attempt to modify read-only object", 2 )
        end
    end

end

---@param state dreamwork.std.net.Message.Outgoing | dreamwork.std.net.Message.Incoming
---@param index integer
---@return integer length
local function segment_length( state, index )
    local count = state.count
    if index == count then
        return state.size - (count - 1) * state.segment_size
    end

    return state.segment_size
end

---@type fun( network: dreamwork.std.net.Message, data: string, peer: ( dreamwork.std.Client | nil ), key: dreamwork.std.Client | string, callback: dreamwork.std.net.Message.FinishFn | nil )
local transmit_start

---@param network dreamwork.std.net.Message
---@param key dreamwork.std.Client | string
---@param peer dreamwork.std.Client | nil
local function transmit_next( network, key, peer )
    local queue = queues[ network ][ key ]
    if queue == nil then return end

    -- singles finish right away, so keep going until a segmented transfer takes the slot
    while outgoing[ network ][ key ] == nil do
        local queued = table_remove( queue, 1 )
        if queued == nil then
            queues[ network ][ key ] = nil
            return
        end

        transmit_start( network, queued.data, peer, key, queued.callback )
    end
end

---@param network dreamwork.std.net.Message
---@param key dreamwork.std.Client | string
---@param peer dreamwork.std.Client | nil
local function queue_flush( network, key, peer )
    local queue = queues[ network ][ key ]
    if queue == nil then return end

    queues[ network ][ key ] = nil

    for i = 1, #queue, 1 do
        local callback = queue[ i ].callback
        if callback ~= nil then
            exceptions_call( callback, network, false, peer )
        end
    end
end

---@param state dreamwork.std.net.Message.Outgoing
---@param success boolean
local function outgoing_finish( state, success )
    active_outgoing[ state ] = nil

    local network, key, peer = state.network, state.key, state.peer

    local states = outgoing[ network ]
    if states[ key ] == state then
        states[ key ] = nil
    end

    -- the next one starts first, so new transfers from the callback are queued behind it
    if peer_valid( peer ) then
        transmit_next( network, key, peer )
    else
        queue_flush( network, key, peer )
    end

    local callback = state.callback
    if callback ~= nil then
        exceptions_call( callback, network, success, peer )
    end
end

---@param state dreamwork.std.net.Message.Outgoing
---@param reason string
local function outgoing_cancel( state, reason )
    if peer_valid( state.peer ) then
        send_control( state.network, OP_CANCEL, state.id, state.peer )
    end

    dreamwork_Logger:warn( "Transmission #%d of network '%s' to %s was cancelled: %s [%d/%d segments, %d resent]", state.id, network_names[ state.network ], peer_tostring( state.peer ), reason, state.acked_count, state.count, state.resent_count )
    outgoing_finish( state, false )
end

---@param state dreamwork.std.net.Message.Incoming
local function incoming_detach( state )
    active_incoming[ state ] = nil

    local states = incoming[ state.network ]
    if states[ state.key ] == state then
        states[ state.key ] = nil
    end

    client_release( state.peer, state.size )
end

---@param state dreamwork.std.net.Message.Incoming
---@param success boolean
local function incoming_close( state, success )
    incoming_detach( state )

    local network = state.network

    events:emit( network, "stream", network, state.peer, nil, state.received_bytes, state.size, success )
end

---@param state dreamwork.std.net.Message.Incoming
---@param reason string
local function incoming_reject( state, reason )
    if peer_valid( state.peer ) then
        send_control( state.network, OP_REJECT, state.id, state.peer )
    end

    dreamwork_Logger:warn( "Receiving #%d of network '%s' from %s was aborted: %s [%d/%d segments]", state.id, network_names[ state.network ], peer_tostring( state.peer ), reason, state.received, state.count )
    incoming_close( state, false )
end

---@param state dreamwork.std.net.Message.Outgoing
---@param index integer
local function send_segment( state, index )
    local offset = (index - 1) * state.segment_size
    local length = segment_length( state, index )

    message_start( state.network, OP_SEGMENT, true )
    network_writeUInt( state.id, transfer_id_size )
    network_writeUInt( index, segment_index_size )
    network_writeData( string_sub( state.data, offset + 1, offset + length ), length )
    message_send( state.peer )
end

---@param state dreamwork.std.net.Message.Outgoing
---@param now number
local function outgoing_pump( state, now )
    local acked, sent_at, resent = state.acked, state.sent_at, state.resent
    local highest = state.highest
    local rto = state.rto

    -- a hole behind newer acknowledged segments is most likely lost
    local srtt = state.srtt
    local fast_rto = (srtt == nil) and rto or math_min( srtt * 1.5, rto )

    local lost = false

    -- the channel can't send more right now, whatever is written would be dropped,
    -- the window isn't cut, choke happens without congestion too and real losses cut it anyway
    if peer_choked( state.peer ) then
        state.pump_time = now
        return
    end

    -- pacing, the window is spread over the rtt instead of a burst in one tick,
    -- and never faster than the data rate of the channel
    local window = state.window
    local elapsed = now - state.pump_time
    state.pump_time = now

    local credit = state.credit
    if srtt == nil then
        credit = window
    else
        credit = credit + math_min( window * pacing_gain * elapsed / srtt, peer_rate( state.peer ) * elapsed / state.segment_size )
    end

    if credit > window then
        credit = window
    end

    for index = state.base, math_min( state.base + math_floor( window ) - 1, state.count ), 1 do
        if credit < 1 then break end

        if not acked[ index ] then
            local time = sent_at[ index ]
            if time == nil or (now - time) >= ((index < highest) and fast_rto or rto) then
                credit = credit - 1

                if time ~= nil then
                    resent[ index ] = true
                    state.resent_count = state.resent_count + 1
                    lost = true
                end

                send_segment( state, index )
                sent_at[ index ] = now
            end
        end
    end

    state.credit = credit

    -- one window cut per rto, many segments time out together
    if lost and (now - state.loss_time) >= rto then
        state.loss_time = now
        state.slow_start = false
        state.window = math_max( state.window * 0.5, 1 )
        state.rto = math_min( rto * 1.5, 3.0 )
    end
end

---@param state dreamwork.std.net.Message.Incoming
---@param now number
local function send_ack( state, now )
    state.ack_pending = false
    state.ack_time = now

    local base, received_flags = state.base, state.received_flags

    local word_count = math_min( math_ceil( (state.highest - base) / 32 ), max_ack_words )
    if word_count < 0 then
        word_count = 0
    end

    message_start( state.network, OP_ACK, true )
    network_writeUInt( state.id, transfer_id_size )
    network_writeUInt( base, segment_index_size )
    network_writeUInt( word_count, ack_words_size )

    local index = base + 1

    for _ = 1, word_count, 1 do
        local word, bit_value = 0, 1

        for _ = 1, 32, 1 do
            if received_flags[ index ] then
                word = word + bit_value
            end

            index = index + 1
            bit_value = bit_value * 2
        end

        write_uint32( word )
    end

    message_send( state.peer )
end

---@param network dreamwork.std.net.Message
---@param data string
---@param peer dreamwork.std.Client | nil
---@param key dreamwork.std.Client | string
---@param callback dreamwork.std.net.Message.FinishFn | nil
function transmit_start( network, data, peer, key, callback )
    local size = #data

    if size == 0 or (size <= single_threshold and (peer_reliable_written( peer ) + size) <= single_burst and single_allowed( peer, key, size )) then
        message_start( network, OP_SINGLE, false )

        if size ~= 0 then
            network_writeData( data, size )
        end

        message_send( peer )

        dreamwork_Logger:debug( "Sent %d bytes to %s using network '%s'.", size, peer_tostring( peer ), network_names[ network ] )
        perform_progress( network, peer, true, size, size )

        if callback ~= nil then
            exceptions_call( callback, network, true, peer )
        end

        return
    end

    transfer_counter = (transfer_counter + 1) % 256

    local segment_size = segment_sizes[ network ]
    local now = dreamwork_getUpTime()

    ---@type dreamwork.std.net.Message.Outgoing
    local state = {
        network = network,
        peer = peer,
        key = key,
        id = transfer_counter,
        data = data,
        size = size,
        segment_size = segment_size,
        count = math_ceil( size / segment_size ),
        acked = {},
        sent_at = {},
        resent = {},
        resent_count = 0,
        acked_count = 0,
        acked_bytes = 0,
        base = 1,
        highest = 0,
        window = 4,
        slow_start = true,
        rto = 0.5,
        loss_time = 0,
        credit = 0,
        pump_time = now,
        accepted = false,
        activity = now,
        start_time = now,
        callback = callback
    }

    outgoing[ network ][ key ] = state
    active_outgoing[ state ] = true

    message_start( network, OP_BEGIN, false )
    network_writeUInt( state.id, transfer_id_size )
    write_uint32( size )
    write_uint32( crc32_digest( data ) )
    network_writeUInt( segment_size, segment_size_size )
    message_send( peer )

    dreamwork_Logger:debug( "Transmission #%d of network '%s' to %s started, %d bytes in %d segments.", state.id, network_names[ network ], peer_tostring( peer ), size, state.count )
end

---@param network dreamwork.std.net.Message
---@param data string
---@param peer dreamwork.std.Client | nil
---@param callback dreamwork.std.net.Message.FinishFn | nil
local function transmit_now( network, data, peer, callback )
    if not peer_valid( peer ) then
        dreamwork_Logger:debug( "Message '%s' can not send to %s, it has no player entity.", network_names[ network ], peer_tostring( peer ) )

        if callback ~= nil then
            exceptions_call( callback, network, false, peer )
        end

        return
    end

    local key = peer or server_key

    if outgoing[ network ][ key ] == nil then
        transmit_start( network, data, peer, key, callback )
        return
    end

    local queue = queues[ network ][ key ]
    if queue == nil then
        queue = {}
        queues[ network ][ key ] = queue
    end

    queue[ #queue + 1 ] = {
        data = data,
        callback = callback
    }
end

---@type fun( network: dreamwork.std.net.Message, data: string, peer: ( dreamwork.std.Client | nil ), callback: dreamwork.std.net.Message.FinishFn | nil )
local transmit

---@type fun( network: dreamwork.std.net.Message, peer: dreamwork.std.Client ): boolean
local pending_has

---@type fun( network: dreamwork.std.net.Message, peer: dreamwork.std.Client ): boolean
local pending_cancel

if LUA_SERVER then

    --- A transmission waiting for its client to be initialized.
    ---
    ---@class dreamwork.std.net.Message.Pending
    ---@field network dreamwork.std.net.Message The network of the transmission.
    ---@field data string The data to send.
    ---@field callback dreamwork.std.net.Message.FinishFn | nil The finish callback of `Message:send`.

    --- The transmissions waiting for one client, items live in `[ head, tail ]`.
    ---
    ---@class dreamwork.std.net.Message.PendingList
    ---@field head integer The index of the first waiting item.
    ---@field tail integer The index of the last waiting item, below `head` when empty.
    ---@field size integer The sum of the data lengths of the waiting items, in bytes.
    ---@field [integer] dreamwork.std.net.Message.Pending

    --- The limit of the data waiting for one client, in bytes.
    ---
    --- Sends over it fail right away, so a client stuck on the loading screen can not pile up memory.
    ---
    ---@type integer
    local max_pending_size = 64 * 1024 * 1024

    --- The transmissions to connected clients that are not initialized yet, in send order over all networks.
    ---
    ---@type table<dreamwork.std.Client, dreamwork.std.net.Message.PendingList>
    local pending = {}
    gc_setTableRules( pending, true, false )

    ---@param network dreamwork.std.net.Message
    ---@param peer dreamwork.std.Client
    ---@return boolean has_pending `true` if the network has a transmission waiting for the peer.
    function pending_has( network, peer )
        local list = pending[ peer ]
        if list == nil then
            return false
        end

        for i = list.head, list.tail, 1 do
            if list[ i ].network == network then
                return true
            end
        end

        return false
    end

    --- Drops the transmissions of the network waiting for the peer, their callbacks get `false`.
    ---
    ---@param network dreamwork.std.net.Message
    ---@param peer dreamwork.std.Client
    ---@return boolean cancelled `true` if anything was dropped.
    function pending_cancel( network, peer )
        local list = pending[ peer ]
        if list == nil then
            return false
        end

        ---@type dreamwork.std.net.Message.Pending[] | nil
        local cancelled = nil

        ---@type integer
        local cancelled_count = 0

        local head, tail = list.head, list.tail
        local length = head - 1

        -- compacts in place from `head`, so a running flush keeps its position
        for i = head, tail, 1 do
            local item = list[ i ]
            if item.network == network then
                if cancelled == nil then
                    cancelled = {}
                end

                cancelled_count = cancelled_count + 1
                cancelled[ cancelled_count ] = item

                list.size = list.size - #item.data
            else
                length = length + 1
                list[ length ] = item
            end
        end

        if cancelled == nil then
            return false
        end

        for i = tail, length + 1, -1 do
            list[ i ] = nil
        end

        list.tail = length

        if length < head then
            pending[ peer ] = nil
        end

        for i = 1, cancelled_count, 1 do
            local callback = cancelled[ i ].callback
            if callback ~= nil then
                exceptions_call( callback, network, false, peer )
            end
        end

        return true
    end

    ---@param network dreamwork.std.net.Message
    ---@param data string
    ---@param peer dreamwork.std.Client | nil
    ---@param callback dreamwork.std.net.Message.FinishFn | nil
    function transmit( network, data, peer, callback )
        -- the client is announced long before it can receive anything, so its transmissions wait for it,
        -- sends during the flush go behind the rest of the list
        local list = pending[ peer ]
        if list == nil and (peer == nil or not peer.is_connected or peer.is_initialized) then
            transmit_now( network, data, peer, callback )
            return
        end

        ---@cast peer dreamwork.std.Client

        local size = #data
        if list ~= nil then
            size = size + list.size
        end

        if size > max_pending_size then
            dreamwork_Logger:warn( "Message '%s' can not hold %d bytes for %s until it is initialized, %d bytes would wait for it, the limit is %d bytes.", network_names[ network ], #data, peer_tostring( peer ), size, max_pending_size )

            if callback ~= nil then
                exceptions_call( callback, network, false, peer )
            end

            return
        end

        if list == nil then
            dreamwork_Logger:debug( "Message '%s' holds transmissions to %s until it is initialized.", network_names[ network ], peer_tostring( peer ) )

            list = {
                head = 1,
                tail = 0,
                size = 0
            }

            pending[ peer ] = list
        end

        local tail = list.tail + 1
        list.tail = tail
        list.size = size

        list[ tail ] = {
            network = network,
            data = data,
            callback = callback
        }
    end

    ---@param client dreamwork.std.Client
    engine_hook.catch( "dreamwork.client.initialized", "std.network.pending", function( client )
        local list = pending[ client ]
        if list == nil then return end

        -- the list stays registered while it drains, so callbacks append behind it,
        -- `abort` and a disconnect from a callback see only the items that are left
        ::flush_pending::

        local head = list.head
        if head > list.tail then
            if pending[ client ] == list then
                pending[ client ] = nil
            end

            return
        end

        local item = list[ head ]
        list[ head ] = nil

        list.head = head + 1
        list.size = list.size - #item.data

        exceptions_call( transmit_now, item.network, item.data, client, item.callback )

        if pending[ client ] == list then
            goto flush_pending
        end
    end )

    ---@param client dreamwork.std.Client
    engine_hook.catch( "dreamwork.client.disconnected", "std.network.pending", function( client )
        local list = pending[ client ]
        if list == nil then return end

        pending[ client ] = nil

        for i = list.head, list.tail, 1 do
            local item = list[ i ]

            local callback = item.callback
            if callback ~= nil then
                exceptions_call( callback, item.network, false, client )
            end
        end
    end )

else
    transmit = transmit_now
end

---@param network dreamwork.std.net.Message
---@param data string
---@param target dreamwork.std.Client | dreamwork.std.Client[] | nil
---@param callback dreamwork.std.net.Message.FinishFn | nil
local function transmit_to( network, data, target, callback )
    if #data > max_transfer_size then
        error( string_format( "Transmission is too large, %d bytes is more than the limit of %d bytes.", #data, max_transfer_size ), 3 )
    end

    if not LUA_SERVER then
        transmit( network, data, nil, callback )
    elseif target == nil then
        error( "Target client is required on the server.", 3 )
    elseif not isObject( target ) then
        ---@cast target dreamwork.std.Client[]
        for i = 1, #target, 1 do
            transmit( network, data, target[ i ], callback )
        end
    else
        ---@cast target dreamwork.std.Client
        transmit( network, data, target, callback )
    end
end

--- [SHARED]
---
--- Sends the data to the target.
---
--- Small data is sent as a single reliable message,
--- larger data is split into segments and streamed with acknowledgements.
---
--- If the target is already receiving a transmission from this network, the data is queued behind it.
---
--- A target client that is not initialized yet gets the data once it is, the callback waits for it.
--- Up to 64 MiB can wait per client, sends over it fail right away.
---
---@param data string The data to send.
---@param target ( dreamwork.std.Client | dreamwork.std.Client[] )? The target client(s), required on the server, ignored on the client.
---@param callback dreamwork.std.net.Message.FinishFn? The callback that is called when the transmission is finished or failed.
function Message:send( data, target, callback )
    transmit_to( self, data, target, callback )
end

--- [SHARED]
---
--- Builds the data with a binary writer and sends it to the target.
---
---@param fn fun( network: dreamwork.std.net.Message, writer: dreamwork.std.BinaryWriter ) The function that writes the data.
---@param target ( dreamwork.std.Client | dreamwork.std.Client[] )? The target client(s), required on the server, ignored on the client.
---@param callback dreamwork.std.net.Message.FinishFn? The callback that is called when the transmission is finished or failed.
function Message:transmit( fn, target, callback )
    local writer = BinaryWriter()
    fn( self, writer )
    transmit_to( self, writer:compile(), target, callback )
end

--- [SHARED]
---
--- Cancels the outgoing transmission to the target and all queued ones.
---
--- On the server this also drops the transmissions waiting for the target client to be initialized.
---
--- All cancelled transmissions call their callbacks with `false`.
---
---@param target dreamwork.std.Client? The target client, required on the server, ignored on the client.
---@return boolean cancelled `true` if anything was cancelled.
function Message:abort( target )
    local key = (LUA_SERVER and target) or server_key
    local peer = LUA_SERVER and target or nil

    local had_queue = LUA_SERVER and target ~= nil and pending_cancel( self, target )

    if queues[ self ][ key ] ~= nil then
        had_queue = true
        queue_flush( self, key, peer )
    end

    local state = outgoing[ self ][ key ]
    if state == nil then
        return had_queue
    end

    outgoing_cancel( state, "aborted" )
    return true
end

--- [SHARED]
---
--- Checks if the network is sending data to the target.
---
---@param target dreamwork.std.Client? The target client, required on the server, ignored on the client.
---@return boolean is_sending `true` if a transmission to the target is running or waits for the client to be initialized.
---@nodiscard
function Message:isSending( target )
    return outgoing[ self ][ (LUA_SERVER and target) or server_key ] ~= nil or (LUA_SERVER and target ~= nil and pending_has( self, target ))
end

--- [SHARED]
---
--- Checks if the network is receiving data from the sender.
---
---@param sender dreamwork.std.Client? The sender client, required on the server, ignored on the client.
---@return boolean is_receiving `true` if a transmission from the sender is running.
---@nodiscard
function Message:isReceiving( sender )
    return incoming[ self ][ (LUA_SERVER and sender) or server_key ] ~= nil
end

---@type table<integer, fun( network: dreamwork.std.net.Message, peer: ( dreamwork.std.Client | nil ), key: dreamwork.std.Client | string, transfer_id: integer, remaining_bits: integer )>
local handlers = {}

-- receiver side

handlers[ OP_BEGIN ] = function( network, peer, key, transfer_id, remaining_bits )
    if remaining_bits < (64 + segment_size_size) then
        violation( network, peer, 8, "malformed BEGIN" )
        return
    end

    local size = read_uint32()
    local checksum = read_uint32()
    local segment_size = network_readUInt( segment_size_size )

    local previous = incoming[ network ][ key ]
    if previous ~= nil then
        dreamwork_Logger:debug( "Receiving #%d of network '%s' from %s was replaced by #%d.", previous.id, network_names[ network ], peer_tostring( peer ), transfer_id )
        incoming_close( previous, false )
    end

    if not receive_allowed[ network ] then
        send_control( network, OP_REJECT, transfer_id, peer )
        violation( network, peer, 4, "transfer to a network that is not receiving" )
        return
    end

    if segment_size < min_segment_size or segment_size > max_segment_size or math_ceil( size / segment_size ) > 0xFFFFFF then
        send_control( network, OP_REJECT, transfer_id, peer )
        violation( network, peer, 8, "invalid segment size of %d bytes", segment_size )
        return
    end

    if size == 0 or size > limits[ network ] then
        send_control( network, OP_REJECT, transfer_id, peer )
        violation( network, peer, 4, "transfer of %d bytes, the limit is %d bytes", size, limits[ network ] )
        return
    end

    local admit_error = client_admit( peer, size )
    if admit_error ~= nil then
        send_control( network, OP_REJECT, transfer_id, peer )
        violation( network, peer, 1, admit_error )
        return
    end

    -- without receive handlers the data is only streamed, so it isn't kept
    local buffered = events:count( network, "receive" ) ~= 0 or events:count( network, "stream" ) == 0

    local now = dreamwork_getUpTime()

    ---@type dreamwork.std.net.Message.Incoming
    local state = {
        network = network,
        peer = peer,
        key = key,
        id = transfer_id,
        size = size,
        segment_size = segment_size,
        count = math_ceil( size / segment_size ),
        checksum = checksum,
        buffered = buffered,
        crc = (not buffered) and CRC32() or nil,
        segments = {},
        received_flags = {},
        received = 0,
        received_bytes = 0,
        base = 1,
        highest = 0,
        ack_pending = false,
        ack_time = now,
        activity = now,
        start_time = now
    }

    incoming[ network ][ key ] = state
    active_incoming[ state ] = true

    send_control( network, OP_ACCEPT, transfer_id, peer )

    dreamwork_Logger:debug( "Receiving #%d of network '%s' from %s started, %d bytes in %d segments.", transfer_id, network_names[ network ], peer_tostring( peer ), size, state.count )
end

handlers[ OP_SEGMENT ] = function( network, peer, key, transfer_id, remaining_bits )
    -- stale segments of a finished or replaced transfer are expected
    local state = incoming[ network ][ key ]
    if state == nil or state.id ~= transfer_id then return end

    if remaining_bits < segment_index_size then
        violation( network, peer, 8, "malformed SEGMENT" )
        return
    end

    local index = network_readUInt( segment_index_size )

    local count = state.count
    if index < 1 or index > count then
        violation( network, peer, 4, "segment %d is out of range [1, %d]", index, count )
        return
    end

    -- duplicates mean the sender missed an ack
    state.ack_pending = true

    local received_flags = state.received_flags
    if received_flags[ index ] then return end

    local length = math_floor( (remaining_bits - segment_index_size) / 8 )

    if length ~= segment_length( state, index ) then
        violation( network, peer, 4, "segment %d has a wrong size of %d bytes", index, length )
        return
    end

    local segments = state.segments

    received_flags[ index ] = true
    segments[ index ] = network_readData( length )

    local received = state.received + 1
    state.received = received
    state.received_bytes = state.received_bytes + length
    state.activity = dreamwork_getUpTime()

    if index > state.highest then
        state.highest = index
    end

    -- in-order delivery to the stream handlers
    local base = state.base
    if index == base then
        local buffered, crc = state.buffered, state.crc

        repeat
            events:emit( network, "stream", network, peer, segments[ base ], (base - 1) * state.segment_size, state.size )

            if not buffered then
                ---@cast crc dreamwork.std.checksum.CRC32
                crc:update( segments[ base ] )
                segments[ base ] = nil
            end

            base = base + 1
        until not received_flags[ base ]

        state.base = base
    end

    perform_progress( network, peer, false, state.received_bytes, state.size )

    if received ~= count then return end

    -- the closing call of the streams must know the result, so it is called below
    incoming_detach( state )

    ---@type string | nil
    local data

    ---@type integer
    local data_checksum

    if state.buffered then
        data = table_concat( segments, "", 1, count )
        data_checksum = crc32_digest( data )
    else
        data_checksum = state.crc:digest()
    end

    local success = data_checksum == state.checksum

    if success then
        send_control( network, OP_FINISH, transfer_id, peer )
        dreamwork_Logger:debug( "Receiving #%d of network '%s' from %s finished, %d bytes in %.2f seconds.", transfer_id, network_names[ network ], peer_tostring( peer ), state.size, state.activity - state.start_time )
    else
        send_control( network, OP_REJECT, transfer_id, peer )
        dreamwork_Logger:error( "Receiving #%d of network '%s' from %s failed, checksum mismatch.", transfer_id, network_names[ network ], peer_tostring( peer ) )
    end

    events:emit( network, "stream", network, peer, nil, state.received_bytes, state.size, success )

    if success and data ~= nil then
        perform_callbacks( network, data, peer )
    end
end

handlers[ OP_CANCEL ] = function( network, peer, key, transfer_id )
    local state = incoming[ network ][ key ]
    if state == nil or state.id ~= transfer_id then return end

    dreamwork_Logger:debug( "Receiving #%d of network '%s' from %s was cancelled by the sender.", transfer_id, network_names[ network ], peer_tostring( peer ) )
    incoming_close( state, false )
end

-- sender side

handlers[ OP_ACCEPT ] = function( network, peer, key, transfer_id )
    local state = outgoing[ network ][ key ]
    if state == nil or state.id ~= transfer_id then return end

    local now = dreamwork_getUpTime()

    state.accepted = true
    state.activity = now
    state.pump_time = now

    -- the first rtt comes from the engine or the handshake, so pacing and rto don't start blind,
    -- the handshake went through the reliable stream that can be clogged, so the first real sample replaces it
    local srtt = peer_latency( peer ) or (now - state.start_time)
    state.srtt = srtt
    state.srtt_seeded = true
    state.rto = math_min( math_max( srtt * 2 + 0.03, 0.06 ), 3.0 )

    -- the first window goes out right away
    state.credit = state.window
end

---@param state dreamwork.std.net.Message.Outgoing
---@param index integer
---@return number | nil sent_at The time the segment was sent, if it is a valid rtt sample.
local function outgoing_ack( state, index )
    local acked = state.acked
    if acked[ index ] then return nil end

    acked[ index ] = true

    state.acked_count = state.acked_count + 1
    state.acked_bytes = state.acked_bytes + segment_length( state, index )

    if index > state.highest then
        state.highest = index
    end

    -- karn's algorithm, resent segments give ambiguous samples
    if state.resent[ index ] then
        return nil
    end

    return state.sent_at[ index ]
end

handlers[ OP_ACK ] = function( network, peer, key, transfer_id, remaining_bits )
    local state = outgoing[ network ][ key ]
    if state == nil or state.id ~= transfer_id or remaining_bits < (segment_index_size + ack_words_size) then return end

    local ack_base = network_readUInt( segment_index_size )
    local word_count = network_readUInt( ack_words_size )

    local count = state.count
    if ack_base < 1 or ack_base > count + 1 or word_count > max_ack_words or remaining_bits < (segment_index_size + ack_words_size + word_count * 32) then return end

    local acked_count = state.acked_count

    ---@type number
    local sample_time = 0

    for index = state.base, ack_base - 1, 1 do
        local sent_at = outgoing_ack( state, index )
        if sent_at ~= nil and sent_at > sample_time then
            sample_time = sent_at
        end
    end

    for word_index = 0, word_count - 1, 1 do
        local word = read_uint32()
        local index = ack_base + 1 + word_index * 32

        while word ~= 0 and index <= count do
            local bit_value = word % 2
            word = (word - bit_value) * 0.5

            if bit_value == 1 then
                local sent_at = outgoing_ack( state, index )
                if sent_at ~= nil and sent_at > sample_time then
                    sample_time = sent_at
                end
            end

            index = index + 1
        end
    end

    local newly_acked = state.acked_count - acked_count
    if newly_acked == 0 then return end

    local now = dreamwork_getUpTime()
    state.activity = now

    -- the newest segment gives the freshest sample
    if sample_time ~= 0 then
        local sample = now - sample_time

        local srtt = state.srtt
        if srtt == nil or state.srtt_seeded then
            srtt = sample
            state.srtt_seeded = false
        else
            srtt = srtt * 0.875 + sample * 0.125
        end

        state.srtt = srtt
        state.rto = math_min( math_max( srtt * 2 + 0.03, 0.06 ), 3.0 )
    end

    local window = state.window
    if state.slow_start then
        window = window + newly_acked
    else
        window = window + newly_acked / window
    end

    state.window = math_min( window, windows[ network ] )

    local acked, base = state.acked, state.base
    while acked[ base ] do
        base = base + 1
    end

    state.base = base

    perform_progress( network, peer, true, state.acked_bytes, state.size )
end

handlers[ OP_FINISH ] = function( network, peer, key, transfer_id )
    local state = outgoing[ network ][ key ]
    if state == nil or state.id ~= transfer_id then return end

    local elapsed = dreamwork_getUpTime() - state.start_time
    dreamwork_Logger:debug( "Transmission #%d of network '%s' to %s finished, %d bytes in %.2f seconds (%.2f KiB/s), window %.1f, srtt %.0f ms, %d/%d segments resent.", transfer_id, network_names[ network ], peer_tostring( peer ), state.size, elapsed, (state.size / 1024) / math_max( elapsed, 0.001 ), state.window, (state.srtt or 0) * 1000, state.resent_count, state.count )

    outgoing_finish( state, true )
end

handlers[ OP_REJECT ] = function( network, peer, key, transfer_id )
    local state = outgoing[ network ][ key ]
    if state == nil or state.id ~= transfer_id then return end

    dreamwork_Logger:warn( "Transmission #%d of network '%s' to %s was rejected by the receiver.", transfer_id, network_names[ network ], peer_tostring( peer ) )
    outgoing_finish( state, false )
end

---@param network dreamwork.std.net.Message
---@param remaining_bits integer
---@param sender dreamwork.std.Client | nil
function network_receive( network, remaining_bits, sender )
    if remaining_bits < opcode_size then
        violation( network, sender, 8, "empty message" )
        return
    end

    local opcode = network_readUInt( opcode_size )
    remaining_bits = remaining_bits - opcode_size

    if opcode == OP_SINGLE then
        if not receive_allowed[ network ] then
            violation( network, sender, 4, "message to a network that is not receiving" )
            return
        end

        local length = math_floor( remaining_bits / 8 )

        if length > limits[ network ] then
            violation( network, sender, 4, "message of %d bytes, the limit is %d bytes", length, limits[ network ] )
            return
        end

        local data = (length == 0) and "" or network_readData( length )

        perform_progress( network, sender, false, length, length )

        events:emit( network, "stream", network, sender, data, 0, length )
        events:emit( network, "stream", network, sender, nil, length, length, true )

        perform_callbacks( network, data, sender )
        return
    end

    if remaining_bits < transfer_id_size then
        violation( network, sender, 8, "malformed message" )
        return
    end

    local transfer_id = network_readUInt( transfer_id_size )

    handlers[ opcode ]( network, sender, sender or server_key, transfer_id, remaining_bits - transfer_id_size )
end

---@type dreamwork.std.net.Message.Outgoing[] | dreamwork.std.net.Message.Incoming[]
local tick_states = {}

engine_hook.catch( "Tick", "net.message.class", function()
    local now = dreamwork_getUpTime()

    -- callbacks can start new transfers, so the sets are not modified while iterating
    local state_count = 0

    for state in raw_pairs( active_outgoing ) do
        state_count = state_count + 1
        tick_states[ state_count ] = state
    end

    for i = 1, state_count, 1 do
        local state = tick_states[ i ]
        tick_states[ i ] = nil

        ---@cast state dreamwork.std.net.Message.Outgoing

        if not active_outgoing[ state ] then
            -- removed by a callback of another state
        elseif not peer_valid( state.peer ) then
            outgoing_finish( state, false )
        elseif (now - state.activity) > timeouts[ state.network ] then
            outgoing_cancel( state, "timed out" )
        elseif state.accepted then
            outgoing_pump( state, now )
        end
    end

    state_count = 0

    for state in raw_pairs( active_incoming ) do
        state_count = state_count + 1
        tick_states[ state_count ] = state
    end

    for i = 1, state_count, 1 do
        local state = tick_states[ i ]
        tick_states[ i ] = nil

        ---@cast state dreamwork.std.net.Message.Incoming

        if active_incoming[ state ] then
            if not peer_valid( state.peer ) then
                incoming_close( state, false )
            elseif (now - state.activity) > timeouts[ state.network ] then
                incoming_reject( state, "timed out" )
            elseif state.ack_pending or (state.received ~= 0 and (now - state.ack_time) >= ack_refresh_interval) then
                -- the refresh repairs lost acks without waiting for the sender to resend
                send_ack( state, now )
            end
        end
    end
end )
