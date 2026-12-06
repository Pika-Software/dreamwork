---@class dreamwork.std
local std = dreamwork.std

local class = std.class

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local raw = std.raw
local raw_type = raw.type
local raw_index = raw.index
local raw_pairs = raw.pairs
local raw_select = raw.select
local raw_tostring = raw.tostring

local string = std.string
local string_format = string.format

local table = std.table
local table_unpack = table.unpack
local table_concat = table.concat

local math = std.math
local math_huge = math.huge
local math_nan = math.nan

-- built at runtime, constant folding can turn a `-0.0` literal into `0`
local negative_zero = 1 / -math_huge

local type = std.type
local error = std.error
local setmetatable = std.setmetatable
local isBigInteger = std.isBigInteger

local exceptions = dreamwork.exceptions
local exceptions_call = exceptions.call
local exceptions_hide = exceptions.hide

local json = std.json
local json_encode = json.encode
local json_serialize = json.serialize
local json_deserialize = json.deserialize

local base64 = std.base64
local base64_encode = base64.encode
local base64_decode = base64.decode

local Future = std.Future
local WebClient = std.WebClient
local BigInteger = std.BigInteger
local ValueError = std.ValueError


--- [SHARED AND MENU]
---
--- An error raised by the WebAssembly runtime (compile / link / trap / bad export access)
--- or by a request to a closed or collected `WebAssembly` instance.
---
---@class dreamwork.std.WebAssemblyError : dreamwork.std.Error
---@field __class dreamwork.std.WebAssemblyErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The error message reported by the browser.
local WebAssemblyError = class.base( "WebAssemblyError", false, std.Error )

--- [SHARED AND MENU]
---
--- The class used to create new `WebAssemblyError` instances.
---
---@class dreamwork.std.WebAssemblyErrorClass : dreamwork.std.WebAssemblyError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.WebAssemblyError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( message: ( string | nil ) ): dreamwork.std.WebAssemblyError
local WebAssemblyErrorClass = class.create( WebAssemblyError )
std.WebAssemblyError = WebAssemblyErrorClass


