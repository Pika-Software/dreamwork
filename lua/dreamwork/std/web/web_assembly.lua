---@class dreamwork.std
local std = dreamwork.std

---@class dreamwork.std.web
local web = std.web

local dreamwork_Logger = dreamwork.Logger
local dreamwork_getUpTime = dreamwork.getUpTime

local engine_hook = dreamwork.engine.hook

local class = std.class

local gc = std.gc
local gc_setTableRules = gc.setTableRules

local raw = std.raw
local raw_type = raw.type
local raw_error = raw.error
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
local pcall = std.pcall
local setmetatable = std.setmetatable
local isBigInteger = std.BigInteger.is

local exceptions = dreamwork.exceptions
local exceptions_call = exceptions.call
local exceptions_hide = exceptions.hide

local json = std.json
local json_encode = json.encode
local json_serialize = json.serialize
local json_deserialize = json.deserialize

local base64 = std.codec.base64
local base64_encode = base64.encode
local base64_decode = base64.decode

local Future = std.Future

local futures = std.futures
local futures_frame = futures.frame

local setTimeout = std.setTimeout
local clearTimeout = std.clearTimeout

local WebClient = std.web.Client
local BigInteger = std.BigInteger
local ValueError = std.ValueError

local LUA_CLIENT = std.lua.client
local LUA_SERVER = std.lua.server


--- [SHARED AND MENU]
---
--- An error raised by the WebAssembly runtime (compile / link / trap / bad export access)
--- or by a request to a closed or collected `web.Assembly` instance.
---
---@class dreamwork.std.web.AssemblyError : dreamwork.std.Error
---@field __class dreamwork.std.web.AssemblyErrorClass
---@field __parent dreamwork.std.Error
---@field message string | nil The error message reported by the browser.
local WebAssemblyError = class.base( "WebAssemblyError", false, std.Error )

--- [SHARED AND MENU]
---
--- The class used to create new `web.AssemblyError` instances.
---
---@class dreamwork.std.web.AssemblyErrorClass : dreamwork.std.web.AssemblyError, dreamwork.std.ErrorClass
---@field __base dreamwork.std.web.AssemblyError
---@field __parent dreamwork.std.ErrorClass
---@overload fun( message: ( string | nil ) ): dreamwork.std.web.AssemblyError
local WebAssemblyErrorClass = class.create( WebAssemblyError )
web.AssemblyError = WebAssemblyErrorClass


--- Browser side of the runtime, shared by pages and Web Workers: loads one module and answers
--- requests through `dwasm.*` ( the WebClient bridge in a page, `postMessage` to the host page in a worker ).
---
--- Every request replies with `dwasm.reply( id, ok, payload )`, `payload` is a JSON array of results
--- (`{"i64":"..."}` for BigInt, `{"f":"NaN"}` for non-finite floats and `-0`) or the error message.
local RUNTIME_JS = [[
var W={p:null,i:null,s:{}};
function b64d(s){var b=atob(s),n=b.length,u=new Uint8Array(n);for(var i=0;i<n;i++)u[i]=b.charCodeAt(i);return u}
function b64e(u){var s='';for(var i=0;i<u.length;i+=32768)s+=String.fromCharCode.apply(null,u.subarray(i,i+32768));return btoa(s)}
function enc(v){return JSON.stringify(v,function(k,x){if(typeof x==='bigint')return{i64:x.toString()};if(typeof x==='number'&&(!isFinite(x)||(x===0&&1/x<0)))return{f:x===0?'-0':String(x)};return x})}
function msg(e){return(e&&e.message!==undefined)?((e.name&&e.name!=='Error'?e.name+': ':'')+e.message):String(e)}
var FEAT={simd:'SIMD128',eh:'exception handling',reftypes:'reference types','return-call':'tail calls',threads:'threads',gc:'GC',memory64:'memory64','extended-const':'extended constant expressions'};
function hint(e){var s=msg(e),f=/--experimental-wasm-([\w-]+)/.exec(s),n=f?(FEAT[f[1] ]||f[1]):(/<(Exception|Tag)>/.test(s)?FEAT.eh:null);if(!n)return s;var v=/Chrome\/(\d+)/.exec(navigator.userAgent);return s+' [the module uses WebAssembly '+n+', which Chromium '+(v?v[1]:'?')+' does not support: rebuild it for the MVP feature set, e.g. emcc -mcpu=mvp -msign-ext -mnontrapping-fptoint -mbulk-memory -mmutable-globals -sMIN_CHROME_VERSION='+(v?v[1]:'86')+' without -msimd128 / -fwasm-exceptions]'}
function ready(mod){var e=mod?WebAssembly.Module.exports(mod):[],l=e.map(function(d){var s=W.s[d.name];return(s&&d.kind==='function')?{name:d.name,kind:d.kind,params:s.p,results:s.r}:{name:d.name,kind:d.kind}}),h={};e.forEach(function(d){h[d.name]=1});if(W.m)for(var k in W.m)if(!h[k]&&typeof W.m[k]==='function')l.push({name:k,kind:'function'});dwasm.ready(JSON.stringify(l))}
function glue(mp,src){
var m=/\bexport\s+default\s+([\w$]+)/.exec(src)||/\bexport\s*\{\s*([\w$]+)\s+as\s+default\s*\}/.exec(src)||/module\.exports\s*=\s*([\w$]+)/.exec(src)||/^(?:var|let|const)\s+([\w$]+)\s*=/m.exec(src);
if(!m)throw new Error('Emscripten factory not found (link with -sMODULARIZE)');
var factory=(0,eval)(src.replace(/\bexport\s+default\s+[\w$]+\s*;?|\bexport\s*\{[^}]*\}\s*;?/g,'').replace(/import\.meta\.url/g,'location.href').replace(/import\.meta/g,'({url:location.href})')+'\n;'+m[1]);
if(typeof factory!=='function')throw new Error("Emscripten factory '"+m[1]+"' is not a function (link with -sMODULARIZE)");
var mod=null,cfg={locateFile:function(p){return p}};
if(mp)cfg.instantiateWasm=function(imp,recv){mp.then(function(c){return WebAssembly.instantiate(c,imp).then(function(i){W.i=i;W.mod=mod=c;recv(i,c)})}).catch(function(e){dwasm.fail(hint(e))});return{}};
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
function boot(mp,spec,g){
if(g!=null){W.p=Promise.resolve().then(function(){return glue(mp,g)});W.p.catch(function(e){dwasm.fail(hint(e))});return}
W.p=(mp||Promise.reject(new Error('the module binary is empty'))).then(function(mod){
W.mod=mod;var imp={};
WebAssembly.Module.imports(mod).forEach(function(d){
var m=imp[d.module]||(imp[d.module]={}),s=spec[d.module],v=s&&s[d.name];
if(v===true)m[d.name]=function(){dwasm.call(d.module,d.name,enc([].slice.call(arguments)))};
else if(typeof v==='number')m[d.name]=function(){return v};
else if(typeof v==='string')m[d.name]=(0,eval)('('+v+')');
else if(d.kind==='function')m[d.name]=function(){throw new Error("missing import '"+d.module+"."+d.name+"'")}});
return WebAssembly.instantiate(mod,imp).then(function(inst){
W.i=inst;
ready(mod)})});
W.p.catch(function(e){dwasm.fail(hint(e))})}
function ok(id,v){dwasm.reply(id,true,enc(v))}
function op(id,f){if(!W.p){dwasm.reply(id,false,'module is not loaded');return}W.p.then(f).then(function(v){ok(id,v)}).catch(function(e){dwasm.reply(id,false,msg(e))})}
function ex(n,c,t){var v=W.i.exports[n];if(!(v instanceof c))throw new Error("export '"+n+"' is not a "+t);return v}
function mem(n){if(n)return ex(n,WebAssembly.Memory,'memory');var e=W.i.exports;for(var k in e)if(e[k] instanceof WebAssembly.Memory)return e[k];throw new Error('module exports no memory')}
function span(n,o,l){var b=mem(n).buffer;if(o<0||l<0||o+l>b.byteLength)throw new Error('memory access out of bounds');return new Uint8Array(b,o,l)}
self.__dw={
load:function(b,spec,g){
if(typeof WebAssembly!=='object'){dwasm.fail('WebAssembly is not supported by this browser, Chromium is required ('+navigator.userAgent+')');return}
var u=b.length?b64d(b):null;W.s=u?sigs(u):{};
boot(u?WebAssembly.compile(u):null,spec,g)},
init:function(mod,s,spec,g){W.s=s||{};boot(mod?Promise.resolve(mod):null,spec,g)},
sigs:sigs,b64d:b64d,hint:hint,
call:function(id,n,a){op(id,function(){if(W.m&&typeof W.m[n]==='function'){var v=W.m[n].apply(W.m,a);return v===undefined?[]:[v]}var f=W.i.exports[n];if(typeof f!=='function')throw new Error("export '"+n+"' is not a function");var s=W.s[n];if(s)for(var i=0;i<s.p.length;i++)if(s.p[i]==='i64')a[i]=BigInt(a[i]===undefined?0:a[i]);var r=f.apply(null,a);if(s)return s.r.length===0?[]:(s.r.length===1?[r]:r);return r===undefined?[]:(Array.isArray(r)?r:[r])})},
read:function(id,n,o,l){op(id,function(){return[b64e(span(n,o,l))]})},
write:function(id,n,o,b){op(id,function(){var d=b64d(b);span(n,o,d.length).set(d);return[]})},
size:function(id,n){op(id,function(){return[mem(n).buffer.byteLength]})},
grow:function(id,n,d){op(id,function(){return[mem(n).grow(d)]})},
get:function(id,n){op(id,function(){return[ex(n,WebAssembly.Global,'global').value]})},
eval:function(id,c){op(id,function(){var f;try{f=new Function('Module','exports','compiled','return ('+c+'\n)')}catch(e){f=new Function('Module','exports','compiled',c)}return Promise.resolve(f(W.m,W.i.exports,W.mod)).then(function(v){return v===undefined?[]:[v]})})},
set:function(id,n,v){op(id,function(){var g=ex(n,WebAssembly.Global,'global');g.value=(typeof g.value==='bigint')?BigInt(v):v;return[]})}
};
]]

