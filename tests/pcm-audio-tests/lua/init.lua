-- Tests of `std.audio.PCM`, they run when the package loads and print the results to the console.
--
-- Server with FFI (HolyLib): the FFI backend, then the table backend from second copies of the audio files
-- and the modules they use, loaded without FFI.
-- Server without FFI and client: the table backend only.

-- the audio files and every module they use that depends on FFI, in the order of `loader.lua`
local NO_FFI_PATHS = {
    "codec/bytepack.lua",
    "codec/base16.lua", -- used by `BinaryReader` and `BinaryWriter`
    "codec/pack.lua", -- has no FFI code, but keeps functions of `bytepack`
    "codec/types/binary_reader.lua",
    "codec/types/binary_writer.lua",
    "audio/pcm.lua",
    "audio/wav.lua",
}

-- the client may be a 32-bit process, 60 seconds of audio in Lua tables is a lot of memory for it
local SPEED_TEST_SECONDS = std.lua.server and 60 or 10
local SPEED_LIMIT = 1.0 -- seconds of work for 60 seconds of audio

local std = std
local raw_type = std.raw.type
local pcall, tostring = std.pcall, std.tostring
local isInstance = std.isInstance
local printf = std.printf

local math_floor, math_min, math_max = std.math.floor, std.math.min, std.math.max
local string_char, string_rep = std.string.char, std.string.rep
local string_find, string_format = std.string.find, std.string.format
local table_concat = std.table.concat
local os_clock = std.os.clock

local TypeError, ValueError, EndOfFileError = std.TypeError, std.ValueError, std.EndOfFileError
local DecodeError, EncodeError = std.DecodeError, std.EncodeError

local FORMATS = { "uint8", "int16", "int24", "int32", "float32" }
local FORMAT_COUNT = 5

local SIZE = { uint8 = 1, int16 = 2, int24 = 3, int32 = 4, float32 = 4 }
local LOWEST = { uint8 = 0, int16 = -32768, int24 = -8388608, int32 = -2147483648, float32 = -1 }
local HIGHEST = { uint8 = 255, int16 = 32767, int24 = 8388607, int32 = 2147483647, float32 = 1 }
local SILENCE = { uint8 = 128, int16 = 0, int24 = 0, int32 = 0, float32 = 0 }

-- bits of precision, a float32 holds any 24-bit integer
local BITS = { uint8 = 8, int16 = 16, int24 = 24, int32 = 32, float32 = 25 }

local NAN = 0 / 0
local HUGE = 1 / 0

-- every run uses the same "random" data, so failures can be repeated
local seed = 1

--- Returns a number from 0 to 1, 1 is excluded.
local function random()
    seed = (seed * 16807) % 2147483647
    return seed / 2147483647
end

local function random_int(low, high)
    return low + math_floor(random() * (high - low + 1))
end

--- Any bytes are valid samples, except for float32, where the exponent is limited to avoid NaN.
local function random_bytes(sample_format, byte_count)
    local parts = {}

    for i = 1, byte_count, 1 do
        if sample_format == "float32" and i % 4 == 0 then
            parts[i] = string_char(random_int(0, 126) + random_int(0, 1) * 128)
        else
            parts[i] = string_char(random_int(0, 255))
        end
    end

    return table_concat(parts)
end

local function join(samples)
    local parts = {}

    for i = 1, #samples, 1 do
        parts[i] = string_format("%.17g", samples[i])
    end

    return table_concat(parts, ",")
end

