---@meta _

---@class Nil : metatable
Nil = {}

Nil.__type = "nil"

--- [SHARED AND MENU]
---
--- Checks whether the value type is `nil`.
---
---@param value any
---@return boolean is_nil
---@nodiscard
function isNil(value) end

---@class Boolean : metatable
Boolean = {}

Boolean.__type = "boolean"

--- [SHARED AND MENU]
---
--- Checks whether the value type is `boolean`.
---
---@param value any
---@return boolean is_bool
---@nodiscard
function isBoolean(value) end

---@class Number : metatable
Number = {}

Number.__type = "number"

--- [SHARED AND MENU]
---
--- Checks whether the value type is a `number`.
---
---@param value any
---@return boolean is_number
---@nodiscard
function isNumber(value) end

---@class Integer : metatable
Integer = {}

Integer.__type = "integer"

--- [SHARED AND MENU]
---
--- Checks whether the value type is a `integer`.
---
---@param value any
---@return boolean is_integer
---@nodiscard
function isInteger(value) end

---@class String : metatable
String = {}

String.__type = "string"

String.__tonumber = raw.tonumber

String.__div = string.divide

String.__len = string.len

--- [SHARED AND MENU]
---
--- Checks whether the value type is a `string`.
---
---@param value any
---@return boolean is_string
---@nodiscard
function isString(value) end

---@class Function : metatable
Function = {}

Function.__type = "function"

--- [SHARED AND MENU]
---
--- Checks whether the value type is a `function`.
---
---@param value any
---@return boolean is_function
---@nodiscard
function isFunction(value) end

--- [SHARED AND MENU]
---
--- Checks if the value is callable, basically it's a function or a table with a callable `__call` metamethod.
---
---@param value any
---@return boolean is_callable
---@nodiscard
function isCallable(value) end

---@class Thread : metatable
Thread = {}

Thread.__type = "thread"

--- [SHARED AND MENU]
---
--- Checks whether the value type is a `thread`.
---
---@param value any
---@return boolean is_thread
---@nodiscard
function isThread(value) end

---@alias dreamwork.Compiler fun( lua_code: string, chunk_name: string, handle_error: ( boolean | "t" | nil ), env: table ): ( function | string | nil ), ( string | nil )

--- [SHARED AND MENU]
---
--- Loads a string as a lua code chunk in the specified
--- environment and returns new function as a compile result.
---
---@param lua_code string The lua code chunk.
---@param chunk_name string | nil The lua code chunk name.
---@param env table | nil The environment of compiled function.
---@return function fn The compiled function.
---@nodiscard
function loadstring(lua_code, chunk_name, env) end

--- [SHARED AND MENU]
---
--- Returns a string representing the name of the type of the passed object.
---
---@param value any The value to get the type of.
---@return type type_name The type name of the given value.
---@nodiscard
function type(value) end

function debug.newproxy(add_metatable) end
