---@meta _

---@class oslib
---@field osx boolean `true` if the game is running on OSX.
---@field linux boolean `true` if the game is running on Linux.
---@field windows boolean `true` if the game is running on Windows.
---@field x64 boolean `true` if the game is running on 64-bit architecture.
---@field x32 boolean `true` if the game is running on 32-bit architecture.
---@field name "osx64" | "osx" | "linux64" | "linux" | "win64" | "win32" The short name of the currently running system with architecture.
os = {}
