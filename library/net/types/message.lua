---@meta _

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
---@class net.Message : Object
---@field __class net.MessageClass
---@field id integer The engine ID of the network, read-only.
---@field name string The name of the network without the internal prefix, read-only.
---@field receiver boolean `true` if the network accepts incoming messages, `false` by default.
---@field timeout number The number of seconds without any progress after which a transfer is aborted, `15` by default, at least `1`.
---@field window integer The maximum number of segments in flight, `64` by default, clamped to `[1, 256]`.
---@field segment integer The size of outgoing segments in bytes, by default fits into a 1 KiB message, at least `256` and at most what fits into one message.
---@field limit integer The maximum size of an incoming message in bytes, `64` MiB by default, `0` rejects everything.
local Message = {}

--- [SHARED]
---
--- The class of `Message`, call it to create or get a network.
---
---@class net.MessageClass : net.Message, Class
---@field __base net.Message
---@overload fun( name: string, can_receive: boolean? ): net.Message
net.Message = {}

--- Called when a message is fully received and its checksum matches.
---
--- `sender` is the client on the server and `nil` on the client.
---
---@alias net.Message.ReceiveFn fun( network: net.Message, reader: BinaryReader, sender: ( Client | nil ) )

--- Called on every transfer progress, both incoming and outgoing.
---
--- `peer` is the other side, the client on the server and `nil` on the client,
--- `is_outgoing` is `true` for sent data, `done_bytes` counts the received
--- or acknowledged bytes out of `total_bytes`.
---
---@alias net.Message.ProgressFn fun( network: net.Message, peer: ( Client | nil ), is_outgoing: boolean, done_bytes: integer, total_bytes: integer )

--- Called for every chunk of incoming data in order, while it arrives.
---
--- `chunk` is the data at the zero-based byte `offset` out of `total` bytes.
--- The last call has `chunk = nil` and `success`, `offset` is the number of delivered bytes then.
---
---@alias net.Message.StreamFn fun( network: net.Message, sender: ( Client | nil ), chunk: ( string | nil ), offset: integer, total: integer, success: ( boolean | nil ) )

--- Called when an outgoing transmission is finished.
---
--- `success` is `false` if it was rejected, cancelled, timed out or the peer left.
---
---@alias net.Message.FinishFn fun( network: net.Message, success: boolean, peer: ( Client | nil ) )

--- [SHARED]
---
--- Checks if a message with the name is registered by the server, it may be created on the client only then.
---
--- The name gets the `{id}::` prefix of the package that calls, like in `net.Message`.
---
---@param name string The name of the message.
---@return boolean exists `true` if the message exists, `false` otherwise.
---@nodiscard
function net.exists(name) end

--- [SHARED]
---
--- Returns the network ID of the message, the same on the server and every client.
---
--- The name gets the `{id}::` prefix of the package that calls, like in `net.Message`.
---
---@param name string The name of the message.
---@return integer | nil id The ID of the message, `nil` if it is not registered.
---@nodiscard
function net.getId(name) end

--- [SHARED]
---
--- Returns the full name of the message with the network ID, with the `{id}::` prefix of its package.
---
---@param id integer The ID of the message.
---@return string | nil name The name of the message, `nil` if there is no message with the ID.
---@nodiscard
function net.getName(id) end

--- [SHARED]
---
--- Returns the full names of all registered messages, with the `{id}::` prefixes of their packages.
---
---@return string[] names The names of the messages.
---@return integer count The number of the messages.
---@nodiscard
function net.getNames() end

--- [SHARED]
---
--- Attaches a handler that is called when a message is fully received.
---
--- If the handler is already attached, it will not be attached twice.
---
---@param handler net.Message.ReceiveFn | Hook | Event The callback or callable object.
function Message:attach(handler) end

--- [SHARED]
---
--- Attaches a handler that automatically detaches
--- itself right before being invoked, so it only ever runs once.
---
---@param handler net.Message.ReceiveFn | Hook | Event The callback or callable object.
function Message:once(handler) end

--- [SHARED]
---
--- Detaches a previously attached receive handler.
---
---@param handler net.Message.ReceiveFn | Hook | Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function Message:detach(handler) end

--- [SHARED]
---
--- Removes every receive handler.
---
function Message:clear() end

--- [SHARED]
---
--- Returns a future of the same wait as `Message:await`, resolved with its values packed into a table.
---
---@return Future<any[]> future
---@nodiscard
function Message:future() end

--- [SHARED]
---
--- Waits for the next fully received message.
---
---@return net.Message network The network.
---@return BinaryReader reader The reader of the message.
---@return Client | nil sender The sender, `nil` on the client.
---@async
function Message:await() end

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
---@param handler net.Message.StreamFn | Hook | Event The callback or callable object.
function Message:stream(handler) end

--- [SHARED]
---
--- Detaches a previously attached stream handler.
---
---@param handler net.Message.StreamFn | Hook | Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function Message:unstream(handler) end

