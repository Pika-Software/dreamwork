---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_get = raw.get
local raw_type = raw.type
local raw_next = raw.next
local raw_pairs = raw.pairs
local raw_tonumber = raw.tonumber

local debug = std.debug
local debug_getmetatable = debug.getmetatable

local math = std.math
local math_huge = math.huge
local math_floor = math.floor

local string = std.string
local string_sub = string.sub
local string_byte = string.byte
local string_find = string.find
local string_gsub = string.gsub
local string_match = string.match
local string_format = string.format

local utf8 = std.utf8
local utf8_encode = utf8.encode

local table = std.table
local table_sort = table.sort
local table_concat = table.concat
local table_isSequential = table.isSequential

local len = std.len
local null = std.null
local type = std.type
local error = std.error

local DecodeError = std.DecodeError
local EncodeError = std.EncodeError

--- [SHARED AND MENU]
---
--- TOML is a minimal configuration file format that maps unambiguously to a hash table.
---
--- Follows [TOML 1.1.0](https://toml.io/en/v1.1.0).
---
---@class dreamwork.std.toml
local toml = {}
std.toml = toml

--- The default maximum nesting depth of arrays and tables, for both decoding and encoding.
local MAX_DEPTH = 512

---@type string
local text

---@type integer
local text_length

--- The current byte position.
---@type integer
local position

--- The nesting depth of the current array or inline table.
---@type integer
local nesting

---@type integer
local nesting_limit

--- A table created as a super-table of a `[header]`, it can still be defined once by its own header.
local KIND_IMPLICIT = 1

--- A table defined by a `[header]` (or the root, or an `[[array]]` element).
local KIND_EXPLICIT = 2

--- A table created by a dotted key, it can only be extended by dotted keys and sub-table headers.
local KIND_DOTTED = 3

--- An array of tables created by `[[header]]`.
local KIND_ARRAY = 4

--- The kinds of a finished document, so the last decoded tables are not kept alive.
---@type table<table, integer>
local no_kinds = {}

--- How each table of the document was created, tables without a kind (arrays and inline tables) are frozen.
---@type table<table, integer>
local kinds = no_kinds

--- Skips spaces and tabs.
local function skipSpace()
    position = string_find( text, "[^ \t]", position ) or (text_length + 1)
end

--- Skips a comment if there is one, stops at the line break.
local function skipComment()
    if string_byte( text, position ) ~= 0x23 --[[ # ]] then
        return
    end

    local stop = string_find( text, "\n", position + 1, true ) or (text_length + 1)

    local comment = string_sub( text, position + 1, stop - 1 )
    local control = string_find( comment, "[%z\1-\8\11-\31\127]" )
    if control ~= nil and not (control == #comment and stop <= text_length and string_byte( comment, control ) == 0x0D) then
        error( DecodeError( "control characters are not allowed in comments", position + control ), 3 )
    end

    position = stop
end

--- Expects the end of a line (spaces, an optional comment and a line break) or the end of the document.
local function expectLineEnd()
    skipSpace()
    skipComment()

    local uint8 = string_byte( text, position )
    if uint8 == 0x0A then
        position = position + 1
    elseif uint8 == 0x0D and string_byte( text, position + 1 ) == 0x0A then
        position = position + 2
    elseif uint8 ~= nil then
        error( DecodeError( "expected a line break", position ), 3 )
    end
end

---@type table<integer, string>
local escapes = {
    [ 0x62 ] = "\b",  -- b
    [ 0x74 ] = "\t",  -- t
    [ 0x6E ] = "\n",  -- n
    [ 0x66 ] = "\f",  -- f
    [ 0x72 ] = "\r",  -- r
    [ 0x65 ] = "\27", -- e
    [ 0x22 ] = "\"",  -- "
    [ 0x5C ] = "\\"   -- \
}

--- The number of hex digits of `\x`, `\u` and `\U` escapes.
---@type table<integer, integer>
local hex_escapes = {
    [ 0x78 ] = 2, -- x
    [ 0x75 ] = 4, -- u
    [ 0x55 ] = 8  -- U
}

--- Decodes the escape sequence at `backslash`.
---
---@param backslash integer
---@return string str
---@return integer next_position
local function parseEscape( backslash )
    local uint8 = string_byte( text, backslash + 1 )

    local str = escapes[ uint8 ]
    if str ~= nil then
        return str, backslash + 2
    end

    local digits = hex_escapes[ uint8 ]
    if digits ~= nil then
        local hex = string_sub( text, backslash + 2, backslash + 1 + digits )
        if #hex == digits and string_find( hex, "^%x+$" ) ~= nil then
            local code = raw_tonumber( hex, 16 ) or 0xD800
            if code < 0xD800 or (code > 0xDFFF and code <= 0x10FFFF) then
                return utf8_encode( code ), backslash + 2 + digits
            end
        end
    end

    error( DecodeError( "invalid escape sequence", backslash ), 4 )
end

--- Raises the error for a byte that ended a string scan.
---
---@param stop integer
---@param multiline boolean
local function badStringByte( stop, multiline )
    local uint8 = string_byte( text, stop )
    if uint8 == nil or (not multiline and (uint8 == 0x0A or (uint8 == 0x0D and string_byte( text, stop + 1 ) == 0x0A))) then
        error( DecodeError( "unterminated string", stop ), 4 )
    end

    error( DecodeError( "control characters must be escaped", stop ), 4 )
end

--- Parses a `"basic string"`.
---
---@return string str
local function parseBasicString()
    local start = position + 1

    ---@type string[] | nil
    local segments = nil
    local segment_count = 0

    ::toml_basic_string::

    local stop = string_find( text, "[%z\1-\8\10-\31\"\\\127]", start ) or (text_length + 1)

    local uint8 = string_byte( text, stop )
    if uint8 == 0x22 --[[ " ]] then
        position = stop + 1

        if segments == nil then
            return string_sub( text, start, stop - 1 )
        end

        segment_count = segment_count + 1
        segments[ segment_count ] = string_sub( text, start, stop - 1 )
        return table_concat( segments, "", 1, segment_count )
    elseif uint8 == 0x5C --[[ \ ]] then
        segments = segments or {}

        segment_count = segment_count + 1
        segments[ segment_count ] = string_sub( text, start, stop - 1 )

        segment_count = segment_count + 1
        segments[ segment_count ], start = parseEscape( stop )
        goto toml_basic_string
    end

    ---@diagnostic disable-next-line: missing-return
    badStringByte( stop, false )
end

--- Parses a `'literal string'`.
---
---@return string str
local function parseLiteralString()
    local start = position + 1

    local stop = string_find( text, "[%z\1-\8\10-\31'\127]", start ) or (text_length + 1)
    if string_byte( text, stop ) ~= 0x27 --[[ ' ]] then
        badStringByte( stop, false )
    end

    position = stop + 1
    return string_sub( text, start, stop - 1 )
end

--- Returns the position after a line break directly at `index`, or `index` itself.
---
---@param index integer
---@return integer
local function skipLineBreak( index )
    local uint8 = string_byte( text, index )
    if uint8 == 0x0A then
        return index + 1
    elseif uint8 == 0x0D and string_byte( text, index + 1 ) == 0x0A then
        return index + 2
    end

    return index
end

--- Finds the end of a run of quote bytes that starts at `stop`, raises if it is longer than 5.
---
---@param stop integer
---@param quote string `"` or `'`
---@return integer run_end The position after the run.
local function quoteRunEnd( stop, quote )
    local run_end = string_find( text, quote == "\"" and "[^\"]" or "[^']", stop ) or (text_length + 1)
    if run_end - stop > 5 then
        error( DecodeError( "too many quotes at the end of a multi-line string", stop + 5 ), 4 )
    end

    return run_end
end

--- Parses a `"""multi-line basic string"""`, line breaks become `\n`.
---
---@return string str
local function parseMultilineBasicString()
    local start = skipLineBreak( position + 3 )

    ---@type string[]
    local segments = {}
    local segment_count = 0

    ::toml_multiline_basic::

    local stop = string_find( text, "[%z\1-\8\11-\31\"\\\127]", start ) or (text_length + 1)

    local uint8 = string_byte( text, stop )
    if uint8 == 0x22 --[[ " ]] then
        local run_end = quoteRunEnd( stop, "\"" )
        if run_end - stop < 3 then
            segment_count = segment_count + 1
            segments[ segment_count ] = string_sub( text, start, run_end - 1 )
            start = run_end
            goto toml_multiline_basic
        end

        segment_count = segment_count + 1
        segments[ segment_count ] = string_sub( text, start, run_end - 4 )
        position = run_end
        return table_concat( segments, "", 1, segment_count )
    elseif uint8 == 0x5C --[[ \ ]] then
        segment_count = segment_count + 1
        segments[ segment_count ] = string_sub( text, start, stop - 1 )

        -- a line ending backslash trims all whitespace and line breaks up to the next content
        local after = string_find( text, "[^ \t]", stop + 1 ) or (text_length + 1)
        if after ~= skipLineBreak( after ) then
            local trimmed_end = string_find( text, "[^ \t\n]", after ) or (text_length + 1)

            ::toml_multiline_trim::

            if string_byte( text, trimmed_end ) == 0x0D and string_byte( text, trimmed_end + 1 ) == 0x0A then
                trimmed_end = string_find( text, "[^ \t\n]", trimmed_end + 2 ) or (text_length + 1)
                goto toml_multiline_trim
            end

            start = trimmed_end
        else
            segment_count = segment_count + 1
            segments[ segment_count ], start = parseEscape( stop )
        end

        goto toml_multiline_basic
    elseif uint8 == 0x0D and string_byte( text, stop + 1 ) == 0x0A then
        segment_count = segment_count + 1
        segments[ segment_count ] = string_sub( text, start, stop - 1 )
        start = stop + 1
        goto toml_multiline_basic
    end

    ---@diagnostic disable-next-line: missing-return
    badStringByte( stop, true )
end

--- Parses a `'''multi-line literal string'''`, line breaks become `\n`.
---
---@return string str
local function parseMultilineLiteralString()
    local start = skipLineBreak( position + 3 )
    local search, has_cr = start, false

    ::toml_multiline_literal::

    local stop = string_find( text, "[%z\1-\8\11-\31'\127]", search ) or (text_length + 1)

    local uint8 = string_byte( text, stop )
    if uint8 == 0x27 --[[ ' ]] then
        local run_end = quoteRunEnd( stop, "'" )
        if run_end - stop < 3 then
            search = run_end
            goto toml_multiline_literal
        end

        position = run_end

        local str = string_sub( text, start, run_end - 4 )
        if has_cr then
            str = string_gsub( str, "\r\n", "\n" )
        end

        return str
    elseif uint8 == 0x0D and string_byte( text, stop + 1 ) == 0x0A then
        has_cr = true
        search = stop + 2
        goto toml_multiline_literal
    end

    ---@diagnostic disable-next-line: missing-return
    badStringByte( stop, true )
end

--- Parses a bare or quoted key.
---
---@return string key
local function parseSimpleKey()
    local uint8 = string_byte( text, position )
    if uint8 == 0x22 --[[ " ]] then
        if string_byte( text, position + 1 ) == 0x22 and string_byte( text, position + 2 ) == 0x22 then
            error( DecodeError( "multi-line strings cannot be keys", position ), 3 )
        end

        return parseBasicString()
    elseif uint8 == 0x27 --[[ ' ]] then
        if string_byte( text, position + 1 ) == 0x27 and string_byte( text, position + 2 ) == 0x27 then
            error( DecodeError( "multi-line strings cannot be keys", position ), 3 )
        end

        return parseLiteralString()
    end

    local key, stop = string_match( text, "^([A-Za-z0-9_%-]+)()", position )
    if key == nil then
        error( DecodeError( "expected a key", position ), 3 )
    end

    position = stop
    return key
end

---@type table<string, number>
local special_floats = {
    inf = math_huge,
    [ "+inf" ] = math_huge,
    [ "-inf" ] = -math_huge,
    nan = 0 / 0,
    [ "+nan" ] = 0 / 0,
    [ "-nan" ] = 0 / 0
}

---@type integer[]
local days_in_month = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

--- Resolves a date-time token into an RFC 3339 string (`T` separator, upper-case `Z`, seconds added), `nil` if it is not valid.
---
---@param token string
---@return string | nil
local function resolveDateTime( token )
    local year_str, month_str, day_str, rest = string_match( token, "^(%d%d%d%d)%-(%d%d)%-(%d%d)(.*)$" )

    local date = ""
    if year_str ~= nil then
        local year, month, day = raw_tonumber( year_str, 10 ), raw_tonumber( month_str, 10 ), raw_tonumber( day_str, 10 )
        if month < 1 or month > 12 or day < 1 then
            return nil
        end

        local max_day = days_in_month[ month ]
        if month == 2 and year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0) then
            max_day = 29
        end

        if day > max_day then
            return nil
        elseif rest == "" then
            return token
        end

        local separator = string_byte( rest, 1 )
        if separator ~= 0x54 --[[ T ]] and separator ~= 0x74 --[[ t ]] then
            return nil
        end

        date = string_sub( token, 1, 10 ) .. "T"
        rest = string_sub( rest, 2 )
    else
        rest = token
    end

    local hours, minutes, seconds, fraction, offset = string_match( rest, "^(%d%d):(%d%d)(:?%d?%d?)(%.?%d*)(.*)$" )
    if hours == nil or raw_tonumber( hours, 10 ) > 23 or raw_tonumber( minutes, 10 ) > 59 then
        return nil
    end

    if seconds == "" then
        if fraction ~= "" then
            return nil
        end

        seconds = ":00"
    elseif #seconds ~= 3 or raw_tonumber( string_sub( seconds, 2 ), 10 ) > 60 or fraction == "." then
        return nil
    end

    if offset == "z" then
        offset = "Z"
    elseif offset ~= "" and offset ~= "Z" then
        local offset_hours, offset_minutes = string_match( offset, "^[%+%-](%d%d):(%d%d)$" )
        if offset_hours == nil or raw_tonumber( offset_hours, 10 ) > 23 or raw_tonumber( offset_minutes, 10 ) > 59 then
            return nil
        end
    end

    if date == "" and offset ~= "" then
        return nil
    end

    return date .. hours .. ":" .. minutes .. seconds .. fraction .. offset
end

---@type table<string, integer>
local integer_bases = { x = 16, o = 8, b = 2 }

---@type table<integer, string>
local integer_digits = { [ 16 ] = "^%x+$", [ 8 ] = "^[0-7]+$", [ 2 ] = "^[01]+$" }

--- The maximum number of significant digits of a 63-bit integer in each base.
---@type table<integer, integer>
local integer_lengths = { [ 16 ] = 16, [ 8 ] = 21, [ 2 ] = 63 }

--- Resolves a number token, `nil` if it is not a valid integer or float, `false` if it is an integer out of the 64-bit range.
---
---@param token string
---@return number | false | nil
local function resolveNumber( token )
    local special = special_floats[ token ]
    if special ~= nil then
        return special
    end

    local prefix, digits = string_match( token, "^0([xob])(.*)$" )
    if prefix ~= nil then
        if string_find( digits, "^_" ) ~= nil or string_find( digits, "_$" ) ~= nil or string_find( digits, "__", 1, true ) ~= nil then
            return nil
        end

        local base = integer_bases[ prefix ]

        digits = string_gsub( digits, "_", "" )
        if string_find( digits, integer_digits[ base ] ) == nil then
            return nil
        end

        local significant = string_match( digits, "^0*(.-)$" )
        local max_length = integer_lengths[ base ]
        if #significant > max_length or (base == 16 and #significant == max_length and raw_tonumber( string_sub( significant, 1, 1 ), 16 ) > 7) then
            return false
        end

        return raw_tonumber( digits, base )
    end

    -- every underscore must be surrounded by digits
    if string_find( token, "_" ) ~= nil and (string_find( token, "%f[%d_]_" ) ~= nil or string_find( token, "_%f[^%d_]" ) ~= nil or string_find( token, "__", 1, true ) ~= nil) then
        return nil
    end

    local clean = string_gsub( token, "_", "" )

    local sign, integer, rest = string_match( clean, "^([%+%-]?)(%d+)(.*)$" )
    if integer == nil or (#integer > 1 and string_byte( integer, 1 ) == 0x30 --[[ 0 ]]) then
        return nil
    end

    if rest == "" then
        if #integer > 19 or (#integer == 19 and integer > (sign == "-" and "9223372036854775808" or "9223372036854775807")) then
            return false
        end

        -- `-0` is the integer zero
        return raw_tonumber( integer, 10 ) * (sign == "-" and -1 or 1) + 0
    end

    if string_find( rest, "^%.%d+$" ) == nil and string_find( rest, "^%.%d+[eE][%+%-]?%d+$" ) == nil and string_find( rest, "^[eE][%+%-]?%d+$" ) == nil then
        return nil
    end

    return raw_tonumber( clean )
end

--- Parses a boolean, number or date-time.
---
---@return boolean | number | string value
local function parseScalar()
    local token, stop = string_match( text, "^([A-Za-z0-9_%+%-%.:]+)()", position )
    if token == nil then
        error( DecodeError( "expected a value", position ), 3 )
    elseif token == "true" then
        position = stop
        return true
    elseif token == "false" then
        position = stop
        return false
    end

    -- a space can separate the date and the time
    if string_byte( text, stop ) == 0x20 and #token == 10 and string_find( text, "^%d%d:", stop + 1 ) ~= nil and string_find( token, "^%d%d%d%d%-%d%d%-%d%d$" ) ~= nil then
        local time_token, time_stop = string_match( text, "^([A-Za-z0-9_%+%-%.:]+)()", stop + 1 )
        token, stop = token .. "T" .. time_token, time_stop
    end

    ---@type boolean | number | string | nil
    local value

    if string_find( token, ":", 3, true ) ~= nil or string_find( token, "^%d%d%d%d%-" ) ~= nil then
        value = resolveDateTime( token )
    else
        value = resolveNumber( token )
        if value == false then
            error( DecodeError( "integer out of the 64-bit range", position ), 3 )
        end
    end

    if value == nil then
        error( DecodeError( "invalid value", position ), 3 )
    end

    position = stop
    return value
end

--- Skips spaces, comments and line breaks (inside arrays and inline tables).
local function skipBlank()
    ::toml_blank::

    skipSpace()
    skipComment()

    local after = skipLineBreak( position )
    if after ~= position then
        position = after
        goto toml_blank
    end
end

---@type fun(): dreamwork.std.toml.Value
local parseValue

---@type fun( tbl: dreamwork.std.toml.Table )
local parseKeyValue

--- Parses an `[ array ]`.
---
---@return dreamwork.std.toml.Array array
local function parseArray()
    nesting = nesting + 1
    if nesting > nesting_limit then
        error( DecodeError( "maximum nesting depth exceeded", position ), 3 )
    end

    position = position + 1

    ---@type dreamwork.std.toml.Array
    local array = {}
    local count = 0

    ::toml_array_value::

    skipBlank()

    if string_byte( text, position ) ~= 0x5D --[[ ] ]] then
        count = count + 1
        array[ count ] = parseValue()
        skipBlank()

        local uint8 = string_byte( text, position )
        if uint8 == 0x2C --[[ , ]] then
            position = position + 1
            goto toml_array_value
        elseif uint8 ~= 0x5D --[[ ] ]] then
            error( DecodeError( "expected ',' or ']'", position ), 2 )
        end
    end

    position = position + 1
    nesting = nesting - 1
    return array
end

--- Parses an `{ inline = "table" }`, line breaks, comments and a trailing comma are allowed (TOML 1.1).
---
---@return dreamwork.std.toml.Table tbl
local function parseInlineTable()
    nesting = nesting + 1
    if nesting > nesting_limit then
        error( DecodeError( "maximum nesting depth exceeded", position ), 3 )
    end

    position = position + 1

    ---@type dreamwork.std.toml.Table
    local tbl = {}

    ::toml_inline_entry::

    skipBlank()

    if string_byte( text, position ) ~= 0x7D --[[ } ]] then
        parseKeyValue( tbl )
        skipBlank()

        local uint8 = string_byte( text, position )
        if uint8 == 0x2C --[[ , ]] then
            position = position + 1
            goto toml_inline_entry
        elseif uint8 ~= 0x7D --[[ } ]] then
            error( DecodeError( "expected ',' or '}'", position ), 2 )
        end
    end

    position = position + 1
    nesting = nesting - 1
    return tbl
end

--- Parses a value.
---
---@return dreamwork.std.toml.Value value
function parseValue()
    local uint8 = string_byte( text, position )
    if uint8 == 0x22 --[[ " ]] then
        if string_byte( text, position + 1 ) == 0x22 and string_byte( text, position + 2 ) == 0x22 then
            return parseMultilineBasicString()
        end

        return parseBasicString()
    elseif uint8 == 0x27 --[[ ' ]] then
        if string_byte( text, position + 1 ) == 0x27 and string_byte( text, position + 2 ) == 0x27 then
            return parseMultilineLiteralString()
        end

        return parseLiteralString()
    elseif uint8 == 0x5B --[[ [ ]] then
        return parseArray()
    elseif uint8 == 0x7B --[[ { ]] then
        return parseInlineTable()
    end

    return parseScalar()
end

--- Parses a `key = value` pair into `tbl`, dotted keys create (or extend) dotted tables.
---
---@param tbl dreamwork.std.toml.Table
function parseKeyValue( tbl )
    local key_position = position
    local key = parseSimpleKey()
    skipSpace()

    ::toml_dotted_key::

    if string_byte( text, position ) == 0x2E --[[ . ]] then
        position = position + 1
        skipSpace()

        local child = tbl[ key ]
        if child == nil then
            child = {}
            kinds[ child ] = KIND_DOTTED
            tbl[ key ] = child
        elseif kinds[ child ] ~= KIND_DOTTED then
            error( DecodeError( "cannot extend '" .. key .. "' with a dotted key", key_position ), 2 )
        end

        ---@cast child dreamwork.std.toml.Table
        tbl = child

        key_position = position
        key = parseSimpleKey()
        skipSpace()
        goto toml_dotted_key
    end

    if tbl[ key ] ~= nil then
        error( DecodeError( "duplicate key '" .. key .. "'", key_position ), 2 )
    end

    if string_byte( text, position ) ~= 0x3D --[[ = ]] then
        error( DecodeError( "expected '='", position ), 2 )
    end

    position = position + 1
    skipSpace()

    tbl[ key ] = parseValue()
end

--- Parses a `[table]` or `[[array of tables]]` header and returns the table that the following pairs go to.
---
---@param root dreamwork.std.toml.Table
---@return dreamwork.std.toml.Table tbl
local function parseHeader( root )
    local is_array = string_byte( text, position + 1 ) == 0x5B --[[ [ ]]
    position = position + (is_array and 2 or 1)
    skipSpace()

    local tbl = root

    local key_position = position
    local key = parseSimpleKey()
    skipSpace()

    ::toml_header_key::

    if string_byte( text, position ) == 0x2E --[[ . ]] then
        position = position + 1
        skipSpace()

        local child = tbl[ key ]
        if child == nil then
            child = {}
            kinds[ child ] = KIND_IMPLICIT
            tbl[ key ] = child
        else
            local kind = kinds[ child ]
            if kind == KIND_ARRAY then
                child = child[ len( child ) ]
            elseif kind == nil then
                error( DecodeError( "cannot extend '" .. key .. "', it is not a table", key_position ), 2 )
            end
        end

        ---@cast child dreamwork.std.toml.Table
        tbl = child

        key_position = position
        key = parseSimpleKey()
        skipSpace()

        goto toml_header_key
    end

    if string_byte( text, position ) ~= 0x5D --[[ ] ]] then
        error( DecodeError( "expected ']'", position ), 2 )
    elseif is_array and string_byte( text, position + 1 ) ~= 0x5D --[[ ] ]] then
        error( DecodeError( "expected ']]'", position + 1 ), 2 )
    end

    position = position + (is_array and 2 or 1)
    expectLineEnd()

    local child = tbl[ key ]

    if is_array then
        if child == nil then
            child = {}
            kinds[ child ] = KIND_ARRAY
            tbl[ key ] = child
        elseif kinds[ child ] ~= KIND_ARRAY then
            error( DecodeError( "cannot redefine '" .. key .. "' as an array of tables", key_position ), 2 )
        end

        ---@type dreamwork.std.toml.Table
        local element = {}
        kinds[ element ] = KIND_EXPLICIT

        ---@cast child dreamwork.std.toml.Array
        child[ len( child ) + 1 ] = element
        return element
    end

    if child == nil then
        child = {}
        tbl[ key ] = child
    elseif kinds[ child ] ~= KIND_IMPLICIT then
        error( DecodeError( "table '" .. key .. "' is already defined", key_position ), 2 )
    end

    ---@cast child dreamwork.std.toml.Table
    kinds[ child ] = KIND_EXPLICIT
    return child
end

--- Raises a `DecodeError` at the first invalid UTF-8 sequence (overlong forms, surrogates and code points above U+10FFFF included).
local function validateUTF8()
    local index = string_find( text, "[\128-\255]" )

    ::toml_utf8_sequence::

    if index == nil then
        return
    end

    local uint8 = string_byte( text, index )

    local length, min_second, max_second = 0, 0x80, 0xBF
    if uint8 >= 0xC2 and uint8 <= 0xDF then
        length = 2
    elseif uint8 >= 0xE0 and uint8 <= 0xEF then
        length = 3

        if uint8 == 0xE0 then
            min_second = 0xA0
        elseif uint8 == 0xED then
            max_second = 0x9F
        end
    elseif uint8 >= 0xF0 and uint8 <= 0xF4 then
        length = 4

        if uint8 == 0xF0 then
            min_second = 0x90
        elseif uint8 == 0xF4 then
            max_second = 0x8F
        end
    else
        error( DecodeError( "invalid UTF-8 sequence", index ), 3 )
    end

    local second = string_byte( text, index + 1 )
    if second == nil or second < min_second or second > max_second then
        error( DecodeError( "invalid UTF-8 sequence", index ), 3 )
    end

    for offset = 2, length - 1, 1 do
        local continuation = string_byte( text, index + offset )
        if continuation == nil or continuation < 0x80 or continuation > 0xBF then
            error( DecodeError( "invalid UTF-8 sequence", index ), 3 )
        end
    end

    index = string_find( text, "[\128-\255]", index + length )
    goto toml_utf8_sequence
end

--- Parses a TOML document.
---
---@param str string
---@param max_depth integer
---@return dreamwork.std.toml.Table root
local function parseDocument( str, max_depth )
    text, text_length, position = str, #str, 1
    nesting, nesting_limit = 0, max_depth

    validateUTF8()

    if string_byte( text, 1 ) == 0xEF and string_byte( text, 2 ) == 0xBB and string_byte( text, 3 ) == 0xBF then
        position = 4
    end

    ---@type dreamwork.std.toml.Table
    local root = {}

    kinds = { [ root ] = KIND_EXPLICIT }

    local current = root

    ::toml_line::

    skipSpace()

    local uint8 = string_byte( text, position )
    if uint8 == nil then
        kinds = no_kinds
        return root
    elseif uint8 == 0x23 --[[ # ]] or uint8 == 0x0A or uint8 == 0x0D then
        expectLineEnd()
    elseif uint8 == 0x5B --[[ [ ]] then
        current = parseHeader( root )
    else
        parseKeyValue( current )
        expectLineEnd()
    end

    ---@diagnostic disable-next-line: missing-return
    goto toml_line
end

--- [SHARED AND MENU]
---
--- Decodes a TOML document into a Lua table.
---
--- Tables and inline tables become tables with string keys, arrays and arrays of tables become sequences.
--- Integers and floats become numbers: integers beyond 2^53 are rounded to the nearest double, integers outside the 64-bit range are rejected.
---
--- Date-times have no Lua type and become RFC 3339 strings, normalized to a `T` separator, an upper-case `Z` and explicit seconds
--- (`1979-05-27 07:32Z` becomes `"1979-05-27T07:32:00Z"`), so offset and local date-times can be read with `time.fromISOString`.
--- Local dates stay `"1979-05-27"`, local times become `"07:32:00"`, fractional seconds keep their written digits.
---
--- A leading UTF-8 BOM is skipped, the document must be valid UTF-8, nesting of arrays and inline tables deeper than `max_depth` levels is rejected.
---
--- Raises a `DecodeError` (with the byte position of the problem) on malformed input, duplicate keys and redefined tables.
---
---@see dreamwork.std.toml.query for a single value.
---
---@param toml_str string The TOML string to decode.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return dreamwork.std.toml.Table toml_table The decoded table.
function toml.decode( toml_str, max_depth )
    return parseDocument( toml_str, max_depth or MAX_DEPTH )
end

--- [SHARED AND MENU]
---
--- Deserializes a TOML document into a Lua table, the same as `toml.decode` (a TOML document is always a table).
---
---@param toml_str string The TOML string to deserialize.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return dreamwork.std.toml.Table toml_table The deserialized table.
function toml.deserialize( toml_str, max_depth )
    return parseDocument( toml_str, max_depth or MAX_DEPTH )
end

--- Writes a number, integers up to 2^63 without a fraction.
---
---@param number number
---@return string
local function encodeNumber( number )
    if number ~= number then
        return "nan"
    elseif number == math_huge then
        return "inf"
    elseif number == -math_huge then
        return "-inf"
    end

    if number == math_floor( number ) and number >= -9223372036854775808 and number < 9223372036854775808 then
        if number == 0 and 1 / number < 0 then
            return "-0.0"
        elseif number >= -9007199254740992 and number <= 9007199254740992 then
            return string_format( "%d", number )
        end

        return string_format( "%.0f", number )
    end

    local str = string_format( "%.14g", number )
    if raw_tonumber( str ) ~= number then
        str = string_format( "%.17g", number )
    end

    return str
end

---@type table<string, string>
local quote_escapes = {
    [ "\"" ] = "\\\"",
    [ "\\" ] = "\\\\",
    [ "\b" ] = "\\b",
    [ "\t" ] = "\\t",
    [ "\n" ] = "\\n",
    [ "\f" ] = "\\f",
    [ "\r" ] = "\\r"
}

---@param char string
---@return string
local function quoteEscape( char )
    return quote_escapes[ char ] or string_format( "\\u%04X", string_byte( char ) )
end

--- Writes a `"basic string"`, control characters are escaped.
---
---@param str string
---@return string
local function quote( str )
    return "\"" .. string_gsub( str, "[%z\1-\31\"\\\127]", quoteEscape ) .. "\""
end

--- Writes a key, bare when possible.
---
---@param key string
---@return string
local function keyText( key )
    if string_find( key, "^[A-Za-z0-9_%-]+$" ) ~= nil then
        return key
    end

    return quote( key )
end

---@param value any
---@return boolean
local function isCustomObject( value )
    local metatable = debug_getmetatable( value )
    return metatable ~= nil and not (
        raw_get( metatable, "__tostring" ) == nil and
        raw_get( metatable, "__tonumber" ) == nil and
        raw_get( metatable, "__totoml" ) == nil
    )
end

---@param value any
---@return boolean
local function isCollection( value )
    return raw_type( value ) == "table" and value ~= null and not isCustomObject( value )
end

--- Writes a scalar value.
---
---@param value any
---@return string
local function scalarText( value )
    local value_type = raw_type( value )
    if value_type == "string" then
        return quote( value )
    elseif value_type == "number" then
        return encodeNumber( value )
    elseif value_type == "boolean" then
        return value and "true" or "false"
    elseif value == nil or value == null then
        error( EncodeError( "TOML has no null value", value ), 4 )
    end

    local metatable = debug_getmetatable( value )
    if metatable ~= nil then
        local to_toml = raw_get( metatable, "__totoml" )
        if to_toml ~= nil then
            return to_toml( value )
        end

        local to_number = raw_get( metatable, "__tonumber" )
        if to_number ~= nil then
            return encodeNumber( to_number( value ) )
        end

        local to_string = raw_get( metatable, "__tostring" )
        if to_string ~= nil then
            return quote( to_string( value ) )
        end
    end

    error( EncodeError( string_format( "unable to serialize '%s' value", type( value ) ), value ), 4 )
end

--- Returns the keys of `tbl` in a stable order (numbers first, then by their text) and their text.
---
---@param tbl table
---@return any[] keys
---@return string[] names The keys as strings.
---@return integer key_count
local function sortedKeys( tbl )
    ---@type table<string, boolean>
    local seen = {}

    local entries, entry_count = {}, 0

    for key in raw_pairs( tbl ) do
        local key_type = raw_type( key )

        ---@type string | nil
        local name

        if key_type == "string" then
            name = key
        elseif key_type == "number" then
            name = encodeNumber( key )
        elseif key_type == "boolean" then
            name = key and "true" or "false"
        else
            local metatable = debug_getmetatable( key )
            local to_string = metatable ~= nil and raw_get( metatable, "__tostring" )
            if not to_string then
                error( EncodeError( string_format( "unable to serialize '%s' key", type( key ) ), key ), 4 )
            end

            name = to_string( key )
        end

        ---@cast name string

        if seen[ name ] then
            error( EncodeError( "duplicate key '" .. name .. "'", tbl ), 4 )
        end

        seen[ name ] = true

        entry_count = entry_count + 1
        entries[ entry_count ] = { key, name, key_type == "number" }
    end

    table_sort( entries, function( a, b )
        if a[ 3 ] ~= b[ 3 ] then
            return a[ 3 ]
        elseif a[ 3 ] then
            return a[ 1 ] < b[ 1 ]
        end

        return a[ 2 ] < b[ 2 ]
    end )

    local keys, names = {}, {}
    for index = 1, entry_count, 1 do
        local entry = entries[ index ]
        keys[ index ], names[ index ] = entry[ 1 ], entry[ 2 ]
    end

    return keys, names, entry_count
end

--- Appends `value` as an inline value (arrays and inline tables on one line) and returns the new buffer size.
---
---@param buffer string[]
---@param buffer_size integer
---@param value any
---@param depth integer
---@param max_depth integer
---@return integer buffer_size
local function writeInline( buffer, buffer_size, value, depth, max_depth )
    if not isCollection( value ) then
        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = scalarText( value )
        return buffer_size
    end

    if depth >= max_depth then
        error( EncodeError( "maximum nesting depth exceeded (circular reference?)", value ), 3 )
    end

    if table_isSequential( value ) then
        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = "["

        for index = 1, len( value ), 1 do
            if index ~= 1 then
                buffer_size = buffer_size + 1
                buffer[ buffer_size ] = ", "
            end

            buffer_size = writeInline( buffer, buffer_size, value[ index ], depth + 1, max_depth )
        end

        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = "]"
        return buffer_size
    end

    local keys, names, key_count = sortedKeys( value )

    buffer_size = buffer_size + 1
    buffer[ buffer_size ] = "{ "

    for index = 1, key_count, 1 do
        if index ~= 1 then
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = ", "
        end

        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = keyText( names[ index ] ) .. " = "

        buffer_size = writeInline( buffer, buffer_size, value[ keys[ index ] ], depth + 1, max_depth )
    end

    buffer_size = buffer_size + 1
    buffer[ buffer_size ] = " }"
    return buffer_size
end

--- A non-empty mapping, written as a `[table]` section.
local SECTION_TABLE = 1

--- A non-empty sequence of non-empty mappings, written as `[[array of tables]]` sections.
local SECTION_ARRAY = 2

--- Returns how `value` is written under its parent: `nil` for a `key = value` pair.
---
---@param value any
---@return integer | nil
local function sectionKind( value )
    if not isCollection( value ) or raw_next( value ) == nil then
        return nil
    elseif not table_isSequential( value ) then
        return SECTION_TABLE
    end

    for index = 1, len( value ), 1 do
        local element = value[ index ]
        if not isCollection( element ) or raw_next( element ) == nil or table_isSequential( element ) then
            return nil
        end
    end

    return SECTION_ARRAY
end

--- Appends the pairs and sub-sections of `tbl`, the header is written only when it is needed.
---
---@param buffer string[]
---@param buffer_size integer
---@param tbl table
---@param path string The dotted header path of `tbl`, `""` for the root.
---@param header string | nil The header line of `tbl`, `nil` if it can stay implicit.
---@param depth integer
---@param max_depth integer
---@return integer buffer_size
local function writeTable( buffer, buffer_size, tbl, path, header, depth, max_depth )
    if depth >= max_depth then
        error( EncodeError( "maximum nesting depth exceeded (circular reference?)", tbl ), 3 )
    end

    local keys, names, key_count = sortedKeys( tbl )

    ---@type integer[]
    local sections = {}
    local section_count = 0

    for index = 1, key_count, 1 do
        local value = tbl[ keys[ index ] ]
        local kind = sectionKind( value )

        if kind == nil then
            if header ~= nil then
                buffer_size = buffer_size + 1
                buffer[ buffer_size ] = buffer_size == 1 and header or ("\n" .. header)
                header = nil
            end

            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = keyText( names[ index ] ) .. " = "

            buffer_size = writeInline( buffer, buffer_size, value, depth + 1, max_depth )

            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = "\n"
        else
            section_count = section_count + 1
            sections[ section_count ] = index
        end
    end

    for section = 1, section_count, 1 do
        local index = sections[ section ]
        local value = tbl[ keys[ index ] ]

        local key_text = keyText( names[ index ] )
        local child_path = path == "" and key_text or (path .. "." .. key_text)

        if sectionKind( value ) == SECTION_TABLE then
            buffer_size = writeTable( buffer, buffer_size, value, child_path, "[" .. child_path .. "]\n", depth + 1, max_depth )
        else
            if depth + 1 >= max_depth then
                error( EncodeError( "maximum nesting depth exceeded (circular reference?)", value ), 3 )
            end

            local element_header = "[[" .. child_path .. "]]\n"

            for element = 1, len( value ), 1 do
                buffer_size = buffer_size + 1
                buffer[ buffer_size ] = buffer_size == 1 and element_header or ("\n" .. element_header)

                buffer_size = writeTable( buffer, buffer_size, value[ element ], child_path, nil, depth + 2, max_depth )
            end
        end
    end

    return buffer_size
end

--- [SHARED AND MENU]
---
--- Encodes a Lua table into a TOML document.
---
--- Pairs come first, then `[table]` and `[[array of tables]]` sections, keys are sorted (numbers first, then by their text).
--- Super-tables without own pairs stay implicit (`[a.b]` without `[a]`).
---
--- Tables with only sequential keys `1..n` become arrays, a non-empty array of non-empty mappings becomes an array of tables,
--- tables inside other arrays are written as inline tables, empty tables are written as `[]`.
--- Number and boolean keys are written as their text (`1 = "a"`).
---
--- Strings are written as basic strings (`"..."`), date-time strings stay strings since TOML date-times have no Lua type.
--- Integers up to 2^63 are written without a fraction, other numbers as floats (`inf`, `nan`, `-0.0`).
---
--- Tables with a metatable are converted by the first available metamethod: `__totoml` (must return a valid TOML value, written as is), `__tonumber` (number) or `__tostring` (string).
---
--- Raises an `EncodeError` for a root that is not a mapping, `nil`/`std.null` values (TOML has no null), functions and threads,
--- keys that collide after conversion, or nesting deeper than `max_depth` levels (circular references).
---
---@param tbl dreamwork.std.toml.Table The table to encode.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string toml_str The TOML string.
---@nodiscard
function toml.encode( tbl, max_depth )
    if not isCollection( tbl ) or (raw_next( tbl ) ~= nil and table_isSequential( tbl )) then
        error( EncodeError( "the root of a TOML document must be a table", tbl ), 2 )
    end

    local buffer = {}
    local buffer_size = writeTable( buffer, 0, tbl, "", nil, 0, max_depth or MAX_DEPTH )
    return table_concat( buffer, "", 1, buffer_size )
end

--- [SHARED AND MENU]
---
--- Serializes a Lua table into a TOML document, the same as `toml.encode`.
---
---@param tbl dreamwork.std.toml.Table The table to serialize.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string toml_str The TOML string.
---@nodiscard
function toml.serialize( tbl, max_depth )
    return toml.encode( tbl, max_depth )
end

--- Compiles a jq-style path into a list of steps: strings are table keys, integers are 0-based array indices (negative counts from the end).
---
---@param path string
---@return ( string | integer )[] steps
---@return integer step_count
local function compilePath( path )
    local steps, step_count = {}, 0
    if path == "." then
        return steps, step_count
    end

    local path_position, path_length = 1, #path

    ::toml_path_step::

    if path_position <= path_length then
        local key, stop = string_match( path, "^%.([%a_][%w_]*)()", path_position )
        if key == nil then
            key, stop = string_match( path, "^%.?%[(%-?%d+)%]()", path_position )
            key = key and raw_tonumber( key, 10 )
        end

        if key == nil then
            local quote_start = string_match( path, "^%.?%[\"()", path_position )
            if quote_start ~= nil then
                -- `\"` and `\\` escapes
                local index = quote_start

                ::toml_path_quoted::

                local uint8 = string_byte( path, index )
                if uint8 == 0x5C then
                    index = index + 2
                    goto toml_path_quoted
                elseif uint8 ~= 0x22 and uint8 ~= nil then
                    index = index + 1
                    goto toml_path_quoted
                end

                if uint8 == 0x22 and string_byte( path, index + 1 ) == 0x5D then
                    key = string_gsub( string_sub( path, quote_start, index - 1 ), "\\([\"\\])", "%1" )
                    stop = index + 2
                end
            end
        end

        if stop == nil then
            error( DecodeError( "invalid path", path_position ), 3 )
        end

        step_count = step_count + 1
        steps[ step_count ] = key
        path_position = stop
        goto toml_path_step
    end

    return steps, step_count
end

--- [SHARED AND MENU]
---
--- Decodes a TOML document and returns the value at `path`.
---
--- `path` is a jq-style path like in `json.query`: `.` (the root), `.name`, `["any key"]` and `[index]` steps, optionally prefixed with `.` (`.servers[0]`, `.["a b"].c`, `.[-1]`).
---
--- Indices are 0-based like in jq and only step into arrays, negative indices count from the end.
---
--- Returns `nil` if the path does not exist (missing key, index out of range, stepping into a scalar).
---
--- Unlike `json.query` the whole document is decoded and validated.
---
--- ```lua
--- print( toml.query( "[[players]]\nname = \"a\"\n[[players]]\nname = \"b\"\n", ".players[-1].name" ) ) -- b
--- ```
---
--- Raises a `DecodeError` on a malformed path or malformed TOML.
---
---@see dreamwork.std.toml.decode for the whole document.
---
---@param toml_str string The TOML string to query.
---@param path string The jq-style path, for example `.a.b[0]`.
---@return dreamwork.std.toml.Value | nil value The value at `path`, or `nil` if it does not exist.
function toml.query( toml_str, path )
    local steps, step_count = compilePath( path )

    ---@type dreamwork.std.toml.Value | nil
    local value = parseDocument( toml_str, MAX_DEPTH )

    for step = 1, step_count, 1 do
        if raw_type( value ) ~= "table" then
            return nil
        end

        ---@cast value table

        local key = steps[ step ]
        if raw_type( key ) == "string" then
            value = value[ key ]
        else
            ---@cast key integer
            if raw_next( value ) ~= nil and not table_isSequential( value ) then
                return nil
            end

            if key < 0 then
                key = len( value ) + key
            end

            value = key >= 0 and value[ key + 1 ] or nil
        end

        if value == nil then
            return nil
        end
    end

    return value
end
