local dreamwork_cli = dreamwork.cli

--- [SHARED]
---
--- The client commands, `dreamwork_sci client <command>` / `dreamwork_cci client <command>`.
---
local client_group = dreamwork_cli.group( "client", "Connected clients." )

-- the variables are created by `std.Client`
client_group:settings( {
    name = "config",
    description = "Shows or changes the settings of the clients, 'reset' restores the default. The server measures its clients, the client only its own connection.",
    settings = {
        {
            name = "timeout",
            variable = dreamwork.selectVariableName( "client_timeout" ),
            type = "number"
        }
    }
} )
