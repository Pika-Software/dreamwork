local dreamwork_cli = dreamwork.cli
local std = dreamwork.std

local cli_error = dreamwork_cli.error
local cli_print = dreamwork_cli.print
local cli_printFieldHeader = dreamwork_cli.printFieldHeader

local colors = dreamwork_cli.colors

local console = std.console
local console_Variable = console.Variable

local raw = std.raw
local raw_type = raw.type

local pcall = std.pcall
local tostring = std.tostring

local string = std.string
local string_format = string.format

local lua = std.lua
local LUA_CLIENT = lua.client

--- The native bridge is loaded in the server and menu states.
local LUA_HOST = lua.server or lua.menu

---@type dreamwork.mcp | nil
local mcp = dreamwork.mcp

-- the variables are created by `dreamwork.mcp`
local ENABLED_VARIABLE = dreamwork.selectVariableName( "mcp_enabled" )
local HOST_VARIABLE = dreamwork.selectVariableName( "mcp_host" )
local PORT_VARIABLE = dreamwork.selectVariableName( "mcp_port" )

local ALLOW_EXEC_VARIABLE = dreamwork.selectVariableName( "mcp_allow_exec" )
local ALLOW_CAPTURE_VARIABLE = dreamwork.selectVariableName( "mcp_allow_capture" )

--- [SHARED AND MENU]
---
--- MCP commands, `dreamwork_sci mcp <command>` / `dreamwork_cci mcp <command>` / `dreamwork_mci mcp <command>`.
---
local mcp_group = dreamwork_cli.group( "mcp", "Model Context Protocol (unknown-gd/gm_mcp) controls." )

---@param value boolean
---@return string
local function format_yes_no( value )
    return value and "yes" or "no"
end

---@param value boolean
---@return dreamwork.std.Color
local function bool_color( value )
    return value and colors.ok or colors.bad
end

---@param loaded boolean
---@return string
local function host_glyph( loaded )
    if not loaded then
        return "!"
    end

    if mcp == nil then
        return "!"
    end

    if LUA_HOST then
        local bridge = mcp.bridge
        if bridge == nil then
            return "!"
        end

        if bridge.isRunning() == true then
            local status_ok, status = pcall( bridge.getStatus )
            if status_ok and raw_type( status ) == "table" and status.connected == true then
                return "+"
            end

            return "~"
        end

        return mcp.isEnabled() and "~" or "-"
    end

    return "+"
end

---@return dreamwork.std.Color
local function host_tone()
    if mcp == nil then
        return colors.bad
    end

    if LUA_HOST then
        local bridge = mcp.bridge
        if bridge == nil then
            return colors.bad
        end

        if bridge.isRunning() == true then
            local status_ok, status = pcall( bridge.getStatus )
            if status_ok and raw_type( status ) == "table" and status.connected == true then
                return colors.ok
            end

            return colors.warn
        end

        return mcp.isEnabled() and colors.warn or colors.description
    end

    return colors.ok
end

