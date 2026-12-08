---@meta _

--- [SHARED]
---
--- A named set of files sent from the server to the clients over the global transport.
---
--- The server adds files and marks them as ready, the clients receive the ready files
--- of every channel the server has, even before they create the channel.
--- The channels of a package are prefixed with its id (`{id}::{name}`) and dropped when the package unloads.
---
---@class FileChannel : Object
---@field __class FileChannelClass
---@field Updated Event Called on the client with `table<string, dreamwork.transport.File>` when the received files of the channel change.
---@field Received Event Called on the client for every downloaded file of the channel, with its `dreamwork.transport.ManifestEntry`, the transport that delivered it and `true` if it was received.
local __FileChannel = {}

--- [SHARED]
---
--- The class of `FileChannel`, call it to create or get a channel.
---
---@class FileChannelClass : FileChannel, Class
---@field __base FileChannel
---@overload fun( name: string ): FileChannel
FileChannel = {}

---@param name string
---@return FileChannel | nil object
---@protected
function FileChannel:__new(name) end

---@return string
---@protected
function __FileChannel:__represent() end

---@param key any
---@protected
function __FileChannel:__index(key) end

--- [SHARED]
---
--- Returns the name of the channel, with the prefix of the package that made it.
---
---@return string name
---@nodiscard
function __FileChannel:getName() end

--- [SHARED]
---
--- Returns the files of the channel: the added files on the server, the received ones on the client.
---
---@return table<string, dreamwork.transport.File> files The files by their names, do not modify.
---@nodiscard
function __FileChannel:getFiles() end

--- [SHARED]
---
--- Checks if the files are ready: marked as ready on the server, received on the client.
---
---@return boolean is_ready
---@nodiscard
function __FileChannel:isReady() end
