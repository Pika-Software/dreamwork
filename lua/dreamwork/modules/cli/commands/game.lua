local dreamwork_cli = dreamwork.cli

--- [SHARED AND MENU]
---
--- The game commands, `dreamwork_sci game <command>` / `dreamwork_cci game <command>` / `dreamwork_mci game <command>`.
---
local game_group = dreamwork_cli.group( "game", "Game state." )

-- the variables are created by `std.game`
game_group:settings( {
    name = "config",
    description = "Shows or changes the settings of the game, 'reset' restores the default. The difficulty is 0 - none, 1 - easy, 2 - normal, 3 - hard, 4 - nightmare.",
    settings = {
        {
            name = "difficulty",
            variable = dreamwork.selectVariableName( "game_difficulty" ),
            type = "integer"
        }
    }
} )