--- A page hosting one module, `dwasm` is the WebClient bridge.
local RUNTIME_HTML = '<!DOCTYPE html><html><head><meta charset="utf-8"><script>\n(function(){\n' .. RUNTIME_JS .. '})();\n</script></head><body></body></html>'

--- A Web Worker hosting one module, `dwasm` posts to the host page, which forwards to Lua with the instance id.
local WORKER_JS = "var dwasm={ready:function(j){postMessage(['ready',j])},fail:function(m){postMessage(['fail',m])},reply:function(i,o,p){postMessage(['reply',i,o,p])},call:function(m,n,a){postMessage(['call',m,n,a])}};\n(function(){\n" .. RUNTIME_JS .. "})();\nonmessage=function(e){var d=e.data;__dw[d[0] ].apply(null,d.slice(1))};"

--- The shared page of worker instances: compiles each module once, hands the compiled module to every
--- worker started from it. Bridge calls carry the instance id first.
local HOST_HTML = '<!DOCTYPE html><html><head><meta charset="utf-8"><script id="w" type="text/plain">' .. WORKER_JS .. '</script><script>\n(function(){\n(function(){\n' .. RUNTIME_JS .. [[})();
var R=self.__dw,M={},K={},url=URL.createObjectURL(new Blob([document.getElementById('w').textContent],{type:'text/javascript'}));
self.__dwh={
module:function(k,b){var u=b.length?R.b64d(b):null;M[k]={s:u?R.sigs(u):{},p:u?WebAssembly.compile(u):null};if(M[k].p)M[k].p.catch(function(){})},
drop:function(k){delete M[k]},
spawn:function(id,k,spec,g){var m=M[k],w=new Worker(url);K[id]=w;
w.onmessage=function(e){var d=e.data;if(d[0]==='reply')dwasm.reply(id,d[1],d[2],d[3]);else if(d[0]==='ready')dwasm.ready(id,d[1]);else if(d[0]==='fail')dwasm.fail(id,d[1]);else dwasm.call(id,d[1],d[2],d[3])};
w.onerror=function(e){e.preventDefault();dwasm.fail(id,e.message||'the worker failed')};
if(!m.p){w.postMessage(['init',null,m.s,spec,g]);return}
m.p.then(function(c){if(K[id]===w)w.postMessage(['init',c,m.s,spec,g])},function(e){dwasm.fail(id,R.hint(e))})},
send:function(id,f,r){var w=K[id];if(!w){dwasm.reply(id,r,false,'WebAssembly instance is closed');return}w.postMessage([].slice.call(arguments,1))},
kill:function(id){var w=K[id];if(w){delete K[id];w.terminate()}}
};
})();
</script></head><body></body></html>]]


---@alias dreamwork.std.web.Assembly.ValueType
---| "i32"
---| "i64" # Arrives in Lua as `BigInteger`; accepts `BigInteger`, integers or decimal strings.
---| "f32"
---| "f64"
---| "v128" # Not callable from Lua.
---| "funcref"
---| "externref"

---@alias dreamwork.std.web.Assembly.Backend
---| "native" # gm_wasm (gmsv_wasm / gmcl_wasm): WAMR, runs on the server and the client.
---| "browser" # Chromium `web.Client`, client and menu only, features depend on the CEF build (`web.Client.features`).

--- [SHARED AND MENU]
---
--- Description of one module export.
---
--- `params` / `results` are present for functions when the signature is known,
--- never for `Module` functions of an Emscripten glue.
---
---@class dreamwork.std.web.Assembly.Export
---@field name string The export name.
---@field kind "function" | "memory" | "global" | "table" The export kind.
---@field params dreamwork.std.web.Assembly.ValueType[] | nil Function parameter types.
---@field results dreamwork.std.web.Assembly.ValueType[] | nil Function result types.
---@field index integer | nil Native backend: the export position used by the driver.

--- Lua side of an import: a Lua function, a numeric constant returned by the imported function,
--- or a JavaScript expression evaluated in the page (browser backend only).
---
--- The native backend calls Lua functions immediately during synchronous calls and from `poll`
--- for calls running on the worker thread; their first result is returned to the guest.
--- The browser backend calls them asynchronously and returns `undefined` to the guest.
---
---@alias dreamwork.std.web.Assembly.Import fun( ...: any ): any | string | number

---@alias dreamwork.std.web.Assembly.Imports table<string, table<string, dreamwork.std.web.Assembly.Import>>

--- [SHARED AND MENU]
---
--- Options of a `web.Assembly` instance.
---
---@class dreamwork.std.web.Assembly.Options
---@field backend dreamwork.std.web.Assembly.Backend? Forces a backend, picked automatically by default (native first).
---@field timeout integer? Native: deadline of synchronous calls in milliseconds, 5000 by default (the server freeze watchdog fires at 10 s).
---@field async_timeout integer? Native: deadline of worker-thread calls (`invoke`) in milliseconds, none by default.
---@field aot boolean? Native: accept a precompiled `.aot` module. Only works with a gm_wasm built with `GM_WASM_AOT` (off by default, `web.Assembly.features.native.aot`): AOT code is unverifiable native code and ignores deadlines.
---@field wasi boolean? Native: serve `wasi_snapshot_preview1` imports with the sandboxed shim (no files, no environment), `true` by default.
---@field stack_size integer? Native: Wasm operand stack size in bytes, 256 KiB by default.
---@field output ( fun( text: string, fd: integer ) )? Native: receives WASI stdout (1) / stderr (2), logged by default.
---@field worker boolean? Browser: run in a Web Worker of a page shared by all such instances instead of a page of its own: starts in milliseconds instead of half a second, compiles each module once, `close` terminates a running call. `evaluate` runs in the worker ( no DOM ) and `client` is nil. Native instances ignore it.