--- [SHARED]
---
--- Attaches a handler that is called on every transfer progress, both incoming and outgoing.
---
---@param handler net.Message.ProgressFn | Hook | Event The callback or callable object.
function Message:watch(handler) end

--- [SHARED]
---
--- Detaches a previously attached progress handler.
---
---@param handler net.Message.ProgressFn | Hook | Event The exact handler reference.
---@return boolean removed `true` if the handler was attached.
function Message:unwatch(handler) end

--- The cached HolyLib net channel access of a client.
---
---@class net.Message.GameClient
---@field client holylib.CGameClient The HolyLib `GameClient`.
---@field reliable holylib.bf_write The reliable stream ( `bf_write` ) of the client.

--- The token bucket that limits single messages to one peer.
---
---@class net.Message.Bucket
---@field tokens number The number of bytes that can be sent as singles right now.
---@field time number The uptime of the last refill.

--- The limits of one client over all networks.
---
---@class net.Message.Client
---@field strikes number The protocol violation strikes, decaying over time.
---@field strike_time number The uptime of the last strike update.
---@field transfers integer The number of incoming transfers in progress.
---@field bytes integer The total size of incoming transfers in progress, in bytes.
---@field begins number The token bucket of new transfers.
---@field begin_time number The uptime of the last `begins` refill.

--- The sender side state of a segmented transfer.
---
---@class net.Message.Outgoing
---@field network net.Message The network of the transfer.
---@field peer Client | nil The receiver, `nil` on the client.
---@field key Client | string The key of the peer in the per-peer tables.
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
---@field callback net.Message.FinishFn | nil The finish callback of `Message:send`.

--- The receiver side state of a segmented transfer.
---
---@class net.Message.Incoming
---@field network net.Message The network of the transfer.
---@field peer Client | nil The sender, `nil` on the client.
---@field key Client | string The key of the peer in the per-peer tables.
---@field id integer The transfer ID, `[0, 255]`.
---@field size integer The size of the data in bytes.
---@field segment_size integer The size of every segment except the last one, in bytes.
---@field count integer The number of segments.
---@field checksum integer The CRC32 of the whole data announced by the sender.
---@field buffered boolean `true` if the segments are kept for the receive handlers.
---@field crc checksum.CRC32 | nil The running checksum of the delivered data, if not buffered.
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
---@class net.Message.Queued
---@field data string The data to send.
---@field callback net.Message.FinishFn | nil The finish callback of `Message:send`.

---@param name string The name of the network.
---@return net.Message | nil object The existing network with this name.
---@protected
function net.Message:__new(name) end

---@return string
---@protected
function Message:__represent() end

---@param name string The name of the network, must be unique.
---@param can_receive boolean? `true` if the network accepts incoming messages, `false` by default.
---@protected
function Message:__init(name, can_receive) end

---@param key string
---@protected
function Message:__index(key) end

---@param key string
---@param value any
---@protected
function Message:__newindex(key, value) end

--- A transmission waiting for its client to be initialized.
---
---@class net.Message.Pending
---@field network net.Message The network of the transmission.
---@field data string The data to send.
---@field callback net.Message.FinishFn | nil The finish callback of `Message:send`.

--- The transmissions waiting for one client, items live in `[ head, tail ]`.
---
---@class net.Message.PendingList
---@field head integer The index of the first waiting item.
---@field tail integer The index of the last waiting item, below `head` when empty.
---@field size integer The sum of the data lengths of the waiting items, in bytes.
---@field [integer] net.Message.Pending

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
---@param target ( Client | Client[] )? The target client(s), required on the server, ignored on the client.
---@param callback net.Message.FinishFn? The callback that is called when the transmission is finished or failed.
function Message:send(data, target, callback) end

--- [SHARED]
---
--- Builds the data with a binary writer and sends it to the target.
---
---@param fn fun( network: net.Message, writer: BinaryWriter ) The function that writes the data.
---@param target ( Client | Client[] )? The target client(s), required on the server, ignored on the client.
---@param callback net.Message.FinishFn? The callback that is called when the transmission is finished or failed.
function Message:transmit(fn, target, callback) end

--- [SHARED]
---
--- Cancels the outgoing transmission to the target and all queued ones.
---
--- On the server this also drops the transmissions waiting for the target client to be initialized.
---
--- All cancelled transmissions call their callbacks with `false`.
---
---@param target Client? The target client, required on the server, ignored on the client.
---@return boolean cancelled `true` if anything was cancelled.
function Message:abort(target) end

--- [SHARED]
---
--- Checks if the network is sending data to the target.
---
---@param target Client? The target client, required on the server, ignored on the client.
---@return boolean is_sending `true` if a transmission to the target is running or waits for the client to be initialized.
---@nodiscard
function Message:isSending(target) end

--- [SHARED]
---
--- Checks if the network is receiving data from the sender.
---
---@param sender Client? The sender client, required on the server, ignored on the client.
---@return boolean is_receiving `true` if a transmission from the sender is running.
---@nodiscard
function Message:isReceiving(sender) end