--- Builds the status fields for the current realm.
---
---@return dreamwork.cli.BoxField[]
local function status_fields()
    ---@type dreamwork.cli.BoxField[]
    local fields = {}

    local function add( label, value, value_color )
        fields[ #fields + 1 ] = {
            label = label,
            value = value,
            color = value_color
        }
    end

    if mcp == nil then
        add( "Loaded", "no", colors.bad )

        if LUA_HOST then
            add( "Enabled", "no", colors.bad )
            add( "Bridge", "missing", colors.bad )
        elseif LUA_CLIENT then
            add( "Allow Lua Exec", "no", colors.bad )
            add( "Allow Screen Capture", "no", colors.bad )
        end

        return fields
    end

    add( "Loaded", "yes", colors.ok )

    if LUA_HOST then
        local enabled = mcp.isEnabled()
        local enabled_text = format_yes_no( enabled )
        if console_Variable.getString( ENABLED_VARIABLE ) == "" then
            enabled_text = enabled_text .. " (developer)"
        end

        add( "Enabled", enabled_text, bool_color( enabled ) )
        add( "Host", console_Variable.getString( HOST_VARIABLE ), colors.value )
        add( "Port", tostring( console_Variable.getInteger( PORT_VARIABLE ) ), colors.value )

        local bridge = mcp.bridge
        if bridge == nil then
            add( "Bridge", "missing", colors.bad )
            return fields
        end

        local listening = bridge.isRunning() == true
        add( "Listening", format_yes_no( listening ), bool_color( listening ) )

        local status_ok, status = pcall( bridge.getStatus )
        if status_ok and raw_type( status ) == "table" then
            if raw_type( status.realm ) == "string" then
                add( "Realm", status.realm, colors.name )
            end

            local connected = status.connected == true
            add( "Connected", format_yes_no( connected ), bool_color( connected ) )

            if raw_type( status.message ) == "string" and status.message ~= "" then
                add( "Status", status.message, listening and colors.ok or colors.warn )
            end
        end

        local endpoint_ok, host, port = pcall( bridge.getEndpoint )
        if endpoint_ok and raw_type( host ) == "string" then
            add( "Endpoint", host .. ":" .. tostring( port ), colors.value )
        end
    elseif LUA_CLIENT then
        local allow_exec = console_Variable.getBoolean( ALLOW_EXEC_VARIABLE )
        local allow_capture = console_Variable.getBoolean( ALLOW_CAPTURE_VARIABLE )

        add( "Allow Lua Exec", format_yes_no( allow_exec ), bool_color( allow_exec ) )
        add( "Allow Screen Capture", format_yes_no( allow_capture ), bool_color( allow_capture ) )
    end

    return fields
end

---@param title string?
local function print_status( title )
    local glyph = host_glyph( mcp ~= nil )
    local tone = host_tone()
    local box_title = string_format( "[%s] %s", glyph, title or "MCP" )

    cli_printFieldHeader( status_fields(), box_title, tone )
end

mcp_group:register( "status", {
    description = "Shows whether MCP is loaded and the current config flags.",
    on_run = function()
        print_status()

        if mcp == nil then
            cli_error( LUA_HOST and "MCP module is not loaded (native mcp binary missing)." or "MCP module is not loaded on this client." )
        end
    end
} )

if mcp == nil then
    return
end

if LUA_HOST then

    mcp_group:register( "start", {
        dangerous = true,
        description = "Starts the MCP bridge listener and marks it connected.",
        on_run = function()
            if not mcp.enable() then
                print_status()
                cli_error( "Failed to start the MCP bridge." )
                return
            end

            print_status()
            cli_print( colors.ok, "MCP bridge started." )
        end
    } )

    mcp_group:register( "stop", {
        dangerous = true,
        description = "Disables MCP and stops the native bridge listener.",
        on_run = function()
            mcp.disable()
            mcp.shutdown()
            print_status()
            cli_print( colors.warn, "MCP bridge stopped." )
        end
    } )

    mcp_group:register( "restart", {
        dangerous = true,
        description = "Restarts the MCP bridge listener.",
        on_run = function()
            mcp.shutdown()

            if not mcp.enable() then
                print_status()
                cli_error( "Failed to restart the MCP bridge." )
                return
            end

            print_status()
            cli_print( colors.ok, "MCP bridge restarted." )
        end
    } )

end

---@type dreamwork.cli.Setting[]
local settings = {}

if LUA_HOST then
    settings[ #settings + 1 ] = {
        name = "enabled",
        variable = "mcp_enabled",
        type = "toggle"
    }

    settings[ #settings + 1 ] = {
        name = "host",
        variable = "mcp_host",
        type = "string"
    }

    settings[ #settings + 1 ] = {
        name = "port",
        variable = "mcp_port",
        type = "integer"
    }
end

if LUA_CLIENT then
    settings[ #settings + 1 ] = {
        name = "allow_exec",
        variable = "mcp_allow_exec",
        type = "boolean"
    }

    settings[ #settings + 1 ] = {
        name = "allow_capture",
        variable = "mcp_allow_capture",
        type = "boolean"
    }
end

if #settings ~= 0 then
    mcp_group:settings( {
        name = "config",
        description = "Shows or changes MCP settings, 'reset' restores the default. Host/port apply on the next start or restart.",
        settings = settings
    } )
end
