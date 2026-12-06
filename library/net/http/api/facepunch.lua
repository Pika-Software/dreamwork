---@meta _

--- [MENU]
---
--- The Facepunch API library.
---
---@class http.facepunch
http.facepunch = {}

--- [MENU]
---
--- Gets miscellaneous information from Facepunches API.
---
---@param timeout number? The timeout in seconds, `30` by default, `0` disables it.
---@return Future<table> future Resolves with the data returned from the API.
---@nodiscard
function http.facepunch.getManifest(timeout) end
