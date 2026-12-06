local dreamwork_engine = dreamwork.engine
local engine_Player = dreamwork_engine.Player
local engine_requireLibrary = dreamwork_engine.requireLibrary

local engine_client = dreamwork_engine.client
local client_fromEntity = engine_client and engine_client.fromEntity

local detour = dreamwork.detour

local engine_hook = dreamwork_engine.hook
local hook_call = engine_hook.call

local std = dreamwork.std

local raw = std.raw
local raw_pairs = raw.pairs

local debug = std.debug
local debug_fempty = debug.fempty
local debug_getmetatable = debug.getmetatable

local json = std.json
local json_deserialize = json.deserialize

local server = std.server

local Client = std.Client
local Client_getLocal = Client and Client.getLocal

local LUA_SERVER = std.LUA_SERVER
local LUA_CLIENT = std.LUA_CLIENT
local LUA_MENU = std.LUA_MENU

local steam = std.steam
local steam_Identifier = steam.Identifier

local URL = std.URL

if LUA_MENU then

    local LoadAddonPresets = LoadAddonPresets or function() return "{}" end

    detour.before( function()
        hook_call( "dreamwork.addon.presets", json_deserialize( LoadAddonPresets() or "{}" ) )
    end, nil, "ListAddonPresets" )

    local DEFAULT_LOADING_URL = "asset://garrysmod/html/loading.html"

    ---@type table<string, boolean>
    local allowed_schemes = {
        [ "http" ] = true,
        [ "https" ] = true
    }

    ---@param server_name string
    ---@param loading_url_str string
    ---@param map_name string
    ---@param max_players integer
    ---@param player_steamid64 string
    ---@param gamemode_name string
    local function game_details( server_name, loading_url_str, map_name, max_players, player_steamid64, gamemode_name )
        ---@type dreamwork.std.URL
        local loading_url

        -- servers without `sv_loadingurl` send an empty string, anything unparsable is replaced too
        if loading_url_str ~= "" and URL.canParse( loading_url_str ) then
            loading_url = URL( loading_url_str )

            if not allowed_schemes[ loading_url.scheme or "" ] then
                loading_url = URL( DEFAULT_LOADING_URL )
            end
        else
            dreamwork.Logger:debug( "Loading url %q is not valid, using the default one.", loading_url_str )
            loading_url = URL( DEFAULT_LOADING_URL )
        end

        hook_call( "dreamwork.server.details", {
            name = server_name,
            level = map_name,
            slots = max_players,
            gamemode = gamemode_name,
            loading_url = loading_url,
            client_identifier = steam_Identifier.from64( player_steamid64 )
        } )
    end

    dreamwork_engine.nextTick( function()
        detour.attach( function( in_fn, ... )
            game_details( ... )

            if in_fn ~= nil then
                return in_fn( ... )
            end
        end, nil, "GameDetails" )
    end )

end

do

    ---@class garrysmod.hook
    local glua_hook = engine_requireLibrary( "hook" )

    --- Events the engine fires through `hook.Run` instead of `hook.Call`.
    ---
    ---@type table<string, boolean>
    local run_events = {
        OnLuaError = true,
        OnClientLuaError = true,

        -- gm_efsw
        FileWatchEvent = true
    }

    detour.simple( function( event_name, _, ... )
        if run_events[ event_name ] == nil then
            return hook_call( event_name, ... )
        end
    end, glua_hook, "Call" )

    detour.simple( function( event_name, ... )
        if run_events[ event_name ] ~= nil then
            return hook_call( event_name, ... )
        end
    end, glua_hook, "Run" )

end

