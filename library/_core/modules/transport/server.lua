---@meta _

---@param name string The name of the channel, unique on the server, the same on the clients.
---@protected
function FileChannel.__base:__init(name) end

--- [SERVER]
---
--- Adds the file, a file with the same name is replaced, the same content again changes nothing.
---
--- Does nothing once the package that made the channel unloaded.
---
---@param name string The name of the file, must not contain `\0`.
---@param content string The content of the file.
function FileChannel.__base:addFile(name, content) end

--- [SERVER]
---
--- Removes the file.
---
---@param name string The name of the file.
---@return boolean removed `true` if the file existed, `false` once the package that made the channel unloaded.
function FileChannel.__base:delFile(name) end

--- [SERVER]
---
--- Removes all files.
---
function FileChannel.__base:clear() end

--- [SERVER]
---
--- Marks the files as ready or not, the clients receive only the files of ready channels
--- and keep the files they have while the channel is not ready.
---
--- Does nothing once the package that made the channel unloaded.
---
---@param ready boolean `true` when the files are ready.
function FileChannel.__base:setReady(ready) end
