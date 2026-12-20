---@meta _

--- [SHARED AND MENU]
---
--- The DNS library, name resolution over DNS-over-HTTPS.
---
---@class dns
dns = {}

--- [SHARED AND MENU]
---
--- The codes of the known record types by their names, `dns.types.AAAA` is `28`.
---
--- Other types are given by their code.
---
dns.types = nil

--- [SHARED AND MENU]
---
--- A DNS-over-HTTPS resolver with its own cache and manual records.
---
--- Uses the JSON API (`application/dns-json`) served by Cloudflare and Google.
---
--- Manual records work like a hosts file: they answer before the cache and the network,
--- and clearing the cache keeps them.
---
---@class dns.DoH : Object
---@field __class dns.DoHClass
local DoH = {}

---@param key string
---@protected
function DoH:__newindex(key) end

---@param endpoints ( string | string[] )?
---@protected
function DoH:__init(endpoints) end

--- [SHARED AND MENU]
---
--- Returns a copy of the manual records for one question, or nil if there are none.
---
---@param name string
---@param record_type ( string | integer )?
---@return dns.Record[] | nil
function DoH:getRecords(name, record_type) end

--- [SHARED AND MENU]
---
--- Replaces the manual records for one question. Strings are shorthand for records without a TTL.
---
--- The whole set expires at its shortest TTL, omit all TTLs to keep it until removed.
--- Records without a TTL report `ttl = nil` even when others in the same set have one.
---
--- An empty list answers the question with no records.
---
---@param name string
---@param record_type string | integer
---@param values ( string | dns.LocalRecord )[]
function DoH:setRecords(name, record_type, values) end

--- [SHARED AND MENU]
---
--- Removes the manual records for one question, the cache and the network answer it again.
---
---@param name string
---@param record_type ( string | integer )?
function DoH:removeRecords(name, record_type) end

--- [SHARED AND MENU]
---
--- Removes all manual records.
function DoH:clearRecords() end

--- [SHARED AND MENU]
---
--- Clears the cached answers, manual records are kept.
---
--- Lookups already in flight are not cached when they finish.
function DoH:clear() end

--- [SHARED AND MENU]
---
--- Returns the counters of this resolver and its endpoints.
---
---@return dns.Status
function DoH:getStats() end

--- [SHARED AND MENU]
---
--- Queries a name and returns the full answer section in provider order, including any CNAME chain.
--- The default type is `A`.
---
--- An existing name without such records returns an empty list.
--- A missing name fails with a `dns.Error` with rcode `3`; HTTP failures, other response codes
--- and malformed responses fail with the error of the last endpoint tried.
---
--- Negative answers are cached for up to `dreamwork_dns_negative_ttl` seconds, 5 minutes by default.
---
---@param name string
---@param record_type ( string | integer )?
---@return Task<dns.Record[]>
function DoH:query(name, record_type) end

--- [SHARED AND MENU]
---
--- Resolves a name to the data of its records of the requested type, like Node.js `dns.resolve`.
--- The default type is `A`.
---
--- Fails like `:query`.
---
--- ```lua
--- local addresses = resolver:resolve( "example.com" ):await() -- { "93.184.215.14" }
--- ```
---
---@param name string
---@param record_type ( string | integer )?
---@return Task<string[]>
function DoH:resolve(name, record_type) end

--- [SHARED AND MENU]
---
--- Creates an independent resolver.
---
--- Endpoints are tried in order on failure, the last one that answered is asked first.
--- Defaults to Cloudflare (`https://cloudflare-dns.com/dns-query`) with Google (`https://dns.google/resolve`) as fallback.
---
---@class dns.DoHClass : dns.DoH, Class
---@field __base dns.DoH
---@overload fun( endpoints: ( string | string[] )? ): dns.DoH
dns.DoH = {}

--- [SHARED AND MENU]
---
--- Queries a name with the global resolver, like `dns.DoH:query`.
---
--- Answers and static records are stored in the database, so they outlive restarts.
---
---@param name string
---@param record_type ( string | integer )?
---@return Task<dns.Record[]>
function dns.query(name, record_type) end

--- [SHARED AND MENU]
---
--- Resolves a name to the data of its records of the requested type with the global resolver, like `dns.DoH:resolve`.
---
--- ```lua
--- local addresses = dns.resolve( "example.com" ):await() -- { "93.184.215.14" }
--- ```
---
---@param name string
---@param record_type ( string | integer )?
---@return Task<string[]>
function dns.resolve(name, record_type) end

--- [SHARED AND MENU]
---
--- Returns a copy of the static records for one question, or nil if there are none.
---
---@param name string
---@param record_type ( string | integer )?
---@return dns.Record[] | nil
function dns.getRecords(name, record_type) end

--- [SHARED AND MENU]
---
--- Replaces the static records for one question, like `dns.DoH:setRecords`, they are stored in the database.
---
---@param name string
---@param record_type string | integer
---@param values ( string | dns.LocalRecord )[]
function dns.setRecords(name, record_type, values) end

--- [SHARED AND MENU]
---
--- Removes the static records for one question.
---
---@param name string
---@param record_type ( string | integer )?
function dns.removeRecords(name, record_type) end

--- [SHARED AND MENU]
---
--- Removes all static records.
function dns.clearRecords() end

--- [SHARED AND MENU]
---
--- Clears the cached answers of the global resolver, static records are kept.
function dns.clear() end

--- [SHARED AND MENU]
---
--- Returns the counters of the global resolver since load and its endpoints.
---
---@return dns.Status
function dns.getStats() end