--- Browser side of the runtime: loads one module per page and answers requests through `dwasm.*`.
---
--- Every request replies with `dwasm.reply( id, ok, payload )`, `payload` is a JSON array of results
--- (`{"i64":"..."}` for BigInt, `{"f":"NaN"}` for non-finite floats and `-0`) or the error message.
local RUNTIME_HTML = [[<!DOCTYPE html><html><head><meta charset="utf-8"><script>
(function(){
var W={p:null,i:null,s:{}};
function b64d(s){var b=atob(s),n=b.length,u=new Uint8Array(n);for(var i=0;i<n;i++)u[i]=b.charCodeAt(i);return u}
function b64e(u){var s='';for(var i=0;i<u.length;i+=32768)s+=String.fromCharCode.apply(null,u.subarray(i,i+32768));return btoa(s)}
function enc(v){return JSON.stringify(v,function(k,x){if(typeof x==='bigint')return{i64:x.toString()};if(typeof x==='number'&&(!isFinite(x)||(x===0&&1/x<0)))return{f:x===0?'-0':String(x)};return x})}
function msg(e){return(e&&e.message!==undefined)?((e.name&&e.name!=='Error'?e.name+': ':'')+e.message):String(e)}
var FEAT={simd:'SIMD128',eh:'exception handling',reftypes:'reference types','return-call':'tail calls',threads:'threads',gc:'GC',memory64:'memory64','extended-const':'extended constant expressions'};
function hint(e){var s=msg(e),f=/--experimental-wasm-([\w-]+)/.exec(s),n=f?(FEAT[f[1] ]||f[1]):(/<(Exception|Tag)>/.test(s)?FEAT.eh:null);if(!n)return s;var v=/Chrome\/(\d+)/.exec(navigator.userAgent);return s+' [the module uses WebAssembly '+n+', which Chromium '+(v?v[1]:'?')+' does not support: rebuild it for the MVP feature set, e.g. emcc -mcpu=mvp -msign-ext -mnontrapping-fptoint -mbulk-memory -mmutable-globals -sMIN_CHROME_VERSION='+(v?v[1]:'86')+' without -msimd128 / -fwasm-exceptions]'}
function ready(mod){var e=mod?WebAssembly.Module.exports(mod):[],l=e.map(function(d){var s=W.s[d.name];return(s&&d.kind==='function')?{name:d.name,kind:d.kind,params:s.p,results:s.r}:{name:d.name,kind:d.kind}}),h={};e.forEach(function(d){h[d.name]=1});if(W.m)for(var k in W.m)if(!h[k]&&typeof W.m[k]==='function')l.push({name:k,kind:'function'});dwasm.ready(JSON.stringify(l))}
function glue(u,src){
var m=/\bexport\s+default\s+([\w$]+)/.exec(src)||/\bexport\s*\{\s*([\w$]+)\s+as\s+default\s*\}/.exec(src)||/module\.exports\s*=\s*([\w$]+)/.exec(src)||/^(?:var|let|const)\s+([\w$]+)\s*=/m.exec(src);
if(!m)throw new Error('Emscripten factory not found (link with -sMODULARIZE)');
var factory=(0,eval)(src.replace(/\bexport\s+default\s+[\w$]+\s*;?|\bexport\s*\{[^}]*\}\s*;?/g,'').replace(/import\.meta\.url/g,'location.href').replace(/import\.meta/g,'({url:location.href})')+'\n;'+m[1]);
if(typeof factory!=='function')throw new Error("Emscripten factory '"+m[1]+"' is not a function (link with -sMODULARIZE)");
var mod=null,cfg={locateFile:function(p){return p}};
if(u)cfg.instantiateWasm=function(imp,recv){WebAssembly.instantiate(u,imp).then(function(r){W.i=r.instance;mod=r.module;recv(r.instance,r.module)},function(e){dwasm.fail(hint(e))});return{}};
return factory(cfg).then(function(M){W.m=M;if(!W.i)W.i={exports:{}};ready(mod)})}
function sigs(u){
var p=8,T=[],F=[],R={},V={127:'i32',126:'i64',125:'f32',124:'f64',123:'v128',112:'funcref',111:'externref'};
function b(){return u[p++]}
function n(){var r=0,s=1,x;do{x=u[p++];r+=(x&127)*s;s*=128}while(x&128);return r}
function str(){var l=n(),s=new TextDecoder().decode(u.subarray(p,p+l));p+=l;return s}
function vt(){var t=V[b()];if(!t)throw 0;return t}
function vec(f){var c=n(),a=[];for(var i=0;i<c;i++)a.push(f());return a}
function lim(){var f=b();n();if(f&1)n()}
try{while(p<u.length){var id=b(),sz=n(),e=p+sz;
if(id===1)T=vec(function(){if(b()!==96)throw 0;var a=vec(vt);return{p:a,r:vec(vt)}});
else if(id===2)vec(function(){str();str();var k=b();if(k===0)F.push(T[n()]);else if(k===1){b();lim()}else if(k===2)lim();else if(k===3){b();b()}else throw 0});
else if(id===3)vec(function(){F.push(T[n()])});
else if(id===7)vec(function(){var m=str(),k=b(),i=n();if(k===0&&F[i])R[m]=F[i]});
p=e}}catch(x){}
return R}
function ok(id,v){dwasm.reply(id,true,enc(v))}
function op(id,f){if(!W.p){dwasm.reply(id,false,'module is not loaded');return}W.p.then(f).then(function(v){ok(id,v)}).catch(function(e){dwasm.reply(id,false,msg(e))})}
function ex(n,c,t){var v=W.i.exports[n];if(!(v instanceof c))throw new Error("export '"+n+"' is not a "+t);return v}
function mem(n){if(n)return ex(n,WebAssembly.Memory,'memory');var e=W.i.exports;for(var k in e)if(e[k] instanceof WebAssembly.Memory)return e[k];throw new Error('module exports no memory')}
window.__dw={
load:function(b,spec,g){
if(typeof WebAssembly!=='object'){dwasm.fail('WebAssembly is not supported by this browser (x86-64 Chromium branch required)');return}
var u=b.length?b64d(b):null;W.s=u?sigs(u):{};
if(g!=null){W.p=Promise.resolve().then(function(){return glue(u,g)});W.p.catch(function(e){dwasm.fail(hint(e))});return}
W.p=WebAssembly.compile(u).then(function(mod){
var imp={};
WebAssembly.Module.imports(mod).forEach(function(d){
var m=imp[d.module]||(imp[d.module]={}),s=spec[d.module],v=s&&s[d.name];
if(v===true)m[d.name]=function(){dwasm.call(d.module,d.name,enc([].slice.call(arguments)))};
else if(typeof v==='number')m[d.name]=function(){return v};
else if(typeof v==='string')m[d.name]=(0,eval)('('+v+')');
else if(d.kind==='function')m[d.name]=function(){throw new Error("missing import '"+d.module+"."+d.name+"'")}});
return WebAssembly.instantiate(mod,imp).then(function(inst){
W.i=inst;
ready(mod)})});
W.p.catch(function(e){dwasm.fail(hint(e))})},
call:function(id,n,a){op(id,function(){if(W.m&&typeof W.m[n]==='function'){var v=W.m[n].apply(W.m,a);return v===undefined?[]:[v]}var f=W.i.exports[n];if(typeof f!=='function')throw new Error("export '"+n+"' is not a function");var s=W.s[n];if(s)for(var i=0;i<s.p.length;i++)if(s.p[i]==='i64')a[i]=BigInt(a[i]===undefined?0:a[i]);var r=f.apply(null,a);if(s)return s.r.length===0?[]:(s.r.length===1?[r]:r);return r===undefined?[]:(Array.isArray(r)?r:[r])})},
read:function(id,n,o,l){op(id,function(){return[b64e(new Uint8Array(mem(n).buffer,o,l))]})},
write:function(id,n,o,b){op(id,function(){new Uint8Array(mem(n).buffer).set(b64d(b),o);return[]})},
size:function(id,n){op(id,function(){return[mem(n).buffer.byteLength]})},
grow:function(id,n,d){op(id,function(){return[mem(n).grow(d)]})},
get:function(id,n){op(id,function(){return[ex(n,WebAssembly.Global,'global').value]})},
eval:function(id,c){op(id,function(){var f;try{f=new Function('Module','exports','return ('+c+'\n)')}catch(e){f=new Function('Module','exports',c)}return Promise.resolve(f(W.m,W.i.exports)).then(function(v){return v===undefined?[]:[v]})})},
set:function(id,n,v){op(id,function(){var g=ex(n,WebAssembly.Global,'global');g.value=(typeof g.value==='bigint')?BigInt(v):v;return[]})}
};
})();
</script></head><body></body></html>]]


