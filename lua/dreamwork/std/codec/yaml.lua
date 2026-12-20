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
local string_rep = string.rep
local string_char = string.char
local string_gmatch = string.gmatch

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
--- The YAML format is a human-friendly data serialization language.
---
--- Follows [YAML 1.2.2](https://yaml.org/spec/1.2.2/) with the core schema.
---
---@class dreamwork.std.yaml
local yaml = {}
std.yaml = yaml

--- The default maximum nesting depth of sequences and mappings, for both decoding and encoding.
local MAX_DEPTH = 512

---@type string
local text

---@type integer
local text_length

--- The current byte position.
---@type integer
local position

--- The position of the first byte of the current line.
---@type integer
local line_start

--- The nesting depth of the current collection.
---@type integer
local nesting

---@type integer
local nesting_limit

--- Resolves a plain scalar with the core schema.
---
---@param str string
---@return dreamwork.std.yaml.Value
local function resolvePlain( str )
    local uint8 = string_byte( str, 1 )
    if uint8 == nil then
        return null
    end

    if uint8 == 0x6E or uint8 == 0x4E or uint8 == 0x7E then -- n N ~
        if str == "null" or str == "Null" or str == "NULL" or str == "~" then
            return null
        end

        return str
    end

    if uint8 == 0x74 or uint8 == 0x54 then -- t T
        if str == "true" or str == "True" or str == "TRUE" then
            return true
        end

        return str
    end

    if uint8 == 0x66 or uint8 == 0x46 then -- f F
        if str == "false" or str == "False" or str == "FALSE" then
            return false
        end

        return str
    end

    if not (uint8 == 0x2B or uint8 == 0x2D or uint8 == 0x2E or (uint8 >= 0x30 and uint8 <= 0x39)) then
        return str
    end

    if string_find( str, "^[-+]?%d+$" ) ~= nil then
        return raw_tonumber( str, 10 ) or str
    end

    if uint8 == 0x30 then
        local prefix = string_byte( str, 2 )
        if prefix == 0x6F and string_find( str, "^0o[0-7]+$" ) ~= nil then
            return raw_tonumber( string_sub( str, 3 ), 8 ) or str
        elseif prefix == 0x78 and string_find( str, "^0x%x+$" ) ~= nil then
            return raw_tonumber( string_sub( str, 3 ), 16 ) or str
        end
    end

    if string_find( str, "^[-+]?%d+%.?%d*$" ) ~= nil or string_find( str, "^[-+]?%d+%.?%d*[eE][-+]?%d+$" ) ~= nil or
        string_find( str, "^[-+]?%.%d+$" ) ~= nil or string_find( str, "^[-+]?%.%d+[eE][-+]?%d+$" ) ~= nil then
        return raw_tonumber( str ) or str
    end

    local special = string_match( str, "^[-+]?(%.%a+)$" )
    if special == ".inf" or special == ".Inf" or special == ".INF" then
        return uint8 == 0x2D and -math_huge or math_huge
    elseif uint8 == 0x2E and (str == ".nan" or str == ".NaN" or str == ".NAN") then
        return 0 / 0
    end

    return str
end

--- Returns `true` if `uint8` is a space, a tab, a line break or the end of input.
---@param uint8 integer | nil
---@return boolean
local function isSeparator( uint8 )
    return uint8 == nil or uint8 == 0x20 or uint8 == 0x0A or uint8 == 0x09
end

--- Returns `true` if the current position is the first non-blank byte of its line.
---@return boolean
local function isFresh()
    return string_find( text, "[^ \t]", line_start ) == position
end

--- Raises a `DecodeError` if a tab comes before `position` in the indentation of the current line.
local function checkTabIndent()
    local tab = string_find( text, "\t", line_start, true )
    if tab ~= nil and tab < position then
        error( DecodeError( "tabs are not allowed for indentation", tab ), 3 )
    end
end

--- Returns `true` if the current position is at a `---` or `...` document marker.
---@return boolean
local function isDocumentMarker()
    if position ~= line_start then
        return false
    end

    local marker = string_sub( text, position, position + 2 )
    return (marker == "---" or marker == "...") and isSeparator( string_byte( text, position + 3 ) )
end

--- Moves to the next content line, skipping blanks, comments and empty lines.
---
--- Returns the indentation of the content line (`-1` at the end of input), or `nil` if there is more content on the current line.
---@return integer | nil indent
local function nextContentLine()
    if position == line_start or isFresh() then
        local content = string_find( text, "[^ ]", line_start )
        if content == nil then
            position = text_length + 1
            return -1
        end

        local uint8 = string_byte( text, string_find( text, "[^ \t]", line_start ) or content )
        if uint8 ~= 0x0A and uint8 ~= 0x23 then
            position = string_find( text, "[^ \t]", line_start ) or text_length + 1
            return content - line_start
        end

        position = string_find( text, "[^ \t]", line_start ) or text_length + 1
    else
        local skipped = string_find( text, "[^ \t]", position ) or text_length + 1
        if string_byte( text, skipped ) == 0x23 and skipped ~= line_start then
            local previous = string_byte( text, skipped - 1 )
            if previous ~= 0x20 and previous ~= 0x09 then
                return nil -- '#' without a blank before it is content
            end
        end

        position = skipped
    end

    ::yaml_next_line::

    local uint8 = string_byte( text, position )
    if uint8 == 0x23 then
        position = string_find( text, "\n", position, true ) or text_length + 1
        uint8 = string_byte( text, position )
    end

    if uint8 == nil then
        return -1
    elseif uint8 ~= 0x0A then
        return nil
    end

    line_start = position + 1

    local content = string_find( text, "[^ \t]", line_start )
    if content == nil then
        position = text_length + 1
        return -1
    end

    position = content

    uint8 = string_byte( text, content )
    if uint8 == 0x0A or uint8 == 0x23 then
        goto yaml_next_line
    end

    return (string_find( text, "[^ ]", line_start ) or content) - line_start
end

--- Returns `true` if the current position is at an indicator (`-`, `?` or `:`) followed by a separator.
---@param indicator integer
---@return boolean
local function isIndicator( indicator )
    return string_byte( text, position ) == indicator and isSeparator( string_byte( text, position + 1 ) )
end

--- Returns `true` if a plain scalar can start at `position`.
---@param flow boolean
---@return boolean
local function isPlainStart( flow )
    local uint8 = string_byte( text, position )
    if uint8 == nil or uint8 == 0x20 or uint8 == 0x09 or uint8 == 0x0A then
        return false
    end

    if uint8 == 0x2D or uint8 == 0x3F or uint8 == 0x3A then -- - ? :
        local next_byte = string_byte( text, position + 1 )
        return not isSeparator( next_byte ) and not (flow and (next_byte == 0x2C or next_byte == 0x5B or next_byte == 0x5D or next_byte == 0x7B or next_byte == 0x7D))
    end

    return string_find( "!\"#%&'*,>@[]`{|}", string_char( uint8 ), 1, true ) == nil
end

--- Scans the rest of a plain scalar line, returns the position after its last non-blank byte.
---@param flow boolean
---@return integer stop
local function scanPlainLine( flow )
    local pattern = flow and "[:#\n,%[%]{}]" or "[:#\n]"
    local search = position

    ::yaml_plain_char::

    local stop = string_find( text, pattern, search )
    if stop == nil then
        stop = text_length + 1
    else
        local uint8 = string_byte( text, stop )
        if uint8 == 0x3A then
            local next_byte = string_byte( text, stop + 1 )
            if not (isSeparator( next_byte ) or (flow and (next_byte == 0x2C or next_byte == 0x5B or next_byte == 0x5D or next_byte == 0x7B or next_byte == 0x7D))) then
                search = stop + 1
                goto yaml_plain_char
            end
        elseif uint8 == 0x23 then
            local previous = string_byte( text, stop - 1 )
            if previous ~= 0x20 and previous ~= 0x09 then
                search = stop + 1
                goto yaml_plain_char
            end
        end
    end

    -- trim trailing blanks
    while stop > position do
        local uint8 = string_byte( text, stop - 1 )
        if uint8 ~= 0x20 and uint8 ~= 0x09 then
            break
        end

        stop = stop - 1
    end

    return stop
end

--- Parses a plain scalar, continuation lines must be indented more than `indent`.
---@param indent integer
---@param flow boolean
---@param single_line boolean
---@return string str
local function parsePlain( indent, flow, single_line )
    local stop = scanPlainLine( flow )
    local str = string_sub( text, position, stop - 1 )
    position = stop

    if single_line then
        return str
    end

    ---@type string[] | nil
    local segments
    local segment_count = 1

    ::yaml_plain_line::

    -- the line must end here for the scalar to continue
    local line_end = string_find( text, "[^ \t]", position )
    if line_end == nil or string_byte( text, line_end ) ~= 0x0A then
        goto yaml_plain_done
    end

    do
        local breaks = 0
        local next_start = line_end + 1
        local content

        ::yaml_plain_empty::

        content = string_find( text, "[^ \t]", next_start )
        if content ~= nil and string_byte( text, content ) == 0x0A then
            breaks = breaks + 1
            next_start = content + 1
            goto yaml_plain_empty
        end

        if content == nil then
            goto yaml_plain_done
        end

        local line_indent = (string_find( text, "[^ ]", next_start ) or content) - next_start
        if line_indent <= indent or string_byte( text, content ) == 0x23 then
            goto yaml_plain_done
        end

        if content == next_start then
            local marker = string_sub( text, content, content + 2 )
            if (marker == "---" or marker == "...") and isSeparator( string_byte( text, content + 3 ) ) then
                goto yaml_plain_done
            end
        end

        local saved_position, saved_line = position, line_start
        position, line_start = content, next_start

        stop = scanPlainLine( flow )
        if stop == position then
            position, line_start = saved_position, saved_line
            goto yaml_plain_done
        end

        if segments == nil then
            segments = { str }
        end

        segment_count = segment_count + 1
        segments[ segment_count ] = breaks == 0 and " " or string_rep( "\n", breaks )

        segment_count = segment_count + 1
        segments[ segment_count ] = string_sub( text, position, stop - 1 )

        position = stop
        goto yaml_plain_line
    end

    ::yaml_plain_done::

    if segments == nil then
        return str
    end

    return table_concat( segments, "", 1, segment_count )
end

--- Folds the line break of a quoted scalar, `position` points to the line break.
---
--- Returns the folded text (a space or the empty lines), `position` is moved to the first non-blank byte of the next line.
---@param indent integer
---@return string folded
local function foldQuotedBreak( indent )
    local breaks = 0

    ::yaml_quoted_line::

    line_start = position + 1

    local content = string_find( text, "[^ \t]", line_start )
    if content == nil then
        error( DecodeError( "unterminated quoted scalar", text_length + 1 ), 4 )
    end

    position = content

    if string_byte( text, content ) == 0x0A then
        breaks = breaks + 1
        goto yaml_quoted_line
    end

    if isDocumentMarker() then
        error( DecodeError( "document marker inside a quoted scalar", position ), 4 )
    end

    if (string_find( text, "[^ ]", line_start ) or content) - line_start <= indent then
        error( DecodeError( "bad indentation of a quoted scalar line", position ), 4 )
    end

    return breaks == 0 and " " or string_rep( "\n", breaks )
end

---@type table<integer, string>
local escapes = {
    [ 0x30 ] = "\0",
    [ 0x61 ] = "\a",
    [ 0x62 ] = "\b",
    [ 0x74 ] = "\t",
    [ 0x09 ] = "\t",
    [ 0x6E ] = "\n",
    [ 0x76 ] = "\v",
    [ 0x66 ] = "\f",
    [ 0x72 ] = "\r",
    [ 0x65 ] = "\27",
    [ 0x20 ] = " ",
    [ 0x22 ] = "\"",
    [ 0x2F ] = "/",
    [ 0x5C ] = "\\",
    [ 0x4E ] = "\194\133",
    [ 0x5F ] = "\194\160",
    [ 0x4C ] = "\226\128\168",
    [ 0x50 ] = "\226\128\169"
}

---@type table<integer, integer>
local hex_escapes = { [ 0x78 ] = 2, [ 0x75 ] = 4, [ 0x55 ] = 8 }

--- Removes trailing blanks of the last segment, line breaks of quoted scalars eat them.
---@param segments string[]
---@param segment_count integer
local function trimSegment( segments, segment_count )
    local segment = segments[ segment_count ]
    local stop = #segment

    while stop > 0 do
        local uint8 = string_byte( segment, stop )
        if uint8 ~= 0x20 and uint8 ~= 0x09 then
            break
        end

        stop = stop - 1
    end

    segments[ segment_count ] = string_sub( segment, 1, stop )
end

--- Parses a double-quoted scalar, `position` points to the opening quote.
---@param indent integer
---@return string str
local function parseDoubleQuoted( indent )
    local start = position + 1
    local stop = string_find( text, "[\"\\\n]", start )

    if stop ~= nil and string_byte( text, stop ) == 0x22 then
        position = stop + 1
        return string_sub( text, start, stop - 1 )
    end

    ---@type string[]
    local segments = {}
    local segment_count = 0

    ::yaml_double_segment::

    if stop == nil then
        error( DecodeError( "unterminated quoted scalar", text_length + 1 ), 3 )
    end

    segment_count = segment_count + 1
    segments[ segment_count ] = string_sub( text, start, stop - 1 )

    local uint8 = string_byte( text, stop )
    if uint8 == 0x22 then
        position = stop + 1
        return table_concat( segments, "", 1, segment_count )
    end

    if uint8 == 0x0A then
        trimSegment( segments, segment_count )
        position = stop

        segment_count = segment_count + 1
        segments[ segment_count ] = foldQuotedBreak( indent )

        start = position
    else
        local escape = string_byte( text, stop + 1 )
        local value = escapes[ escape ]

        if value ~= nil then
            segment_count = segment_count + 1
            segments[ segment_count ] = value
            start = stop + 2
        elseif escape == 0x0A then
            -- escaped line break: no folding, the whitespace before it is kept
            position = stop + 1
            local folded = foldQuotedBreak( indent )
            if folded ~= " " then
                segment_count = segment_count + 1
                segments[ segment_count ] = folded
            end

            start = position
        else
            local digits = hex_escapes[ escape ]
            local hex = digits and string_match( text, "^" .. string_rep( "%x", digits ), stop + 2 )
            if hex == nil then
                error( DecodeError( "invalid escape sequence", stop ), 3 )
            end

            segment_count = segment_count + 1
            segments[ segment_count ] = utf8_encode( raw_tonumber( hex, 16 ) or 0 )
            start = stop + 2 + digits
        end
    end

    stop = string_find( text, "[\"\\\n]", start )

    ---@diagnostic disable-next-line: missing-return
    goto yaml_double_segment
end

--- Parses a single-quoted scalar, `position` points to the opening quote.
---@param indent integer
---@return string str
local function parseSingleQuoted( indent )
    local start = position + 1
    local stop = string_find( text, "['\n]", start )

    if stop ~= nil and string_byte( text, stop ) == 0x27 and string_byte( text, stop + 1 ) ~= 0x27 then
        position = stop + 1
        return string_sub( text, start, stop - 1 )
    end

    ---@type string[]
    local segments = {}
    local segment_count = 0

    ::yaml_single_segment::

    if stop == nil then
        error( DecodeError( "unterminated quoted scalar", text_length + 1 ), 3 )
    end

    segment_count = segment_count + 1
    segments[ segment_count ] = string_sub( text, start, stop - 1 )

    if string_byte( text, stop ) == 0x27 then
        if string_byte( text, stop + 1 ) ~= 0x27 then
            position = stop + 1
            return table_concat( segments, "", 1, segment_count )
        end

        segment_count = segment_count + 1
        segments[ segment_count ] = "'"
        start = stop + 2
    else
        trimSegment( segments, segment_count )
        position = stop

        segment_count = segment_count + 1
        segments[ segment_count ] = foldQuotedBreak( indent )
        start = position
    end

    stop = string_find( text, "['\n]", start )

    ---@diagnostic disable-next-line: missing-return
    goto yaml_single_segment
end

--- Parses a literal (`|`) or folded (`>`) block scalar, `position` points to the indicator.
---@param indent integer The indentation of the parent collection.
---@return string str
local function parseBlockScalar( indent )
    local header_position = position
    local literal = string_byte( text, position ) == 0x7C
    position = position + 1

    -- -1 strip, 0 clip, 1 keep
    local chomping = 0

    ---@type integer | nil
    local content_indent

    for _ = 1, 2, 1 do
        local uint8 = string_byte( text, position )
        if uint8 == 0x2D and chomping == 0 then
            chomping = -1
            position = position + 1
        elseif uint8 == 0x2B and chomping == 0 then
            chomping = 1
            position = position + 1
        elseif uint8 ~= nil and uint8 >= 0x31 and uint8 <= 0x39 and content_indent == nil then
            content_indent = (indent >= 0 and indent or 0) + (uint8 - 0x30)
            position = position + 1
        end
    end

    do
        local stop = string_find( text, "[^ \t]", position ) or text_length + 1
        local uint8 = string_byte( text, stop )
        if uint8 == 0x23 and stop > position then
            stop = string_find( text, "\n", stop, true ) or text_length + 1
        elseif uint8 ~= nil and uint8 ~= 0x0A then
            error( DecodeError( "invalid block scalar header", header_position ), 3 )
        end

        position = stop
    end

    ---@type ( string | false )[]
    local lines = {}
    local line_count, content_count = 0, 0

    -- the most spaces on a leading empty line, they must not exceed the detected indentation
    local leading_spaces = 0
    local last_content_break = false

    ::yaml_block_line::

    if position < text_length then
        local begin = position + 1
        local eol = string_find( text, "\n", begin, true )
        local terminated = eol ~= nil
        eol = eol or text_length + 1

        local first = string_find( text, "[^ ]", begin ) or text_length + 1
        if first > eol then
            first = eol
        end

        local spaces = first - begin

        if first == eol then
            terminated = true -- the end of input ends a line of spaces
            -- a line of spaces only
            if content_indent ~= nil and spaces > content_indent then
                line_count = line_count + 1
                lines[ line_count ] = string_sub( text, begin + content_indent, eol - 1 )
                content_count, last_content_break = line_count, terminated
            elseif terminated then
                if content_indent == nil and spaces > leading_spaces then
                    leading_spaces = spaces
                end

                line_count = line_count + 1
                lines[ line_count ] = false
            else
                goto yaml_block_done
            end
        else
            if content_indent == nil then
                if spaces <= indent then
                    if string_byte( text, first ) == 0x09 then
                        error( DecodeError( "tabs are not allowed for indentation", first ), 3 )
                    end

                    goto yaml_block_done
                end

                if leading_spaces > spaces then
                    error( DecodeError( "leading empty lines are indented more than the block scalar", begin ), 3 )
                end

                content_indent = spaces
            end

            if spaces < content_indent then
                goto yaml_block_done
            end

            if spaces == 0 then
                local marker = string_sub( text, begin, begin + 2 )
                if (marker == "---" or marker == "...") and isSeparator( string_byte( text, begin + 3 ) ) then
                    goto yaml_block_done
                end
            end

            line_count = line_count + 1
            lines[ line_count ] = string_sub( text, begin + content_indent, eol - 1 )
            content_count, last_content_break = line_count, terminated
        end

        line_start, position = begin, eol
        goto yaml_block_line
    end

    ::yaml_block_done::

    local segments, segment_count = {}, 0

    if literal then
        for index = 1, content_count, 1 do
            segment_count = segment_count + 1
            segments[ segment_count ] = lines[ index ] or ""
        end

        segments = { table_concat( segments, "\n", 1, segment_count ) }
        segment_count = 1
    else
        local previous_normal, empty_count, seen_content = false, 0, false

        for index = 1, content_count, 1 do
            local line = lines[ index ]
            if line == false then
                empty_count = empty_count + 1
            else
                local uint8 = string_byte( line, 1 )
                local normal = uint8 ~= 0x20 and uint8 ~= 0x09

                segment_count = segment_count + 1

                if not seen_content then
                    segments[ segment_count ] = string_rep( "\n", empty_count )
                elseif previous_normal and normal then
                    segments[ segment_count ] = empty_count == 0 and " " or string_rep( "\n", empty_count )
                else
                    segments[ segment_count ] = string_rep( "\n", empty_count + 1 )
                end

                segment_count = segment_count + 1
                segments[ segment_count ] = line

                previous_normal, empty_count, seen_content = normal, 0, true
            end
        end
    end

    if chomping ~= -1 and content_count ~= 0 and last_content_break then
        segment_count = segment_count + 1
        segments[ segment_count ] = "\n"
    end

    if chomping == 1 then
        local trailing = line_count - content_count
        if content_count == 0 then
            segment_count = 0
        end

        segment_count = segment_count + 1
        segments[ segment_count ] = string_rep( "\n", trailing )
    elseif content_count == 0 then
        return ""
    end

    return table_concat( segments, "", 1, segment_count )
end

--- Returns the position after a quoted scalar that ends on the current line, or `nil`.
---@param from integer The position of the opening quote.
---@return integer | nil stop
local function scanQuotedLine( from )
    if string_byte( text, from ) == 0x22 then
        local search = from + 1

        ::yaml_scan_double::

        local stop = string_find( text, "[\"\\\n]", search )
        if stop == nil or string_byte( text, stop ) == 0x0A then
            return nil
        elseif string_byte( text, stop ) == 0x5C then
            search = stop + 2
            goto yaml_scan_double
        end

        return stop + 1
    end

    local search = from + 1

    ::yaml_scan_single::

    local stop = string_find( text, "['\n]", search )
    if stop == nil or string_byte( text, stop ) == 0x0A then
        return nil
    elseif string_byte( text, stop + 1 ) == 0x27 then
        search = stop + 2
        goto yaml_scan_single
    end

    return stop + 1
end

--- Returns the position after a flow collection that ends on the current line, or `nil`.
---@param from integer The position of the opening bracket.
---@return integer | nil stop
local function scanFlowLine( from )
    local level, search = 0, from

    ::yaml_scan_flow::

    local stop = string_find( text, "[%[%]{}\"'\n]", search )
    if stop == nil then
        return nil
    end

    local uint8 = string_byte( text, stop )
    if uint8 == 0x0A then
        return nil
    elseif uint8 == 0x5B or uint8 == 0x7B then
        level = level + 1
        search = stop + 1
    elseif uint8 == 0x5D or uint8 == 0x7D then
        level = level - 1
        if level == 0 then
            return stop + 1
        end

        search = stop + 1
    else
        local previous = string_byte( text, stop - 1 )
        if uint8 == 0x27 and previous ~= nil and string_find( " \t[{,:", string_char( previous ), 1, true ) == nil then
            search = stop + 1 -- an apostrophe inside a plain scalar
        else
            local quoted_stop = scanQuotedLine( stop )
            if quoted_stop == nil then
                return nil
            end

            search = quoted_stop
        end
    end

    goto yaml_scan_flow
end

--- Returns `true` if `uint8` is a flow indicator (`,[]{}`).
---@param uint8 integer | nil
---@return boolean
local function isFlowIndicator( uint8 )
    return uint8 == 0x2C or uint8 == 0x5B or uint8 == 0x5D or uint8 == 0x7B or uint8 == 0x7D
end

--- Skips blanks, comments and line breaks inside a flow collection, lines must be indented more than `indent`.
---@param indent integer
local function skipFlowSpace( indent )
    local crossed = false

    ::yaml_flow_space::

    position = string_find( text, "[^ \t]", position ) or text_length + 1

    local uint8 = string_byte( text, position )
    if uint8 == 0x23 then
        local previous = string_byte( text, position - 1 )
        if position == line_start or previous == 0x20 or previous == 0x09 then
            position = string_find( text, "\n", position, true ) or text_length + 1
            uint8 = string_byte( text, position )
        end
    end

    if uint8 == 0x0A then
        position = position + 1
        line_start = position
        crossed = true
        goto yaml_flow_space
    end

    if uint8 == nil then
        error( DecodeError( "unterminated flow collection", text_length + 1 ), 3 )
    end

    if crossed then
        if isDocumentMarker() then
            error( DecodeError( "document marker inside a flow collection", position ), 3 )
        end

        if (string_find( text, "[^ ]", line_start ) or position) - line_start <= indent then
            error( DecodeError( "bad indentation of a flow collection line", position ), 3 )
        end
    end
end

local parseFlowNode

--- Parses the value after `:` in a flow collection, `nil` positions are empty values.
---@param indent integer
---@param closing integer The closing bracket.
---@return dreamwork.std.yaml.Value
local function parseFlowValue( indent, closing )
    skipFlowSpace( indent )

    local uint8 = string_byte( text, position )
    if uint8 == 0x2C or uint8 == closing then
        return null
    end

    return (parseFlowNode( indent ))
end

--- Returns `true` if `position` is at a `?` or `:` indicator in a flow collection.
---@param indicator integer
---@return boolean
local function isFlowIndicatorAt( indicator )
    if string_byte( text, position ) ~= indicator then
        return false
    end

    local next_byte = string_byte( text, position + 1 )
    return isSeparator( next_byte ) or isFlowIndicator( next_byte )
end

--- Parses a flow sequence, `position` points to `[`.
---@param indent integer
---@return dreamwork.std.yaml.Sequence
local function parseFlowSequence( indent )
    nesting = nesting + 1
    if nesting > nesting_limit then
        error( DecodeError( "maximum nesting depth exceeded", position ), 3 )
    end

    position = position + 1

    local result, length = {}, 0

    ::yaml_flow_entry::

    skipFlowSpace( indent )

    if string_byte( text, position ) == 0x5D then
        position = position + 1
        nesting = nesting - 1
        return result
    end

    ---@type dreamwork.std.yaml.Value
    local entry

    if isFlowIndicatorAt( 0x3F ) then
        position = position + 1
        skipFlowSpace( indent )

        ---@type dreamwork.std.yaml.Value
        local key = null

        local uint8 = string_byte( text, position )
        if not (uint8 == 0x2C or uint8 == 0x5D or isFlowIndicatorAt( 0x3A )) then
            key = parseFlowNode( indent )
            skipFlowSpace( indent )
        end

        ---@type dreamwork.std.yaml.Value
        local value = null

        if isFlowIndicatorAt( 0x3A ) then
            position = position + 1
            value = parseFlowValue( indent, 0x5D )
        end

        entry = { [ key ] = value }
    elseif isFlowIndicatorAt( 0x3A ) then
        position = position + 1
        entry = { [ null ] = parseFlowValue( indent, 0x5D ) }
    else
        local key_line = line_start

        local json_like
        entry, json_like = parseFlowNode( indent )

        local after = string_find( text, "[^ \t]", position ) or text_length + 1
        if string_byte( text, after ) == 0x3A then
            local next_byte = string_byte( text, after + 1 )
            if json_like or isSeparator( next_byte ) or isFlowIndicator( next_byte ) then
                if key_line ~= line_start then
                    error( DecodeError( "implicit keys must be on a single line", after ), 2 )
                end

                position = after + 1
                entry = { [ entry ] = parseFlowValue( indent, 0x5D ) }
            end
        end
    end

    length = length + 1
    result[ length ] = entry

    skipFlowSpace( indent )

    local uint8 = string_byte( text, position )
    if uint8 == 0x2C then
        position = position + 1
        goto yaml_flow_entry
    elseif uint8 == 0x5D then
        position = position + 1
        nesting = nesting - 1
        return result
    end

    error( DecodeError( "expected ',' or ']'", position ), 2 )
end

--- Parses a flow mapping, `position` points to `{`.
---@param indent integer
---@return dreamwork.std.yaml.Mapping
local function parseFlowMapping( indent )
    nesting = nesting + 1
    if nesting > nesting_limit then
        error( DecodeError( "maximum nesting depth exceeded", position ), 3 )
    end

    position = position + 1

    local result = {}

    ::yaml_flow_member::

    skipFlowSpace( indent )

    if string_byte( text, position ) == 0x7D then
        position = position + 1
        nesting = nesting - 1
        return result
    end

    local key_position = position

    ---@type dreamwork.std.yaml.Value
    local key = null

    ---@type dreamwork.std.yaml.Value
    local value = null

    if isFlowIndicatorAt( 0x3F ) then
        position = position + 1
        skipFlowSpace( indent )

        local uint8 = string_byte( text, position )
        if not (uint8 == 0x2C or uint8 == 0x7D or isFlowIndicatorAt( 0x3A )) then
            key = parseFlowNode( indent )
            skipFlowSpace( indent )
        end

        if isFlowIndicatorAt( 0x3A ) then
            position = position + 1
            value = parseFlowValue( indent, 0x7D )
        end
    elseif isFlowIndicatorAt( 0x3A ) then
        position = position + 1
        value = parseFlowValue( indent, 0x7D )
    else
        local json_like
        key, json_like = parseFlowNode( indent )
        skipFlowSpace( indent )

        if string_byte( text, position ) == 0x3A then
            local next_byte = string_byte( text, position + 1 )
            if json_like or isSeparator( next_byte ) or isFlowIndicator( next_byte ) then
                position = position + 1
                value = parseFlowValue( indent, 0x7D )
            end
        end
    end

    if result[ key ] ~= nil then
        error( DecodeError( "duplicate mapping key", key_position ), 2 )
    end

    result[ key ] = value

    skipFlowSpace( indent )

    local uint8 = string_byte( text, position )
    if uint8 == 0x2C then
        position = position + 1
        goto yaml_flow_member
    elseif uint8 == 0x7D then
        position = position + 1
        nesting = nesting - 1
        return result
    end

    error( DecodeError( "expected ',' or '}'", position ), 2 )
end

--- The anchored nodes of the current document.
---@type table<string, dreamwork.std.yaml.Value>
local anchors = {}

--- The tag handles of the current document.
---@type table<string, string>
local tag_handles = {}

local CORE_PREFIX = "tag:yaml.org,2002:"

---@param hex string
---@return string
local function decodePercent( hex )
    return string_char( raw_tonumber( hex, 16 ) or 0 )
end

--- Parses a tag, `position` points to `!`.
---@return string tag The resolved tag, `!` for the non-specific tag.
local function parseTag()
    local verbatim = string_match( text, "^!<([^>]*)>", position )
    if verbatim ~= nil then
        position = position + #verbatim + 3
        return verbatim
    end

    local tag_position = position
    local token = string_match( text, "^![^ \t\n,%[%]{}]*", position )
    position = position + #token

    if token == "!" then
        return "!"
    end

    local handle, suffix = string_match( token, "^(![%w%-]*!)(.*)$" )
    if handle == nil then
        handle, suffix = "!", string_sub( token, 2 )
    end

    local prefix = tag_handles[ handle ]
    if prefix == nil then
        error( DecodeError( "undeclared tag handle '" .. handle .. "'", tag_position ), 4 )
    elseif suffix == "" then
        error( DecodeError( "empty tag suffix", tag_position ), 4 )
    end

    return prefix .. string_gsub( suffix, "%%(%x%x)", decodePercent )
end

--- Parses node properties (an anchor and a tag in any order), `position` points to `&` or `!`.
---@param flow boolean
---@param anchor string | nil An anchor from a previous line.
---@param tag string | nil A tag from a previous line.
---@return string | nil anchor
---@return string | nil tag
local function parseProperties( flow, anchor, tag )
    ::yaml_property::

    local uint8 = string_byte( text, position )
    if uint8 == 0x26 and anchor == nil then
        anchor = string_match( text, "^[^ \t\n,%[%]{}]+", position + 1 )
        if anchor == nil then
            error( DecodeError( "empty anchor name", position ), 3 )
        end

        position = position + 1 + #anchor
    elseif uint8 == 0x21 and tag == nil then
        tag = parseTag()
    else
        error( DecodeError( "duplicate node property", position ), 3 )
    end

    local after = string_byte( text, position )
    if not (isSeparator( after ) or (flow and isFlowIndicator( after ))) then
        error( DecodeError( "expected a separator after a node property", position ), 3 )
    end

    local next_position = string_find( text, "[^ \t]", position ) or text_length + 1
    uint8 = string_byte( text, next_position )
    if (uint8 == 0x26 and anchor == nil) or (uint8 == 0x21 and tag == nil) then
        position = next_position
        goto yaml_property
    end

    return anchor, tag
end

--- Parses an alias, `position` points to `*`.
---@return dreamwork.std.yaml.Value
local function parseAlias()
    local name = string_match( text, "^[^ \t\n,%[%]{}]+", position + 1 )
    if name == nil then
        error( DecodeError( "empty alias name", position ), 3 )
    end

    local value = anchors[ name ]
    if value == nil then
        error( DecodeError( "unknown alias '" .. name .. "'", position ), 3 )
    end

    position = position + 1 + #name
    return value
end

--- Builds a scalar from its text, plain scalars without a tag are resolved with the core schema.
---@param str string
---@param plain boolean
---@param tag string | nil
---@param tag_position integer
---@return dreamwork.std.yaml.Value
local function construct( str, plain, tag, tag_position )
    if tag == nil then
        if plain then
            return resolvePlain( str )
        end

        return str
    end

    if string_sub( tag, 1, 18 ) ~= CORE_PREFIX then
        return str
    end

    local name = string_sub( tag, 19 )
    if name == "str" then
        return str
    end

    local value = resolvePlain( str )

    if name == "int" then
        if string_find( str, "^[-+]?%d+$" ) ~= nil or string_find( str, "^0o[0-7]+$" ) ~= nil or string_find( str, "^0x%x+$" ) ~= nil then
            return value
        end
    elseif name == "float" then
        if raw_type( value ) == "number" then
            return value
        end
    elseif name == "bool" then
        if value == true or value == false then
            return value
        end
    elseif name == "null" then
        if value == null then
            return value
        end
    elseif name ~= "map" and name ~= "seq" then
        return str
    end

    error( DecodeError( "invalid !!" .. name .. " value", tag_position ), 3 )
end

--- Registers `value` under `anchor`.
---@param value dreamwork.std.yaml.Value
---@param anchor string | nil
---@return dreamwork.std.yaml.Value value
local function finish( value, anchor )
    if anchor ~= nil then
        anchors[ anchor ] = value
    end

    return value
end

--- Parses a flow node, the second result is `true` for JSON-like nodes (quoted scalars and flow collections).
---@param indent integer
---@return dreamwork.std.yaml.Value value
---@return boolean json_like
function parseFlowNode( indent )
    ---@type string | nil
    local anchor

    ---@type string | nil
    local tag
    local tag_position = position

    local uint8 = string_byte( text, position )
    if uint8 == 0x26 or uint8 == 0x21 then
        anchor, tag = parseProperties( true, nil, nil )
        skipFlowSpace( indent )

        uint8 = string_byte( text, position )
        if uint8 == 0x2C or uint8 == 0x5D or uint8 == 0x7D or isFlowIndicatorAt( 0x3A ) then
            return finish( construct( "", true, tag, tag_position ), anchor ), false
        end
    end

    if uint8 == 0x2A then
        if anchor ~= nil or tag ~= nil then
            error( DecodeError( "an alias cannot have properties", position ), 2 )
        end

        return parseAlias(), false
    elseif uint8 == 0x5B then
        return finish( parseFlowSequence( indent ), anchor ), true
    elseif uint8 == 0x7B then
        return finish( parseFlowMapping( indent ), anchor ), true
    elseif uint8 == 0x22 then
        return finish( construct( parseDoubleQuoted( indent ), false, tag, tag_position ), anchor ), true
    elseif uint8 == 0x27 then
        return finish( construct( parseSingleQuoted( indent ), false, tag, tag_position ), anchor ), true
    elseif isPlainStart( true ) then
        return finish( construct( parsePlain( indent, true, false ), true, tag, tag_position ), anchor ), false
    end

    error( DecodeError( "unexpected character", position ), 2 )
end

--- Returns `true` if the current line starts an implicit mapping key at `position`.
---@return boolean
local function isImplicitKey()
    local start = position
    local uint8 = string_byte( text, position )

    for _ = 1, 2, 1 do
        if uint8 ~= 0x26 and uint8 ~= 0x21 then
            break
        end

        position = string_find( text, "[ \t\n]", position ) or text_length + 1
        position = string_find( text, "[^ \t]", position ) or text_length + 1
        uint8 = string_byte( text, position )
    end

    ---@type integer | nil
    local stop

    if uint8 == 0x22 or uint8 == 0x27 then
        stop = scanQuotedLine( position )
    elseif uint8 == 0x5B or uint8 == 0x7B then
        stop = scanFlowLine( position )
    elseif uint8 == 0x2A then
        stop = string_find( text, "[ \t\n]", position ) or text_length + 1
    elseif position ~= start and uint8 == 0x3A then
        stop = position -- properties of an empty key
    elseif isPlainStart( false ) then
        stop = scanPlainLine( false )
    end

    position = start

    if stop == nil then
        return false
    end

    stop = string_find( text, "[^ \t]", stop ) or text_length + 1
    return string_byte( text, stop ) == 0x3A and isSeparator( string_byte( text, stop + 1 ) )
end

--- Parses a single-line implicit key, `isImplicitKey` must be `true`.
---@param indent integer
---@return dreamwork.std.yaml.Value key
local function parseImplicitKey( indent )
    ---@type string | nil
    local anchor

    ---@type string | nil
    local tag
    local tag_position = position

    local uint8 = string_byte( text, position )
    if uint8 == 0x26 or uint8 == 0x21 then
        anchor, tag = parseProperties( false, nil, nil )
        position = string_find( text, "[^ \t]", position ) or text_length + 1
        uint8 = string_byte( text, position )

        if uint8 == 0x3A then
            return finish( construct( "", true, tag, tag_position ), anchor )
        end
    end

    if uint8 == 0x2A then
        if anchor ~= nil or tag ~= nil then
            error( DecodeError( "an alias cannot have properties", position ), 2 )
        end

        return parseAlias()
    elseif uint8 == 0x22 then
        return finish( construct( parseDoubleQuoted( indent ), false, tag, tag_position ), anchor )
    elseif uint8 == 0x27 then
        return finish( construct( parseSingleQuoted( indent ), false, tag, tag_position ), anchor )
    elseif uint8 == 0x5B then
        return finish( parseFlowSequence( indent ), anchor )
    elseif uint8 == 0x7B then
        return finish( parseFlowMapping( indent ), anchor )
    end

    return finish( construct( parsePlain( indent, false, true ), true, tag, tag_position ), anchor )
end

local parseBlockNode

--- Parses a block sequence, `position` points to the first `-` at column `indent`.
---@param indent integer
---@return dreamwork.std.yaml.Sequence
local function parseBlockSequence( indent )
    nesting = nesting + 1
    if nesting > nesting_limit then
        error( DecodeError( "maximum nesting depth exceeded", position ), 3 )
    end

    local result, length = {}, 0

    ::yaml_sequence_entry::

    if isFresh() then
        checkTabIndent()
    end

    position = position + 1

    length = length + 1
    result[ length ] = parseBlockNode( indent, true, false )

    local line_indent = nextContentLine()
    if line_indent == nil then
        error( DecodeError( "unexpected content after a sequence entry", position ), 3 )
    end

    if line_indent == indent and not isDocumentMarker() and isIndicator( 0x2D ) then
        goto yaml_sequence_entry
    elseif line_indent > indent then
        error( DecodeError( "bad indentation of a sequence entry", position ), 3 )
    end

    nesting = nesting - 1
    return result
end

--- Parses a block mapping, `position` points to the first key at column `indent`.
---@param indent integer
---@return dreamwork.std.yaml.Mapping
local function parseBlockMapping( indent )
    nesting = nesting + 1
    if nesting > nesting_limit then
        error( DecodeError( "maximum nesting depth exceeded", position ), 3 )
    end

    local result = {}

    ::yaml_mapping_entry::

    if isFresh() then
        checkTabIndent()
    end

    local key_position = position

    ---@type dreamwork.std.yaml.Value
    local key

    ---@type dreamwork.std.yaml.Value
    local value

    if isIndicator( 0x3F ) then
        position = position + 1
        key = parseBlockNode( indent, true, true )

        local line_indent = nextContentLine()
        if line_indent == indent and not isDocumentMarker() and isIndicator( 0x3A ) then
            position = position + 1
            value = parseBlockNode( indent, true, true )
        else
            value = null
        end
    elseif isIndicator( 0x3A ) then
        position = position + 1
        key = null
        value = parseBlockNode( indent, true, true )
    elseif isImplicitKey() then
        key = parseImplicitKey( indent )
        position = string_find( text, "[^ \t]", position ) + 1
        value = parseBlockNode( indent, false, true )
    else
        error( DecodeError( "expected a mapping key", position ), 3 )
    end

    if result[ key ] ~= nil then
        error( DecodeError( "duplicate mapping key", key_position ), 3 )
    end

    result[ key ] = value

    local line_indent = nextContentLine()
    if line_indent == nil then
        error( DecodeError( "unexpected content after a mapping value", position ), 3 )
    end

    if line_indent == indent and not isDocumentMarker() then
        goto yaml_mapping_entry
    elseif line_indent > indent then
        error( DecodeError( "bad indentation of a mapping entry", position ), 3 )
    end

    nesting = nesting - 1
    return result
end

--- Parses a block node whose parent collection is at column `indent`.
---
--- `compact` allows a nested collection on the current line (after `- `, `? ` and `: `),
--- `block_out` allows a sequence at the parent indentation (mapping values).
---@param indent integer
---@param compact boolean
---@param block_out boolean
---@return dreamwork.std.yaml.Value
function parseBlockNode( indent, compact, block_out )
    ---@type integer | nil
    local line_indent

    ---@type string | nil
    local anchor

    ---@type string | nil
    local tag

    ---@type integer
    local tag_position

    ---@type integer | nil
    local uint8

    if isFresh() then
        line_indent = (string_find( text, "[^ ]", line_start ) or position) - line_start
        goto yaml_node_line
    end

    do
        local separation = position
        position = string_find( text, "[^ \t]", position ) or text_length + 1

        uint8 = string_byte( text, position )
        if uint8 == nil or uint8 == 0x0A or uint8 == 0x23 then
            goto yaml_node_next_line
        end

        if compact and (isIndicator( 0x2D ) or isIndicator( 0x3F ) or isIndicator( 0x3A ) or isImplicitKey()) then
            local tab = string_find( text, "\t", separation, true )
            if tab ~= nil and tab < position then
                error( DecodeError( "tabs are not allowed before a compact collection", tab ), 2 )
            end

            local column = position - line_start
            if isIndicator( 0x2D ) then
                return parseBlockSequence( column )
            end

            return parseBlockMapping( column )
        end
    end

    goto yaml_node_content

    ::yaml_node_next_line::

    line_indent = nextContentLine()
    if line_indent == nil then
        error( DecodeError( "unexpected content", position ), 2 )
    end

    ::yaml_node_line::

    if line_indent < 0 or isDocumentMarker() then
        return finish( construct( "", true, tag, tag_position ), anchor )
    end

    if isIndicator( 0x2D ) then
        if line_indent > indent or (block_out and line_indent == indent) then
            return finish( parseBlockSequence( line_indent ), anchor )
        end

        return finish( construct( "", true, tag, tag_position ), anchor )
    end

    if line_indent <= indent then
        return finish( construct( "", true, tag, tag_position ), anchor )
    end

    if isIndicator( 0x3F ) or isIndicator( 0x3A ) or isImplicitKey() then
        return finish( parseBlockMapping( line_indent ), anchor )
    end

    ::yaml_node_content::

    uint8 = string_byte( text, position )

    if uint8 == 0x26 or uint8 == 0x21 then
        tag_position = tag_position or position
        anchor, tag = parseProperties( false, anchor, tag )
        position = string_find( text, "[^ \t]", position ) or text_length + 1

        uint8 = string_byte( text, position )
        if uint8 == nil or uint8 == 0x0A or uint8 == 0x23 then
            goto yaml_node_next_line
        end
    end

    if uint8 == 0x2A then
        if anchor ~= nil or tag ~= nil then
            error( DecodeError( "an alias cannot have properties", position ), 2 )
        end

        return parseAlias()
    elseif uint8 == 0x22 then
        return finish( construct( parseDoubleQuoted( indent ), false, tag, tag_position ), anchor )
    elseif uint8 == 0x27 then
        return finish( construct( parseSingleQuoted( indent ), false, tag, tag_position ), anchor )
    elseif uint8 == 0x7C or uint8 == 0x3E then
        return finish( construct( parseBlockScalar( indent ), false, tag, tag_position ), anchor )
    elseif uint8 == 0x5B then
        return finish( parseFlowSequence( indent ), anchor )
    elseif uint8 == 0x7B then
        return finish( parseFlowMapping( indent ), anchor )
    end

    if not isPlainStart( false ) then
        error( DecodeError( "unexpected character", position ), 2 )
    end

    return finish( construct( parsePlain( indent, false, false ), true, tag, tag_position ), anchor )
end

--- Parses a directive line, `position` points to `%`.
---@param seen_version boolean
---@return boolean is_version
local function parseDirective( seen_version )
    local line_end = string_find( text, "\n", position, true ) or text_length + 1
    local line = string_sub( text, position, line_end - 1 )

    -- a comment needs a blank before it
    line = string_gsub( line, "[ \t]+#.*$", "" )

    local name = string_match( line, "^%%(%S+)" )

    if name == "YAML" then
        local major = string_match( line, "^%%YAML[ \t]+(%d+)%.%d+[ \t]*$" )
        if major == nil then
            error( DecodeError( "invalid %YAML directive", position ), 3 )
        elseif seen_version then
            error( DecodeError( "duplicate %YAML directive", position ), 3 )
        elseif major ~= "1" then
            error( DecodeError( "unsupported YAML version", position ), 3 )
        end

        position = line_end
        return true
    elseif name == "TAG" then
        local handle, prefix = string_match( line, "^%%TAG[ \t]+(![%w%-]*!?)[ \t]+(%S+)[ \t]*$" )
        if handle == nil or (#handle > 1 and string_byte( handle, -1 ) ~= 0x21) then
            error( DecodeError( "invalid %TAG directive", position ), 3 )
        end

        tag_handles[ handle ] = prefix
    end

    -- reserved directives are ignored
    position = line_end
    return false
end

--- Parses a YAML stream into a list of documents.
---@param yaml_str string
---@param depth_limit integer
---@return dreamwork.std.yaml.Value[] documents
---@return integer document_count
---@return integer second_document The position of the second document, `0` if there is none.
local function parseStream( yaml_str, depth_limit )
    if string_find( yaml_str, "\r", 1, true ) ~= nil then
        yaml_str = string_gsub( yaml_str, "\r\n?", "\n" )
    end

    text, text_length, nesting_limit, nesting = yaml_str, #yaml_str, depth_limit, 0

    local uint8_1, uint8_2, uint8_3 = string_byte( yaml_str, 1, 3 )
    position = (uint8_1 == 0xEF and uint8_2 == 0xBB and uint8_3 == 0xBF) and 4 or 1   -- skip UTF-8 BOM
    line_start = position

    local documents, document_count, second_document = {}, 0, 0

    -- directives are only allowed at the start of the stream and after `...`
    local directives_allowed = true

    ::yaml_document::

    anchors = {}
    tag_handles = { [ "!" ] = "!", [ "!!" ] = CORE_PREFIX }

    local line_indent = nextContentLine()
    if line_indent == nil then
        error( DecodeError( "unexpected content", position ), 3 )
    elseif line_indent < 0 then
        return documents, document_count, second_document
    end

    local has_directives, seen_version = false, false

    while directives_allowed and position == line_start and string_byte( text, position ) == 0x25 do
        has_directives = true
        seen_version = parseDirective( seen_version ) or seen_version

        line_indent = nextContentLine()
        if line_indent == nil then
            error( DecodeError( "unexpected content", position ), 3 )
        end
    end

    local explicit = line_indent >= 0 and isDocumentMarker() and string_byte( text, position ) == 0x2D

    if has_directives and not explicit then
        error( DecodeError( "expected '---' after directives", position ), 3 )
    elseif line_indent < 0 then
        return documents, document_count, second_document
    end

    if not explicit and isDocumentMarker() then
        -- `...` without a document
        position = position + 3
        directives_allowed = true
        goto yaml_document
    end

    if explicit then
        position = position + 3
    end

    document_count = document_count + 1
    if document_count == 2 then
        second_document = position
    end

    documents[ document_count ] = parseBlockNode( -1, false, false )

    line_indent = nextContentLine()
    if line_indent == nil or (line_indent >= 0 and not isDocumentMarker()) then
        error( DecodeError( "unexpected content after the document", position ), 3 )
    end

    directives_allowed = false

    if line_indent >= 0 and string_byte( text, position ) == 0x2E then
        position = position + 3
        directives_allowed = true
    end

    ---@diagnostic disable-next-line: missing-return
    goto yaml_document
end

--- [SHARED AND MENU]
---
--- Decodes a single YAML document into a Lua value.
---
--- Plain scalars are resolved with the core schema: `null`/`~`/empty become `std.null` (never `nil`), `true`/`false`, decimal, octal (`0o`) and hex (`0x`) integers, floats and `.inf`/`.nan` become numbers,
--- everything else stays a string. Quoted and block scalars are always strings.
---
--- Mappings and sequences become plain tables, keys keep their type (a `1:` key is the number `1`, complex keys are tables),
--- aliases share the anchored value, so a table can appear more than once in the result.
---
--- The core tags (`!!str`, `!!int`, `!!float`, `!!bool`, `!!null`) convert scalars, all other tags are accepted and ignored.
---
--- A leading UTF-8 BOM is skipped, nesting deeper than `max_depth` levels is rejected.
---
--- Raises a `DecodeError` (with the byte position of the problem) on malformed input or a stream with more than one document.
---
---@see dreamwork.std.yaml.decodeAll for multi-document streams.
---@see dreamwork.std.yaml.deserialize for mappings and sequences only.
---
---@param yaml_str string The YAML string to decode.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return dreamwork.std.yaml.Value | nil value The decoded value, `nil` for a stream without documents.
function yaml.decode( yaml_str, max_depth )
    local documents, document_count, second_document = parseStream( yaml_str, max_depth or MAX_DEPTH )
    if document_count > 1 then
        error( DecodeError( "expected a single document", second_document ), 2 )
    end

    return documents[ 1 ]
end

--- [SHARED AND MENU]
---
--- Decodes every document of a YAML stream, documents are separated by `---` and `...` markers.
---
--- Values are converted like in `yaml.decode`, anchors and `%TAG` handles are scoped to their document.
---
--- Raises a `DecodeError` (with the byte position of the problem) on malformed input.
---
---@see dreamwork.std.yaml.decode for a single document.
---
---@param yaml_str string The YAML stream to decode.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return dreamwork.std.yaml.Value[] documents The decoded documents.
---@return integer document_count The number of documents.
function yaml.decodeAll( yaml_str, max_depth )
    local documents, document_count = parseStream( yaml_str, max_depth or MAX_DEPTH )
    return documents, document_count
end

--- [SHARED AND MENU]
---
--- Deserializes a single YAML document into a Lua table, the root must be a mapping or a sequence.
---
--- Values are converted like in `yaml.decode`.
---
--- Raises a `DecodeError` (with the byte position of the problem) on malformed input, more than one document or a non-table root.
---
---@see dreamwork.std.yaml.decode for any YAML value.
---
---@param yaml_str string The YAML string to deserialize.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return dreamwork.std.yaml.Table yaml_table The deserialized table.
function yaml.deserialize( yaml_str, max_depth )
    local documents, document_count, second_document = parseStream( yaml_str, max_depth or MAX_DEPTH )
    if document_count > 1 then
        error( DecodeError( "expected a single document", second_document ), 2 )
    end

    local value = documents[ 1 ]
    if raw_type( value ) ~= "table" or value == null then
        error( DecodeError( "root must be a mapping or a sequence", 1 ), 2 )
    end

    ---@cast value dreamwork.std.yaml.Table

    return value
end

---@type table<integer, string>
local indent_cache = { [ 0 ] = "" }

setmetatable( indent_cache, {
    ---@param self table<integer, string>
    ---@param indent integer
    __index = function( self, indent )
        local value = string_rep( " ", indent )
        self[ indent ] = value
        return value
    end
} )

---@param number number
---@return string
local function encodeNumber( number )
    if number ~= number then
        return ".nan"
    elseif number == math_huge then
        return ".inf"
    elseif number == -math_huge then
        return "-.inf"
    end

    if number == math_floor( number ) and number >= -9007199254740992 and number <= 9007199254740992 then
        if number == 0 and 1 / number < 0 then
            return "-0.0"
        end

        return string_format( "%d", number )
    end

    local str = string_format( "%.14g", number )
    if raw_tonumber( str ) ~= number then
        str = string_format( "%.17g", number )
    end

    return str
end

local quote
do

    ---@type table<string, string>
    local escape_map = {
        [ "\0" ] = "\\0",
        [ "\a" ] = "\\a",
        [ "\b" ] = "\\b",
        [ "\t" ] = "\\t",
        [ "\n" ] = "\\n",
        [ "\v" ] = "\\v",
        [ "\f" ] = "\\f",
        [ "\r" ] = "\\r",
        [ "\27" ] = "\\e",
        [ "\"" ] = "\\\"",
        [ "\\" ] = "\\\\",
        [ "\127" ] = "\\x7F"
    }

    for uint8 = 0, 0x1F do
        local char = string_char( uint8 )
        if escape_map[ char ] == nil then
            escape_map[ char ] = string_format( "\\x%02X", uint8 )
        end
    end

    --- Returns `str` as a double-quoted scalar.
    ---@param str string
    ---@return string
    function quote( str )
        if string_find( str, "[%z\1-\31\"\\\127]" ) ~= nil then
            str = string_gsub( str, "[%z\1-\31\"\\\127]", escape_map )
        end

        return "\"" .. str .. "\""
    end

end

--- Returns `true` if `str` can be written as a plain scalar and reads back as the same string.
---@param str string
---@param flow boolean
---@return boolean
local function isPlainSafe( str, flow )
    local uint8 = string_byte( str, 1 )
    if uint8 == nil or string_find( "-?:,[]{}#&*!|>'\"%@` \t", string_char( uint8 ), 1, true ) ~= nil then
        return false
    end

    local last = string_byte( str, -1 )
    if last == 0x20 or last == 0x09 or last == 0x3A then
        return false
    end

    if string_find( str, "[%z\1-\31\127]" ) ~= nil or string_find( str, ": ", 1, true ) ~= nil or string_find( str, "[ \t]#" ) ~= nil then
        return false
    end

    if flow and string_find( str, "[,%[%]{}]" ) ~= nil then
        return false
    end

    return resolvePlain( str ) == str
end

--- Returns `true` if `str` can be written as a literal block scalar.
---@param str string
---@return boolean
local function isLiteralSafe( str )
    if string_find( str, "\n", 1, true ) == nil or string_find( str, "[^\n]" ) == nil or string_find( str, "[%z\1-\9\11-\31\127]" ) ~= nil then
        return false
    end

    -- the first content line sets the indentation, trailing blanks are ambiguous
    return string_find( str, "^\n*[ \t]" ) == nil and string_find( str, "[ \t]\n" ) == nil and string_find( str, "[ \t]$" ) == nil
end

---@param value any
---@return boolean
local function isCustomObject( value )
    local metatable = debug_getmetatable( value )
    return metatable ~= nil and not (
        raw_get( metatable, "__tostring" ) == nil and
        raw_get( metatable, "__tonumber" ) == nil and
        raw_get( metatable, "__toyaml" ) == nil
    )
end

--- Converts a scalar (or a custom object) to its YAML text.
---@param value any
---@param flow boolean
---@return string
local function scalarText( value, flow )
    if value == nil or value == null then
        return "null"
    end

    local value_type = raw_type( value )
    if value_type == "string" then
        if isPlainSafe( value, flow ) then
            return value
        end

        return quote( value )
    elseif value_type == "number" then
        return encodeNumber( value )
    elseif value_type == "boolean" then
        return value and "true" or "false"
    end

    local metatable = debug_getmetatable( value )
    if metatable ~= nil then
        local to_yaml = raw_get( metatable, "__toyaml" )
        if to_yaml ~= nil then
            return to_yaml( value )
        end

        local to_number = raw_get( metatable, "__tonumber" )
        if to_number ~= nil then
            return encodeNumber( to_number( value ) )
        end

        local to_string = raw_get( metatable, "__tostring" )
        if to_string ~= nil then
            local str = to_string( value )
            return isPlainSafe( str, flow ) and str or quote( str )
        end
    end

    error( EncodeError( string_format( "unable to serialize '%s' value", type( value ) ), value ), 4 )
end

--- Returns `true` if `value` is written as a sequence or a mapping.
---@param value any
---@return boolean
local function isCollection( value )
    return raw_type( value ) == "table" and value ~= null and not isCustomObject( value )
end

---@type table<string, integer>
local key_ranks = { number = 1, string = 2, boolean = 3 }

--- Returns the keys of `tbl` in a stable order: numbers, strings, booleans, then the rest by their text.
---@param tbl table
---@param flow boolean
---@return any[] keys
---@return string[] texts The keys as YAML text, `false` for complex keys.
---@return integer key_count
local function sortedKeys( tbl, flow )
    local entries, entry_count = {}, 0

    for key in raw_pairs( tbl ) do
        local key_type = raw_type( key )

        ---@type string | false
        local text_value = false

        if not isCollection( key ) then
            text_value = scalarText( key, flow )

            if key_type ~= "string" and key_type ~= "number" and key_type ~= "boolean" then
                -- converted keys must not collide with real string keys
                local metatable = debug_getmetatable( key )
                local to_string = metatable ~= nil and raw_get( metatable, "__tostring" )
                if to_string and raw_get( tbl, to_string( key ) ) ~= nil then
                    error( EncodeError( "duplicate mapping key '" .. to_string( key ) .. "'", tbl ), 4 )
                end
            end
        end

        entry_count = entry_count + 1
        entries[ entry_count ] = { key, text_value, key_ranks[ key_type ] or 4 }
    end

    table_sort( entries, function( a, b )
        if a[ 3 ] ~= b[ 3 ] then
            return a[ 3 ] < b[ 3 ]
        elseif a[ 3 ] == 1 then
            return a[ 1 ] < b[ 1 ]
        elseif a[ 3 ] == 3 then
            return a[ 1 ] == false and b[ 1 ] == true
        end

        return (a[ 2 ] or "") < (b[ 2 ] or "")
    end )

    local keys, texts = {}, {}
    for index = 1, entry_count, 1 do
        local entry = entries[ index ]
        keys[ index ], texts[ index ] = entry[ 1 ], entry[ 2 ]
    end

    return keys, texts, entry_count
end

--- Appends `value` in flow style to `buffer` and returns the new buffer size.
---@param buffer string[]
---@param buffer_size integer
---@param value any
---@param depth integer
---@param max_depth integer
---@return integer buffer_size
local function writeFlow( buffer, buffer_size, value, depth, max_depth )
    if not isCollection( value ) then
        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = scalarText( value, true )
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

            buffer_size = writeFlow( buffer, buffer_size, value[ index ], depth + 1, max_depth )
        end

        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = "]"
        return buffer_size
    end

    local keys, texts, key_count = sortedKeys( value, true )

    buffer_size = buffer_size + 1
    buffer[ buffer_size ] = "{"

    for index = 1, key_count, 1 do
        if index ~= 1 then
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = ", "
        end

        local key = keys[ index ]
        if texts[ index ] == false then
            buffer_size = writeFlow( buffer, buffer_size, key, depth + 1, max_depth )
        else
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = texts[ index ]
        end

        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = ": "

        buffer_size = writeFlow( buffer, buffer_size, value[ key ], depth + 1, max_depth )
    end

    buffer_size = buffer_size + 1
    buffer[ buffer_size ] = "}"
    return buffer_size
end

--- Appends a literal block scalar (header and lines indented by `indent`), the current line is ended.
---@param buffer string[]
---@param buffer_size integer
---@param str string
---@param indent integer
---@return integer buffer_size
local function writeLiteral( buffer, buffer_size, str, indent )
    local trailing = #string_match( str, "\n*$" )

    buffer_size = buffer_size + 1
    buffer[ buffer_size ] = trailing == 0 and "|-\n" or trailing == 1 and "|\n" or "|+\n"

    local prefix = indent_cache[ indent ]
    local body = trailing == 0 and str or string_sub( str, 1, -2 )

    for line in string_gmatch( body .. "\n", "([^\n]*)\n" ) do
        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = line == "" and "\n" or (prefix .. line .. "\n")
    end

    return buffer_size
end

local writeBlockCollection

--- Appends `value` after an indicator (`- `, `? `, `: ` or `key:`) and ends the line.
---
--- `compact` writes a nested collection on the same line, otherwise it starts on the next line.
---@param buffer string[]
---@param buffer_size integer
---@param value any
---@param indent integer The indentation of the nested lines.
---@param compact boolean
---@param depth integer
---@param max_depth integer
---@return integer buffer_size
local function writeBlockValue( buffer, buffer_size, value, indent, compact, depth, max_depth )
    if isCollection( value ) and raw_next( value ) ~= nil then
        if compact then
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = " "
        else
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = "\n"
        end

        return writeBlockCollection( buffer, buffer_size, value, indent, compact, depth, max_depth )
    end

    if raw_type( value ) == "string" and not isPlainSafe( value, false ) and isLiteralSafe( value ) then
        buffer_size = buffer_size + 1
        buffer[ buffer_size ] = " "
        return writeLiteral( buffer, buffer_size, value, indent )
    end

    buffer_size = buffer_size + 1
    buffer[ buffer_size ] = " " .. (isCollection( value ) and "[]" or scalarText( value, false )) .. "\n"
    return buffer_size
end

--- Appends a non-empty sequence or mapping with its lines at `indent`.
---
--- `inline` continues the current line with the first entry.
---@param buffer string[]
---@param buffer_size integer
---@param value table
---@param indent integer
---@param inline boolean
---@param depth integer
---@param max_depth integer
---@return integer buffer_size
function writeBlockCollection( buffer, buffer_size, value, indent, inline, depth, max_depth )
    if depth >= max_depth then
        error( EncodeError( "maximum nesting depth exceeded (circular reference?)", value ), 3 )
    end

    local prefix = indent_cache[ indent ]
    local inner = indent + 2

    if table_isSequential( value ) then
        for index = 1, len( value ), 1 do
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = (inline and index == 1) and "-" or (prefix .. "-")
            buffer_size = writeBlockValue( buffer, buffer_size, value[ index ], inner, true, depth + 1, max_depth )
        end

        return buffer_size
    end

    local keys, texts, key_count = sortedKeys( value, false )

    for index = 1, key_count, 1 do
        local key, key_text = keys[ index ], texts[ index ]
        local line_prefix = (inline and index == 1) and "" or prefix

        if key_text == false or #key_text > 1024 then
            -- complex key
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = line_prefix .. "?"
            buffer_size = writeBlockValue( buffer, buffer_size, key, inner, true, depth + 1, max_depth )

            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = prefix .. ":"
            buffer_size = writeBlockValue( buffer, buffer_size, value[ key ], inner, true, depth + 1, max_depth )
        else
            buffer_size = buffer_size + 1
            buffer[ buffer_size ] = line_prefix .. key_text .. ":"
            buffer_size = writeBlockValue( buffer, buffer_size, value[ key ], inner, false, depth + 1, max_depth )
        end
    end

    return buffer_size
end

--- Writes `value` as a YAML document.
---@param value any
---@param flow boolean
---@param max_depth integer
---@return string
local function serializeDocument( value, flow, max_depth )
    local buffer, buffer_size = {}, 0

    if flow then
        buffer_size = writeFlow( buffer, 0, value, 0, max_depth )
    elseif isCollection( value ) and raw_next( value ) ~= nil then
        buffer_size = writeBlockCollection( buffer, 0, value, 0, false, 0, max_depth )
    elseif raw_type( value ) == "string" and not isPlainSafe( value, false ) and isLiteralSafe( value ) then
        buffer_size = writeLiteral( buffer, 0, value, 2 )
    else
        buffer[ 1 ] = (isCollection( value ) and "[]" or scalarText( value, false )) .. "\n"
        buffer_size = 1
    end

    return table_concat( buffer, "", 1, buffer_size )
end

--- [SHARED AND MENU]
---
--- Encodes a Lua value into a YAML document, the root can be any value.
---
--- Block style (the default) ends with a line break, flow style is a single line like `{a: [1, 2]}`.
---
--- Tables with only sequential keys `1..n` (and empty tables, written as `[]`) become sequences, all other tables become mappings.
--- Mapping keys are sorted (numbers, strings, booleans, then the rest), keys keep their type (`1: a`), table keys become complex keys (`? `).
---
--- `nil` and `std.null` are written as `null`, numbers support `.inf` and `.nan`.
--- Strings are written plain when they read back as the same string, multi-line strings as literal blocks (`|`), everything else double-quoted.
---
--- Tables with a metatable are converted by the first available metamethod: `__toyaml` (must return a valid single-line YAML node, written as is), `__tonumber` (number) or `__tostring` (string).
---
--- Raises an `EncodeError` for any other value (functions, threads), keys that collide after conversion, or nesting deeper than `max_depth` levels (circular references).
---
---@see dreamwork.std.yaml.serialize for sequences and mappings only.
---
---@param value dreamwork.std.yaml.Value | nil The value to encode.
---@param flow boolean? Whether to write a single-line flow document, default is `false`.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string yaml_str The YAML string.
---@nodiscard
function yaml.encode( value, flow, max_depth )
    return serializeDocument( value, flow == true, max_depth or MAX_DEPTH )
end

--- [SHARED AND MENU]
---
--- Serializes a Lua table into a YAML document, the root must be a sequence or a mapping.
---
--- Values are converted like in `yaml.encode`.
---
---@see dreamwork.std.yaml.encode for any value.
---
---@param tbl dreamwork.std.yaml.Table The table to serialize.
---@param flow boolean? Whether to write a single-line flow document, default is `false`.
---@param max_depth integer? The maximum nesting depth, default is `512`.
---@return string yaml_str The YAML string.
---@nodiscard
function yaml.serialize( tbl, flow, max_depth )
    return serializeDocument( tbl, flow == true, max_depth or MAX_DEPTH )
end

--- Compiles a jq-style path into a list of steps: strings are mapping keys, integers are 0-based sequence indices (negative counts from the end).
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

    ::yaml_path_step::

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
                ::yaml_path_quoted::

                local uint8 = string_byte( path, index )
                if uint8 == 0x5C then
                    index = index + 2
                    goto yaml_path_quoted
                elseif uint8 ~= 0x22 and uint8 ~= nil then
                    index = index + 1
                    goto yaml_path_quoted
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
        goto yaml_path_step
    end

    return steps, step_count
end

--- [SHARED AND MENU]
---
--- Decodes a single YAML document and returns the value at `path`.
---
--- `path` is a jq-style path like in `json.query`: `.` (the root), `.name`, `["any key"]` and `[index]` steps, optionally prefixed with `.` (`.items[0]`, `.["a b"].c`, `.[-1]`).
---
--- Indices are 0-based like in jq, negative indices count from the end. A quoted step also matches a number key (`.["80"]` finds `80: http`).
---
--- Returns `nil` if the path does not exist (missing key, index out of range, stepping into a scalar), YAML `null` becomes `std.null`.
---
--- Unlike `json.query` the whole document is decoded and validated.
---
--- ```lua
--- print( yaml.query( "players:\n  - name: a\n  - name: b\n", ".players[-1].name" ) ) -- b
--- ```
---
--- Raises a `DecodeError` on a malformed path or malformed YAML.
---
---@see dreamwork.std.yaml.decode for the whole document.
---
---@param yaml_str string The YAML string to query.
---@param path string The jq-style path, for example `.a.b[0]`.
---@return dreamwork.std.yaml.Value | nil value The value at `path`, or `nil` if it does not exist.
function yaml.query( yaml_str, path )
    local steps, step_count = compilePath( path )
    local value = yaml.decode( yaml_str )

    for step = 1, step_count, 1 do
        if not isCollection( value ) then
            return nil
        end

        ---@cast value table

        local key = steps[ step ]
        if raw_type( key ) == "string" then
            ---@cast key string
            local item = value[ key ]
            if item == nil then
                local number = raw_tonumber( key, 10 )
                item = number and value[ number ]
            end

            value = item
        else
            ---@cast key integer
            if not table_isSequential( value ) then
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
