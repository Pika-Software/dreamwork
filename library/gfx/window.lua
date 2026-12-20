---@meta _

---@class dreamwork.engine
local dreamwork_engine = {}

--- [CLIENT AND MENU]
---
--- The game's window library.
---
---@class gfx.window
---@field width number The width of the game's window (in pixels).
---@field height number The height of the game's window (in pixels).
---@field focus boolean `true` if the game's window has focus, `false` otherwise.
gfx.window = {}

--- [CLIENT AND MENU]
---
--- Returns whether the game window is fullscreen.
---
---@return boolean is_on `true` if the game window is fullscreen, `false` if not.
---@nodiscard
function gfx.window.isFullscreen() end
