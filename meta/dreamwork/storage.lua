---@meta dreamwork.storage

--- A cached HTTP response kept by `std.http.client` `store` requests.
---
---@class dreamwork.storage.http.Record
---@field etag string | nil The `ETag` of the cached response.
---@field modified string | nil The `Last-Modified` of the cached response.
---@field content_type string | nil The `Content-Type` of the cached response.
---@field lifetime integer The freshness lifetime by `Cache-Control: max-age` in seconds, kept by `304` responses without `Cache-Control`.
---@field expires integer The unix time in seconds the response is fresh until, `0` if it is always revalidated.
---@field checksum integer The CRC-32 of the response body.

--- A row of the `dreamwork.storage.http` table with its number columns converted, missing text values are empty strings.
---
---@class dreamwork.storage.http.Row
---@field etag string
---@field modified string
---@field content_type string
---@field lifetime integer
---@field expires integer
---@field checksum integer

--- A file kept by `dreamwork.transport`.
---
---@class dreamwork.storage.transport.Record
---@field hash string The SHA-256 hash of the file, lowercase hex, the name of the cached file.
---@field size integer The size of the file in bytes.
---@field checksum integer The CRC-32 of the file.
---@field timestamp integer The last use of the file, unix time in milliseconds.

--- A file downloaded by `dreamwork.engine.downloadMaterialFile`.
---
---@class dreamwork.storage.materials.Record
---@field file_name string The name of the cached file in `/garrysmod/data/dreamwork/cache/materials`, with its extension.
---@field timestamp integer The download time, unix time in milliseconds.

--- A module of `dreamwork.worklets` stored on the disk.
---
---@class dreamwork.storage.worklets.Record
---@field url string The URL the module was downloaded from, a different source URL makes the stored module stale.
---@field checksum integer The CRC-32 of the module.
---@field timestamp integer The download time, unix time in milliseconds.

--- The last resolved release of a GitHub worklet source.
---
---@class dreamwork.storage.worklets.Release
---@field url string The download URL of the asset.
---@field tag string The tag of the release.

--- A persistent cookie of `http.CookieJar:save`.
---
---@class dreamwork.storage.cookies.Record
---@field name string The cookie name.
---@field value string The cookie value.
---@field domain string The domain of the cookie.
---@field path string The path of the cookie.
---@field host_only boolean `true` if the cookie is sent only to `domain` itself.
---@field secure boolean `true` if the cookie is sent only over HTTPS.
---@field http_only boolean `true` if the cookie was set with `HttpOnly`.
---@field same_site string | nil The `SameSite` attribute.
---@field expires number The expiration time, unix time in seconds.

--- A database migration of `dreamwork.storage`.
---
---@class dreamwork.storage.Migration
---@field name string The unique name/version of the migration.
---@field queries string[] The SQL queries of the migration, executed in order inside a single transaction.