---@alias dreamwork.std.web.Assembly.Decoder fun( ...: any ): any

--- Live instances by browser id, bridge callbacks resolve their owner through it so the
--- `web.Client` (kept alive by the engine panel) never holds the `web.Assembly` object strongly.
---
---@type table<integer, dreamwork.std.web.Assembly>
local instances = {}
gc_setTableRules( instances, false, true )

---@type integer
local instance_count = 0

---@type table<dreamwork.std.web.Assembly, table>
local backends = {}
gc_setTableRules( backends, true, false )

---@type table<dreamwork.std.web.Assembly, dreamwork.std.web.Client>
local clients = {}
gc_setTableRules( clients, true, false )

--- Worker instances ( `options.worker` ): their id in the worker page and the page itself.
---
---@type table<dreamwork.std.web.Assembly, integer>
local worker_ids = {}
gc_setTableRules( worker_ids, true, false )

---@type table<dreamwork.std.web.Assembly, dreamwork.std.web.Client>
local worker_clients = {}
gc_setTableRules( worker_clients, true, false )

---@type table<dreamwork.std.web.Assembly, string>
local worker_binaries = {}
gc_setTableRules( worker_binaries, true, false )

---@type table<dreamwork.std.web.Assembly, dreamwork.std.Future>
local loads = {}
gc_setTableRules( loads, true, false )

---@type table<dreamwork.std.web.Assembly, dreamwork.std.web.Assembly.Export[]>
local export_lists = {}
gc_setTableRules( export_lists, true, false )

---@type table<dreamwork.std.web.Assembly, table<string, dreamwork.std.web.Assembly.Export>>
local export_maps = {}
gc_setTableRules( export_maps, true, false )

---@type table<dreamwork.std.web.Assembly, dreamwork.std.web.Assembly.Imports>
local import_tables = {}
gc_setTableRules( import_tables, true, false )

---@type table<dreamwork.std.web.Assembly, table<integer, dreamwork.std.Future>>
local pending_futures = {}
gc_setTableRules( pending_futures, true, false )

---@type table<dreamwork.std.web.Assembly, table<integer, dreamwork.std.web.Assembly.Decoder>>
local pending_decoders = {}
gc_setTableRules( pending_decoders, true, false )

---@type table<dreamwork.std.web.Assembly, integer>
local request_counts = {}
gc_setTableRules( request_counts, true, false )

---@type table<dreamwork.std.web.Assembly, table>
local export_proxies = {}
gc_setTableRules( export_proxies, true, false )

--- Fails every pending request (and the load) of `wasm` with `message`.
---
---@param wasm dreamwork.std.web.Assembly
---@param message string
local function fail_all( wasm, message )
    local load = loads[ wasm ]
    if load ~= nil and load:isPending() then
        ---@diagnostic disable-next-line: param-type-mismatch
        load:setError( message, WebAssemblyErrorClass )
    end

    local future_map = pending_futures[ wasm ]
    if future_map == nil then return end

    pending_futures[ wasm ] = {}
    pending_decoders[ wasm ] = {}

    for _, future in raw_pairs( future_map ) do
        if future:isPending() then
            ---@diagnostic disable-next-line: param-type-mismatch
            future:setError( message, WebAssemblyErrorClass )
        end
    end
end

--- Registers a pending request of `wasm`, returns its id and future.
---
---@param wasm dreamwork.std.web.Assembly
---@param decoder dreamwork.std.web.Assembly.Decoder
---@return integer request
---@return dreamwork.std.Future future
local function open_request( wasm, decoder )
    local request = (request_counts[ wasm ] or 0) + 1
    request_counts[ wasm ] = request

    local future = Future()
    pending_futures[ wasm ][ request ] = future
    pending_decoders[ wasm ][ request ] = decoder

    return request, future
end

--- Returns a future failed with `message`.
---
---@param message string
---@return dreamwork.std.Future future
local function failed_future( message )
    local future = Future()
    ---@diagnostic disable-next-line: param-type-mismatch
    future:setError( message, WebAssemblyErrorClass )
    return future
end

--- Stores the export list of a loaded instance.
---
---@param wasm dreamwork.std.web.Assembly
---@param list dreamwork.std.web.Assembly.Export[]
local function set_exports( wasm, list )
    ---@type table<string, dreamwork.std.web.Assembly.Export>
    local map = {}

    for i = 1, #list, 1 do
        local export = list[ i ]
        map[ export.name ] = export
    end

    export_lists[ wasm ] = list
    export_maps[ wasm ] = map
end

