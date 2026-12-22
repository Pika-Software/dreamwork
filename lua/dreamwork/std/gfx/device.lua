local dreamwork_engine = dreamwork.engine

local vfs = dreamwork.vfs
local vfs_isFile = vfs.isFile
local vfs_readFile = vfs.readFile


---@class dreamwork.std
local std = dreamwork.std

local debug = std.debug
local debug_fempty = debug.fempty

local string = std.string
local string_sub = string.sub
local string_indexOf = string.indexOf
local string_contains = string.contains
local string_hasPrefix = string.hasPrefix
local string_trimSpaces = string.trimSpaces

local lua = std.lua
local futures = std.futures


--- [SHARED AND MENU]
---
--- Graphics capabilities of the game: shader support, DirectX level and the detected `d3d9.dll` wrappers.
---
--- The values are detected on the client and the menu, the server keeps the defaults.
--- `dgvoodoo`, `dxvk`, `reshade` and `dxvk_version` are filled asynchronously, shortly after startup.
---
---@class dreamwork.std.gfx
---@field pixel_shaders1 boolean `true` if the current settings and the system allow the usage of pixel shaders 1.4, `false` otherwise.
---@field pixel_shaders2 boolean `true` if the current settings and the system allow the usage of pixel shaders 2.0, `false` otherwise.
---@field vertex_shaders boolean `true` if the current settings and the system allow the usage of vertex shaders 1.1, `false` otherwise.
---@field directx number The supported DirectX level, 8 for DX8, 9 for DX9, 10 for DX10, 11 for DX11.
---@field hdr boolean `true` if the current settings and the system allow the usage of HDR, `false` otherwise.
---@field dgvoodoo boolean `true` if `dgVoodoo.conf` is present next to the game executable.
---@field dxvk boolean `true` if the loaded `d3d9.dll` is a DXVK wrapper.
---@field reshade boolean `true` if the loaded `d3d9.dll` embeds ReShade.
---@field dxvk_version string | nil The DXVK version string from `d3d9.dll` (e.g. `"3.2"` or `"2.7.1-509-g1676dcaf342a9b1"`), `nil` if DXVK is not present or the version marker is missing.
local gfx = std.gfx

gfx.pixel_shaders1 = gfx.pixel_shaders1 or false
gfx.pixel_shaders2 = gfx.pixel_shaders2 or false
gfx.vertex_shaders = gfx.vertex_shaders or false
gfx.directx = gfx.directx or 0
gfx.hdr = gfx.hdr or false
gfx.dgvoodoo = gfx.dgvoodoo or false
gfx.dxvk = gfx.dxvk or false
gfx.reshade = gfx.reshade or false

if lua.client or lua.menu then

    ---@type garrysmod.render
    local glua_render = dreamwork_engine.requireLibrary( "render" )

    gfx.pixel_shaders1 = (glua_render.SupportsPixelShaders_1_4 or debug_fempty)() == true
    gfx.pixel_shaders2 = (glua_render.SupportsPixelShaders_2_0 or debug_fempty)() == true
    gfx.vertex_shaders = (glua_render.SupportsVertexShaders_2_0 or debug_fempty)() == true

    do

        local directx_version = ((glua_render.GetDXLevel or debug_fempty)() or 80) * 0.1
        gfx.directx = directx_version
        gfx.hdr = directx_version >= 8

    end

    do

        local executable_prefixes = {
            "/bin/" .. std.os.name .. "/",
            "/bin/"
        }

        ---@param name string
        ---@return string | nil
        local function find_executable_file( name )
            for i = 1, #executable_prefixes do
                local path = executable_prefixes[ i ] .. name
                if vfs_isFile( path ) then
                    return path
                end
            end
        end

        ---@async
        futures.run( function()
            gfx.dgvoodoo = find_executable_file( "dgVoodoo.conf" ) ~= nil

            ---@type string
            local d3d9 = ""

            local d3d9_path = find_executable_file( "d3d9.dll" )
            if d3d9_path ~= nil then
                d3d9 = vfs_readFile( d3d9_path )
            end

            gfx.reshade = string_contains( d3d9, "reshade" )

            ---@type string | nil
            local dxvk_version

            local is_dxvk = string_contains( d3d9, "10DxvkDeviceEEEEUlPNS" )
            gfx.dxvk = is_dxvk

            if is_dxvk then
                local marker = "\0DXVK: \0"

                local marker_pos = string_indexOf( d3d9, marker )
                if marker_pos > 0 then
                    local start_pos = marker_pos + #marker
                    local end_pos = string_indexOf( d3d9, "\0", start_pos )
                    if end_pos > 0 then
                        local raw = string_trimSpaces( string_sub( d3d9, start_pos, end_pos - 1 ) )
                        if string_hasPrefix( raw, "v" ) then
                            raw = string_sub( raw, 2 )
                        end

                        -- keep git-describe suffixes from Proton builds (e.g. `2.7.1-509-g…`)
                        dxvk_version = raw
                    end
                end
            end

            gfx.dxvk_version = dxvk_version
        end )

    end

end
