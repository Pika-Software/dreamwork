---@meta _

---@type dreamwork.std
_G = nil

--- The registry of Lua.
---
---@type table
_R = nil

--- A sentinel symbol that represents an explicit "no value", compare it by identity.
---
---@type null
null = nil

--- [SHARED AND MENU]
---
--- Checksum algorithms: `CRC8`, `CRC16`, `CRC32`, `Adler32`, `Fletcher16`, `Fletcher32`.
---
---@class checksum
checksum = {}

--- [SHARED AND MENU]
---
--- Compression algorithms (`deflate`, `zlib`, `gzip`, `lz4`, `lzma`, `lzw`) and archive formats (`Zip`, `Tar`, `GMA`).
---
---@class compress
compress = {}

--- [SHARED AND MENU]
---
--- Text and data encodings: base16/32/64, percent, punycode, UTF-16/32, unicode, VDF, protobuf, XML and HTML.
---
---@class codec
codec = {}

--- [SHARED AND MENU]
---
--- Source engine file formats: models (`MDL`, `VVD`, `VTX`, `PHY`, `ANI`), textures (`VTF`), materials (`VMT`) and shaders (`VCS`).
---
---@class source
source = {}

--- [SHARED AND MENU]
---
--- Geometry: meshes, paths, skeletons and animation clips.
---
---@class geometry
geometry = {}

--- [SHARED AND MENU]
---
--- Graphics objects: textures, materials, shaders, fonts, canvases, models and the game window.
---
---@class gfx
gfx = {}

--- [SHARED AND MENU]
---
--- Web runtimes: `web.Client` (Chromium panel) and `web.Assembly`.
---
---@class web
web = {}

--- [SHARED AND MENU]
---
--- Networking between the realms:
---
--- * `Message` [SHARED] - named channels over the game connection, any size, streams and progress;
--- * `UserMessage` [SHARED AND MENU] - named channels over hidden console commands, also between the client and the menu;
--- * `Replica` [SHARED] - a protobuf message synchronized from the server to the clients;
--- * `Datagram` [SHARED] - small unreliable records, sent once per tick;
--- * `FileSet` [SHARED] - named sets of files delivered from the server to the clients;
--- * `exists`, `getId`, `getName`, `getNames` [SHARED] - the registered messages.
---
---@class net
net = {}

---@class http
http = {}

---@class dns
dns = {}

---@class steam
steam = {}

---@class game
game = {}

---@class lua
lua = {}

lua.realm = "server"

--- [SHARED AND MENU]
---
--- Throws an error with the specified message and level.
---
---@param value any? The error value to throw.
---@param stack_level integer? The stack level to throw the error.
function error(value, stack_level) end

--- [SHARED AND MENU]
---
--- Calls the ISO C function exit to terminate the host program.
---
function os.exit() end

--- [SHARED AND MENU]
---
--- Returns the value of the key in a table.
---
---@param tbl table The table.
---@param key any The key.
---@return any
---@nodiscard
function raw.index(tbl, key) end

--- [SHARED AND MENU]
---
--- A collection of cryptographic utilities.
---
---@class crypto
crypto = {}

--- [SHARED AND MENU]
---
--- Lua 5.1 / LuaJIT code library: lexer, parser and generator.
---
---@class lua
---@field version number The version of the Lua interpreter, e.g. `5.1`.
---@field realm "server" | "client" | "menu" | "unknown" The realm the code is running on.
---@field server boolean `true` if code is running on the server, `false` otherwise.
---@field client boolean `true` if code is running on the client, `false` otherwise.
---@field menu boolean `true` if code is running on the menu, `false` otherwise.
lua = {}

--- [SHARED AND MENU]
---
--- Loads a string as
--- a bytecode chunk in the specified environment
--- and returns function as a compile result.
---
---@param bytecode string The luajit bytecode chunk.
---@param env table | nil The environment of compiled function.
---@return function fn The compiled function.
---@nodiscard
function loadbytecode(bytecode, env) end

--- [SHARED AND MENU]
---
--- Loads a file as a lua code chunk in the specified environment
--- and returns function as a compile result.
---
---@param file_path string The path to the file to read.
---@param env table | nil The environment of compiled function.
---@return function fn The compiled function.
---@nodiscard
function loadfile(file_path, env) end
