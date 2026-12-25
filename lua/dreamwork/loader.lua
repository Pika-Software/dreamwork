if dreamwork == nil then

    --- [SHARED AND MENU]
    ---
    --- Dreamwork global table: a cross-realm Lua runtime (standard library) and package manager.
    ---
    --- - `std` is the standard library (types, codecs, filesystem, networking).
    --- - `engine` is the link to the host game: entities, hooks, console, timers, networking.
    ---
    --- Framework files are pulled in with `dreamwork.load`; packages sit on top of that.
    ---
    ---@class dreamwork
    ---@field Version string Framework version in semver format (e.g., `"0.1.0"`).
    ---@field Prefix string Framework name and version joined by `@`, used in logs and identifiers (e.g., `"dreamwork@0.1.0"`).
    ---@field License string SPDX license id of the framework (`"GPL-3.0"`).
    ---@field DevTeam string Team that maintains the framework (`"Pika Software"`).
    ---@field Copyright string Copyright line built from `Prefix`, the current year, `DevTeam`, and `License`.
    ---@field InitTime number `getUpTime()` captured when the runtime finishes starting, in seconds.
    ---@field std dreamwork.std Standard library: the Lua runtime environment (types, utilities, filesystem, etc.).
    ---@field engine dreamwork.engine Engine linking interface: glue between the framework and the host engine's native API.
    ---@field DEBUG boolean `true` if the `developer` console variable is not `0`, kept in sync with it. Internal, packages use `#if DEBUG`.
    dreamwork = {
        Version = "0.1.0",
        License = "GPL-3.0",
        DevTeam = "Pika Software",
    }

    dreamwork.Prefix = "dreamwork@" .. dreamwork.Version

end

dreamwork.DEBUG = dreamwork.DEBUG ~= false

---@class dreamwork.std
---@field _G dreamwork.std
---@field _R table The registry of Lua.
---@field null dreamwork.std.null A sentinel symbol that represents an explicit "no value", compare it by identity.
local std = dreamwork.std or {}
dreamwork.std = std
std._G = std

--- [SHARED AND MENU]
---
--- Checksum algorithms: `CRC8`, `CRC16`, `CRC32`, `Adler32`, `Fletcher16`, `Fletcher32`.
---
---@class dreamwork.std.checksum
std.checksum = std.checksum or {}

--- [SHARED AND MENU]
---
--- Compression algorithms (`deflate`, `zlib`, `gzip`, `lz4`, `lzma`, `lzw`) and archive formats (`Zip`, `Tar`, `GMA`).
---
---@class dreamwork.std.compress
std.compress = std.compress or {}

--- [SHARED AND MENU]
---
--- Text and data encodings: base16/32/64, percent, punycode, UTF-16/32, unicode, VDF, protobuf, XML and HTML.
---
---@class dreamwork.std.codec
std.codec = std.codec or {}

--- [SHARED AND MENU]
---
--- Source engine file formats: models (`MDL`, `VVD`, `VTX`, `PHY`, `ANI`), textures (`VTF`), materials (`VMT`) and shaders (`VCS`).
---
---@class dreamwork.std.source
std.source = std.source or {}

--- [SHARED AND MENU]
---
--- Geometry: meshes, paths, skeletons and animation clips.
---
---@class dreamwork.std.geometry
std.geometry = std.geometry or {}

--- [SHARED AND MENU]
---
--- Graphics objects: textures, materials, shaders, fonts, canvases, models and the game window.
---
---@class dreamwork.std.gfx
std.gfx = std.gfx or {}

--- [SHARED AND MENU]
---
--- Web runtimes: `web.Client` (Chromium panel) and `web.Assembly`.
---
---@class dreamwork.std.web
std.web = std.web or {}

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
---@class dreamwork.std.net
std.net = std.net or {}

---@class dreamwork.std.http
std.http = std.http or {}

---@class dreamwork.std.dns
std.dns = std.dns or {}

---@class dreamwork.std.steam
std.steam = std.steam or {}

---@class dreamwork.std.game
std.game = std.game or {}
std.game.version = VERSION or 0
std.game.branch = BRANCH or "unknown"

---@class dreamwork.std.lua
std.lua = std.lua or {}

local LUA_MENU = MENU_DLL == true
std.lua.menu = LUA_MENU

local LUA_CLIENT = CLIENT == true and not LUA_MENU
std.lua.client = LUA_CLIENT

local LUA_SERVER = SERVER == true and not LUA_MENU
std.lua.server = LUA_SERVER

if LUA_SERVER then
    std.lua.realm = "server"
elseif LUA_CLIENT then
    std.lua.realm = "client"
elseif LUA_MENU then
    std.lua.realm = "menu"
else
    std.lua.realm = "unknown"
end

