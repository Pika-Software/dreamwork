---@class dreamwork.std
local std = dreamwork.std

local raw = std.raw
local raw_type = raw.type
local raw_pairs = raw.pairs
local raw_tonumber = raw.tonumber

local string = std.string
local string_sub = string.sub
local string_byte = string.byte
local string_find = string.find
local string_gsub = string.gsub
local string_lower = string.lower
local string_match = string.match
local string_byteRep = string.byteRep

local utf8 = std.utf8
local utf8_encode = utf8.encode

local table = std.table
local table_sort = table.sort
local table_concat = table.concat

local error = std.error
local tostring = std.tostring
local setmetatable = std.setmetatable

local DecodeError = std.DecodeError
local EncodeError = std.EncodeError


--- [SHARED AND MENU]
---
--- The XML format, a markup language for documents and data.
---
--- Follows [XML 1.0 (Fifth Edition)](https://www.w3.org/TR/xml/) as a non-validating processor: documents must be well-formed,
--- the internal DOCTYPE subset is read (general entities and attribute defaults), external entities are never loaded.
---
--- Elements are plain tables: `name`, `attributes` (or `nil`) and the children (strings and elements) in document order in the array part.
---
--- ```lua
--- local root = xml.decode( '<p class="note">Hello <b>big</b> world</p>' )
--- -- { name = "p", attributes = { "class", class = "note" }, "Hello ", { name = "b", "big" }, " world" }
---
--- print( xml.encode( root ) ) -- <p class="note">Hello <b>big</b> world</p>
--- ```
---@class dreamwork.std.xml
local xml = {}
std.xml = xml

--- The default maximum nesting depth of elements, for both decoding and encoding.
local MAX_DEPTH = 512

--- The default maximum number of bytes produced by DOCTYPE entities in one document.
local MAX_EXPANSION = 1048576

local name_pattern = "[%a_:\128-\255][%w_:%.%-\128-\255]*"
local name_only_pattern = "^" .. name_pattern .. "$"
local name_start_pattern = "^" .. name_pattern
local attribute_pattern = "^[ \t\r\n]+(" .. name_pattern .. ")[ \t\r\n]*=[ \t\r\n]*([\"'])"

-- characters that are not allowed in XML 1.0 documents, even as character references,
-- text and attribute values are checked, a whole document scan would cost a third of the decoding time
local invalid_char_pattern = "[%z\1-\8\11\12\14-\31]"

---@type table<integer, boolean>
local is_space = {
    [ 0x09 ] = true, -- \t
    [ 0x0A ] = true, -- \n
    [ 0x0D ] = true, -- \r
    [ 0x20 ] = true  -- space
}

---@type table<string, string>
local predefined_entities = {
    lt = "<",
    gt = ">",
    amp = "&",
    quot = "\"",
    apos = "\'"
}

--- Converts `\r\n` and `\r` line breaks to `\n`, as XML requires.
---
---@param str string
---@return string
local function normalize_newlines( str )
    if string_find( str, "\r", 1, true ) == nil then
        return str
    end

    return (string_gsub( str, "\r\n?", "\n" ))
end

--- Decodes the character reference `&#...;` body, `nil` if it is malformed or not an XML character.
---
---@param body string The reference without `&` and `;`, starting with `#`.
---@return string | nil
local function decode_char_reference( body )
    local code_point
    if string_byte( body, 2 ) == 0x78 --[[ x ]] then
        -- `tonumber` also accepts `nan`, `inf`, `1e2` and `0x41`, so digits are validated first
        if string_find( body, "^#x%x+$" ) == nil then
            return nil
        end

        code_point = raw_tonumber( string_sub( body, 3 ), 16 )
    else
        if string_find( body, "^#%d+$" ) == nil then
            return nil
        end

        code_point = raw_tonumber( string_sub( body, 2 ), 10 )
    end

    if code_point == nil then
        return nil
    elseif code_point < 0x20 then
        if code_point ~= 0x09 and code_point ~= 0x0A and code_point ~= 0x0D then
            return nil
        end
    elseif code_point > 0x10FFFF or (code_point >= 0xD800 and code_point <= 0xDFFF) or code_point == 0xFFFE or code_point == 0xFFFF then
        return nil
    end

    return utf8_encode( code_point )
end

local expand_entity

--- Expands the references in `str`, which starts at byte `offset` of the document.
---
---@param str string
---@param offset integer
---@param dtd dreamwork.std.xml.DTD | nil
---@param in_attribute boolean
---@param nested boolean Whether `str` is entity replacement text, then all errors point to `offset`.
---@return string
local function decode_references( str, offset, dtd, in_attribute, nested )
    -- predefined entities only, the common case: no `&` is left after one pass
    local simple = string_gsub( str, "&(%l%l%l?%l?);", predefined_entities )
    if string_find( simple, "&", 1, true ) == nil then
        return simple
    end

    local pieces, piece_count = {}, 0
    local start = 1

    ::xml_reference::

    local amp = string_find( str, "&", start, true )
    if amp == nil then
        if start == 1 then
            return str
        end

        piece_count = piece_count + 1
        pieces[ piece_count ] = string_sub( str, start )
        return table_concat( pieces, "", 1, piece_count )
    end

    if amp > start then
        piece_count = piece_count + 1
        pieces[ piece_count ] = string_sub( str, start, amp - 1 )
    end

    local position = nested and offset or (offset + amp - 1)

    local _, ref_end, body = string_find( str, "^&(#?[%w_:%.%-\128-\255]+);", amp )
    if ref_end == nil then
        error( DecodeError( "'&' must start a reference, use '&amp;' for the character", position ), 3 )
    end

    local replacement
    if string_byte( body, 1 ) == 0x23 --[[ # ]] then
        replacement = decode_char_reference( body )
        if replacement == nil then
            error( DecodeError( "invalid character reference '&" .. body .. ";'", position ), 3 )
        end
    else
        replacement = predefined_entities[ body ]
        if replacement == nil then
            replacement = expand_entity( dtd, body, position, in_attribute )
        end
    end

    piece_count = piece_count + 1
    pieces[ piece_count ] = replacement

    start = ref_end + 1

    ---@diagnostic disable-next-line: missing-return
    goto xml_reference
end

--- Returns the replacement of a DOCTYPE entity reference, every expansion counts towards the document limit.
---
---@param dtd dreamwork.std.xml.DTD | nil
---@param name string
---@param position integer The position of the reference in the document.
---@param in_attribute boolean
---@return string
function expand_entity( dtd, name, position, in_attribute )
    if dtd == nil then
        error( DecodeError( "undeclared entity '&" .. name .. ";'", position ), 4 )
    end

    local replacement = dtd.expanded[ name ]
    if replacement == nil then
        local text = dtd.entities[ name ]
        if text == nil then
            local kind = dtd.external[ name ]
            if kind == "unparsed" then
                error( DecodeError( "reference to the unparsed entity '&" .. name .. ";'", position ), 4 )
            elseif kind ~= nil then
                error( DecodeError( "external entity '&" .. name .. ";' is not supported", position ), 4 )
            elseif dtd.lenient then
                -- declared in a DTD part that is never read, kept as written
                return "&" .. name .. ";"
            end

            error( DecodeError( "undeclared entity '&" .. name .. ";'", position ), 4 )
        end

        local expanding = dtd.expanding
        if expanding[ name ] then
            error( DecodeError( "recursive entity '&" .. name .. ";'", position ), 4 )
        end

        if string_find( text, "<", 1, true ) ~= nil then
            error( DecodeError( "markup in entity '&" .. name .. ";' is not supported", position ), 4 )
        end

        expanding[ name ] = true
        replacement = decode_references( text, position, dtd, false, true )
        expanding[ name ] = nil

        dtd.expanded[ name ] = replacement
    end

    local used = dtd.used + #replacement
    if used > dtd.limit then
        error( DecodeError( "entity expansion limit exceeded", position ), 4 )
    end

    dtd.used = used

    if in_attribute and string_find( replacement, "[\t\n\r]" ) ~= nil then
        return (string_gsub( replacement, "[\t\n\r]", " " ))
    end

    return replacement
end

--- Decodes text or CDATA between `from` and `to`.
---
---@param xml_str string
---@param from integer
---@param to integer
---@param is_cdata boolean
---@param dtd dreamwork.std.xml.DTD | nil
---@return string
local function decode_text( xml_str, from, to, is_cdata, dtd )
    local text = string_sub( xml_str, from, to )

    -- plain finds and a single class are many times faster than a set scan
    if string_find( text, "&", 1, true ) == nil and string_find( text, "]", 1, true ) == nil and string_find( text, "%c" ) == nil then
        return text
    end

    -- a set scan is only needed with control characters
    local invalid = string_find( text, "%c" ) ~= nil and string_find( text, invalid_char_pattern ) or nil
    if invalid ~= nil then
        error( DecodeError( "invalid character", from + invalid - 1 ), 3 )
    end

    if is_cdata then
        return normalize_newlines( text )
    end

    local cdata_end = string_find( text, "]]>", 1, true )
    if cdata_end ~= nil then
        error( DecodeError( "']]>' is not allowed in text", from + cdata_end - 1 ), 3 )
    end

    if string_find( text, "&", 1, true ) == nil then
        return normalize_newlines( text )
    end

    if string_find( text, "\r", 1, true ) == nil then
        return decode_references( text, from, dtd, false, false )
    end

    -- normalized before references, so `&#13;` stays, positions are only approximate after a `\r\n`
    return decode_references( normalize_newlines( text ), from, dtd, false, false )
end

--- Decodes an attribute value between `from` and `to`, normalized as XML requires for CDATA attributes.
---
---@param xml_str string
---@param from integer
---@param to integer
---@param dtd dreamwork.std.xml.DTD | nil
---@return string
local function decode_attribute( xml_str, from, to, dtd )
    if to < from then
        return ""
    end

    local value = string_sub( xml_str, from, to )
    if string_find( value, "&", 1, true ) == nil and string_find( value, "<", 1, true ) == nil and string_find( value, "%c" ) == nil then
        return value
    end

    local less = string_find( value, "<", 1, true )
    if less ~= nil then
        error( DecodeError( "'<' is not allowed in attribute values", from + less - 1 ), 3 )
    end

    local invalid = string_find( value, "%c" ) ~= nil and string_find( value, invalid_char_pattern ) or nil
    if invalid ~= nil then
        error( DecodeError( "invalid character", from + invalid - 1 ), 3 )
    end

    -- line breaks and tabs become spaces, character references are decoded afterwards so they stay
    if string_find( value, "[\t\n\r]" ) ~= nil then
        value = string_gsub( normalize_newlines( value ), "[\t\n]", " " )
    end

    if string_find( value, "&", 1, true ) == nil then
        return value
    end

    return decode_references( value, from, dtd, true, false )
end

---@param xml_str string
---@param from integer
---@param to integer
---@return boolean
local function has_newline( xml_str, from, to )
    local newline = string_find( xml_str, "\n", from, true )
    if newline ~= nil and newline <= to then
        return true
    end

    local carriage = string_find( xml_str, "\r", from, true )
    return carriage ~= nil and carriage <= to
end

--- Appends text to the element, merging it with the text before.
---
---@param element dreamwork.std.xml.Element
---@param count integer
---@param text string
---@return integer count
local function append_text( element, count, text )
    if count ~= 0 then
        local last = element[ count ]
        if raw_type( last ) == "string" then
            element[ count ] = last .. text
            return count
        end
    end

    count = count + 1
    element[ count ] = text

    return count
end

-- parse helpers take all state as arguments: closures over parser locals make the
-- backward `goto` of the parse loop close upvalues, which LuaJIT can not compile (NYI: UCLO)

--- Adds the collected text segments to the element.
---
---@param xml_str string
---@param element dreamwork.std.xml.Element
---@param count integer The number of children of the element.
---@param preserve boolean Whether the text is kept as is.
---@param dtd dreamwork.std.xml.DTD | nil
---@param closing boolean Whether the next tag is the end tag of the element.
---@param segment_start integer[]
---@param segment_end integer[]
---@param segment_first (integer | boolean)[] Position of the first non-space character, `false` for whitespace-only text and `true` for CDATA.
---@param segment_count integer
---@return integer count
local function flush_text( xml_str, element, count, preserve, dtd, closing, segment_start, segment_end, segment_first, segment_count )
    local first_start, last_end = segment_start[ 1 ], segment_end[ segment_count ]

    if not preserve then
        local has_content = false
        for i = 1, segment_count, 1 do
            if segment_first[ i ] ~= false then
                has_content = true
                break
            end
        end

        if not has_content then
            return count
        end

        -- the start of the element text is trimmed fully, later text only loses indentation
        local first = segment_first[ 1 ]
        if first ~= true then
            local text_start = first or (segment_end[ 1 ] + 1)
            ---@cast text_start integer

            if text_start > first_start and (count == 0 or has_newline( xml_str, first_start, text_start - 1 )) then
                first_start = text_start
            end
        end

        -- the end of the element text is trimmed fully, text before a child only loses indentation
        if segment_first[ segment_count ] ~= true then
            local lower = segment_count == 1 and first_start or segment_start[ segment_count ]

            local text_end = last_end
            while text_end >= lower and is_space[ string_byte( xml_str, text_end ) ] do
                text_end = text_end - 1
            end

            if text_end < last_end and (closing or has_newline( xml_str, text_end + 1, last_end )) then
                last_end = text_end
            end
        end
    end

    local text

    if segment_count == 1 then
        if last_end < first_start then
            return count
        end

        text = decode_text( xml_str, first_start, last_end, segment_first[ 1 ] == true, dtd )
    else
        local pieces, piece_count = {}, 0

        for i = 1, segment_count, 1 do
            local from = i == 1 and first_start or segment_start[ i ]
            local to = i == segment_count and last_end or segment_end[ i ]

            if to >= from then
                piece_count = piece_count + 1
                pieces[ piece_count ] = decode_text( xml_str, from, to, segment_first[ i ] == true, dtd )
            end
        end

        text = table_concat( pieces, "", 1, piece_count )
    end

    if text == "" then
        return count
    end

    return append_text( element, count, text )
end

--- Checks a processing instruction, `position` points to `<?`.
---
---@param xml_str string
---@param position integer
---@param prolog integer The only position where the XML declaration is allowed.
---@return integer position The position after `?>`.
---@return boolean standalone Whether this is the XML declaration of a standalone document.
local function read_processing_instruction( xml_str, position, prolog )
    local pi_end = string_find( xml_str, "?>", position + 2, true )
    if pi_end == nil then
        error( DecodeError( "processing instruction is not closed", position ), 3 )
    end

    local _, target_end = string_find( xml_str, name_start_pattern, position + 2 )
    if target_end == nil or (target_end + 1 ~= pi_end and not is_space[ string_byte( xml_str, target_end + 1 ) ]) then
        error( DecodeError( "invalid processing instruction target", position + 2 ), 3 )
    end

    if string_lower( string_sub( xml_str, position + 2, target_end ) ) == "xml" then
        if position ~= prolog then
            error( DecodeError( "the XML declaration is only allowed at the start of the document", position ), 3 )
        end

        local declaration = string_sub( xml_str, target_end + 1, pi_end - 1 )

        local encoding = string_match( declaration, "encoding[ \t\r\n]*=[ \t\r\n]*[\"']([^\"']*)" )
        if encoding ~= nil then
            encoding = string_lower( encoding )
            if encoding ~= "utf-8" and encoding ~= "utf8" and encoding ~= "us-ascii" and encoding ~= "ascii" then
                error( DecodeError( "unsupported encoding '" .. encoding .. "', only UTF-8 is supported", position ), 3 )
            end
        end

        return pi_end + 2, string_find( declaration, "standalone[ \t\r\n]*=[ \t\r\n]*[\"']yes[\"']" ) ~= nil
    end

    return pi_end + 2, false
end

--- Returns the position after the quoted literal at `position`.
---
---@param xml_str string
---@param position integer
---@return integer position
local function skip_literal( xml_str, position )
    local quote = string_sub( xml_str, position, position )
    if quote ~= "\"" and quote ~= "'" then
        error( DecodeError( "expected a quoted literal", position ), 4 )
    end

    local literal_end = string_find( xml_str, quote, position + 1, true )
    if literal_end == nil then
        error( DecodeError( "literal is not closed", position ), 4 )
    end

    return literal_end + 1
end

--- Returns the position after the external id (`SYSTEM "..."` or `PUBLIC "..." "..."`) at `position`, or `nil` if there is none.
---
---@param xml_str string
---@param position integer The position of the whitespace before the keyword.
---@return integer | nil position
local function skip_external_id( xml_str, position )
    local _, keyword_end, keyword = string_find( xml_str, "^[ \t\r\n]+(%u+)[ \t\r\n]*", position )
    if keyword == "SYSTEM" then
        return skip_literal( xml_str, keyword_end + 1 )
    elseif keyword == "PUBLIC" then
        local cursor = skip_literal( xml_str, keyword_end + 1 )

        local _, space_end = string_find( xml_str, "^[ \t\r\n]+", cursor )
        if space_end == nil then
            error( DecodeError( "expected the system literal", cursor ), 3 )
        end

        return skip_literal( xml_str, space_end + 1 )
    end

    return nil
end

--- Returns the replacement text of an entity value literal, character references are decoded and entity references are kept.
---
---@param xml_str string
---@param from integer
---@param to integer
---@return string
local function read_entity_value( xml_str, from, to )
    local value = string_sub( xml_str, from, to )

    local invalid = string_find( value, invalid_char_pattern )
    if invalid ~= nil then
        error( DecodeError( "invalid character", from + invalid - 1 ), 4 )
    end

    local percent = string_find( value, "%", 1, true )
    if percent ~= nil then
        error( DecodeError( "parameter entity references are not allowed in entity values of the internal subset", from + percent - 1 ), 4 )
    end

    value = normalize_newlines( value )

    if string_find( value, "&", 1, true ) == nil then
        return value
    end

    local pieces, piece_count = {}, 0
    local start = 1

    ::xml_entity_value::

    local amp = string_find( value, "&", start, true )
    if amp == nil then
        piece_count = piece_count + 1
        pieces[ piece_count ] = string_sub( value, start )
        return table_concat( pieces, "", 1, piece_count )
    end

    local _, ref_end, body = string_find( value, "^&(#?[%w_:%.%-\128-\255]+);", amp )
    if ref_end == nil then
        error( DecodeError( "'&' must start a reference, use '&#38;#38;' for the character", from + amp - 1 ), 4 )
    end

    piece_count = piece_count + 1

    if string_byte( body, 1 ) == 0x23 --[[ # ]] then
        local replacement = decode_char_reference( body )
        if replacement == nil then
            error( DecodeError( "invalid character reference '&" .. body .. ";'", from + amp - 1 ), 4 )
        end

        pieces[ piece_count ] = string_sub( value, start, amp - 1 ) .. replacement
    else
        -- entity references are bypassed, expanded on use
        pieces[ piece_count ] = string_sub( value, start, ref_end )
    end

    start = ref_end + 1
    ---@diagnostic disable-next-line: missing-return
    goto xml_entity_value
end

--- Returns the position after the markup declaration at `position`, quoted literals may contain `>`.
---
---@param xml_str string
---@param position integer
---@return integer position
local function skip_declaration( xml_str, position )
    local cursor = position + 2

    ::xml_declaration::

    local stop = string_find( xml_str, "[\"'>]", cursor )
    if stop == nil then
        error( DecodeError( "markup declaration is not closed", position ), 3 )
    end

    if string_byte( xml_str, stop ) == 0x3E --[[ > ]] then
        return stop + 1
    end

    cursor = skip_literal( xml_str, stop )
    ---@diagnostic disable-next-line: missing-return
    goto xml_declaration
end

--- Reads an `<!ENTITY` declaration into the DTD.
---
---@param xml_str string
---@param position integer
---@param dtd dreamwork.std.xml.DTD
---@return integer position The position after the declaration.
local function read_entity_declaration( xml_str, position, dtd )
    local _, head_end, percent, entity_name = string_find( xml_str, "^<!ENTITY[ \t\r\n]+(%%?)[ \t\r\n]*(" .. name_pattern .. ")[ \t\r\n]+", position )
    if head_end == nil then
        error( DecodeError( "malformed entity declaration", position ), 3 )
    end

    local cursor = head_end + 1
    local quote = string_byte( xml_str, cursor )

    ---@type string | nil
    local value

    ---@type "external" | "unparsed" | nil
    local kind

    if quote == 0x22 --[[ " ]] or quote == 0x27 --[[ ' ]] then
        local value_end = string_find( xml_str, quote == 0x22 and "\"" or "'", cursor + 1, true )
        if value_end == nil then
            error( DecodeError( "entity value is not closed", cursor ), 3 )
        end

        value = read_entity_value( xml_str, cursor + 1, value_end - 1 )
        cursor = value_end + 1
    else
        local id_end = skip_external_id( xml_str, cursor - 1 )
        if id_end == nil then
            error( DecodeError( "expected an entity value or an external id", cursor ), 3 )
        end

        cursor, kind = id_end, "external"

        local _, ndata_end = string_find( xml_str, "^[ \t\r\n]+NDATA[ \t\r\n]+" .. name_pattern, cursor )
        if ndata_end ~= nil then
            if percent ~= "" then
                error( DecodeError( "parameter entities can not be unparsed", position ), 3 )
            end

            cursor, kind = ndata_end + 1, "unparsed"
        end
    end

    local _, decl_end = string_find( xml_str, "^[ \t\r\n]*>", cursor )
    if decl_end == nil then
        error( DecodeError( "malformed entity declaration", position ), 3 )
    end

    -- the first declaration wins, predefined entities always have their meaning
    if percent == "" and predefined_entities[ entity_name ] == nil and dtd.entities[ entity_name ] == nil and dtd.external[ entity_name ] == nil then
        if value ~= nil then
            dtd.entities[ entity_name ] = value
        else
            dtd.external[ entity_name ] = kind
        end
    end

    return decl_end + 1
end

--- Reads an `<!ATTLIST` declaration, the default values are added to the DTD.
---
---@param xml_str string
---@param position integer
---@param dtd dreamwork.std.xml.DTD
---@return integer position The position after the declaration.
local function read_attlist_declaration( xml_str, position, dtd )
    local _, head_end, element_name = string_find( xml_str, "^<!ATTLIST[ \t\r\n]+(" .. name_pattern .. ")", position )
    if head_end == nil then
        error( DecodeError( "malformed attribute list declaration", position ), 3 )
    end

    local cursor = head_end + 1

    ::xml_attribute_definition::

    local _, name_end, attribute_name = string_find( xml_str, "^[ \t\r\n]+(" .. name_pattern .. ")[ \t\r\n]+", cursor )
    if name_end == nil then
        local _, decl_end = string_find( xml_str, "^[ \t\r\n]*>", cursor )
        if decl_end == nil then
            error( DecodeError( "malformed attribute list declaration", cursor ), 3 )
        end

        return decl_end + 1
    end

    cursor = name_end + 1

    -- type: a keyword, `NOTATION (...)` or an enumeration `(...)`
    local _, type_end, keyword = string_find( xml_str, "^(%u*)", cursor )
    cursor = type_end + 1

    if keyword == "NOTATION" then
        local _, notation_end = string_find( xml_str, "^[ \t\r\n]+", cursor )
        if notation_end == nil then
            error( DecodeError( "malformed attribute type", cursor ), 3 )
        end

        cursor = notation_end + 1
    end

    if keyword == "" or keyword == "NOTATION" then
        if string_byte( xml_str, cursor ) ~= 0x28 --[[ ( ]] then
            error( DecodeError( "malformed attribute type", cursor ), 3 )
        end

        local close = string_find( xml_str, ")", cursor, true )
        if close == nil then
            error( DecodeError( "malformed attribute type", cursor ), 3 )
        end

        cursor = close + 1
    end

    local _, space_end = string_find( xml_str, "^[ \t\r\n]+", cursor )
    if space_end == nil then
        error( DecodeError( "malformed attribute default", cursor ), 3 )
    end

    cursor = space_end + 1

    local _, default_end, default_keyword = string_find( xml_str, "^#(%u+)", cursor )
    if default_keyword == "REQUIRED" or default_keyword == "IMPLIED" then
        cursor = default_end + 1
        goto xml_attribute_definition
    elseif default_keyword == "FIXED" then
        _, space_end = string_find( xml_str, "^[ \t\r\n]+", default_end + 1 )
        if space_end == nil then
            error( DecodeError( "malformed attribute default", default_end + 1 ), 3 )
        end

        cursor = space_end + 1
    elseif default_keyword ~= nil then
        error( DecodeError( "malformed attribute default", cursor ), 3 )
    end

    local value_end = skip_literal( xml_str, cursor ) - 1
    local value = decode_attribute( xml_str, cursor + 1, value_end - 1, dtd )

    -- the first definition wins
    local defaults = dtd.defaults[ element_name ]
    if defaults == nil then
        dtd.defaults[ element_name ] = { attribute_name, [ attribute_name ] = value }
    elseif defaults[ attribute_name ] == nil then
        defaults[ #defaults + 1 ] = attribute_name
        defaults[ attribute_name ] = value
    end

    cursor = value_end + 1
    ---@diagnostic disable-next-line: missing-return
    goto xml_attribute_definition
end

--- The internal DOCTYPE subset of a document.
---
---@class dreamwork.std.xml.DTD
---@field entities table<string, string> The replacement text of internal general entities.
---@field external table<string, "external" | "unparsed"> The external general entities.
---@field defaults table<string, dreamwork.std.xml.Attributes> The default attributes by element name.
---@field expanded table<string, string> The expanded replacement text by entity name.
---@field expanding table<string, boolean> The entities being expanded, to detect recursion.
---@field used integer The number of bytes produced by entity references so far.
---@field limit integer The maximum of `used`.
---@field lenient boolean Whether undeclared entities are kept, they can be declared in parts that are never read.

--- Reads the DOCTYPE, `position` points to `<!DOCTYPE`.
---
---@param xml_str string
---@param position integer
---@param standalone boolean
---@param max_expansion integer
---@return dreamwork.std.xml.DTD dtd
---@return integer position The position after the DOCTYPE.
local function read_doctype( xml_str, position, standalone, max_expansion )
    local _, name_end = string_find( xml_str, "^<!DOCTYPE[ \t\r\n]+" .. name_pattern, position )
    if name_end == nil then
        error( DecodeError( "malformed DOCTYPE", position ), 3 )
    end

    ---@type dreamwork.std.xml.DTD
    local dtd = {
        entities = {},
        external = {},
        defaults = {},
        expanded = {},
        expanding = {},
        used = 0,
        limit = max_expansion,
        lenient = false
    }

    -- declarations in parts that are never read may declare any entity
    local unread = false

    local cursor = skip_external_id( xml_str, name_end + 1 )
    if cursor == nil then
        cursor = name_end + 1
    else
        unread = true
    end

    local _, open_end = string_find( xml_str, "^[ \t\r\n]*%[", cursor )
    if open_end ~= nil then
        cursor = open_end + 1

        ::xml_subset::

        cursor = string_find( xml_str, "[^ \t\r\n]", cursor )
        if cursor == nil then
            error( DecodeError( "DOCTYPE is not closed", position ), 3 )
        end

        local uint8_1, uint8_2, uint8_3 = string_byte( xml_str, cursor, cursor + 2 )
        if uint8_1 == 0x5D --[[ ] ]] then
            cursor = cursor + 1
        elseif uint8_1 == 0x25 --[[ % ]] then
            local _, reference_end = string_find( xml_str, "^%%" .. name_pattern .. ";", cursor )
            if reference_end == nil then
                error( DecodeError( "malformed parameter entity reference", cursor ), 3 )
            end

            unread = true
            cursor = reference_end + 1
            goto xml_subset
        elseif uint8_1 ~= 0x3C --[[ < ]] then
            error( DecodeError( "malformed DOCTYPE subset", cursor ), 3 )
        elseif uint8_2 == 0x3F --[[ ? ]] then
            cursor = read_processing_instruction( xml_str, cursor, 0 )
            goto xml_subset
        elseif uint8_2 == 0x21 --[[ ! ]] and uint8_3 == 0x2D --[[ - ]] then
            local comment_end = string_find( xml_str, "-->", cursor + 4, true )
            if comment_end == nil or string_byte( xml_str, cursor + 3 ) ~= 0x2D then
                error( DecodeError( "comment is not closed", cursor ), 3 )
            end

            local dashes = string_find( xml_str, "--", cursor + 4, true )
            if dashes < comment_end then
                error( DecodeError( "'--' is not allowed in comments", dashes ), 3 )
            end

            cursor = comment_end + 3
            goto xml_subset
        else
            local keyword = string_match( xml_str, "^<!(%u+)", cursor )
            if keyword == "ENTITY" then
                cursor = read_entity_declaration( xml_str, cursor, dtd )
            elseif keyword == "ATTLIST" then
                cursor = read_attlist_declaration( xml_str, cursor, dtd )
            elseif keyword == "ELEMENT" or keyword == "NOTATION" then
                cursor = skip_declaration( xml_str, cursor )
            else
                error( DecodeError( "unknown markup declaration", cursor ), 3 )
            end

            goto xml_subset
        end
    end

    local _, doctype_end = string_find( xml_str, "^[ \t\r\n]*>", cursor )
    if doctype_end == nil then
        error( DecodeError( "DOCTYPE is not closed", position ), 3 )
    end

    dtd.lenient = unread and not standalone

    return dtd, doctype_end + 1
end

--- Decodes an XML document into its root element.
---
---@param xml_str string
---@param options dreamwork.std.xml.DecodeOptions | nil
---@return dreamwork.std.xml.Element root
local function decode_document( xml_str, options )
    local keep_whitespace, max_depth, max_expansion = false, MAX_DEPTH, MAX_EXPANSION
    if options ~= nil then
        keep_whitespace = options.keep_whitespace == true
        max_depth = options.max_depth or MAX_DEPTH
        max_expansion = options.max_expansion or MAX_EXPANSION
    end

    local xml_length = #xml_str

    ---@type integer
    local position = 1

    local bom_1, bom_2, bom_3 = string_byte( xml_str, 1, 3 )
    if bom_1 == 0xEF and bom_2 == 0xBB and bom_3 == 0xBF then
        position = 4
    elseif (bom_1 == 0xFE and bom_2 == 0xFF) or (bom_1 == 0xFF and bom_2 == 0xFE) then
        error( DecodeError( "UTF-16 documents are not supported", 1 ), 3 )
    end

    local prolog = position
    local standalone = false

    ---@type dreamwork.std.xml.Element | nil
    local root

    -- open elements and their child counts
    ---@type dreamwork.std.xml.Element[]
    local stack = {}

    ---@type integer[]
    local counts = {}

    ---@type integer
    local depth = 0

    -- whether the text of the open elements is kept as is
    ---@type boolean[]
    local preserving = {}

    local preserve = keep_whitespace

    ---@type dreamwork.std.xml.DTD | nil
    local dtd

    -- text segments of the innermost element, flushed when the next element tag starts
    ---@type integer[]
    local segment_start = {}

    ---@type integer[]
    local segment_end = {}

    -- position of the first non-space character, `false` for whitespace-only text and `true` for CDATA
    ---@type (integer | boolean)[]
    local segment_first = {}

    ---@type integer
    local segment_count = 0

    ::xml_markup::

    local tag_start = string_find( xml_str, "<", position, true )

    local text_end = (tag_start or (xml_length + 1)) - 1
    if text_end >= position then
        local text_first = string_find( xml_str, "[^ \t\r\n]", position )
        if text_first ~= nil and text_first > text_end then
            text_first = nil
        end

        if depth == 0 then
            if text_first ~= nil then
                error( DecodeError( "text outside of the root element", text_first ), 3 )
            end
        else
            segment_count = segment_count + 1
            segment_start[ segment_count ] = position
            segment_end[ segment_count ] = text_end
            segment_first[ segment_count ] = text_first or false
        end
    end

    if tag_start == nil then
        if depth ~= 0 then
            error( DecodeError( "element '" .. stack[ depth ].name .. "' is not closed", xml_length + 1 ), 3 )
        elseif root == nil then
            error( DecodeError( "no root element", xml_length + 1 ), 3 )
        end

        return root
    end

    local uint8_1, uint8_2, uint8_3 = string_byte( xml_str, tag_start + 1, tag_start + 3 )

    -- processing instruction
    if uint8_1 == 0x3F --[[ ? ]] then
        local is_standalone
        position, is_standalone = read_processing_instruction( xml_str, tag_start, prolog )
        standalone = standalone or is_standalone
        goto xml_markup
    end

    if uint8_1 == 0x21 --[[ ! ]] then
        -- comment
        if uint8_2 == 0x2D --[[ - ]] and uint8_3 == 0x2D --[[ - ]] then
            local comment_end = string_find( xml_str, "-->", tag_start + 4, true )
            if comment_end == nil then
                error( DecodeError( "comment is not closed", tag_start ), 3 )
            end

            local dashes = string_find( xml_str, "--", tag_start + 4, true )
            if dashes < comment_end then
                error( DecodeError( "'--' is not allowed in comments", dashes ), 3 )
            end

            position = comment_end + 3
            goto xml_markup
        end

        -- CDATA section
        if uint8_2 == 0x5B --[[ [ ]] and string_sub( xml_str, tag_start + 3, tag_start + 8 ) == "CDATA[" then
            if depth == 0 then
                error( DecodeError( "CDATA outside of the root element", tag_start ), 3 )
            end

            local cdata_end = string_find( xml_str, "]]>", tag_start + 9, true )
            if cdata_end == nil then
                error( DecodeError( "CDATA section is not closed", tag_start ), 3 )
            end

            if cdata_end > tag_start + 9 then
                segment_count = segment_count + 1
                segment_start[ segment_count ] = tag_start + 9
                segment_end[ segment_count ] = cdata_end - 1
                segment_first[ segment_count ] = true
            end

            position = cdata_end + 3
            goto xml_markup
        end

        -- DOCTYPE
        if uint8_2 == 0x44 --[[ D ]] and string_sub( xml_str, tag_start + 3, tag_start + 8 ) == "OCTYPE" then
            if root ~= nil then
                error( DecodeError( "DOCTYPE must come before the root element", tag_start ), 3 )
            elseif dtd ~= nil then
                error( DecodeError( "only one DOCTYPE is allowed", tag_start ), 3 )
            end

            dtd, position = read_doctype( xml_str, tag_start, standalone, max_expansion )
            goto xml_markup
        end

        error( DecodeError( "unknown markup declaration", tag_start ), 3 )
    end

    do

        local closing = uint8_1 == 0x2F --[[ / ]]
        local name_start = closing and tag_start + 2 or tag_start + 1

        local _, name_end = string_find( xml_str, name_start_pattern, name_start )
        if name_end == nil then
            error( DecodeError( "invalid element name", tag_start ), 3 )
        end

        local tag_name = string_sub( xml_str, name_start, name_end )

        if segment_count ~= 0 then
            -- a single whitespace-only segment is indentation, nothing to add
            if segment_count ~= 1 or segment_first[ 1 ] ~= false or preserve then
                counts[ depth ] = flush_text( xml_str, stack[ depth ], counts[ depth ], preserve, dtd, closing, segment_start, segment_end, segment_first, segment_count )
            end

            segment_count = 0
        end

        if closing then
            local _, tag_end = string_find( xml_str, "^[ \t\r\n]*>", name_end + 1 )
            if tag_end == nil then
                error( DecodeError( "malformed end tag '" .. tag_name .. "'", tag_start ), 3 )
            end

            local element = stack[ depth ]
            if element == nil then
                error( DecodeError( "unexpected end tag '" .. tag_name .. "'", tag_start ), 3 )
            elseif element.name ~= tag_name then
                error( DecodeError( "end tag '" .. tag_name .. "' does not match the start tag '" .. element.name .. "'", tag_start ), 3 )
            end

            stack[ depth ] = nil
            depth = depth - 1

            if depth == 0 then
                preserve = keep_whitespace
            else
                preserve = preserving[ depth ]
            end

            position = tag_end + 1
            goto xml_markup
        end

        if depth == 0 and root ~= nil then
            error( DecodeError( "multiple root elements, '" .. tag_name .. "'", tag_start ), 3 )
        elseif depth >= max_depth then
            error( DecodeError( "maximum nesting depth exceeded", tag_start ), 3 )
        end

        ---@type dreamwork.std.xml.Attributes | nil
        local attributes

        local attribute_count = 0
        local cursor = name_end + 1

        ::xml_attribute::

        local _, value_start, attribute_name, quote = string_find( xml_str, attribute_pattern, cursor )
        if value_start ~= nil then
            local value_end = string_find( xml_str, quote, value_start + 1, true )
            if value_end == nil then
                error( DecodeError( "value of attribute '" .. attribute_name .. "' is not closed", value_start ), 3 )
            end

            if attributes == nil then
                attributes = {}
            elseif attributes[ attribute_name ] ~= nil then
                error( DecodeError( "duplicate attribute '" .. attribute_name .. "'", string_find( xml_str, attribute_name, cursor, true ) ), 3 )
            end

            attribute_count = attribute_count + 1
            attributes[ attribute_count ] = attribute_name
            attributes[ attribute_name ] = decode_attribute( xml_str, value_start + 1, value_end - 1, dtd )

            cursor = value_end + 1
            goto xml_attribute
        end

        local _, tag_end, self_closing = string_find( xml_str, "^[ \t\r\n]*(/?)>", cursor )
        if tag_end == nil then
            error( DecodeError( "malformed start tag '" .. tag_name .. "'", tag_start ), 3 )
        end

        if dtd ~= nil then
            local defaults = dtd.defaults[ tag_name ]
            if defaults ~= nil then
                if attributes == nil then
                    attributes = {}
                end

                for i = 1, #defaults, 1 do
                    local default_name = defaults[ i ]
                    if attributes[ default_name ] == nil then
                        attribute_count = attribute_count + 1
                        attributes[ attribute_count ] = default_name
                        attributes[ default_name ] = defaults[ default_name ]
                    end
                end
            end
        end

        ---@type dreamwork.std.xml.Element
        local element = { name = tag_name, attributes = attributes }

        if depth == 0 then
            root = element
        else
            local count = counts[ depth ] + 1
            counts[ depth ] = count
            stack[ depth ][ count ] = element
        end

        if self_closing == "" then
            depth = depth + 1
            stack[ depth ] = element
            counts[ depth ] = 0

            if attributes ~= nil and not keep_whitespace then
                local space = attributes[ "xml:space" ]
                if space == "preserve" then
                    preserve = true
                elseif space == "default" then
                    preserve = false
                end
            end

            preserving[ depth ] = preserve
        end

        position = tag_end + 1
    end

    ---@diagnostic disable-next-line: missing-return
    goto xml_markup
end

--- [SHARED AND MENU]
---
--- Decodes an XML document into its root element.
---
--- Elements are plain tables: `name`, `attributes` (`nil` without attributes, names in document order in the array part)
--- and the children in document order in the array part, text is merged into strings, CDATA sections become text.
---
--- By default the text of text-only elements is trimmed, in mixed content only indentation (whitespace with line breaks) is removed
--- and whitespace-only text is skipped. With `keep_whitespace` or `xml:space="preserve"` all text is kept exactly as written.
---
--- Comments, processing instructions and the DOCTYPE are not part of the result.
---
--- Raises a `DecodeError` (with the byte position of the problem) on documents that are not well-formed.
---
---@param xml_str string The XML document.
---@param options dreamwork.std.xml.DecodeOptions? The decoding options.
---@return dreamwork.std.xml.Element root The root element.
function xml.decode( xml_str, options )
    return decode_document( xml_str, options )
end

local escape_text, escape_attribute
do

    ---@type table<string, string>
    local text_escapes = {
        [ "&" ] = "&amp;",
        [ "<" ] = "&lt;",
        [ ">" ] = "&gt;",
        [ "\r" ] = "&#13;"
    }

    ---@type table<string, string>
    local attribute_escapes = {
        [ "&" ] = "&amp;",
        [ "<" ] = "&lt;",
        [ "\"" ] = "&quot;",
        [ "\t" ] = "&#9;",
        [ "\n" ] = "&#10;",
        [ "\r" ] = "&#13;"
    }

    --- Escapes text content, `>` too so `]]>` can never appear.
    ---
    ---@param str string
    ---@return string
    function escape_text( str )
        -- plain finds and a single class are many times faster than a set scan
        if string_find( str, "&", 1, true ) == nil and string_find( str, "<", 1, true ) == nil and
            string_find( str, ">", 1, true ) == nil and string_find( str, "%c" ) == nil then
            return str
        elseif string_find( str, invalid_char_pattern ) ~= nil then
            error( EncodeError( "invalid character in text", str ), 3 )
        end

        return (string_gsub( str, "[&<>\r]", text_escapes ))
    end

    --- Escapes a double-quoted attribute value, whitespace characters are written as references so they survive normalization.
    ---
    ---@param str string
    ---@return string
    function escape_attribute( str )
        if string_find( str, "&", 1, true ) == nil and string_find( str, "<", 1, true ) == nil and
            string_find( str, "\"", 1, true ) == nil and string_find( str, "%c" ) == nil then
            return str
        elseif string_find( str, invalid_char_pattern ) ~= nil then
            error( EncodeError( "invalid character in attribute value", str ), 4 )
        end

        return (string_gsub( str, "[&<\"\t\n\r]", attribute_escapes ))
    end

end

---@type table<integer, string>
local indent_cache = {
    [ 0 ] = "\n",
}

setmetatable( indent_cache, {
    ---@param self table<integer, string>
    ---@param depth integer
    __index = function( self, depth )
        local value = "\n" .. string_byteRep( 0x20, depth * 2 )
        self[ depth ] = value
        return value
    end
} )

--- Returns ` name="value"`.
---
---@param name string
---@param value any
---@return string
local function encode_attribute( name, value )
    if raw_type( name ) ~= "string" or string_find( name, name_only_pattern ) == nil then
        error( EncodeError( "invalid attribute name '" .. tostring( name ) .. "'", name ), 3 )
    end

    if raw_type( value ) ~= "string" then
        value = tostring( value )
    end

    return " " .. name .. "=\"" .. escape_attribute( value ) .. "\""
end

--- Appends the attributes to `buffer`, names from the array part first, then the other names sorted.
---
---@param buffer string[]
---@param buffer_size integer
---@param attributes dreamwork.std.xml.Attributes
---@return integer buffer_size
local function encode_attributes( buffer, buffer_size, attributes )
    local listed = #attributes
    local written = 0

    for i = 1, listed, 1 do
        local name = attributes[ i ]
        local value = attributes[ name ]
        if value ~= nil then
            written = written + 1
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = encode_attribute( name, value )
        end
    end

    local total = 0
    for key in raw_pairs( attributes ) do
        if raw_type( key ) ~= "number" then
            total = total + 1
        end
    end

    if total == written then
        return buffer_size
    end

    ---@type table<string, boolean>
    local is_listed = {}
    for i = 1, listed, 1 do
        is_listed[ attributes[ i ] ] = true
    end

    ---@type string[]
    local extra, extra_count = {}, 0
    for key in raw_pairs( attributes ) do
        if raw_type( key ) ~= "number" and not is_listed[ key ] then
            extra_count = extra_count + 1
            extra[ extra_count ] = key
        end
    end

    table_sort( extra )

    for i = 1, extra_count, 1 do
        local name = extra[ i ]
        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = encode_attribute( name, attributes[ name ] )
    end

    return buffer_size
end

--- Appends `element` to `buffer` and returns the new buffer size.
---
---@param buffer string[]
---@param buffer_size integer
---@param element dreamwork.std.xml.Element
---@param depth integer
---@param max_depth integer
---@param pretty boolean
---@return integer buffer_size
local function encode_element( buffer, buffer_size, element, depth, max_depth, pretty )
    if depth > max_depth then
        error( EncodeError( "maximum nesting depth exceeded (circular reference?)", element ), 2 )
    end

    local name = element.name
    if raw_type( name ) ~= "string" or string_find( name, name_only_pattern ) == nil then
        error( EncodeError( "invalid element name '" .. tostring( name ) .. "'", element ), 2 )
    end

    buffer_size = buffer_size + 1
    buffer[ buffer_size ] = "<" .. name

    local attributes = element.attributes
    if attributes ~= nil then
        buffer_size = encode_attributes( buffer, buffer_size, attributes )
    end

    local count = #element
    if count == 0 then
        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = "/>"
        return buffer_size
    end

    buffer_size = buffer_size + 1
    buffer[ buffer_size ] = ">"

    -- whitespace is only added between elements, text would change
    local indent = pretty
    if indent then
        for i = 1, count, 1 do
            if raw_type( element[ i ] ) ~= "table" then
                indent = false
                break
            end
        end
    end

    for i = 1, count, 1 do
        local child = element[ i ]
        if raw_type( child ) == "table" then
            if indent then
                buffer_size = buffer_size + 1
                buffer[ buffer_size ] = indent_cache[ depth ]
            end

            ---@cast child dreamwork.std.xml.Element
            buffer_size = encode_element( buffer, buffer_size, child, depth + 1, max_depth, indent )
        else
            ---@cast child string
            if raw_type( child ) ~= "string" then
                child = tostring( child )
            end

            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = escape_text( child )
        end
    end

    buffer_size = buffer_size + 1

    if indent then
        buffer[ buffer_size ] = indent_cache[ depth - 1 ] .. "</" .. name .. ">"
    else
        buffer[ buffer_size ] = "</" .. name .. ">"
    end

    return buffer_size
end

--- [SHARED AND MENU]
---
--- Encodes an element into an XML string, without the XML declaration.
---
--- Attributes are written in the order of the names in the array part of `attributes`, other names follow sorted.
---
--- Children that are not elements are written as text (numbers via `tostring`), adjacent strings are not separated.
---
--- Pretty output indents only element content, text and mixed content are written as they are, so decoding gives the same tree.
---
--- Raises an `EncodeError` for invalid element or attribute names, characters XML 1.0 can not represent,
--- or nesting deeper than `max_depth` levels (circular references).
---
---@param element dreamwork.std.xml.Element The root element.
---@param pretty boolean? Whether to indent element content, default is `false`.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string xml_str The XML string.
---@nodiscard
function xml.encode( element, pretty, max_depth )
    local buffer = {}
    return table_concat( buffer, "", 1, encode_element( buffer, 0, element, 1, max_depth or MAX_DEPTH, pretty == true ) )
end

--- [SHARED AND MENU]
---
--- Returns the element or attribute value at `path` relative to `element`.
---
--- `path` is a list of `/`-separated steps: an element name or `*` for any element, optionally with a 1-based index
--- among the matching children (`child[2]`), and an optional last `@name` step for an attribute value.
---
--- An empty path returns `element` itself.
---
--- ```lua
--- local root = xml.decode( '<list><item id="a"/><item id="b"><name>B</name></item></list>' )
---
--- print( xml.query( root, "item[2]/@id" ) ) -- b
--- print( xml.text( xml.query( root, "item[2]/name" ) ) ) -- B
--- ```
---
--- Raises a `DecodeError` (with the position in `path`) on a malformed path.
---
---@param element dreamwork.std.xml.Element The element to start from.
---@param path string The path, for example `child[2]/title` or `child/@id`.
---@return dreamwork.std.xml.Element | string | nil value The element or attribute value, or `nil` if there is none.
---@nodiscard
function xml.query( element, path )
    local path_length = #path
    if path_length == 0 then
        return element
    end

    local position = 1

    ::xml_query_step::

    if string_byte( path, position ) == 0x40 --[[ @ ]] then
        if string_find( path, "^@" .. name_pattern .. "$", position ) == nil then
            error( DecodeError( "invalid path", position ), 2 )
        end

        local attributes = element.attributes
        if attributes == nil then
            return nil
        end

        return attributes[ string_sub( path, position + 1 ) ]
    end

    ---@type string | nil
    local name

    local cursor
    if string_byte( path, position ) == 0x2A --[[ * ]] then
        cursor = position + 1
    else
        local _, name_end = string_find( path, name_start_pattern, position )
        if name_end == nil then
            error( DecodeError( "invalid path", position ), 2 )
        end

        name = string_sub( path, position, name_end )
        cursor = name_end + 1
    end

    local index = 1

    if string_byte( path, cursor ) == 0x5B --[[ [ ]] then
        local _, close, digits = string_find( path, "^%[ *(%d+) *%]", cursor )
        if close == nil then
            error( DecodeError( "invalid path", cursor ), 2 )
        end

        index = raw_tonumber( digits, 10 ) or index
        cursor = close + 1
    end

    ---@type dreamwork.std.xml.Element | nil
    local found

    for i = 1, #element, 1 do
        local child = element[ i ]
        if raw_type( child ) == "table" and (name == nil or child.name == name) then
            index = index - 1
            if index == 0 then
                found = child
                break
            end
        end
    end

    if found == nil then
        return nil
    elseif cursor > path_length then
        return found
    elseif string_byte( path, cursor ) ~= 0x2F --[[ / ]] then
        error( DecodeError( "invalid path", cursor ), 2 )
    end

    element = found
    position = cursor + 1

    goto xml_query_step
end

--- Appends the text of `element` and its descendants to `buffer`.
---
---@param buffer string[]
---@param buffer_size integer
---@param element dreamwork.std.xml.Element
---@return integer buffer_size
local function collect_text( buffer, buffer_size, element )
    for i = 1, #element, 1 do
        local child = element[ i ]
        if raw_type( child ) == "table" then
            ---@cast child dreamwork.std.xml.Element
            buffer_size = collect_text( buffer, buffer_size, child )
        else
            ---@cast child string
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = raw_type( child ) == "string" and child or tostring( child )
        end
    end

    return buffer_size
end

--- [SHARED AND MENU]
---
--- Returns the text of the element and all its descendants in document order, like `textContent` in the DOM.
---
---@param element dreamwork.std.xml.Element The element.
---@return string text The text, empty if there is none.
---@nodiscard
function xml.text( element )
    local count = #element
    local first = element[ 1 ]
    if count == 1 and raw_type( first ) == "string" then
        ---@cast first string
        return first
    end

    local buffer = {}
    return table_concat( buffer, "", 1, collect_text( buffer, 0, element ) )
end

--- Returns the simplified table of `element`.
---
---@param element dreamwork.std.xml.Element
---@return table
local function simplify( element )
    local result = {}

    ---@type table<string, boolean> | nil
    local lists

    ---@type string[] | nil
    local texts

    local text_count = 0

    for i = 1, #element, 1 do
        local child = element[ i ]
        if raw_type( child ) == "table" then
            ---@cast child dreamwork.std.xml.Element

            local is_leaf = true
            for j = 1, #child, 1 do
                if raw_type( child[ j ] ) == "table" then
                    is_leaf = false
                    break
                end
            end

            local value
            if is_leaf then
                value = xml.text( child )
            else
                value = simplify( child )
            end

            local name = child.name

            local existing = result[ name ]
            if existing == nil then
                result[ name ] = value
            elseif lists ~= nil and lists[ name ] then
                existing[ #existing + 1 ] = value
            else
                if lists == nil then
                    lists = {}
                end

                lists[ name ] = true
                result[ name ] = { existing, value }
            end
        else
            if texts == nil then
                texts = {}
            end

            ---@cast child string
            text_count = text_count + 1
            texts[ text_count ] = raw_type( child ) == "string" and child or tostring( child )
        end
    end

    if texts ~= nil then
        result[ 1 ] = table_concat( texts, "", 1, text_count )
    end

    return result
end

--- [SHARED AND MENU]
---
--- Returns a simplified, lossy table of the element, handy for data documents.
---
--- Child elements are stored by name, elements without child elements become their text,
--- children with the same name become a list in document order, the direct text of the element is stored in `[1]`.
---
--- Attributes, the positions of text and the order of differently named children are not included.
---
--- ```lua
--- local config = xml.simplify( xml.decode( "<config><name>srv</name><port>27015</port><port>27016</port></config>" ) )
---
--- print( config.name, config.port[ 2 ] ) -- srv 27016
--- ```
---
---@param element dreamwork.std.xml.Element The element.
---@return table result The simplified table.
---@nodiscard
function xml.simplify( element )
    return simplify( element )
end
