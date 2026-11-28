local dreamwork_cli = dreamwork.cli
local std = dreamwork.std

local cli_error = dreamwork_cli.error
local cli_print = dreamwork_cli.print
local cli_printHeader = dreamwork_cli.printHeader

local colors = dreamwork_cli.colors

local console = std.console
local console_Variable = console.Variable

local raw = std.raw
local raw_type = raw.type

local pcall = std.pcall

local LUA_CLIENT = std.LUA_CLIENT

--- The native bridge is loaded in the server and menu states.
local LUA_HOST = std.LUA_SERVER or std.LUA_MENU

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

--- Builds the status lines for the current realm.
---
---@return string[] lines
local function status_lines()
    ---@type string[]
    local lines = {}

    ---@type integer
    local line_count = 0

    ---@param key string
    ---@param value string
    local function add( key, value )
        line_count = line_count + 1
        lines[ line_count ] = key .. ": " .. value
    end

    if mcp == nil then
        add( "Loaded", "no" )

        if LUA_HOST then
            add( "Enabled", "no" )
            add( "Bridge", "missing" )
        elseif LUA_CLIENT then
            add( "Allow Lua Exec", "no" )
            add( "Allow Screen Capture", "no" )
        end

        return lines
    end

    add( "Loaded", "yes" )

    if LUA_HOST then
        local enabled = format_yes_no( mcp.isEnabled() )
        if console_Variable.getString( ENABLED_VARIABLE ) == "" then
            enabled = enabled .. " (developer)"
        end

        add( "Enabled", enabled )
        add( "Host", console_Variable.getString( HOST_VARIABLE ) )
        add( "Port", tostring( console_Variable.getInteger( PORT_VARIABLE ) ) )

        local bridge = mcp.bridge
        if bridge == nil then
            add( "Bridge", "missing" )
            return lines
        end

        add( "Listening", format_yes_no( bridge.isRunning() == true ) )

        local status_ok, status = pcall( bridge.getStatus )
        if status_ok and raw_type( status ) == "table" then
            if raw_type( status.realm ) == "string" then
                add( "Realm", status.realm )
            end

            add( "Connected", format_yes_no( status.connected == true ) )

            if raw_type( status.message ) == "string" and status.message ~= "" then
                add( "Status", status.message )
            end
        end

        local endpoint_ok, host, port = pcall( bridge.getEndpoint )
        if endpoint_ok and raw_type( host ) == "string" then
            add( "Endpoint", host .. ":" .. tostring( port ) )
        end
    elseif LUA_CLIENT then
        add( "Allow Lua Exec", format_yes_no( console_Variable.getBoolean( ALLOW_EXEC_VARIABLE ) ) )
        add( "Allow Screen Capture", format_yes_no( console_Variable.getBoolean( ALLOW_CAPTURE_VARIABLE ) ) )
    end

    return lines
end

---@param title string?
local function print_status( title )
    cli_printHeader( status_lines(), title or "MCP" )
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
        description = "Starts the MCP bridge listener and marks it connected.",
        on_run = function()
            if not mcp.enable() then
                print_status()
                cli_error( "Failed to start the MCP bridge." )
                return
            end

            print_status()
            cli_print( colors.name, "MCP bridge started." )
        end
    } )

    mcp_group:register( "stop", {
        description = "Disables MCP and stops the native bridge listener.",
        on_run = function()
            mcp.disable()
            mcp.shutdown()
            print_status()
            cli_print( colors.name, "MCP bridge stopped." )
        end
    } )

    mcp_group:register( "restart", {
        description = "Restarts the MCP bridge listener.",
        on_run = function()
            mcp.shutdown()

            if not mcp.enable() then
                print_status()
                cli_error( "Failed to restart the MCP bridge." )
                return
            end

            print_status()
            cli_print( colors.name, "MCP bridge restarted." )
        end
    } )

end

---@type dreamwork.cli.Setting[]
local settings = {}

if LUA_HOST then
    settings[ #settings + 1 ] = {
        name = "enabled",
        variable = ENABLED_VARIABLE,
        type = "toggle"
    }

    settings[ #settings + 1 ] = {
        name = "host",
        variable = HOST_VARIABLE,
        type = "string"
    }

    settings[ #settings + 1 ] = {
        name = "port",
        variable = PORT_VARIABLE,
        type = "integer"
    }
end

if LUA_CLIENT then
    settings[ #settings + 1 ] = {
        name = "allow_exec",
        variable = ALLOW_EXEC_VARIABLE,
        type = "boolean"
    }

    settings[ #settings + 1 ] = {
        name = "allow_capture",
        variable = ALLOW_CAPTURE_VARIABLE,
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