--- [SHARED AND MENU]
---
--- Small util function for internal console variables.
---
---@param name string
---@return string full_name
function dreamwork.selectVariableName( name )
    if LUA_MENU then
        return "dreamwork_menu_" .. name
    end

    return "dreamwork_" .. name
end

local error = error

do

    ---@type fun( lua_path: string ): ...
    local include = include

    ---@type fun( lua_path: string ): ...
    local dofile = dofile

    ---@type fun( lua_path: string )
    local send_file

    if LUA_SERVER then
        send_file = AddCSLuaFile
    end

    if include == nil and dofile == nil then
        error( "`dofile` not found, dreamwork cannot be loaded!" )
    end

    --- [SHARED AND MENU]
    ---
    --- Loads a Lua file of the framework.
    ---
    ---@param relative_path string Path to the file including the leading `lua/` folder (e.g., `"lua/dreamwork/std/raw.lua"`), which is stripped for `include` and `AddCSLuaFile`.
    ---@param skip_client boolean? If `true`, the file is also marked to be sent to clients (server only).
    ---@param skip_include boolean? If `true`, the file is not executed, only (optionally) sent to clients.
    ---@return any ... Values returned by the loaded file, nothing if `skip_include` is set.
    function dreamwork.load( relative_path, skip_client, skip_include )
        if LUA_SERVER then
            if not skip_client and send_file ~= nil then
                send_file( "dreamwork/" .. relative_path )
            end
        end

        if skip_include then return end

        if include == nil then
            return dofile( "lua/dreamwork/" .. relative_path )
        end

        return include( "dreamwork/" .. relative_path )
    end

end

local dreamwork_load = dreamwork.load
dreamwork_load( "loader.lua", false, true )

std.getmetatable = getmetatable
std.setmetatable = setmetatable

std.xpcall = xpcall
std.pcall = pcall

local pcall = std.pcall

-- raw data library
dreamwork_load( "std/raw.lua" )

---@class dreamwork.std.raw
local raw = std.raw
local raw_get = raw.get
local raw_tonumber = raw.tonumber

-- Modules loaded before std/types/error.lua capture this forwarder.
--- [SHARED AND MENU]
---
--- Throws an error with the specified message and level.
---
---@param value any? The error value to throw.
---@param stack_level integer? The stack level to throw the error.
function std.error( value, stack_level )
    return error( value, stack_level )
end

-- debug library
dreamwork_load( "std/debug.lua" )

---@class dreamwork.std.debug
local debug = std.debug

local raw_type = raw.type

-- garbage collector
dreamwork_load( "std/gc.lua" )

local gc = std.gc
local startup_memory = gc.getMemory()

dreamwork_load( "std/base.compat.lua" )

-- jit library
dreamwork_load( "std/jit.lua" )

local jit = std.jit

---@class dreamwork.std.jit.ffi
local ffi = jit.ffi

dreamwork_load( "std/base.lua" )
dreamwork_load( "std/iterators.lua" )

-- math library
dreamwork_load( "std/math/init.lua" )
dreamwork_load( "std/math/bezier.lua" )
-- dreamwork_load( "std/math/ik.lua" )

---@class dreamwork.std.math
local math = std.math

--- [SHARED AND MENU]
---
--- The global environment table (outside of DreamWork).
---
---@type _G
dreamwork.global = std.getfenv( 1 )

dreamwork_load( "std/os.lua" )

---@class dreamwork.std.os
local os = std.os

--- [SHARED AND MENU]
---
--- Returns a highly accurate amount of seconds since Lua/Engine started.
---
---@type fun(): number
dreamwork.getUpTime = SysTime or os.clock

local dreamwork_getUpTime = dreamwork.getUpTime
dreamwork.InitTime = dreamwork_getUpTime()

dreamwork_load( "modules/detour.lua" )
dreamwork_load( "std/table.lua" )

dreamwork_load( "std/vararg.lua" )

---@class dreamwork.std.table
local table = std.table
local table_concat = table.concat

dreamwork_load( "std/ascii/init.lua" )

dreamwork_load( "std/string.lua" )
dreamwork_load( "std/coroutine.lua" )

---@class dreamwork.std.string
local string = std.string
local string_sub = string.sub
local string_match = string.match
local string_format = string.format

dreamwork.Copyright = string_format( "%s - Copyright (c) 2023-%s %s. Licensed under %s.", dreamwork.Prefix, os.date( "!%Y" ), dreamwork.DevTeam, dreamwork.License )

std.lua.version = raw_tonumber( string_match( _VERSION or "0", "Lua ([%d.]+)" ) or 0, 10 ) or 0

dreamwork_load( "std/hash.lua" )

dreamwork_load( "std/types/symbol.lua" )

dreamwork_load( "std/os.ext.lua" )