---@alias dreamwork.std.WebAssembly.ValueType
---| "i32"
---| "i64" # Arrives in Lua as `BigInteger`; accepts `BigInteger`, integers or decimal strings.
---| "f32"
---| "f64"
---| "v128" # Not callable from JavaScript.
---| "funcref"
---| "externref"

--- [SHARED AND MENU]
---
--- Description of one module export.
---
--- `params` / `results` are present for functions when the module type section could be parsed,
--- never for `Module` functions of an Emscripten glue.
---
---@class dreamwork.std.WebAssembly.Export
---@field name string The export name.
---@field kind "function" | "memory" | "global" | "table" The export kind.
---@field params dreamwork.std.WebAssembly.ValueType[] | nil Function parameter types.
---@field results dreamwork.std.WebAssembly.ValueType[] | nil Function result types.

--- Lua side of an import: a Lua function (fire-and-forget, JS receives `undefined`)
--- a numeric constant returned by the imported function, or a JavaScript expression evaluated in the page (function, `WebAssembly.Memory`, `WebAssembly.Global`, ...).
---
---@alias dreamwork.std.WebAssembly.Import fun( ...: any ) | string | number

---@alias dreamwork.std.WebAssembly.Imports table<string, table<string, dreamwork.std.WebAssembly.Import>>

---@alias dreamwork.std.WebAssembly.Decoder fun( values: any[] ): any

--- Live instances by id, bridge callbacks resolve their owner through it so the
--- `WebClient` (kept alive by the engine panel) never holds the `WebAssembly` object strongly.
---
---@type table<integer, dreamwork.std.WebAssembly>
local instances = {}
gc_setTableRules( instances, false, true )

---@type integer
local instance_count = 0

---@type table<dreamwork.std.WebAssembly, dreamwork.std.WebClient>
local clients = {}
gc_setTableRules( clients, true, false )

---@type table<dreamwork.std.WebAssembly, dreamwork.std.Future>
local loads = {}
gc_setTableRules( loads, true, false )

---@type table<dreamwork.std.WebAssembly, dreamwork.std.WebAssembly.Export[]>
local export_lists = {}
gc_setTableRules( export_lists, true, false )

---@type table<dreamwork.std.WebAssembly, table<string, dreamwork.std.WebAssembly.Export>>
local export_maps = {}
gc_setTableRules( export_maps, true, false )

---@type table<dreamwork.std.WebAssembly, dreamwork.std.WebAssembly.Imports>
local import_tables = {}
gc_setTableRules( import_tables, true, false )

---@type table<dreamwork.std.WebAssembly, table<integer, dreamwork.std.Future>>
local pending_futures = {}
gc_setTableRules( pending_futures, true, false )

---@type table<dreamwork.std.WebAssembly, table<integer, dreamwork.std.WebAssembly.Decoder>>
local pending_decoders = {}
gc_setTableRules( pending_decoders, true, false )

---@type table<dreamwork.std.WebAssembly, integer>
local request_counts = {}
gc_setTableRules( request_counts, true, false )

---@type table<dreamwork.std.WebAssembly, table>
local export_proxies = {}
gc_setTableRules( export_proxies, true, false )


local driver = _G.wasm
local native = ( std.LUA_SERVER or std.LUA_CLIENT ) and raw_type( driver ) == "table"
    and raw_type( driver.submit ) == "function" and raw_type( driver.poll ) == "function" and driver
local native_ids = {}
gc_setTableRules( native_ids, true, false )

