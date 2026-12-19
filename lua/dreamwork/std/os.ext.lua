local std = dreamwork.std

local jit = std.jit
local string = std.string

---@class dreamwork.std.os
---@field osx boolean `true` if the game is running on OSX.
---@field linux boolean `true` if the game is running on Linux.
---@field windows boolean `true` if the game is running on Windows.
---@field x64 boolean `true` if the game is running on 64-bit architecture.
---@field x32 boolean `true` if the game is running on 32-bit architecture.
---@field name "osx64" | "osx" | "linux64" | "linux" | "win64" | "win32" The short name of the currently running system with architecture.
local os = std.os


local jit_os = string.lower( jit.os )

os.osx = jit_os == "osx"

local is_linux = jit_os == "linux"
os.linux = is_linux

local is_windows = jit_os == "windows"
os.windows = is_windows

local is_x64 = string.match( jit.arch, "64" ) ~= nil
os.x64 = is_x64

local is_x32 = not is_x64
os.x32 = is_x32

os.name = ({ "osx64", "osx", "linux64", "linux", "win64", "win32" })[ (is_windows and 4 or 0) + (is_linux and 2 or 0) + (is_x32 and 1 or 0) + 1 ]