dreamwork_load( "std/types/primitives.lua" )

dreamwork_load( "modules/engine.lua" )
local dreamwork_engine = dreamwork.engine

-- class library
dreamwork_load( "std/class.lua" )

dreamwork_load( "std/class.ext.lua" )

dreamwork_load( "std/types/stack.lua" )
dreamwork_load( "std/types/queue.lua" )
dreamwork_load( "std/types/node.lua" )

dreamwork_load( "std/raw.ext.lua" )
dreamwork_load( "std/bit.lua" )

dreamwork_load( "std/codec/bitpack.lua" )
dreamwork_load( "std/codec/bytepack.lua" )

dreamwork_load( "std/string.ext.lua" )
dreamwork_load( "std/table.ext.lua" )

dreamwork_load( "std/types/version.lua" )

dreamwork_load( "std/checksum/types/crc.lua" )
dreamwork_load( "std/checksum/types/adler.lua" )
dreamwork_load( "std/checksum/types/fletcher.lua" )

dreamwork_load( "std/codec/base16.lua" )
dreamwork_load( "std/codec/base32.lua" )
dreamwork_load( "std/codec/base64.lua" )

dreamwork_load( "std/codec/utf8.lua" )
dreamwork_load( "std/codec/utf16.lua" )
dreamwork_load( "std/codec/utf32.lua" )

dreamwork_load( "std/codec/unicode.lua" )
dreamwork_load( "std/codec/percent.lua" )
dreamwork_load( "std/codec/punycode.lua" )

dreamwork_load( "modules/exceptions.lua" )
dreamwork_load( "modules/engine/mounts.lua" )

dreamwork_load( "std/represent.lua" )
dreamwork_load( "std/path.lua" )
dreamwork_load( "std/gfx/color.lua" )

dreamwork_load( "std/math/types/vector2.lua" )
dreamwork_load( "std/math/types/vector3.lua" )
dreamwork_load( "std/math/types/vector4.lua" )
dreamwork_load( "std/math/types/matrix3.lua" )

dreamwork_load( "std/math/types/quaternion.lua" )
dreamwork_load( "std/math/types/vmatrix.lua" )
dreamwork_load( "std/math/types/angle3.lua" )

dreamwork_load( "std/math/types/aabb2.lua" )
dreamwork_load( "std/math/types/aabb3.lua" )
-- dreamwork_load( "std/math/types/bounding_circle.lua" )
-- dreamwork_load( "std/math/types/bounding_sphere.lua" )
-- dreamwork_load( "std/math/types/procedural.lua" )

dreamwork_load( "modules/engine/proxies.lua" )

dreamwork_load( "modules/engine/console.lua" )

if os.exit == nil then

    local engine_console = dreamwork_engine.console

    --- [SHARED AND MENU]
    ---
    --- Calls the ISO C function exit to terminate the host program.
    ---
    function os.exit()
        engine_console.commandRun( "_restart" )
    end

end

---@class dreamwork.std.color
local color_lib = std.color
local color_scheme = color_lib.Scheme

do

    local string_hasPrefix = string.hasPrefix

    --- [SHARED AND MENU]
    ---
    --- Returns the value of the key in a table.
    ---
    ---@param tbl table The table.
    ---@param key any The key.
    ---@return any
    ---@nodiscard
    function raw.index( tbl, key )
        if raw_type( key ) == "string" then
            ---@cast key string
            if string_hasPrefix( key, "__" ) then
                return nil
            end
        end

        return raw_get( tbl, key )
    end

end

dreamwork_load( "std/math/types/big_integer.lua" )
dreamwork_load( "std/math/types/big_fixed.lua" )

dreamwork_load( "std/time.lua" )

local time = std.time

if math.randomseed == 0 then
    math.randomseed = time.now( "ms", false )
end

dreamwork_load( "std/coroutine.ext.lua" )
dreamwork_load( "std/jit.ext.lua" )

dreamwork_load( "std/types/error.lua" )
error = std.error

dreamwork_load( "std/net/ipv4.lua" )
dreamwork_load( "std/net/ipv6.lua" )

dreamwork_load( "std/unit.lua" )
dreamwork_load( "modules/engine/utils.lua" )

dreamwork_load( "std/codec/pack.lua" )

dreamwork_load( "std/codec/types/binary_reader.lua" )
dreamwork_load( "std/codec/types/binary_writer.lua" )

dreamwork_load( "std/validate.lua" )

dreamwork_load( "std/print.lua" )

dreamwork_load( "modules/sandbox.lua" )
dreamwork_load( "modules/engine/timer.lua" )

dreamwork_load( "std/timers.lua" )

-- futures library
dreamwork_load( "std/futures.lua" )

