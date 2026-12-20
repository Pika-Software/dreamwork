---@meta _

--- [SHARED AND MENU]
---
--- An error raised when a Steam API call fails.
---
--- `result` is the Steam [EResult](https://partner.steamgames.com/doc/api/steam_api#EResult) code of the failure,
--- `nil` when Steam didn't report one.
---
--- ```lua
--- steam.Error( 16 ) -- "Steam EResult 16: Operation timed out"
--- steam.Error( 16, "player info request timed out" ) -- "player info request timed out (EResult 16: Operation timed out)"
--- steam.Error( nil, "steam is not available" ) -- "steam is not available"
--- steam.Error.Messages[ 15 ] -- "Access is denied"
--- ```
---
---@class steam.Error : Error
---@field __class steam.ErrorClass
---@field __parent Error
---@field message string | nil The reason of the failure.
---@field result integer | nil The Steam `EResult` code, `nil` if Steam didn't report one.
---@field Messages table<integer, string> The `EResult` description lookup table.
local SteamError = {}

--- [SHARED AND MENU]
---
--- Steam [EResult](https://partner.steamgames.com/doc/api/steam_api#EResult) descriptions.
---
---@type table<integer, string>
SteamError.Messages = nil

---@param result integer | nil
---@param message string | nil
---@protected
function SteamError:__init(result, message) end

---@param error_message string | nil
---@return string
---@protected
function SteamError:__message(error_message) end

--- [SHARED AND MENU]
---
--- The class used to create new `steam.Error` instances.
---
--- ```lua
--- print( tostring( steam.Error( 16 ) ) ) -- Steam EResult 16: Operation timed out
--- ```
---
---@class steam.ErrorClass : steam.Error, ErrorClass
---@field __base steam.Error
---@field __parent ErrorClass
---@overload fun( result: ( integer | nil ), message: ( string | nil ) ): steam.Error
steam.Error = {}
