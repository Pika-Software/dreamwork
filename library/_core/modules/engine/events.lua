---@meta _

---@class oslib
---@field country string The country code of the operating system. (ISO 3166-1 alpha-2)
---@field has_battery boolean `true` if the operating system has a battery, `false` if not.
---@field battery_level integer The battery level, from `0` to `100`.

os.has_battery = false

os.battery_level = 100