dreamwork_load( "std/codec/json.lua" )
dreamwork_load( "std/codec/yaml.lua" )
dreamwork_load( "std/codec/toml.lua" )
dreamwork_load( "std/codec/vdf.lua" )

dreamwork_load( "std/i18n/fluent.lua" )

dreamwork_load( "std/codec/xml.lua" )
dreamwork_load( "std/codec/html.lua" )

dreamwork_load( "std/types/url.lua" )

--- [SHARED AND MENU]
---
--- A collection of cryptographic utilities.
---
---@class dreamwork.std.crypto
std.crypto = std.crypto or {}

dreamwork_load( "std/crypto/types/md5.lua" )
dreamwork_load( "std/crypto/types/sha1.lua" )
dreamwork_load( "std/crypto/types/sha256.lua" )
dreamwork_load( "std/crypto/types/sha512.lua" )
dreamwork_load( "std/crypto/types/sha384.lua" )

dreamwork_load( "std/crypto/hmac.lua" )
dreamwork_load( "std/crypto/pbkdf2.lua" )
dreamwork_load( "std/crypto/hkdf.lua" )

dreamwork_load( "std/crypto/chacha20.lua" )
dreamwork_load( "std/crypto/random.lua" )

dreamwork_load( "std/uuid.lua" )

dreamwork_load( "std/compress/lzw.lua" )
dreamwork_load( "std/compress/lz4.lua" )
dreamwork_load( "std/compress/deflate.lua" )
dreamwork_load( "std/compress/zlib.lua" )
dreamwork_load( "std/compress/gzip.lua" )
dreamwork_load( "std/compress/lzma.lua" )

--- [SHARED AND MENU]
---
--- Lua 5.1 / LuaJIT code library: lexer, parser and generator.
---
---@class dreamwork.std.lua
---@field version number The version of the Lua interpreter, e.g. `5.1`.
---@field realm "server" | "client" | "menu" | "unknown" The realm the code is running on.
---@field server boolean `true` if code is running on the server, `false` otherwise.
---@field client boolean `true` if code is running on the client, `false` otherwise.
---@field menu boolean `true` if code is running on the menu, `false` otherwise.
std.lua = std.lua or {}

dreamwork_load( "std/lua/lexer.lua" )
dreamwork_load( "std/lua/parser.lua" )
dreamwork_load( "std/lua/generator.lua" )

dreamwork_load( "std/types/mixin.lua" )
dreamwork_load( "std/types/hook.lua" )
dreamwork_load( "std/types/event.lua" )
dreamwork_load( "std/types/emitter.lua" )
dreamwork_load( "std/types/timer.lua" )

dreamwork_load( "std/io/console.lua" )

local console = std.console

local logger = console.Logger( {
    color = color_scheme.dreamwork_main,
    title = string.gsub( string.lower( dreamwork.DevTeam ), "[^%w]", "-" ) .. "/" .. dreamwork.Prefix,
    interpolation = false
} )

dreamwork.Logger = logger

dreamwork_load( "std/db/sqlite.lua" )
dreamwork_load( "modules/storage.lua" )

dreamwork_load( "std/io/types/variable.lua" )

do

    local developer = console.Variable.get( "developer", "integer" )

    developer:attach( function( _, value )
        dreamwork.DEBUG = value ~= 0
    end )

    dreamwork.DEBUG = developer.value ~= 0

end

dreamwork_load( "std/server/init.lua" )
dreamwork_load( "std/ascii/art.lua" )