--- Converts a JS → Lua payload value (`{"i64":...}` / `{"f":...}` markers) into a Lua value.
---
---@param value any
---@return any
local function decode_value( value )
    if raw_type( value ) == "table" then
        local i64 = value.i64
        if i64 ~= nil then
            return BigInteger( i64 )
        end

        local f = value.f
        if f == "NaN" then
            return math_nan
        elseif f == "Infinity" then
            return math_huge
        elseif f == "-Infinity" then
            return -math_huge
        elseif f == "-0" then
            return negative_zero
        end
    end

    return value
end

--- Decodes a JSON payload array into a Lua array, returns it and its length.
---
---@param payload string
---@return any[] values
---@return integer count
local function decode_values( payload )
    local values = json_deserialize( payload )

    ---@cast values any[]
    local count = #values

    for i = 1, count, 1 do
        values[ i ] = decode_value( values[ i ] )
    end

    return values, count
end

--- Encodes a Lua value as a JavaScript literal.
---
---@param value any
---@return string
local function encode_value( value, native_mode )
    if raw_type( value ) == "number" then
        if value ~= value then
            return native_mode and '"NaN"' or "NaN"
        elseif value == math_huge then
            return native_mode and '"Infinity"' or "Infinity"
        elseif value == -math_huge then
            return native_mode and '"-Infinity"' or "-Infinity"
        elseif native_mode and value == 0 and 1 / value == -math_huge then
            return "-0.0"
        end

        return string_format( "%.17g", value )
    elseif isBigInteger( value ) then
        return '"' .. value:toString( 10 ) .. '"'
    elseif value == nil then
        return native_mode and "null" or "undefined"
    elseif raw_type( value ) == "string" or raw_type( value ) == "boolean" then
        return json_encode( value )
    end

    error( ValueError( value, "WebAssembly values must be numbers, BigIntegers, strings, booleans or nil" ), 2 )
end

--- Encodes the export name and call arguments as `__dw.call` arguments.
---
---@param name string
---@param ... any
---@return string
local function encode_call( wasm, name, ... )
    local argument_count = raw_select( "#", ... )
    local arguments = { ... }

    for i = 1, argument_count, 1 do
        arguments[ i ] = encode_value( arguments[ i ], native_ids[ wasm ] )
    end

    return json_encode( name ) .. ",[" .. table_concat( arguments, ",", 1, argument_count ) .. "]"
end

--- Export results: nothing, the single value, or an array for multi-value returns.
---
---@param values any[]
---@return any | any[] | nil
local function decode_results( values )
    local count = #values
    if count == 0 then
        return nil
    elseif count == 1 then
        return values[ 1 ]
    end

    return values
end

---@param values any[]
---@return any
local function decode_first( values )
    return values[ 1 ]
end

---@param values any[]
---@return string
local function decode_bytes( values )
    return base64_decode( values[ 1 ] )
end

---@return nil
local function decode_nothing()
    return nil
end

if native then
    hook.Add( "Think", "dreamwork.WebAssembly", function()
        for _ = 1, 64 do
            local message, bytes = native.poll()
            if message == nil then return end
            local reply = json_deserialize( message )
            local instance = instances[ reply.id ]
            if instance and native_ids[ instance ] then
                if reply.event == "load" then
                    local future = loads[ instance ]
                    if reply.error then
                        future:setError( reply.error, WebAssemblyErrorClass )
                    else
                        local map = {}
                        for _, item in ipairs( reply.values ) do map[ item.name ] = item end
                        export_lists[ instance ], export_maps[ instance ] = reply.values, map
                        future:setResult( true )
                    end
                elseif reply.event == "import" then
                    local fn = import_tables[ instance ][ reply.group ][ reply.name ]
                    local args = reply.args
                    for i = 1, #args do args[i] = decode_value( args[i] ) end
                    exceptions_call( fn, table_unpack( args ) )
                else
                    local future = pending_futures[ instance ][ reply.request ]
                    local decoder = pending_decoders[ instance ][ reply.request ]
                    pending_futures[ instance ][ reply.request ] = nil
                    pending_decoders[ instance ][ reply.request ] = nil
                    if future then
                        if reply.error then
                            future:setError( reply.error, WebAssemblyErrorClass )
                        elseif decoder == decode_bytes then
                            future:setResult( bytes )
                        else
                            local values = reply.values
                            for i = 1, #values do values[i] = decode_value( values[i] ) end
                            future:setResult( decoder( values ) )
                        end
                    end
                end
            end
        end
    end )
end

--- Fails every pending request (and the load) of `wasm` with `message`.
---
---@param wasm dreamwork.std.WebAssembly
---@param message string
local function fail_all( wasm, message )
    local load = loads[ wasm ]
    if load ~= nil and load:isPending() then
        ---@diagnostic disable-next-line: param-type-mismatch
        load:setError( message, WebAssemblyErrorClass )
    end

    local futures = pending_futures[ wasm ]
    if futures == nil then return end

    pending_futures[ wasm ] = {}
    pending_decoders[ wasm ] = {}

    for _, future in raw_pairs( futures ) do
        if future:isPending() then
            ---@diagnostic disable-next-line: param-type-mismatch
            future:setError( message, WebAssemblyErrorClass )
        end
    end
