---@class dreamwork.engine
local dreamwork_engine = dreamwork.engine

local vfs = dreamwork.vfs
local vfs_getInfo = vfs.getInfo
local vfs_isFile = vfs.isFile
local vfs_readFile = vfs.readFile
local vfs_writeFile = vfs.writeFile
local vfs_createDirectory = vfs.createDirectory

local storage_materials = dreamwork.storage.materials
local storage_materials_read = storage_materials.read
local storage_materials_write = storage_materials.write

local cleanup = dreamwork.cleanup
local cleanup_access = cleanup.access
local cleanup_registerCache = cleanup.registerCache

local std = dreamwork.std

local debug = std.debug
local debug_getupvalues = debug.getupvalues

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local raw = std.raw

local rbit = raw.bit
local rbit_band = rbit.band

local string = std.string
local string_sub = string.sub
local string_byte = string.byte
local string_match = string.match
local string_find = string.find
local string_lower = string.lower
local string_format = string.format

local table = std.table
local table_concat = table.concat

local coroutine = std.coroutine
local coroutine_isyieldable = coroutine.isyieldable

local path = std.path
local path_getExtension = path.getExtension

local crypto = std.crypto

local crypto_SHA256 = crypto.SHA256
local SHA256_digest = crypto_SHA256.digest

local time = std.time
local time_now = time.now

local http = std.http
local http_Error = http.Error
local http_client = http.client
local http_get = http_client.get

local lua = std.lua
local lua_menu = lua.menu

local error = std.error

local ValueError = std.ValueError


--- The error of writes in the menu outside of a coroutine.
local MENU_WRITE_ERROR = "the menu writes files only from a coroutine, call this from one ( e.g. `std.futures.run` ) or use a cached file"

--- `false` where `DATA` is read-only ( the menu without HolyLib or gm_asyncio ): writes go to vfs memory, the engine can not load them.
local DATA_WRITABLE = vfs.isWritable( "/garrysmod/data", "mount" )

--- The error of writes where `DATA` is read-only.
local READ_ONLY_ERROR = "files can not be written here ( the menu without HolyLib or gm_asyncio ), use a cached file or a file of the game file system"


local glua_Material = Material

--- The supported bits of `dreamwork.std.MaterialParameters`, the menu has no `VertexLitGeneric` ( `1` ).
local PARAMETERS_MASK = lua_menu and 126 or 127

--- The engine `Material` without the keyword parsing of the Lua wrapper, takes a string of 7 flag bits.
---
---@type fun( name: string, bit_string: string | nil ): garrysmod.Material, number
local C_Material = debug_getupvalues( glua_Material ).C_Material

if C_Material == nil then

    ---@type string[]
    local words = { "vertexlitgeneric", "nocull", "alphatest", "mips", "noclamp", "smooth", "ignorez" }

    ---@param name string
    ---@param bit_string string | nil
    ---@return garrysmod.Material material
    ---@return number time_taken
    function C_Material( name, bit_string )
        if bit_string == nil then
            return glua_Material( name )
        end

        local list, count = {}, 0

        for i = 1, 7, 1 do
            if string_sub( bit_string, i, i ) == "1" then
                count = count + 1
                list[ count ] = words[ i ]
            end
        end

        return glua_Material( name, table_concat( list, " ", 1, count ) )
    end

end

--- `C_Material` flag strings by parameter bits, the first character is the lowest bit.
---
---@type table<integer, string>
local bit_strings = {}

for parameters = 0, 127, 1 do
    local chars = {}

    for i = 1, 7, 1 do
        chars[ i ] = (rbit_band( parameters, 2 ^ (i - 1) ) == 0) and "0" or "1"
    end

    bit_strings[ parameters ] = table_concat( chars, "", 1, 7 )
end