-- Welcome message
do

    ---@type table<string, string>
    local variables = {}

    local cvar = console.Variable.get( LUA_SERVER and "hostname" or "name", "string" )
    if cvar ~= nil then
        local value = cvar.value
        if not string.isEmpty( value ) and value ~= "unnamed" then
            variables.username = value
        end
    end

    if variables.username == nil then
        variables.username = dreamwork.DEBUG and "develoer" or "stranger"
    end

    ---@type string[]
    local splashes = {
        "We'll Sandblast these walls and paint them again ♪",
        ";fix these broken wings, then show me how to fly ♪",
        "And I feel like I could spread my wings and fly ♪",
        "They'll wait for me to fall under the pressure ♪",
        "nf2ca53pnz2caytfebzw6idfmfzxsidun4qho2lo * 0.5",
        "eW91dHViZS5jb20vd2F0Y2g/dj1kUXc0dzlXZ1hjUQ==",
        "Woah-oh-oh, tell me where you wanna go ♪",
        "Let's write our names here in the sky ♪",
        "We will have a great Future together.",
        "Millions of pieces without a tether ♪",
        "It always seems time is on the side ♪",
        "Why are we always looking for more ♪",
        "Never forget to finish your Task's!",
        "They'll wait for me to give it up ♪",
        "This distance is getting shorter...",
        "I don't care who I'm meant to be ♪",
        "Flip through the pages of reality ♪",
        "Take it in and breathe the light ♪",
        "T2gsIHlvdSdyZSBhIHNtYXJ0IG9uZS4=",
        "I'm tired of these darker days ♪",
        "You my light in the darkness ♪",
        "...shooting star in the sky ♪",
        "As we build it once agai1n ♪",
        "I'm turning the lights on ♪",
        "Big Brother is watching you",
        "Don't worry, {username} :>",
        "I'm calling out for help ♪",
        "I'll make you a promise.",
        "Flying over rooftops...",
        "Dream + Framework = <3",
        "We need more packages!",
        "You my reason to try ♪",
        "Pew-pew-pew-pew-pew! ♪",
        "I'm watching you o///o",
        "Do you feel it too?",
        "Play SOMA sometime;",
        "Where's fireworks!?",
        "Let the sun arise ♪",
        "so sHow me heAVEn ♪",
        "Looking For More ♪",
        "Dreams get bigger!",
        "Hello, {username}!",
        "Faster than ever.",
        "Love Wins Again ♪",
        "Made with love <3",
        "Thin Distance ♪",
        "I burn my sky ♪",
        "Blazing fast ☄",
        "Ancient Tech ♪",
        "Here For You ♪",
        "Good Enough ♪",
        "Manifest It ♪",
        "MAKE A MOVE ♪",
        "Unrequited ♪",
        "v" .. dreamwork.Version,
        "Hello World!",
        "all_the_same",
        "Star Glide ♪",
        "Once Again ♪",
        "Without Us ♪",
        "Data Loss ♪",
        "Sandblast ♪",
        "Now on LLS!",
        "Light Up ♪",
        "Majesty ♪",
        "Eat Me ♪",
        "FLY ♪",
        "𓆤"
    }

    local splash_count = #splashes + 1
    splashes[ splash_count ] = "Wow, there are over " .. (splash_count - 1) .. " splashes here!"

    local star = color_scheme.starlight
    local moon = color_scheme.moonlight
    local title = color_scheme.dreamwork_main
    local splash_color = color_scheme.light_gray
    local frame = color_scheme.dark_gray
    local label = color_scheme.dreamwork_main
    local value = color_scheme.light_gray
    local bullet = color_scheme.dreamwork_debug

    local sky = { { 1, star } }
    local row_map = { { 1, frame }, { 3, bullet }, { 5, label }, { 16, value }, { 57, frame } }
    local row_star_map = { { 1, frame }, { 3, bullet }, { 5, label }, { 16, value }, { 57, frame }, { 59, star } }
    local top_map = { { 1, frame }, { 58, star } }
    local rule_map = { { 1, frame } }

    local string_interpolate = string.interpolate
    local unicode_pad = std.codec.unicode.pad

    local splash = string_interpolate( splashes[ math.random( 1, splash_count ) ], variables )

    local lines = {
        "               /          .      +           /                                    ",
        "          .   *                             /  '           '     .                ",
        "   .             .             '           /           *                `         ",
        "                     +                    *        *                         .    ",
        "     '              /                                 _|_     '    *              ",
        "           ,       +            .            .         |              +     |     ",
        "            '       \\            \\                       .     '          --o--   ",
        "  `      * .         +            \\          ,                         '    |     ",
        "             ____                  \\        __        __            __            ",
        "    .       / __ \\ ____ __   __ __  __ ____\\  \\      /  /___  _____/ /__ ` .     .",
        "   /   .   / / / / __// _ \\ /  _` || '_ ` _ \\  \\ __ /  / _  \\/ ___/ //_/  `     / ",
        "  /   /   / /_/ / /  /  __//  (_) || | | | | \\  V  V  / (_) / /  / ,<\\         /  ",
        " *   *   /_____/_/   \\ ___|\\ __/__||_| |_| |_|\\ _/\\_/ \\ ___/_/  /_/|_|        /   ",
        "  ,                 .      +              \\                 '                *    ",
        "       +         \\  %s `",
        "  .               \\              *           \\               *              ,     ",
        "     .-.    `      *                          *        |         '                ",
        "      ) )               *     '                      --o--         ,   +          ",
        "     '-´                           *                   |                          ",
        "         '        +           *           *   '               +                   ",
        ""
    }

    local maps = {
        sky, sky, sky, sky, sky, sky, sky, sky,

        -- title
        { { 1, star }, { 14, title }, { 18, star }, { 45, title }, { 47, star }, { 55, title }, { 57, star }, { 69, title }, { 71, star } },
        { { 1, star }, { 13, title }, { 78, star } },
        { { 1, star }, { 12, title }, { 77, star } },
        { { 1, star }, { 11, title }, { 80, star } },
        { { 1, star }, { 10, title }, { 79, star } },
        sky,

        -- splash
        { { 1, star }, { 21, splash_color }, { 72, star } },
        sky,

        -- moon
        { { 1, star }, { 6, moon },          { 9, star } },
        { { 1, star }, { 7, moon },          { 10, star } },
        { { 1, star }, { 6, moon },          { 9, star } },
        sky,

        -- empty
        sky
    }

    local box_lines = std.ascii.art.keyValues( {
        {
            { "GitHub",  "https://github.com/Pika-Software" },
            { "Discord", "https://discord.gg/Gzak99XGvv" },
            { "Website", "https://p1ka.eu" },
            { "DevTeam", dreamwork.DevTeam },
            { "License", dreamwork.License }
        },
        {
            { "JIT",      jit.version .. " (" .. (jit.status() and "on" or "off") .. ")" },
            { "Lua",      string_format( "%.1f (%s)", std.lua.version, std.lua.realm ) },
            { "Game",     string_format( "%d (%s)", std.game.version, std.game.branch ) },
            { "Platform", string_format( "%s %s", jit.os, jit.arch ) }
        }
    } )

    do

        local first_row = true

        for i = 1, #box_lines do
            local item = box_lines[ i ]
            local line = item.text
            local map = rule_map

            if item.kind == "top" then
                line = line .. " ` ."
                map = top_map
            elseif item.kind == "text" then
                if first_row then
                    line = line .. " `"
                    map = row_star_map
                    first_row = false
                else
                    map = row_map
                end
            end

            lines[ #lines + 1 ] = line
            maps[ #maps + 1 ] = map
        end

    end

    for i = 1, #lines, 1 do
        lines[ i ] = unicode_pad( string_format( lines[ i ], unicode_pad( splash, 50, true, true ) ), 82, false, true )
    end

    local utf8_charpattern = std.utf8.charpattern
    local string_gmatch = string.gmatch
    local string_find = string.find

    local function color_at( map, column )
        local color = map[ 1 ][ 2 ]

        for i = 2, #map, 1 do
            if map[ i ][ 1 ] > column then
                break
            end

            color = map[ i ][ 2 ]
        end

        return color
    end

    local function write_mapped_line( line, map )
        local color = frame
        local buffer = {}
        local buffer_size = 0
        local column = 0

        for ch in string_gmatch( line, utf8_charpattern ) do
            column = column + 1

            local next_color = color
            if ch ~= " " then
                next_color = color_at( map, column )
            end

            if next_color ~= color then
                if buffer_size ~= 0 then
                    console.write( color, table_concat( buffer, "", 1, buffer_size ) )
                    buffer_size = 0
                end

                color = next_color
            end

            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = ch
        end

        if buffer_size ~= 0 then
            console.write( color, table_concat( buffer, "", 1, buffer_size ) )
        end
    end

    console.write( "\n" )

    local welcome_art = table_concat( lines, "\n", 1 )
    local line_index = 1
    local position = 1

    while position <= (#welcome_art + 1) do
        local ending = string_find( welcome_art, "\n", position, true ) or (#welcome_art + 1)

        write_mapped_line(
            string_sub( welcome_art, position, ending - 1 ),
            maps[ line_index ] or sky
        )

        console.write( "\n" )

        line_index = line_index + 1
        position = ending + 1
    end

    console.write( "\n" )

end

if ffi ~= nil then
    if not ffi.sandboxed then
        logger:warn( "FFI is in unsafe mode, raw memory access is enabled and FFI fast paths are used." )
    elseif ffi.string ~= nil then
        logger:warn( "FFI is in safe mode (sandboxed), `ffi.C` and `ffi.load` are disabled, raw memory functions are emulated with `string.buffer`." )
    else
        logger:warn( "FFI is in safe mode (sandboxed), raw memory access is disabled and FFI fast paths fall back to pure Lua." )
    end
end

dreamwork.storage.init()

dreamwork_load( "modules/vfs.lua" )
dreamwork_load( "std/io/fs.lua" )

dreamwork_load( "modules/cleanup.lua" )
dreamwork_load( "std/codec/protobuf.lua" )

local vfs = dreamwork.vfs

dreamwork_load( "modules/sigil.lua" )

do

    local HolyLib = HolyLib

    if HolyLib ~= nil and raw_type( HolyLib.GetRegistry ) == "function" then
        -- https://github.com/RaphaelIT7/gmod-holylib
        debug.setregistry( HolyLib.GetRegistry() )
        logger:info( "`holylib` was connected, enjoy full access to `debug.getregistry`." )
    elseif std.loadbinary( "getregistry" ) and getregistry ~= nil then
        -- https://github.com/wrefgtzweve/gm_getregistry
        debug.setregistry( (getregistry.Get or debug.getregistry)() )
        logger:info( "`gm_getregistry` was loaded & connected, enjoy full access to `debug.getregistry`." )
    end

end

if LUA_SERVER then

    -- https://github.com/unknown-gd/gmsv_workshop
    -- https://github.com/WilliamVenner/gmsv_workshop
    if std.loadbinary( "workshop" ) then
        logger:info( "`gmsv_workshop` was loaded & connected as server-side Steam Workshop API." )
    else
        logger:warn( "`gmsv_workshop` is missing, `steam.workshop.Item:download` will cause an error on the server." )
    end

    -- https://github.com/WilliamVenner/gmsv_serverstat
    if std.loadbinary( "serverstat" ) then
        logger:info( "`gmsv_serverstat` was loaded & connected as server performance stats API." )
    else
        logger:warn( "`gmsv_serverstat` is missing, server performance stats will be unavailable." )
    end

end

dreamwork_load( "modules/engine/gui.lua", false, LUA_SERVER )
dreamwork_load( "std/gfx/color.ext.lua" )

dreamwork_load( "std/gfx/window.lua", false, LUA_SERVER )
dreamwork_load( "std/gfx/types/viewport_layout.lua", false, LUA_SERVER )
dreamwork_load( "std/gfx/device.lua" )

dreamwork_load( "std/menu/init.lua" )

dreamwork_load( "std/game/types/content.lua" )

dreamwork_load( "std/game/init.lua" )
dreamwork_load( "std/futures.ext.lua" )

dreamwork_load( "modules/engine/network.lua", false, LUA_MENU )
dreamwork_load( "modules/engine/http.lua" )
dreamwork_load( "std/net/http.lua" )
dreamwork_load( "std/net/dns.lua" )

dreamwork_load( "modules/engine/entity.lua", false, LUA_MENU )

dreamwork_load( "std/net/steam.lua" )

dreamwork_load( "std/compress/types/zip.lua" )
dreamwork_load( "std/compress/types/tar.lua" )
dreamwork_load( "std/compress/types/gma.lua" )

dreamwork_load( "std/audio/pcm.lua" )
dreamwork_load( "std/audio/wav.lua" )

dreamwork_load( "std/server/client.lua" )
dreamwork_load( "modules/engine/injection.lua" )

dreamwork_load( "std/web/web_client.lua", false, LUA_SERVER )
dreamwork_load( "std/web/web_assembly.lua" )

dreamwork_load( "std/net/http/stream.lua", false, LUA_SERVER )
dreamwork_load( "std/net/http/event_source.lua", false, LUA_SERVER )

dreamwork_load( "modules/engine/websocket.lua" )
dreamwork_load( "std/net/types/websocket.lua" )

dreamwork_load( "modules/worklets.lua" )

dreamwork_load( "std/net/types/message.lua", false, LUA_MENU )
dreamwork_load( "std/net/types/user_message.lua" )

dreamwork_load( "std/net/types/replica.lua", false, LUA_MENU )
dreamwork_load( "std/net/types/datagram.lua", false, LUA_MENU )

dreamwork_load( "std/i18n/init.lua" )

dreamwork_load( "modules/engine/material.lua" )
dreamwork_load( "modules/engine/matproxy.lua", false, not LUA_CLIENT )

-- dreamwork_load( "std/geometry/types/mesh2d.lua" )
-- dreamwork_load( "std/geometry/types/mesh3d.lua" )
-- dreamwork_load( "std/geometry/types/edit_mesh.lua" )
-- dreamwork_load( "std/geometry/types/path2d.lua" )
-- dreamwork_load( "std/geometry/types/animation_clip.lua" )
-- dreamwork_load( "std/geometry/types/skeleton2d.lua" )
-- dreamwork_load( "std/geometry/types/skeleton3d.lua" )
-- dreamwork_load( "std/geometry/types/animation_player.lua" )

-- dreamwork_load( "std/gfx/types/gradient.lua" )
-- dreamwork_load( "std/gfx/types/canvas.lua" )
-- dreamwork_load( "std/gfx/types/svg.lua" )
-- dreamwork_load( "std/gfx/types/font.lua" )
-- dreamwork_load( "std/gfx/types/glyph_atlas.lua" )
-- dreamwork_load( "std/gfx/types/text_layout.lua" )
-- dreamwork_load( "std/source/vtf.lua" )

-- dreamwork_load( "modules/worklets/procedural.lua" )
-- dreamwork_load( "modules/worklets/texconv.lua" )
-- dreamwork_load( "modules/worklets/shadercompiler.lua" )

-- dreamwork_load( "std/gfx/types/texture.lua", false, LUA_SERVER )

-- dreamwork_load( "std/source/vcs.lua" )
-- dreamwork_load( "std/source/vmt.lua" )

-- dreamwork_load( "std/gfx/types/shader.lua", false, LUA_SERVER )
-- dreamwork_load( "std/gfx/types/material.lua", false, LUA_SERVER )
-- dreamwork_load( "std/gfx/types/text_mesh.lua", false, LUA_SERVER )
-- dreamwork_load( "std/gfx/types/material_proxy.lua", false, not LUA_CLIENT )

-- dreamwork_load( "std/source/mdl.lua" )
-- dreamwork_load( "std/source/vvd.lua" )
-- dreamwork_load( "std/source/vtx.lua" )
-- dreamwork_load( "std/source/phy.lua" )
-- dreamwork_load( "std/source/ani.lua" )
-- dreamwork_load( "std/gfx/types/studio_model.lua" )

-- dreamwork_load( "std/gfx/gfx2d.lua", false, LUA_SERVER )
-- dreamwork_load( "std/gfx/gfx3d.lua", false, LUA_SERVER )

-- MCP bridge: https://github.com/unknown-gd/gm_mcp (`require( "mcp" )` / `gmsv_mcp_*`)
if (LUA_SERVER or LUA_MENU) then
    if std.loadbinary( "mcp" ) then
        dreamwork_load( "modules/mcp.lua" )
        logger:info( "'gm_mcp' was loaded & connected as MCP bridge." )
    end
elseif LUA_CLIENT and vfs.isFile( "/game/lua/dreamwork/modules/mcp.lua" ) and std.net.exists( "dreamwork.mcp" ) then
    dreamwork_load( "modules/mcp.lua" )
end

dreamwork_load( "modules/engine/remote.lua", false, LUA_MENU )
dreamwork_load( "modules/engine/events.lua" )
dreamwork_load( "modules/cli/init.lua" )

do

    ---@type fun( bytecode: string ): function | nil
    local compile_bytecode

    -- https://github.com/unknown-gd/gm_bytecode
    if std.loadbinary( "bytecode" ) and raw_type( load_bytecode ) == "function" then
        logger:info( "'gm_bytecode' was loaded & connected as LuaJIT bytecode compiler." )
        compile_bytecode = load_bytecode
    else

        -- right now is broken in holylib so no bytecode :c

        -- local load = load or loadstring
        -- if load ~= nil and jit.isFFI( load ) then
        --     function compile_bytecode( bytecode )
        --         return load( bytecode, "=(load)", "b" )
        --     end

        --     logger:debug( "Native bytecode compilation is available, skipping custom implementation." )
        -- end

        if compile_bytecode == nil then
            function compile_bytecode()
                return error( "bytecode compilation not available.", 1 )
            end

            logger:warn( "'gm_bytecode' is missing, bytecode compilation not available." )
        end

    end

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
    function std.loadbytecode( bytecode, env )
        local success, result = pcall( compile_bytecode, bytecode )
        if success and raw_type( result ) == "function" then
            ---@cast result function
            setfenv( result, env or getfenv( 2 ) )
            return result
        end

        ---@diagnostic disable-next-line: cast-type-mismatch
        ---@cast result string | nil

        error( result or "unknown error", 2 )
    end

end

do

    local vfs_readFile = vfs.readFile

    local string_isBytecode = string.isBytecode

    local loadbytecode = std.loadbytecode
    local loadstring = std.loadstring

    --- [SHARED AND MENU]
    ---
    --- Loads a file as a lua code chunk in the specified environment
    --- and returns function as a compile result.
    ---
    ---@param file_path string The path to the file to read.
    ---@param env table | nil The environment of compiled function.
    ---@return function fn The compiled function.
    ---@nodiscard
    function std.loadfile( file_path, env )
        local content = vfs_readFile( file_path, false, 2 )

        if env == nil then
            env = getfenv( 2 )
        end

        if string_isBytecode( content, jit.version_byte ) then
            return loadbytecode( content, env )
        end

        return loadstring( content, file_path, env )
    end

end

dreamwork_load( "modules/transport/init.lua", false, LUA_MENU )

dreamwork_load( "modules/loader/init.lua" )
dreamwork_load( "modules/loading.lua", false, not LUA_CLIENT )

local total_memory = gc.getMemory()
logger:info( "Start-up time: %.2f ms, memory used during startup: %.02f MB.", (dreamwork_getUpTime() - dreamwork.InitTime) * 1000, (total_memory - startup_memory) / 1024 )

-- Memory clean-up
time.tick( "ms" )
gc.collect()

local cleanup_memory = gc.getMemory()
logger:info( "Clean-up finished, took %.2f ms, cleaned up %.02f MB of garbage, total memory used by LuaJIT: %.02f MB.", time.tick( "ms" ), (total_memory - cleanup_memory) / 1024, cleanup_memory / 1024 )
