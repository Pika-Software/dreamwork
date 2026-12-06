---@meta _


--- A DNS resource record.
---@class dns.Record
---@field name string DNS owner name, lowercase without the trailing dot.
---@field type integer DNS resource record type.
---@field data string Presentation-format record data.
---@field ttl integer? Time to live in seconds, `nil` for manual records without one.

--- A manual record for `dns.DoH:setRecords`.
---@class dns.LocalRecord
---@field data string
---@field ttl integer? Omit to keep the record until manually removed.

--- The decoded JSON response from a DNS-over-HTTPS provider.
---@class dns.DoH.Message
---@field Status integer DNS response code, with `0` indicating success.
---@field TC boolean? Whether the DNS response was truncated.
---@field Answer dns.DoH.Message.Answer[]? The answer section in provider order, if present.
---@field Authority dns.DoH.Message.Answer[]? The authority section, holds the zone SOA record of negative answers.

--- A resource record in the provider's JSON answer section.
---@class dns.DoH.Message.Answer
---@field name string DNS owner name.
---@field type integer DNS resource record type.
---@field TTL integer Time to live in seconds as reported by the provider.
---@field data string Presentation-format record data.

--- A stored answer or set of static records.
---@class dns.Entry
---@field records dns.Record[]
---@field rcode integer `0`, or `3` for a cached missing name.
---@field expires number The unix time in seconds the entry expires at, `0` for static records kept until removed.

--- The storage of a resolver's entries by question, in memory or `dreamwork.storage.dns.cache/records`.
---@class dns.Store
---@field read fun( question: string ): dns.Entry | nil
---@field write fun( question: string, entry: dns.Entry )
---@field delete fun( question: string )
---@field clear fun()
---@field prune fun( now: number )

---@class dns.State
---@field endpoints string[] The endpoints in fallback order.
---@field current integer The index of the endpoint asked first, the last one that answered.
---@field records dns.Store The static records, answered before the cache.
---@field cache dns.Store The cached network answers.
---@field pending table<string, table> The latest active lookup for each question.
---@field inserts integer The cache insertions since the last sweep of expired entries.
---@field stats dns.Stats

--- The counters of a resolver.
---@class dns.Stats
---@field lookups integer Questions asked, `query` and `resolve` calls.
---@field static_hits integer Questions answered by static records.
---@field cache_hits integer Questions answered by the cache.
---@field requests integer Requests sent to the endpoints, fallbacks included.
---@field failures integer Requests that failed and fell back to the next endpoint.
---@field missing integer Questions answered with a missing name (`NXDOMAIN`).

--- The counters and endpoints of a resolver.
---@class dns.Status : dns.Stats
---@field endpoints string[] The endpoints in fallback order.
---@field endpoint string The endpoint asked first, the last one that answered.
