---@meta _

--- [SHARED AND MENU]
---
--- Graphics capabilities of the game: shader support, DirectX level and the detected `d3d9.dll` wrappers.
---
--- The values are detected on the client and the menu, the server keeps the defaults.
--- `dgvoodoo`, `dxvk`, `reshade` and `dxvk_version` are filled asynchronously, shortly after startup.
---
---@class gfx
---@field pixel_shaders1 boolean `true` if the current settings and the system allow the usage of pixel shaders 1.4, `false` otherwise.
---@field pixel_shaders2 boolean `true` if the current settings and the system allow the usage of pixel shaders 2.0, `false` otherwise.
---@field vertex_shaders boolean `true` if the current settings and the system allow the usage of vertex shaders 1.1, `false` otherwise.
---@field directx number The supported DirectX level, 8 for DX8, 9 for DX9, 10 for DX10, 11 for DX11.
---@field hdr boolean `true` if the current settings and the system allow the usage of HDR, `false` otherwise.
---@field dgvoodoo boolean `true` if `dgVoodoo.conf` is present next to the game executable.
---@field dxvk boolean `true` if the loaded `d3d9.dll` is a DXVK wrapper.
---@field reshade boolean `true` if the loaded `d3d9.dll` embeds ReShade.
---@field dxvk_version string | nil The DXVK version string from `d3d9.dll` (e.g. `"3.2"` or `"2.7.1-509-g1676dcaf342a9b1"`), `nil` if DXVK is not present or the version marker is missing.
gfx = {}