end

--- Returns `true` while the hosting client of `wasm` is alive.
---
---@param wasm dreamwork.std.WebAssembly
---@return boolean
local function is_alive( wasm )
    local client = clients[ wasm ]
    return native_ids[ wasm ] ~= nil or ( client ~= nil and not client:isClosed() )
end

--- Returns the live client of `wasm`; throws when closed.
---
---@param wasm dreamwork.std.WebAssembly
---@return dreamwork.std.WebClient
local function require_client( wasm )
    if not is_alive( wasm ) then
        error( WebAssemblyErrorClass( "WebAssembly instance is closed" ), 2 )
    end

    return clients[ wasm ]
end

--- Sends `__dw.<method>( id, <arguments> )` to the page and returns the reply future.
---
---@param wasm dreamwork.std.WebAssembly
---@param decoder dreamwork.std.WebAssembly.Decoder
---@param method string
---@param arguments string Already encoded JS arguments, after the request id.
---@return dreamwork.std.Future<any>
local function request( wasm, decoder, method, arguments, bytes )
    local client = require_client( wasm )

    local id = (request_counts[ wasm ] or 0) + 1
    request_counts[ wasm ] = id

    local future = Future()
    pending_futures[ wasm ][ id ] = future
    pending_decoders[ wasm ][ id ] = decoder

    if native_ids[ wasm ] then
        local header = string_format( '{"id":%d,"request":%d,"op":"%s","args":[%s]}', native_ids[ wasm ], id, method, arguments )
        native.submit( header, bytes )
        return future
    end

    client:run( string_format( "__dw.%s(%d,%s)", method, id, arguments ) )

    return future
end

--- Encodes an optional memory export name as a JS literal.
---
---@param name string | nil
---@return string
local function encode_memory( name )
    if name == nil then
        return "null"
    end

    return json_encode( name )
end

-- errors of the helpers below blame the caller of the public method
exceptions_hide( encode_value, encode_call, require_client, request )


--- [SHARED AND MENU]
---
--- A WebAssembly module hosted by the native WAMR module or by a Chromium WebClient.
---
--- Both backends dispatch calls asynchronously. Methods marked `@async` must run inside
--- a coroutine (`futures.run`), the `invoke` / `*Future` style methods return a `Future` for plain callbacks.
---
--- Values: `i32` / `f32` / `f64` are Lua numbers, `i64` is a `BigInteger` (integers and
--- decimal strings are accepted as arguments). Multi-value results come back as an array.
---
--- Imported functions can return a fixed numeric value or notify Lua asynchronously.
--- JavaScript import expressions and Emscripten glue require a WebClient.
---
--- Emscripten builds that need their JS glue (Embind, `-sMODULARIZE`, classic or `-sEXPORT_ES6`) load by
--- passing the glue source instead of `imports`; `exports` then also lists the `Module` functions
--- (Embind functions, `_name` wrappers), and `evaluate` reaches anything else, e.g. Embind classes.
---
--- Prefers gmsv_wasm on the server and gmcl_wasm on the client when installed.
--- Garry's Mod's browser provides the client fallback.
--- Its Chromium 86 has no SIMD128, Wasm exceptions or reference types: modules must be built
--- for the MVP feature set (+ sign-ext, non-trapping float-to-int, bulk memory, mutable globals),
--- a compile error names the missing feature.
---
---@class dreamwork.std.WebAssembly : dreamwork.std.Object
---@field __class dreamwork.std.WebAssemblyClass
---@field exports table<string, async fun( ...: any ): ...: any> Async callable proxy: `wasm.exports.add( 2, 3 )` behaves like `wasm:call( "add", 2, 3 )`.
---@field client ( dreamwork.std.WebClient | nil ) The hosting `WebClient`, or nil for native and closed instances.
local WebAssembly = class.base( "WebAssembly", true, nil )

---@type table<string, function>
local exports_metatable = {}

---@param proxy table
---@param name string
---@return function
function exports_metatable.__index( proxy, name )
    local holder = proxy[ exports_metatable ]

    local fn = function( ... )
        local wasm = holder[ 1 ]
        if wasm == nil then
            error( WebAssemblyErrorClass( "WebAssembly instance was collected" ), 2 )
        end

        return wasm:call( name, ... )
    end

    proxy[ name ] = fn
    return fn
end

---@param key string
---@return any
---@protected
function WebAssembly:__index( key )
    if key == "exports" then
        local proxy = export_proxies[ self ]
        if proxy == nil then
            -- the proxy is a value of a weak-keyed table, it must reference `self` weakly
            local holder = { self }
            gc_setTableRules( holder, false, true )

            proxy = { [ exports_metatable ] = holder }
            setmetatable( proxy, exports_metatable )
            export_proxies[ self ] = proxy
        end

        return proxy
    elseif key == "client" then
        local client = clients[ self ]
        if client ~= nil and not client:isClosed() then
            return client
        end

        return nil
    end

    return raw_index( WebAssembly, key )
