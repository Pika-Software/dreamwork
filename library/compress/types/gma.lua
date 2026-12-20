---@meta _

--- [SHARED AND MENU]
---
--- The Garry's Mod addon (`.gma`) archive.
---
--- Parses and builds the same format as `gmad`, legacy LZMA compressed addons are decompressed on parse.
---
--- ```lua
--- local addon = compress.GMA()
--- addon.title = "My Addon"
--- addon.type = "tool"
--- addon.tags = { "fun", "build" }
--- addon:addFile( "lua/autorun/test.lua", "print( 'hello' )" )
---
--- local data = addon:compile()
--- print( compress.GMA( data ):readFile( "lua/autorun/test.lua" ) ) -- print( 'hello' )
--- ```
---
---@class compress.GMA : Object
---@field __class compress.GMAClass
---@field format_version integer The version of the `.gma` format, `3` by default.
---@field steamid steam.Identifier The Steam ID of the author, all zero bytes by default (`gmad` doesn't set it).
---@field timestamp integer The Unix timestamp of the creation in seconds.
---@field required_content string[] The content required by the addon, unused by the game.
---@field title string The title of the addon.
---@field description string The description of the addon.
---@field type string The type of the addon, one of `GMAClass.Types`.
---@field tags string[] The tags of the addon, from `1` to `3` of `GMAClass.Tags`.
---@field author string The author of the addon, unused by the game.
---@field version integer The version of the addon, unused by the game.
---@field files compress.GMA.File[] The files of the addon.
---@field file_count integer The number of files.
---@field size integer The size of the addon data in bytes without the trailing checksum, `0` until parsed or compiled.
---@field checksum integer The CRC-32 checksum of the addon data, `0` until parsed or compiled.
---@field legacy boolean `true` if the parsed addon was LZMA compressed.
---@field data string | nil The parsed addon data, the content of not yet read files.
---@field file_indexes table<string, integer> The indexes of files in `files` by their paths.
local GMA = {}

--- [SHARED AND MENU]
---
--- The class used to create new `GMA` objects.
---
--- ```lua
--- local addon = compress.GMA()
--- addon:addFile( "lua/autorun/test.lua", "print( 'hello' )" )
--- print( compress.GMA( addon:compile() ):readFile( "lua/autorun/test.lua" ) ) -- print( 'hello' )
--- ```
---
---@class compress.GMAClass : compress.GMA, Class
---@field __base compress.GMA
---@overload fun( data: string?, ratio: number? ): compress.GMA
compress.GMA = {}

--- `GMAD` as little endian uint32.
---
---@type integer
compress.GMA.Signature = nil

--- The latest supported format version.
---
---@type integer
compress.GMA.Version = nil

--- [SHARED AND MENU]
---
--- Checks if the type is allowed by `gmad`.
---
---@param type_name string The addon type, e.g. `tool`.
---@return boolean is_valid `true` if the type is allowed.
---@nodiscard
function compress.GMA.isValidType(type_name) end

--- [SHARED AND MENU]
---
--- Checks if the tag is allowed by `gmad`.
---
---@param tag_name string The addon tag, e.g. `fun`.
---@return boolean is_valid `true` if the tag is allowed.
---@nodiscard
function compress.GMA.isValidTag(tag_name) end

--- [SHARED AND MENU]
---
--- Checks if the file path is allowed by the `gmad` whitelist.
---
---@param file_path string The path of the file inside of the addon, e.g. `lua/autorun/test.lua`.
---@return boolean is_allowed `true` if the path is allowed.
---@nodiscard
function compress.GMA.isAllowedPath(file_path) end

---@return string
---@nodiscard
---@protected
function GMA:__represent() end

---@return fun( addon: compress.GMA, index: ( integer | nil ) ): ( integer | nil ), ( compress.GMA.File | nil )
---@protected
function GMA:__pairs() end

---@param data string?
---@param ratio number?
---@protected
function GMA:__init(data, ratio) end

--- [SHARED AND MENU]
---
--- Replaces the addon with the parsed `.gma` data.
---
--- Legacy LZMA compressed addons are decompressed first, on a separate thread when HolyLib is installed and the call is made from a coroutine.
---
--- File contents are not copied, they are read from the data on demand by `readFile`.
---
--- `ratio` limits how much a legacy addon may expand, see `lzma.decompress`; pass a value like `0.99` for untrusted data,
--- since a few bytes of crafted lzma data can claim up to 4 GiB of output.
---
---@param data string The `.gma` data.
---@param ratio number? The maximum allowed compression ratio of legacy addons, no limit by default.
---@async
function GMA:parse(data, ratio) end

--- [SHARED AND MENU]
---
--- Builds the `.gma` data of the addon, same as `gmad create`.
---
--- Updates `size` and `checksum` of the addon.
---
--- Doesn't check `type`, `tags` and file paths, use `validate` for that.
---
---@return string data The `.gma` data.
---@nodiscard
function GMA:compile() end

--- [SHARED AND MENU]
---
--- Returns the file of the addon.
---
---@param file_path string The path of the file inside of the addon.
---@return compress.GMA.File | nil file The file, `nil` if there is no such file.
---@nodiscard
function GMA:getFile(file_path) end

--- [SHARED AND MENU]
---
--- Returns the content of the file of the addon.
---
---@param file_path string The path of the file inside of the addon.
---@return string | nil content The file content, `nil` if there is no such file.
---@nodiscard
function GMA:readFile(file_path) end

--- [SHARED AND MENU]
---
--- Adds the file to the addon, replaces the existing file with the same path.
---
--- The path is lowercased, same as `gmad` does.
---
---@param file_path string The path of the file inside of the addon, e.g. `lua/autorun/test.lua`.
---@param content string The file content.
---@return compress.GMA.File file The added file.
function GMA:addFile(file_path, content) end

--- [SHARED AND MENU]
---
--- Removes the file from the addon.
---
---@param file_path string The path of the file inside of the addon.
---@return boolean removed `true` if the file was removed, `false` if there is no such file.
function GMA:removeFile(file_path) end

--- [SHARED AND MENU]
---
--- Checks the CRC-32 checksums of the parsed addon data and all files.
---
--- Zero checksums are skipped, same as `gmad`.
---
---@return boolean is_valid `true` if all checksums match.
---@return string | nil file_path The path of the first damaged file, `nil` if the addon data itself is damaged.
---@nodiscard
function GMA:verify() end

--- [SHARED AND MENU]
---
--- Checks the addon against the `gmad` rules:
--- an allowed type, `1` - `3` unique allowed tags and whitelisted file paths.
---
---@return boolean is_valid `true` if the addon follows the rules.
---@return string | nil reason The reason why the addon is invalid.
---@nodiscard
function GMA:isAllowed() end

--- [SHARED AND MENU]
---
--- Compiles the addon into a temporary `.gma` in `/garrysmod/data/dreamwork/tmp/` and mounts it into the game.
---
--- The file is written asynchronously when called from a coroutine.
---
--- > **NOTE**: Mounted addons cannot be unmounted. The file is registered with `dreamwork.cleanup` and deleted once its time to live passes. `cleanup.access` keeps a file that is still in use.
---
---@return boolean success `true` if the addon was mounted.
---@return string[] files If successful, a list of files that have been mounted.
---@async
function GMA:mount() end
