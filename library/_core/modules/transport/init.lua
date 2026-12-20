---@meta _

--- [SHARED]
---
--- A named set of files sent from the server to the clients over the global transport.
---
--- The server adds files and marks them as ready, the clients receive the ready files
--- of every file set the server has, even before they create the set.
--- The file sets of a package are prefixed with its id (`{id}::{name}`) and dropped when the package unloads.
---
---@class net.FileSet : Object
---@field __class net.FileSetClass
---@field Updated Event Called on the client with `table<string, dreamwork.transport.File>` when the received files of the set change.
---@field Received Event Called on the client for every downloaded file of the set, with its `dreamwork.transport.ManifestEntry`, the transport that delivered it and `true` if it was received.
local FileSet = {}

--- [SHARED]
---
--- The class of `net.FileSet`, call it to create or get a file set.
---
---@class net.FileSetClass : net.FileSet, Class
---@field __base net.FileSet
---@overload fun( name: string ): net.FileSet
net.FileSet = {}

---@param name string
---@return net.FileSet | nil object
---@protected
function net.FileSet:__new(name) end

---@return string
---@protected
function FileSet:__represent() end

---@param key any
---@protected
function FileSet:__index(key) end

--- [SHARED]
---
--- Returns the name of the channel, with the prefix of the package that made it.
---
---@return string name
---@nodiscard
function FileSet:getName() end

--- [SHARED]
---
--- Returns the files of the channel: the added files on the server, the received ones on the client.
---
---@return table<string, dreamwork.transport.File> files The files by their names, do not modify.
---@nodiscard
function FileSet:getFiles() end

--- [SHARED]
---
--- Checks if the files are ready: marked as ready on the server, received on the client.
---
---@return boolean is_ready
---@nodiscard
function FileSet:isReady() end
