---@meta dreamwork.std.font


--- [SHARED AND MENU]
---
--- A glyph of a `Font`, in font units with the y axis up and the origin on the baseline at the pen position.
---
---@class dreamwork.std.gfx.Font.Glyph
---@field index integer The glyph index.
---@field advance integer How far the pen moves after the glyph.
---@field left_bearing integer The distance from the pen position to the left of the outline.
---@field x_min integer The left of the outline bounds.
---@field y_min integer The bottom of the outline bounds.
---@field x_max integer The right of the outline bounds.
---@field y_max integer The top of the outline bounds.
---@field path dreamwork.std.geometry.Path2D The outline, empty for blank glyphs like the space.
