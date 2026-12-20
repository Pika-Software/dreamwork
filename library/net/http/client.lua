---@meta _

--- [SHARED AND MENU]
---
--- The HTTP client library, asynchronous requests over the engine http client
--- (`garrysmod`, `chttp` or `reqwest`) with timeouts, cookies, redirects and caching.
---
---@class http.client
http.client = {}

--- [SHARED AND MENU]
---
--- Executes an asynchronous http request with the given options.
---
--- Response header names are always lowercase.
---
--- Responses shared by identical requests (`cache`, or **GET** and **HEAD** sent at the same time) are copies, so they can be changed freely.
---
--- With `cookies` and the `chttp` client, redirects are followed in Lua (up to `max_redirects`),
--- so the cookies set by every redirect response are stored.
---
---@see http.Request for the request options structure.
---@see http.Response for the response structure.
---
---@param options http.Request The request options.
---@return Task<http.Response> future Resolves with the response, fails with `http.Error`.
---@nodiscard
function http.client.request(options) end

--- [SHARED AND MENU]
---
--- Prunes the disk cache of `store` requests: removes the records not used for `dreamwork_cache_lifetime` days.
---
--- Their files are deleted by `dreamwork.cleanup`, a body is never kept longer than its record.
---
function http.client.pruneCache() end

--- [SHARED AND MENU]
---
--- Sends a GET request.
---
---@param url http.RequestURL The URL to send the request to.
---@param headers http.RequestHeaders? The headers to send with the request.
---@param timeout integer? The timeout in seconds.
---@return Task<http.Response> future Resolves with the response.
---@nodiscard
function http.client.get(url, headers, timeout) end

--- [SHARED AND MENU]
---
--- Sends a POST request.
---
---@param url http.RequestURL The URL to send the request to.
---@param parameters http.Parameters? The body to send with the request.
---@param headers http.RequestHeaders? The headers to send with the request.
---@param timeout integer? The timeout in seconds.
---@return Task<http.Response> future Resolves with the response.
---@nodiscard
function http.client.post(url, parameters, headers, timeout) end

--- [SHARED AND MENU]
---
--- Sends a PUT request.
---
---@param url http.RequestURL The URL to send the request to.
---@param parameters http.Parameters? The body to send with the request.
---@param headers http.RequestHeaders? The headers to send with the request.
---@param timeout integer? The timeout in seconds.
---@return Task<http.Response> future Resolves with the response.
---@nodiscard
function http.client.put(url, parameters, headers, timeout) end

--- [SHARED AND MENU]
---
--- Sends a PATCH request.
---
---@param url http.RequestURL The URL to send the request to.
---@param parameters http.Parameters? The body to send with the request.
---@param headers http.RequestHeaders? The headers to send with the request.
---@param timeout integer? The timeout in seconds.
---@return Task<http.Response> future Resolves with the response.
---@nodiscard
function http.client.patch(url, parameters, headers, timeout) end

--- [SHARED AND MENU]
---
--- Sends a DELETE request.
---
---@param url http.RequestURL The URL to send the request to.
---@param headers http.RequestHeaders? The headers to send with the request.
---@param timeout integer? The timeout in seconds.
---@return Task<http.Response> future Resolves with the response.
---@nodiscard
function http.client.delete(url, headers, timeout) end

--- [SHARED AND MENU]
---
--- Sends an OPTIONS request.
---
---@param url http.RequestURL The URL to send the request to.
---@param headers http.RequestHeaders? The headers to send with the request.
---@param timeout integer? The timeout in seconds.
---@return Task<http.Response> future Resolves with the response.
---@nodiscard
function http.client.options(url, headers, timeout) end

--- [SHARED AND MENU]
---
--- Sends a HEAD request.
---
---@param url http.RequestURL The URL to send the request to.
---@param headers http.RequestHeaders? The headers to send with the request.
---@param timeout integer? The timeout in seconds.
---@return Task<http.Response> future Resolves with the response.
---@nodiscard
function http.client.head(url, headers, timeout) end