---@param backend string
---@param std dreamwork.std The real `std` or the one without FFI.
---@return integer check_count
---@return integer fail_count
---@return string output Converted audio, must be equal on every backend.
local function run_tests(backend, std)
    local PCM, wav = std.audio.PCM, std.audio.wav
    local BinaryReader, BinaryWriter = std.BinaryReader, std.BinaryWriter
    seed = 1

    local check_count, fail_count = 0, 0

    local function fail(name, message)
        fail_count = fail_count + 1
        printf("[pcm-tests] FAIL [%s] %s: %s", backend, name, message)
    end

    --- Values are compared as is, long strings are not printed.
    local function check(name, value, expected)
        check_count = check_count + 1

        if value == expected then
            return
        end

        if raw_type(value) == "string" and #value > 200 then
            fail(name, "strings are not equal")
        else
            fail(name, string_format("expected '%s', got '%s'", tostring(expected), tostring(value)))
        end
    end

    --- `fn` must throw an error of the class with the text in it, that is blamed on `fn` itself.
    --- `is_unblamed` skips the last part, for errors that have no level in `pcm.lua` yet.
    local function check_error(name, error_class, text, fn, is_unblamed)
        check_count = check_count + 1

        local success, err = pcall(fn)
        if success then
            fail(name, "no error was thrown")
            return
        end

        if error_class ~= nil and not isInstance(err, error_class) then
            fail(name, "wrong error class: " .. tostring(err))
            return
        end

        local message = tostring(err)
        if string_find(message, text, 1, true) == nil then
            fail(name, string_format("'%s' was not found in '%s'", text, message))
            return
        end

        if is_unblamed then
            return
        end

        local stack = raw_type(err) == "table" and err.stack or nil
        local frame = stack ~= nil and stack[stack.size] or nil

        if frame == nil then
            fail(name, "the error has no call stack")
        elseif frame.func ~= fn then
            fail(
                name,
                string_format(
                    "blamed on %s:%s instead of the caller",
                    tostring(frame.source),
                    tostring(frame.currentline)
                )
            )
        end
    end

    local stereo = { channels = 2 }

    --- Runs a group of tests, an unexpected error fails only its group.
    local function group(name, fn)
        local success, err = pcall(fn)
        if not success then
            check_count = check_count + 1
            fail(name, "unexpected error: " .. tostring(err))
        end
    end

    -- must run first: some LuaJIT versions read negative floats as 0 until the code gets compiled by JIT
    group("bytepack", function()
        check("bytepack.readFloatLE reads -1", std.bytepack.readFloatLE(0, 0, 128, 191), -1)
        check("bytepack.readFloatLE reads -0.5", std.bytepack.readFloatLE(0, 0, 0, 191), -0.5)
    end)

    group("getters", function()
        local pcm = PCM()
        check("default rate", pcm:getSampleRate(), 48000)
        check("default channels", pcm:getChannelCount(), 1)
        check("default format", pcm:getSampleFormat(), "int16")
        check("default frames", pcm:getFrameCount(), 0)
        check("default duration", pcm:getDuration(), 0)

        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]
            pcm = PCM.silenceSecs(1.5, { sample_rate = 8000, channels = 2, sample_format = sample_format })

            check("frames " .. sample_format, pcm:getFrameCount(), 12000)
            check("duration " .. sample_format, pcm:getDuration(), 1.5)
            check("len " .. sample_format, std.len(pcm), 12000)
            check("bytes per sample " .. sample_format, pcm:getBytesPerSample(), SIZE[sample_format])
            check("bytes per frame " .. sample_format, pcm:getBytesPerFrame(), SIZE[sample_format] * 2)
            check("silence " .. sample_format, pcm:getSample(12000, 2), SILENCE[sample_format])

            local text = tostring(pcm)
            check(
                "tostring " .. sample_format,
                string_find(text, "8000 Hz, 2 ch, " .. sample_format .. ", 1.5", 1, true) ~= nil,
                true
            )
            check("represent " .. sample_format, std.represent(pcm), text)
        end

        check("silence frames", PCM.silenceFrames(3):getFrameCount(), 3)
        check("seconds are rounded to frames", PCM.silenceSecs(1 / 3):getFrameCount(), 16000)
    end)

    group("parameters", function()
        local constructors = {
            {
                "PCM",
                function(params)
                    return PCM, params
                end,
            },
            {
                "fromBytes",
                function(params)
                    return PCM.fromBytes, "", params
                end,
            },
            {
                "fromTable",
                function(params)
                    return PCM.fromTable, {}, params
                end,
            },
            {
                "fromReader",
                function(params)
                    return PCM.fromReader, BinaryReader(""), 0, params
                end,
            },
            {
                "silenceFrames",
                function(params)
                    return PCM.silenceFrames, 1, params
                end,
            },
            {
                "silenceSecs",
                function(params)
                    return PCM.silenceSecs, 1, params
                end,
            },
        }

        local invalid = {
            { sample_rate = 0 },
            { sample_rate = 1.5 },
            { sample_rate = "48000" },
            { sample_rate = {} },
            { sample_rate = NAN },
            { channels = 0 },
            { channels = -1 },
            { channels = 0.5 },
            { channels = "2" },
            { channels = {} },
            { sample_format = "int8" },
            { sample_format = 16 },
            { sample_format = {} },
        }

        for i = 1, #constructors, 1 do
            local name, arguments = constructors[i][1], constructors[i][2]

            for j = 1, #invalid, 1 do
                local create, a, b, c = arguments(invalid[j])
                check_error(name .. " invalid parameters #" .. j, nil, "parameter `", function()
                    local pcm = create(a, b, c)
                    return pcm
                end)
            end
        end
    end)

    group("samples", function()
        local pcm = PCM.fromTable({ 11, 12, 21, 22, 31, 32 }, stereo)
        check("first", pcm:getSample(1, 1), 11)
        check("last", pcm:getSample(3, 2), 32)

        pcm:setSample(3, 1, 1000.6)
        check("set is rounded", pcm:getSample(3, 1), 1001)
        check("neighbours are kept", join(pcm:toTable()), "11,12,21,22,1001,32")

        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]
            local one = PCM.silenceFrames(1, { sample_format = sample_format })

            one:setSample(1, 1, HUGE)
            check("clamped to highest " .. sample_format, one:getSample(1, 1), HIGHEST[sample_format])
            one:setSample(1, 1, -HUGE)
            check("clamped to lowest " .. sample_format, one:getSample(1, 1), LOWEST[sample_format])
        end

        check_error("get frame 0", ValueError, "frame must be", function()
            local v = pcm:getSample(0, 1)
            return v
        end)
        check_error("get frame 4", ValueError, "frame must be", function()
            local v = pcm:getSample(4, 1)
            return v
        end)
        check_error("get channel 3", ValueError, "channel must be", function()
            local v = pcm:getSample(1, 3)
            return v
        end)
        check_error("get frame 1.5", TypeError, "getSample", function()
            local v = pcm:getSample(1.5, 1)
            return v
        end)
        check_error("get channel nil", TypeError, "getSample", function()
            local v = pcm:getSample(1)
            return v
        end)
        check_error("set frame 0", ValueError, "frame must be", function()
            pcm:setSample(0, 1, 1)
            return true
        end)
        check_error("set channel nil", TypeError, "setSample", function()
            pcm:setSample(1, nil, 1)
            return true
        end)
        check_error("set NaN", nil, "must be a number", function()
            pcm:setSample(1, 1, NAN)
            return true
        end)
        check_error("set string", nil, "must be a number", function()
            pcm:setSample(1, 1, "1")
            return true
        end)
        check_error("get from empty", ValueError, "frame must be", function()
            local v = PCM():getSample(1, 1)
            return v
        end)
    end)

    group("channels", function()
        local pcm = PCM.fromTable({ 1, 2, 3, 4, 5, 6 }, stereo)
        check("left", join(pcm:getChannel(1)), "1,3,5")
        check("right", join(pcm:getChannel(2)), "2,4,6")
        check("channel bytes", pcm:getChannelBytes(2), "\2\0\4\0\6\0")

        pcm:setChannel(2, { 7.4, 8, 99999 })
        check("set channel", join(pcm:toTable()), "1,7,3,8,5,32767")
        pcm:setChannelBytes(1, "\9\0\8\0\255\255")
        check("set channel bytes", join(pcm:toTable()), "9,7,8,8,-1,32767")

        check_error("get channel 0", ValueError, "channel must be", function()
            local v = pcm:getChannel(0)
            return v
        end)
        check_error("get channel string", TypeError, "getChannel", function()
            local v = pcm:getChannel("1")
            return v
        end)
        check_error("set channel 3", ValueError, "channel must be", function()
            pcm:setChannel(3, { 1, 2, 3 })
            return true
        end)
        check_error("set channel number", TypeError, "setChannel", function()
            pcm:setChannel(1, 5)
            return true
        end)
        check_error("set channel short", ValueError, "exactly 3 values, got 2", function()
            pcm:setChannel(1, { 1, 2 })
            return true
        end)
        check_error("set channel string sample", ValueError, "sample #2", function()
            pcm:setChannel(1, { 1, "2", 3 })
            return true
        end)
        check("unchanged after errors", join(pcm:toTable()), "9,7,8,8,-1,32767")

        check_error("channel bytes channel", nil, "channel must be", function()
            local v = pcm:getChannelBytes(3)
            return v
        end, true)
        check_error("channel bytes length", nil, "bytes must be", function()
            pcm:setChannelBytes(1, "\1")
            return true
        end, true)
    end)

    group("bytes", function()
        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]

            for channels = 1, 3, 1 do
                local params = { channels = channels, sample_format = sample_format }
                local bytes = random_bytes(sample_format, SIZE[sample_format] * channels * 500)
                local name = sample_format .. " x" .. channels

                local pcm = PCM.fromBytes(bytes, params)
                check("frames " .. name, pcm:getFrameCount(), 500)
                check("round trip " .. name, pcm:toBytes() == bytes, true)

                if SIZE[sample_format] * channels > 1 then
                    check_error("partial frame " .. name, nil, "multiple of frame size", function()
                        local v = PCM.fromBytes(bytes .. "\0", params)
                        return v
                    end, true)
                end
            end

            check("empty " .. sample_format, PCM.fromBytes("", { sample_format = sample_format }):toBytes(), "")
        end

        check("never filled", PCM():toBytes(), "")
        check("little-endian", PCM.fromTable({ 1, -1, 32767, -32768 }):toBytes(), "\1\0\255\255\255\127\0\128")
        check("uint8 silence", PCM.silenceFrames(3, { sample_format = "uint8" }):toBytes(), "\128\128\128")

        -- 1.5, inf, -inf, -0, the smallest subnormal
        local special = "\0\0\192\63" .. "\0\0\128\127" .. "\0\0\128\255" .. "\0\0\0\128" .. "\1\0\0\0"
        check("special floats", PCM.fromBytes(special, { sample_format = "float32" }):toBytes(), special)
    end)

    group("tables", function()
        check("rounded and clamped", join(PCM.fromTable({ 1.6, -9e9, 3, 4 }, stereo):toTable()), "2,-32768,3,4")
        check("empty", #PCM():toTable(), 0)

        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]
            local params = { channels = 2, sample_format = sample_format }

            local pcm = PCM.fromTable({ 1, 0, 1, 1, 0, 1 }, params)
            local samples = pcm:toTable()

            check("is a table " .. sample_format, raw_type(samples), "table")
            check("is 1-indexed " .. sample_format, samples[0], nil)
            check("samples " .. sample_format, join(samples), "1,0,1,1,0,1")
            check("round trip " .. sample_format, PCM.fromTable(samples, params):toBytes(), pcm:toBytes())

            samples[1] = 0
            check("is a copy " .. sample_format, pcm:getSample(1, 1), 1)
        end

        check(
            "float32 precision",
            string_format("%.17g", PCM.fromTable({ 0.1 }, { sample_format = "float32" }):getSample(1, 1)),
            "0.10000000149011612"
        )
        check_error("partial frame", nil, "full frames", function()
            local v = PCM.fromTable({ 1, 2, 3 }, stereo)
            return v
        end, true)
        check_error("string sample", nil, "sample #2", function()
            local v = PCM.fromTable({ 1, "2" })
            return v
        end, true)
        check_error("NaN sample", nil, "sample #1", function()
            local v = PCM.fromTable({ NAN })
            return v
        end, true)
        check_error("negative silence", nil, "non-negative", function()
            local v = PCM.silenceFrames(-1)
            return v
        end, true)
    end)

    group("reader", function()
        local reader = BinaryReader("\1\0\2\0\255\255\0\128\5\0\6\0\9\9\9")
        check("first frames", join(PCM.fromReader(reader, 2, stereo):toTable()), "1,2,-1,-32768")
        check("cursor", reader:tell(true), 8)
        check("next frame", join(PCM.fromReader(reader, 1, stereo):toTable()), "5,6")
        check("no whole frames left", PCM.fromReader(reader, nil, stereo):getFrameCount(), 0)
        check("partial frame is not read", reader:tell(true), 12)

        reader = BinaryReader("\3\0\0")
        check("one bit", reader:readBit(), 1)
        check("unaligned", PCM.fromReader(reader, 1):getSample(1, 1), 1)

        local invalid = {
            { "too many frames", EndOfFileError, "", 2 },
            { "fractional frames", TypeError, "fromReader", 1.5 },
            { "string frames", TypeError, "fromReader", "1" },
            { "negative frames", ValueError, "negative", -1 },
        }

        for i = 1, #invalid, 1 do
            local case = invalid[i]
            reader = BinaryReader("\1\0\2\0\3\0")
            reader:seek(1, true)

            check_error(case[1], case[2], case[3], function()
                local v = PCM.fromReader(reader, case[4], stereo)
                return v
            end)

            check(case[1] .. " cursor", reader:tell(true), 1)
        end

        check_error("not a reader", TypeError, "fromReader", function()
            local v = PCM.fromReader("\1\0", 1)
            return v
        end)
    end)

    group("writer", function()
        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]
            local params = { channels = 2, sample_format = sample_format }
            local pcm = PCM.fromTable({ 1, 0, 1, 0, 1, 1 }, params)
            local bytes = pcm:toBytes()

            local writer = BinaryWriter("ab")
            pcm:toWriter(writer)
            check("cursor " .. sample_format, writer:tell(true), 2 + #bytes)
            writer:write("z")
            check("bytes " .. sample_format, writer:compile(), "ab" .. bytes .. "z")

            writer = BinaryWriter()
            writer:writeBit(1)
            pcm:toWriter(writer)

            local reader = BinaryReader(writer)
            check("one bit " .. sample_format, reader:readBit(), 1)
            check("unaligned " .. sample_format, PCM.fromReader(reader, 3, params):toBytes(), bytes)
        end

        local writer = BinaryWriter()
        PCM():toWriter(writer)
        check("empty", writer:compile(), "")
        check_error("not a writer", TypeError, "toWriter", function()
            PCM():toWriter("x")
            return true
        end)
    end)

    --- Results of every conversion, compared between the backends.
    local output = {}

    group("formats", function()
        for i = 1, FORMAT_COUNT, 1 do
            for j = 1, FORMAT_COUNT, 1 do
                local from, to = FORMATS[i], FORMATS[j]
                local name = from .. " to " .. to

                local low, high, silence = LOWEST[from], HIGHEST[from], SILENCE[from]
                local params = { sample_rate = 44100, channels = 3, sample_format = from }

                local samples = { silence, low, high }
                for index = 4, 3000, 1 do
                    samples[index] = from == "float32" and random() * 2 - 1 or random_int(low, high)
                end

                local pcm = PCM.fromTable(samples, params)
                local bytes = pcm:toBytes()
                local converted = pcm:toFormat(to)

                check("format " .. name, converted:getSampleFormat(), to)
                check("rate " .. name, converted:getSampleRate(), 44100)
                check("channels " .. name, converted:getChannelCount(), 3)
                check("frames " .. name, converted:getFrameCount(), 1000)
                check("silence " .. name, converted:getSample(1, 1), SILENCE[to])
                check("lowest " .. name, converted:getSample(1, 2), LOWEST[to])
                check("original is unchanged " .. name, pcm:toBytes() == bytes, true)

                if to == from or (from ~= "float32" and BITS[from] <= BITS[to]) then
                    check("round trip " .. name, converted:toFormat(from):toBytes() == bytes, true)
                end

                check("empty " .. name, PCM(params):toFormat(to):getFrameCount(), 0)
                output[#output + 1] = converted:toBytes()
            end
        end

        local function convert(from, to, value)
            return PCM.fromTable({ value }, { sample_format = from }):toFormat(to):getSample(1, 1)
        end

        check("int16 to float32", convert("int16", "float32", -16384), -0.5)
        check("float32 to int16", convert("float32", "int16", 0.5), 16384)
        check("int16 to uint8", convert("int16", "uint8", -16384), 64)
        check("uint8 to int16", convert("uint8", "int16", 255), 32512)
        check("highest int16 to uint8", convert("int16", "uint8", 32767), 255)
        check("highest float32 to int32", convert("float32", "int32", 1), 2147483647)

        -- 1.5, NaN, inf, -inf
        local special = PCM.fromBytes(
            "\0\0\192\63" .. "\0\0\192\127" .. "\0\0\128\127" .. "\0\0\128\255",
            { sample_format = "float32" }
        )
        check("special floats to int16", join(special:toFormat("int16"):toTable()), "32767,0,32767,-32768")
        check("NaN to uint8", special:toFormat("uint8"):getSample(2, 1), 128)
        check("same format is not clamped", special:toFormat("float32"):getSample(1, 1), 1.5)

        local original = PCM.fromTable({ 1, 2 })
        original:toFormat("int16"):setSample(1, 1, 9)
        check("same format is a copy", original:getSample(1, 1), 1)

        check_error("unknown format", ValueError, "sample_format", function()
            local v = original:toFormat("int8")
            return v
        end)
        check_error("number format", TypeError, "toFormat", function()
            local v = original:toFormat(16)
            return v
        end)
    end)

    group("channel conversion", function()
        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]
            local low, high = LOWEST[sample_format], HIGHEST[sample_format]
            local mono_params = { sample_rate = 44100, channels = 1, sample_format = sample_format }
            local stereo_params = { sample_rate = 44100, channels = 2, sample_format = sample_format }

            local samples = { low, high, SILENCE[sample_format] }
            for index = 4, 1000, 1 do
                samples[index] = sample_format == "float32" and random() * 2 - 1 or random_int(low, high)
            end

            local mono = PCM.fromTable(samples, mono_params)
            local bytes = mono:toBytes()
            local wide = mono:toStereo()

            check("stereo channels " .. sample_format, wide:getChannelCount(), 2)
            check("stereo rate " .. sample_format, wide:getSampleRate(), 44100)
            check("stereo format " .. sample_format, wide:getSampleFormat(), sample_format)
            check("stereo frames " .. sample_format, wide:getFrameCount(), 1000)
            check("left is duplicated " .. sample_format, wide:getChannelBytes(1) == bytes, true)
            check("right is duplicated " .. sample_format, wide:getChannelBytes(2) == bytes, true)
            check("mono is unchanged " .. sample_format, mono:toBytes() == bytes, true)

            local back = wide:toMono()
            check("mono channels " .. sample_format, back:getChannelCount(), 1)
            check("mono rate " .. sample_format, back:getSampleRate(), 44100)
            check("mono format " .. sample_format, back:getSampleFormat(), sample_format)
            check("mono frames " .. sample_format, back:getFrameCount(), 1000)
            check("round trip " .. sample_format, back:toBytes() == bytes, true)

            -- the same samples as 500 stereo frames, so the channels are different
            local mixed = PCM.fromTable(samples, stereo_params)
            local mixed_bytes = mixed:toBytes()
            output[#output + 1] = mixed:toMono():toBytes()
            check("stereo is unchanged " .. sample_format, mixed:toBytes() == mixed_bytes, true)

            check("empty to stereo " .. sample_format, PCM(mono_params):toStereo():toBytes(), "")
            check("empty to mono " .. sample_format, PCM(stereo_params):toMono():toBytes(), "")
        end

        local function average(sample_format, left, right)
            return PCM.fromTable({ left, right }, { channels = 2, sample_format = sample_format })
                :toMono()
                :getSample(1, 1)
        end

        check("average", average("int16", 100, 200), 150)
        check("opposite samples", average("int16", 1000, -1000), 0)
        check("half is rounded up", average("int16", 1, 2), 2)
        check("negative half is rounded up", average("int16", -1, -2), -1)
        check("highest int16", average("int16", 32767, 32767), 32767)
        check("highest int32", average("int32", 2147483647, 2147483647), 2147483647)
        check("lowest int32", average("int32", -2147483648, -2147483648), -2147483648)
        check("uint8", average("uint8", 0, 255), 128)
        check("float32", average("float32", 0.5, 0.25), 0.375)

        -- frames: 1.5 and 1.5, NaN and 0.5, inf and -inf
        local special = PCM.fromBytes(
            "\0\0\192\63\0\0\192\63" .. "\0\0\192\127\0\0\0\63" .. "\0\0\128\127\0\0\128\255",
            { channels = 2, sample_format = "float32" }
        )
        check("special floats", join(special:toMono():toTable()), "1.5,0,0")

        local original = PCM.fromTable({ 1, 2 })
        local copy = original:toMono()
        copy:setSample(1, 1, 9)
        check("mono to mono is a copy", join(original:toTable()), "1,2")

        original = PCM.fromTable({ 1, 2 }, stereo)
        copy = original:toStereo()
        check("stereo to stereo", join(copy:toTable()), "1,2")
        copy:setSample(1, 1, 9)
        check("stereo to stereo is a copy", join(original:toTable()), "1,2")

        local surround = PCM.silenceFrames(1, { channels = 3 })
        check_error("3 channels to mono", ValueError, "only mono and stereo", function()
            local v = surround:toMono()
            return v
        end)
        check_error("3 channels to stereo", ValueError, "only mono and stereo", function()
            local v = surround:toStereo()
            return v
        end)
    end)

    group("clone", function()
        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]
            local params = { sample_rate = 44100, channels = 3, sample_format = sample_format }
            local bytes = random_bytes(sample_format, SIZE[sample_format] * 3 * 200)

            local original = PCM.fromBytes(bytes, params)
            local clone = original:clone()

            check("is a new object " .. sample_format, std.raw.equal(clone, original), false)
            check("is a PCM " .. sample_format, isInstance(clone, PCM), true)
            check("rate " .. sample_format, clone:getSampleRate(), 44100)
            check("channels " .. sample_format, clone:getChannelCount(), 3)
            check("format " .. sample_format, clone:getSampleFormat(), sample_format)
            check("frames " .. sample_format, clone:getFrameCount(), 200)
            check("samples " .. sample_format, clone:toBytes() == original:toBytes(), true)
            check("std.copy " .. sample_format, std.copy(original):toBytes() == original:toBytes(), true)

            local before = original:toBytes()
            clone:setSample(1, 1, clone:getSample(1, 1) == 1 and 0 or 1)
            check("clone is changed " .. sample_format, clone:toBytes() == before, false)
            check("original is unchanged " .. sample_format, original:toBytes() == before, true)

            local empty = PCM(params):clone()
            check("empty " .. sample_format, empty:toBytes(), "")
            check("empty channels " .. sample_format, empty:getChannelCount(), 3)
        end

        -- 1.5, inf, -inf are out of range, but must be kept
        local special = "\0\0\192\63" .. "\0\0\128\127" .. "\0\0\128\255"
        check("special floats", PCM.fromBytes(special, { sample_format = "float32" }):clone():toBytes(), special)
    end)

    group("slice", function()
        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]
            local frame_size = SIZE[sample_format] * 3
            local params = { sample_rate = 44100, channels = 3, sample_format = sample_format }

            local original = PCM.fromBytes(random_bytes(sample_format, frame_size * 200), params)
            local bytes = original:toBytes()
            local slice = original:slice(51, 150)

            check("rate " .. sample_format, slice:getSampleRate(), 44100)
            check("channels " .. sample_format, slice:getChannelCount(), 3)
            check("format " .. sample_format, slice:getSampleFormat(), sample_format)
            check("frames " .. sample_format, slice:getFrameCount(), 100)
            check("samples " .. sample_format, slice:toBytes() == std.string.sub(bytes, 50 * frame_size + 1, 150 * frame_size), true)
            check("whole audio " .. sample_format, original:slice(1, 200):toBytes() == bytes, true)

            slice:setSample(1, 1, slice:getSample(1, 1) == 1 and 0 or 1)
            check("original is unchanged " .. sample_format, original:toBytes() == bytes, true)
        end

        local pcm = PCM.fromTable({ 11, 12, 21, 22, 31, 32 }, stereo)
        check("first frame", join(pcm:slice(1, 1):toTable()), "11,12")
        check("last frame", join(pcm:slice(3, 3):toTable()), "31,32")
        check("both ends are included", join(pcm:slice(2, 3):toTable()), "21,22,31,32")
        check("slice of a slice", join(pcm:slice(2, 3):slice(2, 2):toTable()), "31,32")

        local invalid = {
            { "start 0", ValueError, "start_frame must be in range from 1 to 3", 0, 2 },
            { "start -1", ValueError, "start_frame must be in range from 1 to 3", -1, 2 },
            { "start 4", ValueError, "start_frame must be in range from 1 to 3", 4, 4 },
            { "end 4", ValueError, "end_frame must be in range from 2 to 3", 2, 4 },
            { "end before start", ValueError, "end_frame must be in range from 2 to 3", 2, 1 },
            { "start 1.5", TypeError, "slice", 1.5, 2 },
            { "start nil", TypeError, "slice", nil, 2 },
            { "start string", TypeError, "slice", "1", 2 },
            { "end 2.5", TypeError, "slice", 1, 2.5 },
            { "end nil", TypeError, "slice", 1, nil },
            { "end NaN", TypeError, "slice", 1, NAN },
        }

        for i = 1, #invalid, 1 do
            local case = invalid[i]
            check_error(case[1], case[2], case[3], function()
                local v = pcm:slice(case[4], case[5])
                return v
            end)
        end

        check_error("empty audio", ValueError, "start_frame", function()
            local v = PCM():slice(1, 1)
            return v
        end)
    end)

    group("append", function()
        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]
            local params = { sample_rate = 44100, channels = 3, sample_format = sample_format }
            local frame_size = SIZE[sample_format] * 3

            -- chunks of different sizes, some of them are empty
            local stream, chunks, frame_count = PCM(params), {}, 0
            for index = 1, 100, 1 do
                local chunk_frames = random_int(0, 40)
                local chunk = PCM.fromBytes(random_bytes(sample_format, frame_size * chunk_frames), params)
                chunks[index] = chunk:toBytes()
                frame_count = frame_count + chunk_frames

                stream:append(chunk)

                if chunk:toBytes() ~= chunks[index] then
                    check("chunk #" .. index .. " is unchanged " .. sample_format, false, true)
                end
            end

            local bytes = table_concat(chunks)
            check("stream frames " .. sample_format, stream:getFrameCount(), frame_count)
            check("stream samples " .. sample_format, stream:toBytes() == bytes, true)
            check("stream rate " .. sample_format, stream:getSampleRate(), 44100)

            -- the buffer has spare space now, it must not get into other methods
            check("clone " .. sample_format, stream:clone():toBytes() == bytes, true)
            check("last frame " .. sample_format, stream:slice(frame_count, frame_count):toBytes() == std.string.sub(bytes, -frame_size), true)
            check("table size " .. sample_format, #stream:toTable(), frame_count * 3)
            check("channel size " .. sample_format, #stream:getChannel(3), frame_count)

            local clone = stream:clone()
            clone:append(clone)
            check("append to itself " .. sample_format, clone:toBytes() == bytes .. bytes, true)
            check("original is unchanged " .. sample_format, stream:toBytes() == bytes, true)
        end

        local pcm = PCM.fromTable({ 1, 2 }, stereo)
        local other = PCM.fromTable({ 3, 4, 5, 6 }, stereo)
        pcm:append(other)
        other:setSample(1, 1, 9)
        check("samples are copied", join(pcm:toTable()), "1,2,3,4,5,6")

        pcm:append(PCM(stereo))
        check("append empty", join(pcm:toTable()), "1,2,3,4,5,6")

        local empty = PCM(stereo)
        empty:append(empty)
        check("append empty to itself", empty:getFrameCount(), 0)

        local invalid = {
            { "other rate", ValueError, "sample rate must be 48000 Hz, got 44100 Hz", PCM({ sample_rate = 44100, channels = 2 }) },
            { "other channels", ValueError, "number of channels must be 2, got 1", PCM() },
            { "other format", ValueError, "sample format must be int16, got uint8", PCM({ channels = 2, sample_format = "uint8" }) },
            { "nil", TypeError, "append", nil },
            { "table", TypeError, "append", {} },
            { "bytes", TypeError, "append", "\1\0\2\0" },
        }

        for i = 1, #invalid, 1 do
            local case = invalid[i]
            check_error(case[1], case[2], case[3], function()
                pcm:append(case[4])
                return true
            end)
        end

        check("unchanged after errors", join(pcm:toTable()), "1,2,3,4,5,6")
    end)

    group("wav", function()
        for i = 1, FORMAT_COUNT, 1 do
            local sample_format = FORMATS[i]

            for channels = 1, 3, 1 do
                local name = sample_format .. " x" .. channels
                local params = { sample_rate = 44100, channels = channels, sample_format = sample_format }

                -- an odd number of frames, so uint8 and int24 need a padding byte
                local pcm = PCM.fromBytes(random_bytes(sample_format, SIZE[sample_format] * channels * 101), params)
                local samples = pcm:toBytes()
                local bytes = wav.encode(pcm)
                local decoded = wav.decode(bytes)

                check("rate " .. name, decoded:getSampleRate(), 44100)
                check("channels " .. name, decoded:getChannelCount(), channels)
                check("format " .. name, decoded:getSampleFormat(), sample_format)
                check("frames " .. name, decoded:getFrameCount(), 101)
                check("samples " .. name, decoded:toBytes() == samples, true)
                check("audio is unchanged " .. name, pcm:toBytes() == samples, true)
                check("size is even " .. name, #bytes % 2, 0)
                check("RIFF size " .. name, std.pack.readUInt32LE(bytes, 5), #bytes - 8)
                check("empty " .. name, wav.decode(wav.encode(PCM(params))):getFrameCount(), 0)

                output[#output + 1] = bytes
            end
        end

        local u16, u32 = std.pack.writeUInt16LE, std.pack.writeUInt32LE

        local function chunk(name, data)
            return name .. u32(#data) .. data .. (#data % 2 == 0 and "" or "\0")
        end

        local function riff(...)
            local content = "WAVE" .. table_concat({ ... })
            return "RIFF" .. u32(#content) .. content
        end

        local function format(tag, channels, bits, frame_size, sample_rate)
            sample_rate = sample_rate or 8000
            frame_size = frame_size or channels * bits / 8
            return u16(tag) .. u16(channels) .. u32(sample_rate) .. u32(sample_rate * frame_size) .. u16(frame_size) .. u16(bits)
        end

        -- the whole files, written by hand
        check(
            "int16 file",
            wav.encode(PCM.fromTable({ 1, -2 }, { sample_rate = 8000, channels = 2 })),
            "RIFF\40\0\0\0WAVEfmt \16\0\0\0\1\0\2\0\64\31\0\0\0\125\0\0\4\0\16\0data\4\0\0\0\1\0\254\255"
        )
        check(
            "float32 file",
            wav.encode(PCM.fromTable({ 1 }, { sample_rate = 8000, sample_format = "float32" })),
            "RIFF\54\0\0\0WAVEfmt \18\0\0\0\3\0\1\0\64\31\0\0\0\125\0\0\4\0\32\0\0\0fact\4\0\0\0\1\0\0\0data\4\0\0\0\0\0\128\63"
        )

        local fmt = chunk("fmt ", format(1, 1, 16))
        local data = chunk("data", "\1\0\2\0")

        check("simple", join(wav.decode(riff(fmt, data)):toTable()), "1,2")
        check("extra chunks", join(wav.decode(riff(chunk("LIST", "abc"), fmt, chunk("cue ", ""), chunk("junk", "x"), data, chunk("LIST", "end"))):toTable()), "1,2")
        check("bytes after the end", join(wav.decode(riff(fmt, data) .. "\0\0\0"):toTable()), "1,2")
        check("wrong RIFF size", join(wav.decode("RIFF\0\0\0\0WAVE" .. fmt .. data):toTable()), "1,2")
        check("missing padding", join(wav.decode(riff(chunk("fmt ", format(1, 1, 8))) .. "data\1\0\0\0\7"):toTable()), "7")

        local guid = "\0\0\0\0\16\0\128\0\0\170\0\56\155\113"
        local function extensible(tag, bits)
            return format(0xFFFE, 1, bits) .. u16(22) .. u16(bits) .. u32(4) .. u16(tag) .. guid
        end

        local int24 = wav.decode(riff(chunk("fmt ", extensible(1, 24)), chunk("data", "\255\255\255")))
        check("extensible int24", int24:getSampleFormat(), "int24")
        check("extensible int24 sample", int24:getSample(1, 1), -1)
        check("extensible float32", wav.decode(riff(chunk("fmt ", extensible(3, 32)), chunk("data", ""))):getSampleFormat(), "float32")

        local invalid = {
            { "empty string", "invalid WAV signature", "" },
            { "not a WAV", "invalid WAV signature", "ID3" .. string_rep("\0", 100) },
            { "other RIFF", "invalid WAV signature", "RIFF\4\0\0\0AVI " },
            { "no chunks", "format chunk is missing", riff() },
            { "no samples", "samples are missing", riff(fmt) },
            { "samples first", "before the format", riff(data, fmt) },
            { "cut off samples", "chunk 'data' is cut off, expected 4 bytes, got 3", std.string.sub(riff(fmt, data), 1, -2) },
            { "huge chunk", "expected 4294967295 bytes", riff(fmt, "data\255\255\255\255\1\0") },
            { "short format", "at least 16 bytes, got 14", riff(chunk("fmt ", std.string.sub(format(1, 1, 16), 1, 14)), data) },
            { "short extensible", "expected 40 bytes, got 16", riff(chunk("fmt ", format(0xFFFE, 1, 16)), data) },
            { "unknown extensible", "unknown extensible sub-format", riff(chunk("fmt ", std.string.sub(extensible(1, 16), 1, -2) .. "\0"), data) },
            { "ADPCM", "unsupported format 0x0002 with 4 bits", riff(chunk("fmt ", format(2, 1, 4, 1)), data) },
            { "A-law", "unsupported format 0x0006 with 8 bits", riff(chunk("fmt ", format(6, 1, 8)), data) },
            { "64-bit float", "unsupported format 0x0003 with 64 bits", riff(chunk("fmt ", format(3, 1, 64)), data) },
            { "no channels", "number of channels", riff(chunk("fmt ", format(1, 0, 16)), data) },
            { "no rate", "sample rate", riff(chunk("fmt ", format(1, 1, 16, 2, 0)), data) },
            { "wrong frame size", "frame size must be 2 bytes, got 4", riff(chunk("fmt ", format(1, 1, 16, 4)), data) },
            { "partial frame", "multiple of 2 bytes, got 3", riff(fmt, chunk("data", "\1\0\2")) },
        }

        for i = 1, #invalid, 1 do
            local case = invalid[i]
            check_error("decode " .. case[1], DecodeError, case[2], function()
                local v = wav.decode(case[3])
                return v
            end)
        end

        check_error("decode number", TypeError, "decode", function()
            local v = wav.decode(5)
            return v
        end)
        check_error("encode string", TypeError, "encode", function()
            local v = wav.encode("abc")
            return v
        end)
        check_error("encode too many channels", EncodeError, "too many channels", function()
            local v = wav.encode(PCM({ channels = 32768 }))
            return v
        end)
        check_error("encode too high rate", EncodeError, "sample rate is too high", function()
            local v = wav.encode(PCM({ sample_rate = 2147483648 }))
            return v
        end)
    end)

    group("speed", function()
        local seconds = SPEED_TEST_SECONDS
        local bytes = string_rep(random_bytes("int16", 48000 * 4), seconds)

        std.gc.collect()

        local start = os_clock()
        local pcm = PCM.fromBytes(bytes, stereo)
        local loaded = os_clock()
        local converted = pcm:toFormat("float32")
        local finished = os_clock()
        local result = converted:toBytes()
        local exported = os_clock()

        check("speed test size", #result, #bytes * 2)

        local total = exported - start
        local scaled = total * 60 / seconds

        printf(
            "[pcm-tests] [%s] %d s of 48 kHz stereo int16 to float32: load %.3f s, convert %.3f s, export %.3f s, total %.3f s (%s for 60 s: %.3f s, limit %.1f s)",
            backend,
            seconds,
            loaded - start,
            finished - loaded,
            exported - finished,
            total,
            scaled < SPEED_LIMIT and "OK" or "SLOW",
            scaled,
            SPEED_LIMIT
        )
    end)

    printf(
        "[pcm-tests] [%s] %s: %d checks, %d failed",
        backend,
        fail_count == 0 and "PASSED" or "FAILED",
        check_count,
        fail_count
    )
    return check_count, fail_count, table_concat(output)
end

--- Returns a copy of `std` where the audio files and the modules they use were loaded without FFI, `std` itself is not changed.
---@return dreamwork.std
local function load_std_without_ffi()
    local fake_std = std.setmetatable({
        jit = {},
        codec = std.setmetatable({}, { __index = std.codec }), -- `base16.lua` writes itself here
    }, { __index = std })

    for i = 1, #NO_FFI_PATHS, 1 do
        std.loadfile("/game/lua/dreamwork/std/" .. NO_FFI_PATHS[i], {
            dreamwork = { std = fake_std },
            tostring = tostring,
            type = raw_type,
        })()
    end

    return fake_std
end

--- Writes a second of tone in every sample format to `data/pcm_audio_tests/`, plays the files one by one
--- and compares what the game says about them. The left channel plays first, then the right one.
local function create_play_command()
    local PCM, wav = std.audio.PCM, std.audio.wav

    local DIRECTORY = "pcm_audio_tests/"
    local RATE = 44100

    -- packages do not see the globals of the game, so `sound` is taken from the global environment
    local sound = std.getfenv(0).sound

    -- the sound stops when its channel is garbage collected
    local playing
    local is_running = false

    local function create_tone(sample_format)
        local samples = {}
        for frame = 1, RATE, 1 do
            local is_left = frame <= RATE / 2
            local value = std.math.sin(frame / RATE * 2 * std.math.pi * (is_left and 440 or 660)) * 0.2
            samples[frame * 2 - 1] = is_left and value or 0
            samples[frame * 2] = is_left and 0 or value
        end

        return PCM.fromTable(samples, { sample_rate = RATE, channels = 2, sample_format = "float32" }):toFormat(sample_format)
    end

    local function play(index)
        playing = nil

        local sample_format = FORMATS[index]
        if sample_format == nil then
            is_running = false
            printf("[pcm-play] done")
            return
        end

        local function fail(message)
            printf("[pcm-play] FAIL %s: %s", sample_format, message)
            play(index + 1)
        end

        local file_path = DIRECTORY .. sample_format .. ".wav"
        local success, message = pcall(function()
            local pcm = create_tone(sample_format)
            local file = std.File("/garrysmod/data/" .. file_path)
            file:write(wav.encode(pcm))

            if wav.decode(file:read()):toBytes() ~= pcm:toBytes() then
                std.error("the file read back is different")
            end
        end)

        if not success then
            fail(tostring(message))
            return
        end

        sound.PlayFile("data/" .. file_path, "", function(channel, _, error_name)
            if channel == nil then
                fail("the game can't play it, " .. tostring(error_name))
                return
            end

            playing = channel

            local length, sample_rate = channel:GetLength(), channel:GetSamplingRate()
            local is_right = length > 0.99 and length < 1.01 and sample_rate == RATE
            printf(
                "[pcm-play] %s %s: %.3f s, %d Hz, expected 1.000 s, %d Hz",
                is_right and "OK" or "FAIL",
                sample_format,
                length,
                sample_rate,
                RATE
            )

            std.setTimeout(function()
                play(index + 1)
            end, 1.5)
        end)
    end

    local command = std.console.Command({
        name = "pcm_audio_play",
        description = "Plays a WAV file in every sample format of std.audio.PCM.",
    })

    command:attach(function()
        if sound == nil or sound.PlayFile == nil then
            printf("[pcm-play] sound.PlayFile is not available")
        elseif is_running then
            printf("[pcm-play] already running")
        else
            is_running = true
            play(1)
        end
    end)
end

--- Prints what the speed test results depend on. Lua does not know the name of the CPU,
--- its cores and the memory are only known on servers with `gmsv_serverstat`.
local function print_system_info()
    local jit = std.jit
    printf("[pcm-tests] platform: %s %s, %s, JIT %s, FFI %s", jit.os, jit.arch, jit.version, jit.status() and "on" or "off", jit.ffi and "on" or "off")

    if not std.lua.server then return end

    local hardware = std.server.hardware
    if hardware.available then
        printf(
            "[pcm-tests] hardware: %d CPU cores (%d threads), %.1f GiB of memory",
            hardware.physical_cores,
            hardware.logical_cores,
            hardware.total_memory / 1024 ^ 3
        )
    else
        printf("[pcm-tests] hardware: unknown, install gmsv_serverstat to see it")
    end
end

printf("[pcm-tests] running on the %s", std.lua.realm)
print_system_info()

local has_ffi = std.jit.ffi ~= nil
local _, fail_count, output = run_tests(has_ffi and "ffi" or "table", std)

if has_ffi then
    local success, result = pcall(load_std_without_ffi)
    if success then
        local _, table_fail_count, table_output = run_tests("table", result)
        fail_count = fail_count + table_fail_count

        if output == table_output then
            printf("[pcm-tests] both backends give the same converted audio")
        else
            fail_count = fail_count + 1
            printf("[pcm-tests] FAIL the backends give different converted audio")
        end
    else
        fail_count = fail_count + 1
        printf("[pcm-tests] FAIL the table backend was not loaded: %s", tostring(result))
    end
else
    printf("[pcm-tests] FFI is not available, only the table backend was tested")
end

if std.lua.client then
    create_play_command()
    printf("[pcm-tests] type pcm_audio_play to hear the WAV files")
end

printf("[pcm-tests] %s", fail_count == 0 and "ALL PASSED" or (fail_count .. " FAILED"))

return fail_count == 0