end

---@return string
---@protected
function WebAssembly:__represent()
    local load = loads[ self ]

    local status
    if not is_alive( self ) then
        status = "closed"
    elseif load:isPending() then
        status = "loading"
    elseif load:error() ~= nil then
        status = "failed"
    else
        status = "ready"
    end

    return string_format( "%s: %p [%s]", type( self ), self, status )
end

---@param binary string The raw `.wasm` module bytes, `""` for a `-sSINGLE_FILE` Emscripten glue.
---@param imports ( dreamwork.std.WebAssembly.Imports | string )? Import object, `{ env = { log = function( x ) end, now = "() => Date.now()" } }`, or the source of the Emscripten JS glue that builds them.
---@protected
function WebAssembly:__init( binary, imports )
    ---@type table<string, table<string, boolean | string>>
    local spec = {}

    ---@type string | nil
    local glue

    if raw_type( imports ) == "string" then
        ---@cast imports string
        glue, imports = imports, nil
    elseif imports ~= nil then
        ---@cast imports dreamwork.std.WebAssembly.Imports

        for module_name, entries in raw_pairs( imports ) do
            if not (raw_type( module_name ) == "string" and raw_type( entries ) == "table") then
                error( ValueError( module_name, "WebAssembly import modules must map names to tables" ), 4 )
            end

            local module_spec = {}

            for name, value in raw_pairs( entries ) do
                if raw_type( value ) == "function" then
                    module_spec[ name ] = true
                elseif raw_type( value ) == "string" or raw_type( value ) == "number" then
                    module_spec[ name ] = value
                else
                    error( ValueError( value, string_format( "import '%s.%s' must be a Lua function, numeric constant or JavaScript expression", module_name, raw_tostring( name ) ) ), 4 )
                end
            end

            spec[ module_name ] = module_spec
        end
    end

    instance_count = ( native and native.sequence or instance_count ) + 1
    if native then native.sequence = instance_count end
    local uid = instance_count
    instances[ uid ] = self

    loads[ self ] = Future()
    pending_futures[ self ] = {}
    pending_decoders[ self ] = {}
    import_tables[ self ] = imports or {}

    local native_mode = native and glue == nil
    for _, entries in raw_pairs( spec ) do
        for _, value in raw_pairs( entries ) do
            if raw_type( value ) == "string" then native_mode = false end
        end
    end
    if native_mode then
        native_ids[ self ] = uid
        native.submit( json_serialize( { id = uid, op = "load", imports = spec } ), binary )
        return
    end
    if WebClient == nil then
        loads[ self ]:setError( "JavaScript imports require WebClient", WebAssemblyErrorClass )
        return
    end

    local client = WebClient()
    clients[ self ] = client

    -- Bridge callbacks capture `uid` only, see `instances`.

    client:bind( "dwasm.ready", function( exports_json )
        local wasm = instances[ uid ]
        if wasm == nil then return end

        local list = json_deserialize( exports_json )

        ---@cast list dreamwork.std.WebAssembly.Export[]

        ---@type table<string, dreamwork.std.WebAssembly.Export>
        local map = {}

        for i = 1, #list, 1 do
            local export = list[ i ]
            map[ export.name ] = export
        end

        export_lists[ wasm ] = list
        export_maps[ wasm ] = map

        local load = loads[ wasm ]
        if load:isPending() then
            load:setResult( true )
        end
    end )

    client:bind( "dwasm.fail", function( message )
        local wasm = instances[ uid ]
        if wasm == nil then return end

        local load = loads[ wasm ]
        if load:isPending() then
            ---@diagnostic disable-next-line: param-type-mismatch
            load:setError( message, WebAssemblyErrorClass )
        end
    end )

    client:bind( "dwasm.reply", function( id, success, payload )
        local wasm = instances[ uid ]
        if wasm == nil then return end

        local futures = pending_futures[ wasm ]
        local future = futures[ id ]
        if future == nil then return end

        local decoders = pending_decoders[ wasm ]
        local decoder = decoders[ id ]

        futures[ id ] = nil
        decoders[ id ] = nil

        if not future:isPending() then return end

        if success then
            future:setResult( decoder( (decode_values( payload )) ) )
        else
            ---@diagnostic disable-next-line: param-type-mismatch
            future:setError( payload, WebAssemblyErrorClass )
        end
    end )

    client:bind( "dwasm.call", function( module_name, name, arguments_json )
        local wasm = instances[ uid ]
        if wasm == nil then return end

        local entries = import_tables[ wasm ][ module_name ]
        local fn = entries and entries[ name ]

        if raw_type( fn ) == "function" then
            ---@cast fn function
            local values, count = decode_values( arguments_json )
            exceptions_call( fn, table_unpack( values, 1, count ) )
        end
    end )

    client:attach( "destroy", function()
        local wasm = instances[ uid ]
        if wasm ~= nil then
            fail_all( wasm, "WebAssembly instance was closed" )
        end
    end )

    client.html = RUNTIME_HTML
    -- old browsers (Awesomium) have no WebAssembly and don't run the runtime script, the load fails here instead of never settling
    client:run( string_format(
        "if(typeof WebAssembly!=='object')dwasm.fail('WebAssembly is not supported by this browser, Chromium is required ('+navigator.userAgent+')');" ..
        "else if(!window.__dw)dwasm.fail('the WebAssembly runtime script failed to start ('+navigator.userAgent+')');" ..
        "else __dw.load(%s,%s,%s)",
        json_encode( base64_encode( binary ) ), json_serialize( spec ), glue == nil and "null" or json_encode( glue ) ) )
