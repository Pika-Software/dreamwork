---@class dreamwork.engine
local dreamwork_engine = dreamwork.engine

---@class garrysmod.matproxy
local glua_matproxy = dreamwork_engine.requireLibrary( "matproxy" )

---@type table<string, garrysmod.MatProxyData>
local proxy_list = glua_matproxy.ProxyList or {}
glua_matproxy.ProxyList = proxy_list

---@type table<string, garrysmod.MatProxyInstance>
local active_list = glua_matproxy.ActiveList or {}
glua_matproxy.ActiveList = active_list


local std = dreamwork.std

local raw = std.raw
local raw_pairs = raw.pairs

local error = std.error


--- [CLIENT]
---
--- Called by the engine, checks if a material proxy is registered in Lua.
---
---@param name string The name of the proxy.
---@return boolean is_registered `true` if the proxy is registered.
---@return boolean | nil has_no_bind `true` if the proxy has no `bind` function.
local function shouldOverrideProxy( name )
    local proxy = proxy_list[ name ]
    if proxy == nil then
        return false
    end

    return true, proxy.bind == nil
end

glua_matproxy.ShouldOverrideProxy = shouldOverrideProxy

--- [CLIENT]
---
--- Called by the engine, creates an active instance of the proxy for a material and calls its `init`.
---
---@param name string The name of the proxy.
---@param uname string The name of the active instance.
---@param material garrysmod.Material The material.
---@param values garrysmod.Material.KeyValues The settings of the proxy in the `.vmt` file.
local function init( name, uname, material, values )
    local proxy = proxy_list[ name ]
    if proxy == nil then return end

    ---@type garrysmod.MatProxyInstance
    ---@diagnostic disable-next-line: missing-fields
    local instance = {}

    for key, value in raw_pairs( proxy ) do
        instance[ key ] = value
    end

    -- kept for reloads
    instance.Values = values
    instance.Material = material

    active_list[ uname ] = instance

    local init_fn = instance.init
    if init_fn ~= nil then
        init_fn( instance, material, values )
    end
end

glua_matproxy.Init = init

--- [CLIENT]
---
--- Called by the engine, calls `bind` of the active instance of a proxy.
---
---@param uname string The name of the active instance.
---@param entity garrysmod.Entity The entity the material is drawn on.
function glua_matproxy.Call( uname, _, entity )
    local instance = active_list[ uname ]
    if instance ~= nil then
        local bind_fn = instance.bind
        if bind_fn ~= nil then
            bind_fn( instance, instance.Material, entity )
        end
    end
end

--- [CLIENT]
---
--- Registers a material proxy, a proxy of the same name is replaced.
---
--- Active instances of the name ( of a replaced or removed proxy ) are initialized again with the new proxy.
---
---@param proxy garrysmod.MatProxyData The proxy.
function glua_matproxy.Add( proxy )
    local name = proxy.name
    if name == nil then
        error( "bad argument #1 to 'Add' (missing 'name' key)", 2 )
    end

    proxy_list[ name ] = proxy

    for uname, instance in raw_pairs( active_list ) do
        if instance.name == name then
            init( name, uname, instance.Material, instance.Values )
        end
    end
end

dreamwork_engine.addMaterialProxy = glua_matproxy.Add

--- [CLIENT]
---
--- Unregisters a material proxy, its active instances stop calling `bind`.
---
--- The instances are kept, registering a proxy of the name again initializes them with it.
---
---@param name string The name of the proxy.
---@param proxy garrysmod.MatProxyData? Only remove the proxy if it is this one.
---@return boolean is_removed `true` if the proxy was removed.
function dreamwork_engine.removeMaterialProxy( name, proxy )
    local registered = proxy_list[ name ]
    if registered == nil or (proxy ~= nil and registered ~= proxy) then
        return false
    end

    proxy_list[ name ] = nil

    for _, instance in raw_pairs( active_list ) do
        if instance.name == name then
            instance.bind = nil
        end
    end

    return true
end