--- Unpacks a multi-value result of `name` like a direct call returns it.
---
---@param wasm dreamwork.std.web.Assembly
---@param name string
---@param result any
---@return any ...
local function unpack_result( wasm, name, result )
    local map = export_maps[ wasm ]
    local export = map and map[ name ]
    local results = export and export.results

    if results ~= nil and #results > 1 then
        ---@cast result any[]
        return table_unpack( result, 1, #results )
    end

    return result
end

--- The gm_wasm driver, protocol 2. Detected here only, the loader just loads this file.
local driver

if (LUA_SERVER or LUA_CLIENT) and std.loadbinary( "wasm" ) then
    local glua_wasm = wasm
    if raw_type( glua_wasm ) == "table" then
        if glua_wasm.version == 2 and raw_type( glua_wasm.load ) == "function" then
            driver = glua_wasm
        else
            dreamwork_Logger:warn( "gm_wasm is outdated (protocol %s, 2 is required), the native WebAssembly backend is disabled.", raw_tostring( glua_wasm.version ) )
        end
    end
end

---@type table<dreamwork.std.web.Assembly, integer>
local native_ids = {}
gc_setTableRules( native_ids, true, false )

---@type table<integer, dreamwork.std.web.Assembly>
local native_instances = {}
gc_setTableRules( native_instances, false, true )

--- Lua import functions by import position (1-based).
---
---@type table<dreamwork.std.web.Assembly, table<integer, function>>
local import_functions = {}
gc_setTableRules( import_functions, true, false )

---@type table<dreamwork.std.web.Assembly, integer>
local sync_timeouts = {}
gc_setTableRules( sync_timeouts, true, false )

---@type table<dreamwork.std.web.Assembly, integer>
local async_timeouts = {}
gc_setTableRules( async_timeouts, true, false )

---@type table<dreamwork.std.web.Assembly, fun( text: string, fd: integer )>
local outputs = {}
gc_setTableRules( outputs, true, false )

local Native = {}

--- The driver passes i64 as decimal strings, nothing else arrives as a string except memory reads.
---
---@param value any
---@return any
local function from_native( value )
    if raw_type( value ) == "string" then
        return BigInteger( value )
    end

    return value
end

---@param value any
---@return any
local function to_native( value )
    if isBigInteger( value ) then
        return value:toString( 10 )
    end

    return value
end

--- Converts the i64 strings of `...` into `BigInteger`s.
---
---@param ... any
---@return any ...
local function native_values( ... )
    local count = raw_select( "#", ... )

    for i = 1, count, 1 do
        if raw_type( (raw_select( i, ... )) ) == "string" then
            local values = { ... }

            for j = i, count, 1 do
                values[ j ] = from_native( values[ j ] )
            end

            return table_unpack( values, 1, count )
        end
    end

    return ...
end

--- Converts the `BigInteger`s of `...` into decimal strings.
---
---@param ... any
---@return any ...
local function native_arguments( ... )
    local count = raw_select( "#", ... )

    for i = 1, count, 1 do
        if isBigInteger( (raw_select( i, ... )) ) then
            local values = { ... }

            for j = i, count, 1 do
                values[ j ] = to_native( values[ j ] )
            end

            return table_unpack( values, 1, count )
        end
    end

    return ...
end

--- Export results: nothing, the single value, or an array for multi-value returns.
---
---@param ... any
---@return any | any[] | nil
local function native_results( ... )
    local count = raw_select( "#", ... )
    if count == 0 then
        return nil
    elseif count == 1 then
        return from_native( (...) )
    end

    return { native_values( ... ) }
end

---@param value any
---@return any
local function native_first( value )
    return from_native( value )
end

---@param value any
---@return any
local function native_raw( value )
    return value
end

---@return nil
local function native_nothing()
    return nil
end

---@type table<string, dreamwork.std.web.Assembly.Decoder>
local native_decoders = {
    read = native_raw,
    write = native_nothing,
    size = native_first,
    grow = native_first,
    get = native_first,
    set = native_nothing
}

--- Returns the values of a synchronous driver result, throws its error.
---
---@param status boolean | nil
---@param ... any
---@return any ...
local function settle_call( status, ... )
    if status then
        return native_values( ... )
    elseif status == false then
        error( WebAssemblyErrorClass( (...) ), 2 )
    end

    error( WebAssemblyErrorClass( "re-entrant call into a WebAssembly instance that is already running" ), 2 )
end

---@param decoder dreamwork.std.web.Assembly.Decoder
---@param status boolean | nil
---@param ... any
---@return any
local function settle_operation( decoder, status, ... )
    if status then
        return decoder( ... )
    elseif status == false then
        error( WebAssemblyErrorClass( (...) ), 2 )
    end

    error( WebAssemblyErrorClass( "re-entrant call into a WebAssembly instance that is already running" ), 2 )
end

--- Returns the driver id of `wasm`; throws when closed.
---
---@param wasm dreamwork.std.web.Assembly
---@return integer
local function native_id( wasm )
    local id = native_ids[ wasm ]
    if id == nil then
        error( WebAssemblyErrorClass( "WebAssembly instance is closed" ), 2 )
    end

    return id
end

--- Returns the function export `name`, waiting for the load first.
---
---@param wasm dreamwork.std.web.Assembly
---@param name string
---@return dreamwork.std.web.Assembly.Export
---@async
local function native_function( wasm, name )
    local map = export_maps[ wasm ]
    if map == nil then
        loads[ wasm ]:await()
        map = export_maps[ wasm ]
    end

    local export = map[ name ]
    if export == nil or export.kind ~= "function" then
        error( WebAssemblyErrorClass( string_format( "export '%s' is not a function", raw_tostring( name ) ) ), 2 )
    end

    return export
end

--- Queues `op` on the worker thread of `wasm`.
---
---@param wasm dreamwork.std.web.Assembly
---@param decoder dreamwork.std.web.Assembly.Decoder
---@param op string
---@param ... any
---@return dreamwork.std.Future future
local function native_submit( wasm, decoder, op, ... )
    local id = native_ids[ wasm ]
    if id == nil then
        return failed_future( "WebAssembly instance is closed" )
    end

    local request, future = open_request( wasm, decoder )
    driver.submit( id, request, op, ... )
    return future
end

---@param wasm dreamwork.std.web.Assembly
---@param binary string
---@param spec table
---@param options dreamwork.std.web.Assembly.Options
function Native.start( wasm, binary, spec, options )
    sync_timeouts[ wasm ] = options.timeout or 5000
    async_timeouts[ wasm ] = options.async_timeout or 0
    outputs[ wasm ] = options.output

    local id = driver.load( binary, json_serialize( spec ), json_serialize( {
        allow_aot = options.aot == true,
        wasi = options.wasi ~= false,
        stack_size = options.stack_size
    } ) )

    native_ids[ wasm ] = id
    native_instances[ id ] = wasm
end

---@param wasm dreamwork.std.web.Assembly
---@param name string
---@param ... any
---@return any ...
---@async
function Native.call( wasm, name, ... )
    local id = native_id( wasm )
    local export = native_function( wasm, name )

    if driver.busy( id ) then
        -- a worker-thread call is queued or running: keep the order, wait for it
        return unpack_result( wasm, name, native_submit( wasm, native_results, "call", export.index, async_timeouts[ wasm ], native_arguments( ... ) ):await() )
    end

    return settle_call( driver.call( id, export.index, sync_timeouts[ wasm ], native_arguments( ... ) ) )
end

---@param wasm dreamwork.std.web.Assembly
---@param name string
---@param ... any
---@return dreamwork.std.Future future
function Native.invoke( wasm, name, ... )
    local map = export_maps[ wasm ]
    if map == nil then
        local count = raw_select( "#", ... )
        local arguments = { ... }

        return loads[ wasm ]:map( function()
            return Native.invoke( wasm, name, table_unpack( arguments, 1, count ) )
        end )
    end

    local export = map[ name ]
    if export == nil or export.kind ~= "function" then
        return failed_future( string_format( "export '%s' is not a function", raw_tostring( name ) ) )
    end

    return native_submit( wasm, native_results, "call", export.index, async_timeouts[ wasm ], native_arguments( ... ) )
end

---@param wasm dreamwork.std.web.Assembly
---@param op string
---@param a any
---@param b any
---@param c any
---@return dreamwork.std.Future future
function Native.request( wasm, op, a, b, c )
    if op == "set" then
        b = to_native( b )
    end

    return native_submit( wasm, native_decoders[ op ], op, a, b, c )
end

---@param wasm dreamwork.std.web.Assembly
---@param op string
---@param a any
---@param b any
---@param c any
---@return any
---@async
function Native.perform( wasm, op, a, b, c )
    local id = native_id( wasm )

    if export_maps[ wasm ] == nil then
        loads[ wasm ]:await()
    end

    if op == "set" then
        b = to_native( b )
    end

    local decoder = native_decoders[ op ]

    if driver.busy( id ) then
        return native_submit( wasm, decoder, op, a, b, c ):await()
    end

    return settle_operation( decoder, driver.run( id, op, a, b, c ) )
end

---@return dreamwork.std.Future future
function Native.evaluate()
    return failed_future( "JavaScript evaluation requires the browser backend" )
end

---@param wasm dreamwork.std.web.Assembly
function Native.release( wasm )
    local id = native_ids[ wasm ]
    if id ~= nil then
        native_ids[ wasm ] = nil
        native_instances[ id ] = nil
        driver.close( id )
    end
end

---@param wasm dreamwork.std.web.Assembly
---@return boolean
function Native.alive( wasm )
    return native_ids[ wasm ] ~= nil
end

--- Handles a finished load: export list and the Lua functions by import position.
---
---@param wasm dreamwork.std.web.Assembly
---@param success boolean
---@param payload string
local function native_loaded( wasm, success, payload )
    local load = loads[ wasm ]

    if not success then
        if load:isPending() then
            ---@diagnostic disable-next-line: param-type-mismatch
            load:setError( payload, WebAssemblyErrorClass )
        end

        return
    end

    local info = json_deserialize( payload )
    ---@cast info { exports: dreamwork.std.web.Assembly.Export[], imports: { module: string, name: string }[] }

    local list = info.exports
    for i = 1, #list, 1 do
        list[ i ].index = i - 1
    end

    set_exports( wasm, list )

    local functions = {}
    local imports = import_tables[ wasm ]
    local declared = info.imports

    for i = 1, #declared, 1 do
        local import = declared[ i ]
        local entries = imports[ import.module ]
        local fn = entries and entries[ import.name ]

        if raw_type( fn ) == "function" then
            functions[ i ] = fn
        end
    end

    import_functions[ wasm ] = functions

    if load:isPending() then
        load:setResult( true )
    end
end

--- Answers a blocking import of a worker-thread call.
---
---@param token integer
---@param success boolean
---@param value any
local function resolve_import( token, success, value )
    if success then
        driver.resolve( token, true, to_native( value ) )
    else
        driver.resolve( token, false, raw_tostring( value ) )
    end
end

---@param kind string
---@param id integer
---@param a any
---@param b any
---@param ... any
local function handle_message( kind, id, a, b, ... )
    local wasm = native_instances[ id ]

    if kind == "reply" then -- a: request, b: success, ...: values | error
        if wasm == nil then return end

        local future_map, decoders = pending_futures[ wasm ], pending_decoders[ wasm ]

        local future, decoder = future_map[ a ], decoders[ a ]
        future_map[ a ], decoders[ a ] = nil, nil

        if future == nil or not future:isPending() then return end

        if b then
            future:setResult( decoder( ... ) )
        else
            ---@diagnostic disable-next-line: param-type-mismatch
            future:setError( (...), WebAssemblyErrorClass )
        end
    elseif kind == "import" then -- a: token (0 = notification), b: import index, ...: arguments
        local functions = wasm and import_functions[ wasm ]
        local fn = functions and functions[ b + 1 ]

        if a == 0 then
            if fn ~= nil then
                exceptions_call( fn, native_values( ... ) )
            end
        elseif fn == nil then
            driver.resolve( a, false, "the Lua import is unavailable (instance collected or still starting)" )
        else
            resolve_import( a, pcall( fn, native_values( ... ) ) )
        end
    elseif kind == "load" then -- a: success, b: exports info | error
        if wasm == nil then
            driver.close( id )
            return
        end

        native_loaded( wasm, a, b )
    elseif kind == "output" then -- a: fd, b: text
        local fn = wasm and outputs[ wasm ]
        if fn ~= nil then
            exceptions_call( fn, b, a )
        else
            dreamwork_Logger:info( "WebAssembly #%d %s: %s", id, a == 2 and "stderr" or "stdout", b )
        end
    end
end

---@param kind string | nil
---@return boolean handled
local function dispatch_message( kind, ... )
    if kind == nil then
        return false
    end

    exceptions_call( handle_message, kind, ... )
    return true
end

if driver ~= nil then
    local driver_poll = driver.poll

    engine_hook.catch( "Think", "dreamwork.WebAssembly", function()
        ::next_message::

        if dispatch_message( driver_poll() ) then
            goto next_message
        end
    end )

    -- Lua imports of synchronous calls run right here, on the calling thread.
    driver.dispatcher( function( id, index, ... )
        local wasm = native_instances[ id ]
        local functions = wasm and import_functions[ wasm ]
        local fn = functions and functions[ index + 1 ]

        if fn == nil then
            raw_error( "the Lua import is unavailable (instance collected or still starting)", 0 )
        end

        local success, result = pcall( fn, native_values( ... ) )
        if not success then
            -- the driver reads the message as a string: `std.error` objects would arrive empty
            raw_error( raw_tostring( result ), 0 )
        end

        return to_native( result )
    end )
end

local Browser = {}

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
local function encode_value( value )
    if raw_type( value ) == "number" then
        if value ~= value then
            return "NaN"
        elseif value == math_huge then
            return "Infinity"
        elseif value == -math_huge then
            return "-Infinity"
        end

        return string_format( "%.17g", value )
    elseif isBigInteger( value ) then
        return '"' .. value:toString( 10 ) .. '"'
    elseif value == nil then
        return "undefined"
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
local function encode_call( name, ... )
    local argument_count = raw_select( "#", ... )
    local arguments = { ... }

    for i = 1, argument_count, 1 do
        arguments[ i ] = encode_value( arguments[ i ] )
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

--- Sends `__dw.<method>( id, <arguments> )` to the page and returns the reply future.
---
---@param wasm dreamwork.std.web.Assembly
---@param decoder dreamwork.std.web.Assembly.Decoder
---@param method string
---@param arguments string Already encoded JS arguments, after the request id.
---@return dreamwork.std.Future<any>
local function browser_request( wasm, decoder, method, arguments )
    local worker_id = worker_ids[ wasm ]
    local client = worker_id == nil and clients[ wasm ] or worker_clients[ wasm ]

    if client == nil or client:isClosed() then
        error( WebAssemblyErrorClass( "WebAssembly instance is closed" ), 2 )
    end

    local request, future = open_request( wasm, decoder )

    if worker_id == nil then
        client:run( string_format( "__dw.%s(%d,%s)", method, request, arguments ) )
    else
        client:run( string_format( "__dwh.send(%d,'%s',%d,%s)", worker_id, method, request, arguments ) )
    end

    return future
end

--- Bridge `dwasm.ready`: the module is instantiated, `exports_json` lists its exports.
---
---@param owner dreamwork.std.web.Assembly
---@param exports_json string
local function browser_ready( owner, exports_json )
    set_exports( owner, json_deserialize( exports_json ) )

    local load = loads[ owner ]
    if load:isPending() then
        load:setResult( true )
    end
end

--- Bridge `dwasm.fail`: compiling or instantiating failed.
---
---@param owner dreamwork.std.web.Assembly
---@param message string
local function browser_fail( owner, message )
    local load = loads[ owner ]
    if load:isPending() then
        ---@diagnostic disable-next-line: param-type-mismatch
        load:setError( message, WebAssemblyErrorClass )
    end
end

--- Bridge `dwasm.reply`: settles the request `id`.
---
---@param owner dreamwork.std.web.Assembly
---@param id integer
---@param success boolean
---@param payload string
local function browser_reply( owner, id, success, payload )
    local future_map = pending_futures[ owner ]

    local future = future_map[ id ]
    if future == nil then return end

    local decoders = pending_decoders[ owner ]
    local decoder = decoders[ id ]

    future_map[ id ] = nil
    decoders[ id ] = nil

    if not future:isPending() then return end

    if success then
        future:setResult( decoder( (decode_values( payload )) ) )
    else
        ---@diagnostic disable-next-line: param-type-mismatch
        future:setError( payload, WebAssemblyErrorClass )
    end
end

--- Bridge `dwasm.call`: the guest called a Lua import, its result is dropped.
---
---@param owner dreamwork.std.web.Assembly
---@param module_name string
---@param name string
---@param arguments_json string
local function browser_import( owner, module_name, name, arguments_json )
    local entries = import_tables[ owner ][ module_name ]
    local fn = entries and entries[ name ]

    if raw_type( fn ) == "function" then
        ---@cast fn function
        local values, count = decode_values( arguments_json )
        exceptions_call( fn, table_unpack( values, 1, count ) )
    end
end

--- Binds the bridge of `client` to `browser_*`, `instance_id` resolves the owner:
--- a constant for a page of one instance, nil for the worker page, whose calls carry the id first.
---
---@param client dreamwork.std.web.Client
---@param instance_id integer | nil
local function bind_bridge( client, instance_id )
    local handlers = {
        ready = browser_ready,
        fail = browser_fail,
        reply = browser_reply,
        call = browser_import
    }

    for name, handler in raw_pairs( handlers ) do
        if instance_id == nil then
            client:bind( "dwasm." .. name, function( uid, ... )
                local owner = instances[ uid ]
                if owner ~= nil then
                    handler( owner, ... )
                end
            end )
        else
            client:bind( "dwasm." .. name, function( ... )
                local owner = instances[ instance_id ]
                if owner ~= nil then
                    handler( owner, ... )
                end
            end )
        end
    end
end

--- Registers `wasm` under a new instance id.
---
---@param wasm dreamwork.std.web.Assembly
---@return integer uid
local function register_instance( wasm )
    instance_count = instance_count + 1

    local uid = instance_count
    instances[ uid ] = wasm
    return uid
end

--- JS guard of a start request: fails the load when the page has no WebAssembly or no runtime.
---
---@param fail string The JS call prefix reporting the failure, e.g. `dwasm.fail(` .
---@param runtime string The runtime global, `__dw` or `__dwh`.
---@return string
local function start_guard( fail, runtime )
    return "if(typeof WebAssembly!=='object')" .. fail .. "'WebAssembly is not supported by this browser, Chromium is required ('+navigator.userAgent+')');" ..
        "else if(!window." .. runtime .. ")" .. fail .. "'the WebAssembly runtime script failed to start ('+navigator.userAgent+')');else "
end

---@param wasm dreamwork.std.web.Assembly
---@param binary string
---@param spec table
---@param glue string | nil
function Browser.start( wasm, binary, spec, glue )
    local uid = register_instance( wasm )

    local client = WebClient()
    clients[ wasm ] = client

    -- bridge callbacks capture `uid` only, see `instances`
    bind_bridge( client, uid )

    client:attach( "destroy", function()
        local owner = instances[ uid ]
        if owner ~= nil then
            fail_all( owner, "WebAssembly instance was closed" )
        end
    end )

    client.html = RUNTIME_HTML
    -- old browsers (Awesomium) have no WebAssembly and don't run the runtime script, the load fails here instead of never settling
    client:run( start_guard( "dwasm.fail(", "__dw" ) .. string_format( "__dw.load(%s,%s,%s)",
        json_encode( base64_encode( binary ) ), json_serialize( spec ), glue == nil and "null" or json_encode( glue ) ) )
end

---@param wasm dreamwork.std.web.Assembly
---@param name string
---@param ... any
---@return dreamwork.std.Future future
function Browser.invoke( wasm, name, ... )
    return browser_request( wasm, decode_results, "call", encode_call( name, ... ) )
end

---@param wasm dreamwork.std.web.Assembly
---@param name string
---@param ... any
---@return any ...
---@async
function Browser.call( wasm, name, ... )
    return unpack_result( wasm, name, browser_request( wasm, decode_results, "call", encode_call( name, ... ) ):await() )
end

---@param wasm dreamwork.std.web.Assembly
---@param op string
---@param a any
---@param b any
---@param c any
---@return dreamwork.std.Future future
function Browser.request( wasm, op, a, b, c )
    if op == "read" then
        return browser_request( wasm, decode_bytes, "read", string_format( "%s,%d,%d", encode_memory( a ), b, c ) )
    elseif op == "write" then
        return browser_request( wasm, decode_nothing, "write", string_format( "%s,%d,%s", encode_memory( a ), b, json_encode( base64_encode( c ) ) ) )
    elseif op == "size" then
        return browser_request( wasm, decode_first, "size", encode_memory( a ) )
    elseif op == "grow" then
        return browser_request( wasm, decode_first, "grow", string_format( "%s,%d", encode_memory( a ), b ) )
    elseif op == "get" then
        return browser_request( wasm, decode_first, "get", json_encode( a ) )
    end

    return browser_request( wasm, decode_nothing, "set", json_encode( a ) .. "," .. encode_value( b ) )
end

---@param wasm dreamwork.std.web.Assembly
---@param op string
---@param a any
---@param b any
---@param c any
---@return any
---@async
function Browser.perform( wasm, op, a, b, c )
    return Browser.request( wasm, op, a, b, c ):await()
end

---@param wasm dreamwork.std.web.Assembly
---@param code string
---@return dreamwork.std.Future future
function Browser.evaluate( wasm, code )
    return browser_request( wasm, decode_first, "eval", json_encode( code ) )
end

---@param wasm dreamwork.std.web.Assembly
function Browser.release( wasm )
    local client = clients[ wasm ]
    if client ~= nil then
        client:close()
    end
end

---@param wasm dreamwork.std.web.Assembly
---@return boolean
function Browser.alive( wasm )
    local client = clients[ wasm ]
    return client ~= nil and not client:isClosed()
end

--- Browser instances in Web Workers of one shared page ( `options.worker` ): starting one costs
--- milliseconds instead of a page, each module is compiled once per page, `close` terminates a running call.
--- Requests go through `browser_request` like for a page, only starting and closing differ.
local BrowserWorker = {
    invoke = Browser.invoke,
    call = Browser.call,
    request = Browser.request,
    perform = Browser.perform,
    evaluate = Browser.evaluate
}

--- Seconds the worker page stays open without workers, a new burst of instances reuses it.
local WORKER_PAGE_LINGER = 30

---@type dreamwork.std.web.Client | nil
local worker_page

--- Module keys in the worker page by binary, and the number of live workers of each.
---
---@type table<string, integer>
local page_module_keys = {}

---@type table<string, integer>
local page_module_users = {}

---@type integer
local page_module_count = 0

---@type integer
local page_worker_count = 0

---@type integer | nil
local page_linger_timeout

--- Closes the worker page, its workers fail through the `destroy` handler.
local function close_worker_page()
    page_linger_timeout = nil

    if worker_page ~= nil and page_worker_count == 0 then
        worker_page:close()
    end
end

---@return dreamwork.std.web.Client
local function open_worker_page()
    local client = WebClient()

    -- bridge calls carry the instance id first
    bind_bridge( client, nil )

    client:attach( "destroy", function()
        if worker_page == client then
            worker_page = nil
            page_module_keys, page_module_users, page_worker_count = {}, {}, 0
        end

        for owner, owner_client in raw_pairs( worker_clients ) do
            if owner_client == client then
                fail_all( owner, "WebAssembly instance was closed" )
            end
        end
    end )

    client.html = HOST_HTML
    worker_page = client
    return client
end

---@param wasm dreamwork.std.web.Assembly
---@param binary string
---@param spec table
---@param glue string | nil
function BrowserWorker.start( wasm, binary, spec, glue )
    local uid = register_instance( wasm )

    if page_linger_timeout ~= nil then
        clearTimeout( page_linger_timeout )
        page_linger_timeout = nil
    end

    local client = worker_page
    if client == nil or client:isClosed() then
        client = open_worker_page()
    end

    local key = page_module_keys[ binary ]
    if key == nil then
        page_module_count = page_module_count + 1
        key = page_module_count

        page_module_keys[ binary ] = key
        page_module_users[ binary ] = 0

        client:run( string_format( "if(window.__dwh)__dwh.module(%d,%s)", key, json_encode( base64_encode( binary ) ) ) )
    end

    page_module_users[ binary ] = page_module_users[ binary ] + 1
    page_worker_count = page_worker_count + 1

    worker_ids[ wasm ] = uid
    worker_clients[ wasm ] = client
    worker_binaries[ wasm ] = binary

    local fail = string_format( "dwasm.fail(%d,", uid )
    client:run( start_guard( fail, "__dwh" ) ..
        "if(typeof Worker!=='function')" .. fail .. "'Web Workers are not supported by this browser');else " ..
        string_format( "__dwh.spawn(%d,%d,%s,%s)", uid, key, json_serialize( spec ), glue == nil and "null" or json_encode( glue ) ) )
end

---@param wasm dreamwork.std.web.Assembly
function BrowserWorker.release( wasm )
    local uid = worker_ids[ wasm ]
    if uid == nil then return end

    local client, binary = worker_clients[ wasm ], worker_binaries[ wasm ]

    worker_ids[ wasm ] = nil
    worker_clients[ wasm ] = nil
    worker_binaries[ wasm ] = nil
    instances[ uid ] = nil

    if client ~= worker_page or client:isClosed() then return end

    client:run( string_format( "__dwh.kill(%d)", uid ) )

    local users = page_module_users[ binary ] - 1
    if users == 0 then
        client:run( string_format( "__dwh.drop(%d)", page_module_keys[ binary ] ) )
        page_module_keys[ binary ] = nil
        page_module_users[ binary ] = nil
    else
        page_module_users[ binary ] = users
    end

    page_worker_count = page_worker_count - 1
    if page_worker_count == 0 and page_linger_timeout == nil then
        page_linger_timeout = setTimeout( close_worker_page, WORKER_PAGE_LINGER )
    end
end

---@param wasm dreamwork.std.web.Assembly
---@return boolean
function BrowserWorker.alive( wasm )
    local client = worker_clients[ wasm ]
    return client ~= nil and not client:isClosed()
end

-- errors of the helpers below blame the caller of the public method
exceptions_hide(
    encode_value,
    encode_call,
    browser_request,
    settle_call,
    settle_operation,
    native_id,
    native_function
)

--- Backend used by a closed instance or one that could not start: every request fails.
local Unavailable = {}

--- The load error of an instance that never started, "closed" otherwise.
---
---@param wasm dreamwork.std.web.Assembly
---@return string
local function unavailable_reason( wasm )
    local load = loads[ wasm ]
    local reason = load ~= nil and load:error()

    if reason then
        return raw_tostring( reason.message or reason )
    end

    return "WebAssembly instance is closed"
end

---@param wasm dreamwork.std.web.Assembly
function Unavailable.call( wasm )
    error( WebAssemblyErrorClass( unavailable_reason( wasm ) ), 3 )
end

Unavailable.perform = Unavailable.call

---@param wasm dreamwork.std.web.Assembly
---@return dreamwork.std.Future future
function Unavailable.invoke( wasm )
    return failed_future( unavailable_reason( wasm ) )
end

Unavailable.request = Unavailable.invoke
Unavailable.evaluate = Unavailable.invoke

function Unavailable.release() end

---@return boolean
function Unavailable.alive()
    return false
end

--- [SHARED AND MENU]
---
--- A WebAssembly module hosted by the native gm_wasm module (WAMR) or by a Chromium WebClient.
---
--- The native backend (server and client, `gmsv_wasm` / `gmcl_wasm`) runs `call`, `read`, `write`
--- and the global / memory methods synchronously on the calling thread, guarded by a deadline,
--- so they also work outside coroutines. `invoke` and the `*Future` methods run on the worker
--- thread of the instance without blocking the frame: use them for long jobs.
--- It supports SIMD (not on Windows), tail calls, bulk memory, reference types, WASI preview 1
--- (sandboxed shim), see `web.Assembly.features`.
---
--- The browser backend (client and menu) runs every request asynchronously: methods marked
--- `@async` must run inside a coroutine (`futures.run`). Its features depend on the CEF build
--- (`web.Client.features`): the stock Chromium 86 has no SIMD128, Wasm exceptions or reference
--- types, so portable modules are built for the MVP feature set (+ sign-ext, non-trapping
--- float-to-int, bulk memory, mutable globals); GModPatchTool builds are newer. Awesomium has no
--- WebAssembly at all.
---
--- Values: `i32` / `f32` / `f64` are Lua numbers, `i64` is a `BigInteger` (integers and
--- decimal strings are accepted as arguments). Multi-value results come back unpacked.
---
--- Emscripten builds that need their JS glue (Embind, `-sMODULARIZE`, classic or `-sEXPORT_ES6`) load by
--- passing the glue source instead of `imports` (browser backend); `exports` then also lists the `Module`
--- functions, and `evaluate` reaches anything else, e.g. Embind classes.
---
---@class dreamwork.std.web.Assembly : dreamwork.std.Object
---@field __class dreamwork.std.web.AssemblyClass
---@field exports table<string, async fun( ...: any ): ...: any> Callable proxy: `wasm.exports.add( 2, 3 )` behaves like `wasm:call( "add", 2, 3 )`.
---@field client ( dreamwork.std.web.Client | nil ) The hosting `web.Client`, nil for native, worker ( `options.worker` ) and closed instances.
---@field backend ( dreamwork.std.web.Assembly.Backend | nil ) The backend hosting the module, nil once closed.
local WebAssembly = class.base( "web.Assembly", true, nil )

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
    elseif key == "backend" then
        local backend = backends[ self ]
        if backend == Native and Native.alive( self ) then
            return "native"
        elseif (backend == Browser or backend == BrowserWorker) and backend.alive( self ) then
            return "browser"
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
    if not backends[ self ].alive( self ) then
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

--- Builds the import spec sent to the backend, returns it and whether it needs JavaScript.
---
---@param imports dreamwork.std.web.Assembly.Imports
---@return table<string, table<string, string | number | boolean>> spec
---@return boolean javascript
local function build_spec( imports )
    local spec, javascript = {}, false

    for module_name, entries in raw_pairs( imports ) do
        local module_spec = {}

        for name, value in raw_pairs( entries ) do
            local value_type = raw_type( value )
            if value_type == "function" then
                module_spec[ name ] = true
            elseif value_type == "number" then
                module_spec[ name ] = value
            elseif value_type == "string" then
                module_spec[ name ] = value
                javascript = true
            else
                error( ValueError( value, string_format( "import '%s.%s' must be a Lua function, numeric constant or JavaScript expression", module_name, raw_tostring( name ) ) ), 4 )
            end
        end

        spec[ module_name ] = module_spec
    end

    return spec, javascript
end

--- The native driver marks Lua imports with `"lua"`, `true` is the browser's marker.
---
---@param spec table
---@return table
local function native_spec( spec )
    local result = {}

    for module_name, entries in raw_pairs( spec ) do
        local module_spec = {}

        for name, value in raw_pairs( entries ) do
            module_spec[ name ] = value == true and "lua" or value
        end

        result[ module_name ] = module_spec
    end

    return result
end

---@param binary string The raw `.wasm` module bytes, `""` for a `-sSINGLE_FILE` Emscripten glue.
---@param imports ( dreamwork.std.web.Assembly.Imports | string )? Import object, `{ env = { log = function( x ) end, now = "() => Date.now()" } }`, or the source of the Emscripten JS glue that builds them.
---@param options dreamwork.std.web.Assembly.Options?
---@protected
function WebAssembly:__init( binary, imports, options )
    options = options or {}

    ---@type string | nil
    local glue

    local spec, javascript = {}, false

    if raw_type( imports ) == "string" then
        ---@cast imports string
        glue, imports, javascript = imports, nil, true
    elseif imports ~= nil then
        ---@cast imports dreamwork.std.web.Assembly.Imports
        spec, javascript = build_spec( imports )
    end

    loads[ self ] = Future()
    pending_futures[ self ] = {}
    pending_decoders[ self ] = {}
    import_tables[ self ] = imports or {}

    local wanted = options.backend
    local native_ok = driver ~= nil and not javascript and wanted ~= "browser"
    local browser_ok = WebClient ~= nil and wanted ~= "native"

    if native_ok then
        backends[ self ] = Native
        Native.start( self, binary, native_spec( spec ), options )
    elseif browser_ok then
        local backend = options.worker and BrowserWorker or Browser
        backends[ self ] = backend
        backend.start( self, binary, spec, glue )
    else
        backends[ self ] = Unavailable

        local reason
        if javascript and driver ~= nil then
            reason = "JavaScript imports and Emscripten glue require the browser backend (WebClient), which is unavailable here"
        elseif wanted == "native" then
            reason = "the native WebAssembly backend is unavailable, install gm_wasm (gmsv_wasm / gmcl_wasm)"
        else
            reason = "no WebAssembly backend is available, install gm_wasm (gmsv_wasm / gmcl_wasm)"
        end

        ---@diagnostic disable-next-line: param-type-mismatch
        loads[ self ]:setError( reason, WebAssemblyErrorClass )
    end
end

---@param self dreamwork.std.web.Assembly
local function release_instance( self )
    local backend = backends[ self ]
    if backend ~= nil then
        backend.release( self )
    end
end

---@protected
WebAssembly.__gc = release_instance

---@return boolean is_valid
---@protected
function WebAssembly:__isvalid()
    return backends[ self ].alive( self )
end

--- [SHARED AND MENU]
---
--- Returns `true` once the module is compiled and instantiated.
---
---@return boolean is_ready
---@nodiscard
function WebAssembly:isReady()
    local load = loads[ self ]
    return load:isFinished() and load:error() == nil and backends[ self ].alive( self )
end

--- [SHARED AND MENU]
---
--- Returns the `Future` resolved once the module is instantiated, failed with a `web.AssemblyError`
--- on compile / link errors.
---
---@return dreamwork.std.Future<boolean> future
---@nodiscard
function WebAssembly:getLoadFuture()
    return loads[ self ]
end

--- [SHARED AND MENU]
---
--- Waits until the module is instantiated; throws a `web.AssemblyError` if compiling or linking failed.
---
---@return dreamwork.std.web.Assembly self
---@async
function WebAssembly:await()
    loads[ self ]:await()
    return self
end

--- [SHARED AND MENU]
---
--- Returns the module exports, `nil` until ready. Do not modify the returned tables.
---
---@return dreamwork.std.web.Assembly.Export[] | nil exports
---@nodiscard
function WebAssembly:getExports()
    return export_lists[ self ]
end

--- [SHARED AND MENU]
---
--- Returns the description of the export `name`, `nil` if missing or not ready yet.
---
---@param name string
---@return dreamwork.std.web.Assembly.Export | nil export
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
--- Calls the exported function `name` without blocking: on the worker thread of a native
--- instance, in the page of a browser one. Returns a `Future` with its result
--- (`nil`, the single value, or an array for multi-value returns).
---
--- Calls made before the module is ready start once it is.
---
---@param name string The export name.
---@param ... any Arguments: numbers, `BigInteger`s (`i64`), strings or booleans.
---@return dreamwork.std.Future<any> future
function WebAssembly:invoke( name, ... )
    return backends[ self ].invoke( self, name, ... )
end

--- [SHARED AND MENU]
---
--- Calls the exported function `name` and returns its results.
---
--- Native instances run it right away on the calling thread (deadline: `options.timeout`),
--- waiting first only while loading or while worker-thread calls are queued.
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
    return backends[ self ].call( self, name, ... )
end

--- [SHARED AND MENU]
---
--- Evaluates JavaScript in the page and returns a `Future` with its JSON-compatible result.
--- Browser backend only.
---
--- `code` is an expression or, if it is not one, a function body (`return` the result);
--- `Module` (Emscripten glue only), `exports` (the raw instance exports) and `compiled`
--- (the `WebAssembly.Module`, e.g. to instantiate it again in a Web Worker) are in scope,
--- promises are awaited.
---
---@param code string The JavaScript code.
---@return dreamwork.std.Future<any> future
function WebAssembly:evaluateFuture( code )
    return backends[ self ].evaluate( self, code )
end

--- [SHARED AND MENU]
---
--- Evaluates JavaScript in the page and waits for its JSON-compatible result.
--- Browser backend only.
---
--- ```lua
--- futures.run( function()
---     wasm:evaluate( "globalThis.world = new Module.SteamAudioWorld( Module.defaultWorldConfig() ), 0" )
---     print( wasm:evaluate( "world.addSource( 1, 2, 3 )" ) )
--- end )
--- ```
---
---@param code string The JavaScript code: an expression, or a function body that `return`s; `Module`, `exports` and `compiled` are in scope.
---@return any result
---@async
function WebAssembly:evaluate( code )
    return backends[ self ].evaluate( self, code ):await()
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
    return backends[ self ].request( self, "read", memory, offset, length )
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
    return backends[ self ].perform( self, "read", memory, offset, length )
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
    return backends[ self ].request( self, "write", memory, offset, data )
end

--- [SHARED AND MENU]
---
--- Writes `data` into linear memory at `offset`.
---
---@param offset integer The byte offset.
---@param data string The bytes to write.
---@param memory string? The memory export name, defaults to the first exported memory.
---@async
function WebAssembly:write( offset, data, memory )
    backends[ self ].perform( self, "write", memory, offset, data )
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
    return backends[ self ].perform( self, "size", memory )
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
    return backends[ self ].perform( self, "grow", memory, pages )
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
    return backends[ self ].perform( self, "get", name )
end

--- [SHARED AND MENU]
---
--- Sets the value of the exported mutable global `name`.
---
---@param name string The global export name.
---@param value number | string | dreamwork.std.BigInteger The new value, strings are decimal `i64` values.
---@async
function WebAssembly:setGlobal( name, value )
    backends[ self ].perform( self, "set", name, value )
end

--- [SHARED AND MENU]
---
--- Destroys the instance: a running native call is terminated, pending requests fail with a `web.AssemblyError`.
---
function WebAssembly:close()
    release_instance( self )
    backends[ self ] = Unavailable

    fail_all( self, "WebAssembly instance was closed" )
end

--- [SHARED AND MENU]
---
--- The class used to create new `web.Assembly` instances.
---
--- ```lua
--- local wasm = std.web.Assembly( file.read( "add.wasm" ), {
---     env = {
---         log = function( value ) print( "wasm says", value ) end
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
---@class dreamwork.std.web.AssemblyClass : dreamwork.std.web.Assembly, dreamwork.std.Class
---@field __base dreamwork.std.web.Assembly
---@field features dreamwork.std.web.Assembly.Features The features of the native and browser backends.
---@overload fun( binary: string, imports: ( dreamwork.std.web.Assembly.Imports | string )?, options: dreamwork.std.web.Assembly.Options? ): dreamwork.std.web.Assembly
local WebAssemblyClass = class.create( WebAssembly )
web.Assembly = WebAssemblyClass

--- Features of the native backend: the gm_wasm build.
---
---@class dreamwork.std.web.Assembly.NativeFeatures
---@field mode string The WAMR running mode, `"fast-interp"`.
---@field aot boolean `true` if precompiled `.aot` modules are accepted (`GM_WASM_AOT` builds only).
---@field simd boolean Fixed-width SIMD128.
---@field wasi boolean WASI preview 1 (sandboxed shim).
---@field tail_calls boolean Tail calls (`return_call`).
---@field exceptions boolean Exception handling.
---@field sync boolean Synchronous calls on the calling thread.

--- Features of both backends, `nil` where the backend is unavailable.
---
---@class dreamwork.std.web.Assembly.Features
---@field native dreamwork.std.web.Assembly.NativeFeatures | nil The gm_wasm features, `nil` without gm_wasm.
---@field browser dreamwork.std.web.Client.WebAssemblyFeatures | nil The WebAssembly features of the browser (`web.Client.features.webassembly`), `nil` on the server, without WebAssembly (Awesomium) and until the first rendered frames probed them.

local features = {
    native = driver ~= nil and driver.features() or nil
}

WebAssemblyClass.features = features

if WebClient ~= nil then
    --- Seconds to wait for `web.Client.features`, its probe page gives up after 15.
    local BROWSER_FEATURES_TIMEOUT = 20

    -- `web.Client` probes on its first rendered frame, the page answers a few frames later
    futures.run( function()
        local deadline = dreamwork_getUpTime() + BROWSER_FEATURES_TIMEOUT

        ::wait_for_browser::

        futures_frame()

        local browser_features = WebClient.features
        if browser_features == nil then
            if dreamwork_getUpTime() < deadline then
                goto wait_for_browser
            end

            return
        end

        features.browser = browser_features.webassembly
    end )
end