end

---@protected
local function release_instance( self )
    local id = native_ids[ self ]
    if id then
        native_ids[ self ] = nil
        native.submit( json_serialize( { op = "close", id = id } ) )
    end
    local client = clients[ self ]
    if client ~= nil then
        client:close()
    end
end

---@return boolean is_valid
---@protected
WebAssembly.__gc = release_instance

function WebAssembly:__isvalid()
    return is_alive( self )
end

--- [SHARED AND MENU]
---
--- Returns `true` once the module is compiled and instantiated.
---
---@return boolean is_ready
---@nodiscard
function WebAssembly:isReady()
    local load = loads[ self ]
    return load:isFinished() and load:error() == nil and is_alive( self )
end

--- [SHARED AND MENU]
---
--- Returns the `Future` resolved once the module is instantiated, failed with a `WebAssemblyError`
--- on compile / link errors.
---
---@return dreamwork.std.Future<boolean> future
---@nodiscard
function WebAssembly:getLoadFuture()
    return loads[ self ]
end

--- [SHARED AND MENU]
---
--- Waits until the module is instantiated; throws a `WebAssemblyError` if compiling or linking failed.
---
---@return dreamwork.std.WebAssembly self
---@async
function WebAssembly:await()
    loads[ self ]:await()
    return self
end

--- [SHARED AND MENU]
---
--- Returns the module exports, `nil` until ready. Do not modify the returned tables.
---
---@return dreamwork.std.WebAssembly.Export[] | nil exports
---@nodiscard
function WebAssembly:getExports()
    return export_lists[ self ]
end

--- [SHARED AND MENU]
---
--- Returns the description of the export `name`, `nil` if missing or not ready yet.
---
---@param name string
---@return dreamwork.std.WebAssembly.Export | nil export
---@nodiscard
function WebAssembly:getExport( name )
    local map = export_maps[ self ]
    if map ~= nil then
        return map[ name ]
    end

    return nil
end

--- [SHARED AND MENU]
---
--- Calls the exported function `name`, returning a `Future` with its result
--- (`nil`, the single value, or an array for multi-value returns).
---
--- Calls made before the module is ready are queued in the page.
---
---@param name string The export name.
---@param ... any Arguments: numbers, `BigInteger`s (`i64`), strings or booleans.
---@return dreamwork.std.Future<any> future
function WebAssembly:invoke( name, ... )
    return request( self, decode_results, "call", encode_call( self, name, ... ) )
end