--- [SHARED AND MENU]
---
--- Loads a material by name, or an image ( `.png` / `.jpg` ) by its path from `materials/`.
---
--- `parameters` only apply to images, see `dreamwork.std.MaterialParameters`.
--- The menu ignores `vertexlitgeneric` ( `1` ): it has no `VertexLitGeneric`, the engine returns no material for it.
---
---@param name string The material name or image path.
---@param parameters dreamwork.std.MaterialParameters? The image parameters, `0` by default.
---@return garrysmod.Material material The loaded material, an error material ( `IsError` ) if it does not exist.
---@return number time_taken The time taken to load the material.
---@nodiscard
function dreamwork_engine.loadMaterial( name, parameters )
    if parameters == nil or parameters == 0 then
        return C_Material( name )
    end

    return C_Material( name, bit_strings[ rbit_band( parameters, PARAMETERS_MASK ) ] )
end

--- [SHARED AND MENU]
---
--- The engine `IMaterial` of every `dreamwork.std.gfx.Material`.
---
---@type table<dreamwork.std.gfx.Material, garrysmod.Material>
local material_handles = {}
gc_setTableRules( material_handles, true, false )
dreamwork_engine.material_handles = material_handles

--- [SHARED AND MENU]
---
--- The engine `ITexture` of every `dreamwork.std.gfx.Texture`.
---
---@type table<dreamwork.std.gfx.Texture, garrysmod.Texture>
local texture_handles = {}
gc_setTableRules( texture_handles, true, false )
dreamwork_engine.texture_handles = texture_handles

--- The virtual directory of the cached files.
local CACHE_DIRECTORY = "/garrysmod/data/dreamwork/cache/materials"

--- The same directory as an engine path relative to `materials/`.
local CACHE_ENGINE_DIRECTORY = "../data/dreamwork/cache/materials"

--- Registers a new cached file, or moves the expiry of one that is used again.
---
---@param cache_path string
---@param created boolean
local function useCachedFile( cache_path, created )
    if created or not cleanup_access( cache_path ) then
        cleanup_registerCache( cache_path )
    end
end

--- Writes the data to the cache under its SHA-256 hash, if it is not there yet.
---
--- The menu writes files only with gm_asyncio from a coroutine, other callers can only use files that are already cached.
--- Without gm_asyncio ( and HolyLib ) it writes nothing, see `DATA_WRITABLE`.
---
---@param data string The file data.
---@param extension string The lower case extension, without the dot.
---@param stack_level integer The stack level that errors blame, `1` is the function calling this one.
---@return string file_name The name of the cached file, `{hash}.{extension}`.
local function cacheData( data, extension, stack_level )
    local file_name = SHA256_digest( data, true ) .. "." .. extension

    local cache_path = CACHE_DIRECTORY .. "/" .. file_name
    local created = not vfs_isFile( cache_path )
    if created then
        if not DATA_WRITABLE then
            error( READ_ONLY_ERROR, stack_level + 1 )
        elseif lua_menu and not coroutine_isyieldable() then
            error( MENU_WRITE_ERROR, stack_level + 1 )
        end

        vfs_createDirectory( CACHE_DIRECTORY )
        vfs_writeFile( cache_path, data, true )
    end

    useCachedFile( cache_path, created )
    return file_name
end

--- Returns the engine path of a cached file, `.vtf` files without the extension.
---
---@param file_name string The name of the cached file.
---@param extension string The lower case extension, without the dot.
---@return string engine_path
local function getCachePath( file_name, extension )
    if extension == "vtf" then
        return CACHE_ENGINE_DIRECTORY .. "/" .. string_sub( file_name, 1, -5 )
    end

    return CACHE_ENGINE_DIRECTORY .. "/" .. file_name
end