do

    ---@class garrysmod.concommand
    local concommand = engine_requireLibrary( "concommand" )

    local fallback_exists = concommand.Run ~= nil

    ---@param pl garrysmod.Player | nil
    ---@param cmd string
    ---@param args string[]
    ---@param argument_string string
    detour.simple( function( pl, cmd, args, argument_string )
        local client

        if LUA_SERVER then
            if server.dedicated then
                if pl ~= nil then
                    client = client_fromEntity( pl )
                end
            else
                client = Client_getLocal() -- we can get "local" player on non dedicated server
            end
        elseif LUA_CLIENT then
            client = Client_getLocal() -- only local client can exists on the client in this call
        end

        local is_command_found = hook_call( "dreamwork.console.command.execute", client, cmd, args, argument_string ) == true
        if not is_command_found then
            if fallback_exists then
                return nil
            end

            dreamwork.Logger:error( "Catched attempt to run unknown console command '%s %s' by %s.", cmd, argument_string or "", client )
        end

        return is_command_found
    end, concommand, "Run" )

    ---@param command string
    ---@param argument_string string
    ---@param args string[]
    ---@return string[] | nil
    detour.simple( function( command, argument_string, args )
        return hook_call( "dreamwork.console.command.autocomplete", Client_getLocal(), command, args, argument_string )
    end, concommand, "AutoComplete" )

end

if LUA_SERVER or LUA_CLIENT then

    do

        ---@class garrysmod.gamemode
        local gamemode = engine_requireLibrary( "gamemode" )

        if gamemode.Get == nil then

            ---@type table<string, table>
            local gamemodes = {}

            ---@param name string
            ---@return table | nil
            ---@nodiscard
            function gamemode.Get( name )
                return hook_call( "dreamwork.gamemode.select", name, gamemodes[ name ] )
            end

            if gamemode.Register == nil then

                ---@param gm table
                ---@param name string
                ---@param base_name string
                function gamemode.Register( gm, name, base_name )
                    gamemodes[ name ] = {
                        FolderName = gm.FolderName,
                        Name = gm.Name or name,
                        Folder = gm.Folder,
                        Base = base_name
                    }
                end

            end

        else

            ---@param fn fun( name: string ): table
            ---@param name string
            ---@return table | nil
            detour.attach( function( fn, name )
                return hook_call( "dreamwork.gamemode.select", name, fn( name ) )
            end, gamemode, "Get" )

            gamemode.Register = gamemode.Register or debug_fempty

        end

    end

    do

        local entity_metatables = {
            dreamwork_engine.Entity,
            dreamwork_engine.Player,
            dreamwork_engine.Weapon,
            dreamwork_engine.Vehicle,
            dreamwork_engine.NPC,
            dreamwork_engine.NextBot,
        }

        for i = 1, #entity_metatables, 1 do
            local metatable = entity_metatables[ i ]
            detour.before( function( entity_userdata )
                local is_client = debug_getmetatable( entity_userdata ) == engine_Player
                hook_call( "dreamwork.entity.gc", entity_userdata, is_client )

                if is_client then
                    hook_call( "dreamwork.entity.client.gc", entity_userdata )
                end
            end, metatable, "__gc" )
        end

    end

    do

        ---@class garrysmod.scripted_ents
        local scripted_ents = engine_requireLibrary( "scripted_ents" )

        ---@param name string
        ---@param output table | nil
        ---@return table | nil
        detour.simple( function( name, output )
            return hook_call( "dreamwork.entity.create", name, output )
        end, scripted_ents, "Get" )

        ---@type table<string, metatable>
        local SEntList = debug.getupvalues( scripted_ents.GetStored ).SEntList

        detour.before( function()
            for class_name, metatable in raw_pairs( SEntList ) do
                hook_call( "dreamwork.entity.load", class_name, metatable )
            end
        end, scripted_ents, "OnLoaded" )
    end

    do

        ---@class garrysmod.weapons
        local weapons = engine_requireLibrary( "weapons" )

        ---@param name string
        ---@param output table | nil
        ---@return table | nil
        detour.simple( function( name, output )
            return hook_call( "dreamwork.weapon.create", name, output )
        end, weapons, "Get" )

        ---@type table<string, metatable>
        local WeaponList = debug.getupvalues( weapons.GetStored ).WeaponList

        detour.before( function()
            for class_name, metatable in raw_pairs( WeaponList ) do
                hook_call( "dreamwork.weapon.load", class_name, metatable )
            end
        end, weapons, "OnLoaded" )

    end

    do

        ---@class garrysmod.effects
        local effects = engine_requireLibrary( "effects" )

        ---@param name string
        ---@param output table | nil
        ---@return table | nil
        detour.simple( function( name, output )
            return hook_call( "dreamwork.effect.create", name, output )
        end, effects, "Create" )

        -- TODO: register?

    end

end