--- [SHARED AND MENU]
---
--- Calls the exported function `name` and waits for its results.
---
--- ```lua
--- futures.run( function()
---     print( wasm:call( "add", 2, 3 ) ) -- 5
--- end )
--- ```
---
---@param name string The export name.
---@param ... any Arguments: numbers, `BigInteger`s (`i64`), strings or booleans.
---@return any ... The results, multi-value returns are unpacked.
---@async
function WebAssembly:call( name, ... )
    local result = request( self, decode_results, "call", encode_call( self, name, ... ) ):await()

    local export = self:getExport( name )
    if export ~= nil and export.results ~= nil and #export.results > 1 then
        ---@cast result any[]
        return table_unpack( result, 1, #export.results )
    end

    return result
end

--- [SHARED AND MENU]
---
--- Evaluates JavaScript in the page and returns a `Future` with its JSON-compatible result.
---
--- `code` is an expression or, if it is not one, a function body (`return` the result);
--- `Module` (Emscripten glue only) and `exports` (the raw instance exports) are in scope,
--- promises are awaited.
---
---@param code string The JavaScript code.
---@return dreamwork.std.Future<any> future
function WebAssembly:evaluateFuture( code )
    return request( self, decode_first, "eval", json_encode( code ) )
end

--- [SHARED AND MENU]
---
--- Evaluates JavaScript in the page and waits for its JSON-compatible result.
---
--- ```lua
--- futures.run( function()
---     wasm:evaluate( "globalThis.world = new Module.SteamAudioWorld( Module.defaultWorldConfig() ), 0" )
---     print( wasm:evaluate( "world.addSource( 1, 2, 3 )" ) )
--- end )
--- ```
---
---@param code string The JavaScript code: an expression, or a function body that `return`s; `Module` and `exports` are in scope.
---@return any result
---@async
function WebAssembly:evaluate( code )
    return request( self, decode_first, "eval", json_encode( code ) ):await()
end

--- [SHARED AND MENU]
---
--- Reads `length` bytes of linear memory starting at `offset`.
---
---@param offset integer The byte offset.
---@param length integer The number of bytes.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return dreamwork.std.Future<string> future
---@nodiscard
function WebAssembly:readFuture( offset, length, memory )
    return request( self, decode_bytes, "read", string_format( "%s,%d,%d", encode_memory( memory ), offset, length ) )
end

--- [SHARED AND MENU]
---
--- Reads `length` bytes of linear memory starting at `offset`.
---
---@param offset integer The byte offset.
---@param length integer The number of bytes.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return string data
---@nodiscard
---@async
function WebAssembly:read( offset, length, memory )
    return request( self, decode_bytes, "read", string_format( "%s,%d,%d", encode_memory( memory ), offset, length ) ):await()
end

--- [SHARED AND MENU]
---
--- Writes `data` into linear memory at `offset`.
---
---@param offset integer The byte offset.
---@param data string The bytes to write.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return dreamwork.std.Future<nil> future
function WebAssembly:writeFuture( offset, data, memory )
    if native_ids[ self ] then
        return request( self, decode_nothing, "write", string_format( "%s,%d", encode_memory( memory ), offset ), data )
    end
    return request( self, decode_nothing, "write", string_format( "%s,%d,%s", encode_memory( memory ), offset, json_encode( base64_encode( data ) ) ) )
end

--- [SHARED AND MENU]
---
--- Writes `data` into linear memory at `offset` and waits until it is written.
---
---@param offset integer The byte offset.
---@param data string The bytes to write.
---@param memory string? The memory export name, defaults to the first exported memory.
---@async
function WebAssembly:write( offset, data, memory )
    self:writeFuture( offset, data, memory ):await()
end

--- [SHARED AND MENU]
---
--- Returns the linear memory size in bytes.
---
---@param memory string? The memory export name, defaults to the first exported memory.
---@return integer size
---@nodiscard
---@async
function WebAssembly:getMemorySize( memory )
    return request( self, decode_first, "size", encode_memory( memory ) ):await()
end

--- [SHARED AND MENU]
---
--- Grows linear memory by `pages` 64 KiB pages, returns the previous size in pages.
---
---@param pages integer The number of pages to add.
---@param memory string? The memory export name, defaults to the first exported memory.
---@return integer previous_pages
---@async
function WebAssembly:growMemory( pages, memory )
    return request( self, decode_first, "grow", string_format( "%s,%d", encode_memory( memory ), pages ) ):await()
end

--- [SHARED AND MENU]
---
--- Returns the value of the exported global `name`.
---
---@param name string The global export name.
---@return number | dreamwork.std.BigInteger value
---@nodiscard
---@async
function WebAssembly:getGlobal( name )
    return request( self, decode_first, "get", json_encode( name ) ):await()
end

--- [SHARED AND MENU]
---
--- Sets the value of the exported mutable global `name`.
---
---@param name string The global export name.
---@param value number | string | dreamwork.std.BigInteger The new value, strings are decimal `i64` values.
---@async
function WebAssembly:setGlobal( name, value )
    request( self, decode_nothing, "set", json_encode( name ) .. "," .. encode_value( value, native_ids[ self ] ) ):await()
end

--- [SHARED AND MENU]
---
--- Destroys the hosting client, pending requests fail with a `WebAssemblyError`.
---
function WebAssembly:close()
    release_instance( self )

    fail_all( self, "WebAssembly instance was closed" )
end

--- [SHARED AND MENU]
---
--- The class used to create new `WebAssembly` instances.
---
--- ```lua
--- local wasm = std.WebAssembly( file.read( "add.wasm" ), {
---     env = {
---         log = function( value ) print( "wasm says", value ) end, -- Lua, fire-and-forget
---         now = "() => Date.now()" -- JavaScript expression
---     }
--- } )
---
--- std.futures.run( function()
---     wasm:await()
---     print( wasm.exports.add( 2, 3 ) ) -- 5
---     print( wasm:read( 0, 16 ) )
--- end )
--- ```
---
---@class dreamwork.std.WebAssemblyClass : dreamwork.std.WebAssembly, dreamwork.std.Class
---@field __base dreamwork.std.WebAssembly
---@overload fun( binary: string, imports: ( dreamwork.std.WebAssembly.Imports | string )? ): dreamwork.std.WebAssembly
std.WebAssembly = class.create( WebAssembly )