--- [SHARED AND MENU]
---
--- Writes image or texture data to the cache under its SHA-256 hash and returns its engine path, relative to `materials/`.
---
--- The same data always gets the same path, so the engine reuses the texture it already loaded.
---
--- The menu writes only from a coroutine and with gm_asyncio: elsewhere it raises an error unless the data is already cached.
---
---@param data string The file data.
---@param extension string The lower case extension, without the dot.
---@param stack_level integer? The stack level of the caller, `1` (default) is the function calling this one, errors blame it.
---@return string engine_path The engine path, `.vtf` files without the extension.
function dreamwork_engine.cacheMaterialData( data, extension, stack_level )
    return getCachePath( cacheData( data, extension, (stack_level or 1) + 1 ), extension )
end

--- [SHARED AND MENU]
---
--- Writes image or texture data to a fixed cache path of a name and returns its engine path, relative to `materials/`.
---
--- Writing the same name again replaces the file, reload loaded textures of it with `ITexture:Download`.
---
--- The menu writes only from a coroutine and with gm_asyncio, it raises an error elsewhere.
---
---@param name string The lower case name, `/` separates directories.
---@param data string The file data.
---@param extension string The lower case extension, without the dot.
---@param stack_level integer? The stack level of the caller, `1` (default) is the function calling this one, errors blame it.
---@return string engine_path The engine path, `.vtf` files without the extension.
function dreamwork_engine.writeMaterialFile( name, data, extension, stack_level )
    if not DATA_WRITABLE then
        error( READ_ONLY_ERROR, (stack_level or 1) + 1 )
    elseif lua_menu and not coroutine_isyieldable() then
        error( MENU_WRITE_ERROR, (stack_level or 1) + 1 )
    end

    local file_name = "named/" .. name .. "." .. extension
    local cache_path = CACHE_DIRECTORY .. "/" .. file_name

    local created = not vfs_isFile( cache_path )
    if created then
        vfs_createDirectory( string_match( cache_path, "^(.*)/[^/]*$" ) )
    end

    vfs_writeFile( cache_path, data, true )
    useCachedFile( cache_path, created )

    return getCachePath( file_name, extension )
end

--- Search paths whose `materials/` directory is the one of the engine.
---
---@type table<string, boolean>
local material_search_paths = {
    GAME = true,
    MOD = true
}

--- [SHARED AND MENU]
---
--- Returns the engine path of a file of the virtual file system, relative to `materials/`,
--- for `Material` and `IMaterial:SetTexture`.
---
--- Files in `materials/` of `GAME` / `MOD` and files of `DATA` are used where they are, other files ( memory files
--- of packages, other directories and search paths ) are copied to `/garrysmod/data/dreamwork/cache/materials` under their SHA-256 hash.
---
--- `.vtf` files are returned without the extension, as texture names.
---
---@param file_path string The absolute path to the file.
---@param stack_level integer? The stack level of the caller, `1` (default) is the function calling this one, errors blame it.
---@return string engine_path The engine path.
---@return string extension The lower case extension of the file, without the dot.
---@nodiscard
function dreamwork_engine.resolveMaterialFile( file_path, stack_level )
    stack_level = (stack_level or 1) + 1

    local info = vfs_getInfo( file_path )
    if info == nil or not vfs_isFile( file_path ) then
        error( string_format( "file '%s' does not exist", file_path ), stack_level )
    end

    ---@cast info dreamwork.vfs.Info

    local extension = string_lower( path_getExtension( file_path, false ) )
    local is_texture = extension == "vtf"

    ---@type string | nil
    local engine_path

    local relative_path = info.relative_path or ""
    local search_path = info.search_path

    if search_path == "DATA" then
        engine_path = "../data/" .. relative_path
    elseif material_search_paths[ search_path or "" ] and string_sub( relative_path, 1, 10 ) == "materials/" then
        engine_path = string_sub( relative_path, 11 )
    end

    if engine_path ~= nil then
        if is_texture then
            engine_path = string_sub( engine_path, 1, -5 )
        end

        return engine_path, extension
    end

    return getCachePath( cacheData( vfs_readFile( file_path, true, stack_level ), extension, stack_level ), extension ), extension
