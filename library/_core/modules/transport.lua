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

---@param name string The name of the channel.
---@return FileChannel | nil object The existing channel with this name.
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

---@param name string The name of the channel, unique on the server, the same on the clients.
---@protected
function __FileChannel:__init(name) end

--- [SERVER]
---
--- Adds the file, a file with the same name is replaced, the same content again changes nothing.
---
--- Does nothing once the package that made the channel unloaded.
---
---@param name string The name of the file, must not contain `\0`.
---@param content string The content of the file.
function __FileChannel:addFile(name, content) end

--- [SERVER]
---
--- Removes the file.
---
---@param name string The name of the file.
---@return boolean removed `true` if the file existed, `false` once the package that made the channel unloaded.
function __FileChannel:delFile(name) end

--- [SERVER]
---
--- Removes all files.
---
function __FileChannel:clear() end

--- [SERVER]
---
--- Marks the files as ready or not, the clients receive only the files of ready channels
--- and keep the files they have while the channel is not ready.
---
--- Does nothing once the package that made the channel unloaded.
---
---@param ready boolean `true` when the files are ready.
function __FileChannel:setReady(ready) end

---@param name string The name of the channel, the same as on the server.
---@protected
function __FileChannel:__init(name) end
