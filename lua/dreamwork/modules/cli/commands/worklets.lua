local dreamwork_cli = dreamwork.cli
local dreamwork_worklets = dreamwork.worklets

local worklets_list = dreamwork_worklets.list
local worklets_status = dreamwork_worklets.status
local worklets_drop = dreamwork_worklets.drop

local cli_error = dreamwork_cli.error
local cli_print = dreamwork_cli.print
local cli_complete = dreamwork_cli.complete
local cli_printFieldHeader = dreamwork_cli.printFieldHeader

local colors = dreamwork_cli.colors


local std = dreamwork.std

local string = std.string
local string_format = string.format

local tostring = std.tostring


--- [SHARED AND MENU]
---
--- The worklet commands, `dreamwork_sci worklets <command>` on the server, `dreamwork_cci` / `dreamwork_mci` on the client and in the menu.
---
--- There are no start / stop commands: worklets start instances on use and close idle ones themselves.
---
local worklets_group = dreamwork_cli.group( "worklets", "WebAssembly worklets (Steam Audio, texture tools, ...)." )

---@type table<dreamwork.worklets.Phase, dreamwork.std.Color>
local phase_colors = {
    idle = colors.description,
    loading = colors.warn,
    ready = colors.ok,
    failed = colors.bad
}

---@param argument_string string
---@return string[] | nil
local function complete_name( _, __, argument_string )
    local suggestions = cli_complete( argument_string, worklets_list() )
    if suggestions[ 1 ] == nil then
        return nil
    end

    return suggestions
end

---@param status dreamwork.worklets.Status
local function print_status( status )
    local phase = status.phase

    ---@type dreamwork.cli.BoxField[]
    local fields = {
        { label = "Phase",   value = phase,          color = phase_colors[ phase ] },
        { label = "Backend", value = status.backend, color = status.backend == "lua" and colors.warn or nil }
    }

    -- TODO: replace fields # with faster counter or direct indexes

    local repository = status.repository
    if repository ~= nil then
        fields[ #fields + 1 ] = { label = "Repository", value = repository }
    end

    local release = status.release
    if release ~= nil then
        fields[ #fields + 1 ] = { label = "Release", value = release }
    end

    -- the box drops leading spaces, so the items are marked with a dash
    fields[ #fields + 1 ] = { label = "Workers", value = "" }
    fields[ #fields + 1 ] = { label = "- Running", value = tostring( status.workers ) }
    fields[ #fields + 1 ] = { label = "- Busy", value = tostring( status.busy ) }
    fields[ #fields + 1 ] = { label = "- Starting", value = tostring( status.starting ) }
    fields[ #fields + 1 ] = { label = "- Limits", value = string_format( "%d - %d", status.min_workers, status.max_workers ) }

    if status.dedicated ~= 0 then
        fields[ #fields + 1 ] = { label = "Dedicated", value = tostring( status.dedicated ) }
    end

    fields[ #fields + 1 ] = { label = "Jobs", value = "" }
    fields[ #fields + 1 ] = { label = "- Queued", value = tostring( status.jobs_queued ) }
    fields[ #fields + 1 ] = { label = "- Finished", value = tostring( status.jobs_finished ) }

    if status.worker_starts ~= 0 then
        fields[ #fields + 1 ] = { label = "Worker starts", value = tostring( status.worker_starts ) }
    end

    local load_time = status.load_time
    if load_time ~= nil then
        fields[ #fields + 1 ] = { label = "Load time", value = string_format( "%.2f s", load_time ) }
    end

    local reason = status.error
    if reason ~= nil then
        fields[ #fields + 1 ] = { label = "Error", value = reason, color = colors.bad }
    end

    local retry_in = status.retry_in
    if retry_in ~= nil and retry_in > 0 then
        fields[ #fields + 1 ] = { label = "Retry in", value = string_format( "%.0f s", retry_in ), color = colors.warn }
    end

    cli_printFieldHeader( fields, status.name )
end

worklets_group:register( "status", {
    description = "Shows the state of every worklet, or of the given one.",
    usage = "[name]",
    on_run = function( _, args )
        local name = args[ 1 ]
        if name ~= nil then
            local status = worklets_status( name )
            if status == nil then
                cli_error( "Unknown worklet '%s', see 'worklets status'.", name )
                return
            end

            print_status( status )
            return
        end

        local names = worklets_list()
        if names[ 1 ] == nil then
            cli_print( colors.description, "No worklets are registered." )
            return
        end

        for index = 1, #names, 1 do
            print_status( worklets_status( names[ index ] ) --[[@as dreamwork.worklets.Status]] )
        end
    end,
    on_type = complete_name
} )

worklets_group:register( "drop", {
    dangerous = true,
    description = "Closes the instances of the worklet and forgets its module ( e.g. after a new local build ), a failed one gets a new attempt on its next use.",
    usage = "<name>",
    on_run = function( _, args )
        local name = args[ 1 ]
        if name == nil then
            worklets_group:printUsage( "drop" )
            return
        end

        if worklets_status( name ) == nil then
            cli_error( "Unknown worklet '%s', see 'worklets status'.", name )
            return
        end

        worklets_drop( name )
        print_status( worklets_status( name ) --[[@as dreamwork.worklets.Status]] )
    end,
    on_type = complete_name
} )