end

--- Returns the extension of image or texture data by its signature: `png`, `jpg` or `vtf`, GIF images are loaded as `png`.
---
---@param data string
---@return string | nil extension
local function getDataExtension( data )
    local b1, b2, b3, b4 = string_byte( data, 1, 4 )

    if b1 == 0x89 and b2 == 0x50 and b3 == 0x4E and b4 == 0x47 --[[ \x89PNG ]] then
        return "png"
    elseif b1 == 0xFF and b2 == 0xD8 and b3 == 0xFF then
        return "jpg"
    elseif b1 == 0x56 and b2 == 0x54 and b3 == 0x46 and b4 == 0x00 --[[ VTF\0 ]] then
        return "vtf"
    elseif b1 == 0x47 and b2 == 0x49 and b3 == 0x46 and b4 == 0x38 --[[ GIF8 ]] then
        -- the engine loads any image with the `.png` or `.jpg` extension
        return "png"
    end

    return nil
end

--- [SHARED AND MENU]
---
--- Downloads an image or texture and returns its engine path, relative to `materials/`.
---
--- The file is cached in `/garrysmod/data/dreamwork/cache/materials` under the SHA-256 hash of its data,
--- `dreamwork.storage.materials` remembers the cached file of the URL, so cached URLs are loaded without a request.
--- A changed file gets a new path, so the engine does not reuse the material of the old one.
---
--- The type is found by the signature of the data: `.png`, `.jpg` ( and GIF ) and `.vtf` are supported.
---
--- Raises `http.Error` if the request fails, `ValueError` if the data is not an image or texture.
---
---@param url string The URL of the file.
---@param lifetime number? The number of seconds a cached file is used for before it is downloaded again, forever by default.
---@param stack_level integer? The stack level of the caller, `1` (default) is the function calling this one, errors blame it.
---@return string engine_path The engine path, `.vtf` files without the extension.
---@return string extension The extension of the file, without the dot.
---@async
function dreamwork_engine.downloadMaterialFile( url, lifetime, stack_level )
    stack_level = (stack_level or 1) + 1

    local record = storage_materials_read( url )
    if record ~= nil then
        local file_name = record.file_name
        local extension = string_match( file_name, "^%x+%.(%a+)$" )
        if extension ~= nil then
            local cache_path = CACHE_DIRECTORY .. "/" .. file_name
            if vfs_isFile( cache_path ) and (lifetime == nil or time_now( "ms", false ) - record.timestamp < lifetime * 1000) then
                useCachedFile( cache_path, false )
                return getCachePath( file_name, extension ), extension
            end
        end
    end

    local response = http_get( url ):await()

    local status = response.status
    if status < 200 or status > 299 then
        error( http_Error( status, url ), stack_level )
    end

    local data = response.body

    local extension = getDataExtension( data )
    if extension == nil then
        error( ValueError( url, string_format( "'%s' is not a .png, .jpg or .vtf file", url ) ), stack_level )
    end

    ---@cast extension string

    local file_name = cacheData( data, extension, stack_level )
    storage_materials_write( url, file_name )

    return getCachePath( file_name, extension ), extension
end

--- [SHARED AND MENU]
---
--- Returns the root directory of the file, the part before its first `materials/` directory.
---
--- ```lua
--- dreamwork.engine.getMaterialRoot( "/packages/a/b@1.0.0/materials/b/icon.vmt" ) -- "/packages/a/b@1.0.0"
--- ```
---
---@param file_path string The absolute path to the file.
---@return string | nil root The root directory, `nil` if the file is not inside of a `materials` directory.
---@nodiscard
function dreamwork_engine.getMaterialRoot( file_path )
    local position = string_find( file_path, "/materials/", 1, true )
    if position == nil then
        return nil
    end

    return string_sub( file_path, 1, position - 1 )
end
