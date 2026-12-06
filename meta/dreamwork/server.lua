---@meta dreamwork.std.server


--- [MENU]
---
--- The server details table.
---
---@class dreamwork.std.server.ConnectionDetails
---@field name string The server name.
---@field level string The name of the loaded level on the server.
---@field slots integer The maximum number of clients on the server.
---@field gamemode string The name of current server gamemode.
---@field loading_url dreamwork.std.URL The URL that the server specifies to ~~grap your ip~~ show its own loading screen.
---@field client_identifier dreamwork.std.steam.Identifier Current client SteamID as object.


--- [SHARED AND MENU]
---
--- The server information table.
---
---@class dreamwork.std.server.Info
local ServerInfo = {}

--- The server ping in milliseconds.
---
---@type number
ServerInfo.ping = 0

--- The server name.
---
---@type string
ServerInfo.name = "Garry's Mod"

--- The name of the loaded level on the server.
---
--- - BSP: `maps/{name}.bsp`
--- - AI navigation: `maps/{name}.ain`
--- - Navigation Mesh: `maps/{name}.nav`
---
---@type string
ServerInfo.level = "gm_construct"

--- Contains the version number of GMod.
---
---@type number
ServerInfo.version = 201211

--- The server IPv4 address.
---
---@type integer
ServerInfo.address = 0x7F000001

--- The server port.
---
---@type integer
ServerInfo.port = 27015

--- Two digit country code in the [ISO 3166-1 alpha-2](https://en.wikipedia.org/wiki/ISO_3166-1_alpha-2) standard.
---
--- This value is set on the server by the [sv_location](https://wiki.facepunch.com/gmod/Downloading_a_Dedicated_Server#locationflag) convar.
---
---@type string?
ServerInfo.country = nil

--- Time when you last played on this server, as UNIX timestamp or 0.
---
---@type integer
ServerInfo.last_played_time = 0

--- Whether this server has password or not.
---
--- On the server, this value is set by the console variable `sv_password`.
---
---@type boolean
ServerInfo.has_password = false

--- Is the server signed into an anonymous account?
---
--- The value will be `false` if `+sv_setsteamaccount` is equal to a valid Steam game server token.
---
--- [Steam Game Server Accounts](https://wiki.facepunch.com/gmod/Steam_Game_Server_Accounts)
---
---@type boolean
ServerInfo.is_anonymous = false

--- The number of players on the server.
---
--- This is a total player count including both real people and bots created by the server.
---
---@type number
ServerInfo.client_count = 0

--- The maximum number of players on the server.
---
--- This value can be set at server startup using the console variable [`+maxplayers`](https://developer.valvesoftware.com/wiki/Maxplayers).
---
---@type number
ServerInfo.client_limit = 0

--- The number of bots on the server created by the server itself.
---
---@type number
ServerInfo.client_bots = 0

--- The number of real people (game clients) on the server.
---
---@type number
ServerInfo.client_humans = 0

--- The [gamemode folder](https://wiki.facepunch.com/gmod/Gamemode_Creation#gamemodefolder) name and the [`GM.Folder`](https://wiki.facepunch.com/gmod/Gamemode_Creation#gamemodefoldername) value.
---
--- This applies to Garry's gamemodes, they are different from the gamemodes in dreamwork...
---
---@type string
ServerInfo.gamemode_name = "sandbox"

--- The [`GM.Name`](https://wiki.facepunch.com/gmod/Gamemode_Creation#sharedlua) value.
---
--- This applies to Garry's gamemodes, they are different from the gamemodes in dreamwork...
---
---@type string
ServerInfo.gamemode_title = "Sandbox"

--- The identifier of the gamemode workshop item in the Steam workshop.
---
---@type string?
ServerInfo.gamemode_wsid = nil

--- The [category](https://wiki.facepunch.com/gmod/Gamemode_Creation#gamemodetextfile) of the gamemode, ex. `pvp`, `pve`, `rp` or `roleplay`.
---
---@type string
ServerInfo.gamemode_category = "other"


---@class dreamwork.std.server.QueryClient
---@field name string The name of the player.
---@field score integer The score of the player.
---@field time number The time the player has been connected, in seconds.


--- [MENU]
---
--- Queries the servers for it's information.
---
---@class dreamwork.std.server.QueryData
local QueryData = {}

--- The game directory to get the servers for.
---
---@type string
QueryData.directory = "garrysmod"

--- Type of servers to retrieve.
---
---@type "internet" | "favorite" | "history" | "lan"
QueryData.type = nil

--- Steam application ID to get the servers for
---
---@type number
QueryData.appid = 4000

--- Called when a new server is found and queried.
---
--- Function argument(s):
--- * dreamwork.std.server.Info `info` - The information of the queried server.
---
--- Function return value(s):
--- * boolean `stop` - Return `false` to stop the query.
---
---@type fun( info: dreamwork.std.server.Info ): boolean?
QueryData.server_queried = nil

--- Called if the query has failed, called with the servers IP Address
---
---@type function
QueryData.query_failed = nil

--- Called when the query is finished. No arguments
---
---@type function
QueryData.finished = nil
