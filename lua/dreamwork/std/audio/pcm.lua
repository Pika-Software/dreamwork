---@class dreamwork.std
local std = dreamwork.std

local class = std.class
local bytepack = std.bytepack
local string = std.string
local string_char = string.char
local table = std.table
local table_concat = table.concat
local math = std.math
local ffi = std.jit.ffi

local error = std.error
local ValueError = std.ValueError
local TypeError = std.TypeError
local EndOfFileError = std.EndOfFileError

---@class dreamwork.std.audio
local audio = {}
std.audio = audio

--- [SHARED AND MENU]
---
--- Raw (uncompressed) audio: samples with their sample rate, number of channels and sample format.
---
--- It is the common format between codecs and consumers of audio: codecs decode files into it and encode files from it,
--- see `dreamwork.std.audio.Codec`, and its bytes can be sent over the network or passed to libraries like Steam Audio.
---
--- ```lua
--- local PCM = std.audio.PCM
---
--- local pcm = PCM.fromBytes( bytes, { sample_rate = 44100, channels = 2, sample_format = "int16" } )
--- print( pcm:getFrameCount(), pcm:getDuration() )
---
--- local mono = pcm:toMono():toFormat( "float32" )
--- local mono_bytes = mono:toBytes()
--- ```
---
--- **Layout.** A frame is one sample of every channel at the same moment. Samples are interleaved, `[L R L R ...]`
--- for 2 channels, and little-endian in byte strings.
---
--- **Silence.** Each sample format has a neutral value that means silence: `128` for `uint8`, `0` for all others.
---
--- **Storage.** Samples are kept in a C array if FFI is available and in a plain table otherwise,
--- results are the same with both.
---
--- **Indexing.** Frames and channels are numbered from 1 in every method, like Lua tables:
--- frame `1` is the first frame, channel `1` is the first (left) channel.
--- Tables of samples taken or returned by methods are 1-indexed as well. The internal sample buffer is 0-indexed,
--- but it is never exposed.
---
---@class dreamwork.std.audio.PCM : dreamwork.std.Object
---@field __class dreamwork.std.audio.PCMClass
---@field protected samples dreamwork.std.audio.PCM.Buffer Samples stored as numbers interleaved per channel. ([L R L R ...] for channels=2)
---@field protected capacity? integer Used in FFI backend. Number of samples that fit into `samples`, set only after `PCM:append` has left spare space.
---@field protected frame_count integer Number of frames.
---@field protected sample_rate integer Sample rate in Hz.
---@field protected channels integer Number of channels.
---@field protected sample_format dreamwork.std.audio.PCM.SampleFormat Sample format.
local PCM = class.base("PCM", false, nil)

--- [SHARED AND MENU]
---
--- The class used to create new `PCM` instances.
---
---@class dreamwork.std.audio.PCMClass : dreamwork.std.audio.PCM, dreamwork.std.Class
---@field __base dreamwork.std.audio.PCM
---@overload fun(params?: dreamwork.std.audio.PCM.Parameters): dreamwork.std.audio.PCM
local PCMClass = class.create(PCM)
audio.PCM = PCMClass

---@type fun(count: integer, format: dreamwork.std.audio.PCM.SampleFormat): dreamwork.std.audio.PCM.Buffer
local new_buffer

if ffi ~= nil then
    ---@type table<dreamwork.std.audio.PCM.SampleFormat, ffi.cdata*>
    local CTYPES = {
        uint8 = ffi.typeof("uint8_t[?]"),
        int16 = ffi.typeof("int16_t[?]"),
        int24 = ffi.typeof("int32_t[?]"),
        int32 = ffi.typeof("int32_t[?]"),
        float32 = ffi.typeof("float[?]"),
    }

    --- Allocate a new buffer for storing the audio samples.
    ---@param count integer
    ---@param format "float32"|"int16"|"int24"|"int32"|"uint8"
    ---@return dreamwork.std.audio.PCM.Buffer
    function new_buffer(count, format)
        return CTYPES[format](count)
    end
else
    --- Create a new table for storing the audio samples.
    ---@param _count integer
    ---@param _format "float32"|"int16"|"int24"|"int32"|"uint8"
    ---@return dreamwork.std.audio.PCM.Buffer
    function new_buffer(_count, _format)
        return {}
    end
end

---@return integer frame_count
---@nodiscard
---@protected
function PCM:__len()
    return self.frame_count -- number of frames
end

---@return string
---@nodiscard
---@protected
function PCM:__represent()
    return string.format(
        "PCM: %p [%d Hz, %d ch, %s, %.5f s]",
        self,
        self.sample_rate,
        self.channels,
        self.sample_format,
        self:getDuration()
    )
end

---@return string
---@nodiscard
---@protected
function PCM:__tostring()
    return self:__represent()
end

--- [SHARED AND MENU]
---
--- Get the sample rate, the number of frames per second.
---@return integer sample_rate The sample rate in Hz.
---@nodiscard
function PCM:getSampleRate()
    return self.sample_rate
end

--- [SHARED AND MENU]
---
--- Get the number of channels.
---@return integer channels
---@nodiscard
function PCM:getChannelCount()
    return self.channels
end

--- [SHARED AND MENU]
---
--- Get the sample format.
---@return dreamwork.std.audio.PCM.SampleFormat sample_format
---@nodiscard
function PCM:getSampleFormat()
    return self.sample_format
end

---@type table<dreamwork.std.audio.PCM.SampleFormat, integer>
local BYTES_PER_SAMPLE = {
    uint8 = 1,
    int16 = 2,
    int24 = 3,
    int32 = 4,
    float32 = 4,
}

--- [SHARED AND MENU]
---
--- Get the size of a single sample in bytes, as in `PCM:toBytes`.
---@return integer byte_count
---@nodiscard
function PCM:getBytesPerSample()
    return BYTES_PER_SAMPLE[self.sample_format]
end

--- [SHARED AND MENU]
---
--- Get the size of a single frame in bytes: one sample of every channel.
---@return integer byte_count
---@nodiscard
function PCM:getBytesPerFrame()
    return BYTES_PER_SAMPLE[self.sample_format] * self.channels
end

--- [SHARED AND MENU]
---
--- Get the total number of frames in the audio object, `std.len` returns the same.
---@return integer frame_count
---@nodiscard
function PCM:getFrameCount()
    return self.frame_count
end

--- [SHARED AND MENU]
---
--- Get the duration of the audio in seconds.
---@return number seconds
---@nodiscard
function PCM:getDuration()
    return self.frame_count / self.sample_rate
end

---@param pcm dreamwork.std.audio.PCM
---@param frame integer 1-based.
---@param channel integer 1-based.
---@param function_name string The public method to blame in errors.
---@return integer index 0-based position in `pcm.samples`.
local function resolve_index(pcm, frame, channel, function_name)
    if not std.isInteger(frame) then
        error(TypeError(2, frame, "integer", "frame", function_name), 3)
    end

    local frame_count = pcm.frame_count
    if frame < 1 or frame > frame_count then
        error(ValueError(frame, string.format("frame must be in range from 1 to %d", frame_count)), 3)
    end

    if not std.isInteger(channel) then
        error(TypeError(3, channel, "integer", "channel", function_name), 3)
    end

    local channels = pcm.channels
    if channel < 1 or channel > channels then
        error(ValueError(channel, string.format("channel must be in range from 1 to %d", channels)), 3)
    end

    return (frame - 1) * channels + (channel - 1)
end

--- [SHARED AND MENU]
---
--- Get a single sample from the audio object.
---
--- Throws `ValueError` if there is no such frame or channel.
---@param frame integer
---@param channel integer
---@return number value The value in the range of the sample format.
---@nodiscard
function PCM:getSample(frame, channel)
    return self.samples[resolve_index(self, frame, channel, "getSample")]
end

local math_floor = math.floor
local math_min, math_max = math.min, math.max

--- The lowest and the highest value of each format.
---@type table<dreamwork.std.audio.PCM.SampleFormat, number[]>
local RANGES = {
    uint8 = { 0, 255 },
    int16 = { -32768, 32767 },
    int24 = { -8388608, 8388607 },
    int32 = { -2147483648, 2147483647 },
    float32 = { -1.0, 1.0 },
}

---@type table<dreamwork.std.audio.PCM.SampleFormat, number>
local SILENCE_VALUE = {
    -- silence is on the middle of all format ranges
    uint8 = 128,
    int16 = 0,
    int24 = 0,
    int32 = 0,
    float32 = 0.0,
}

--- The distance from silence to the lowest value of each format.
---@type table<dreamwork.std.audio.PCM.SampleFormat, number>
local SCALES = {
    uint8 = 128,
    int16 = 32768,
    int24 = 8388608,
    int32 = 2147483648,
    float32 = 1.0,
}

--- Turns a Lua number into a value that can be stored in the given format:
--- integer formats are rounded to the nearest integer, then every format is clamped to its range.
---
--- `float32` values are also rounded to the nearest 32-bit float on the table backend,
--- a C array does the same by itself, so both backends store equal values.
---
---@param value number
---@param sample_format dreamwork.std.audio.PCM.SampleFormat
---@param level? integer The error level if the value is not a number, counted from this function.
---@return number
local function normalize(value, sample_format, level)
    if std.raw.type(value) ~= "number" or value ~= value then -- `value ~= value` is true only for NaN
        std.error("sample value must be a number", level)
    end

    if sample_format ~= "float32" then
        value = math.floor(value + 0.5)
    end

    local range = RANGES[sample_format]
    value = math.min(math.max(value, range[1]), range[2])

    if ffi == nil and sample_format == "float32" then
        return bytepack.readFloatLE(bytepack.writeFloatLE(value))
    end

    return value
end

--- [SHARED AND MENU]
---
--- Set a single sample of the audio object.
---
--- The value is rounded to the nearest integer (integer formats) and clamped to the range of the sample format,
--- `[-1, 1]` for `float32`.
---
--- Throws `ValueError` if there is no such frame or channel.
---@param frame integer
---@param channel integer
---@param value number The value in the range of the sample format, NaN is an error.
function PCM:setSample(frame, channel, value)
    self.samples[resolve_index(self, frame, channel, "setSample")] = normalize(value, self.sample_format, 3)
end

--- [SHARED AND MENU]
---
--- Get the samples of a single channel as a separate (deinterleaved) Lua table.
---
--- The table holds one sample per frame.
--- It is a new plain Lua table on every storage backend, changing it does not affect the audio object.
---@param channel integer
---@return number[] samples
---@nodiscard
function PCM:getChannel(channel)
    if not std.isInteger(channel) then
        error(TypeError(2, channel, "integer", "channel", "getChannel"), 2)
    end

    local channels = self.channels
    if not (channel >= 1 and channel <= channels) then
        error(ValueError(channel, string.format("channel must be in range from 1 to %d", channels)), 2)
    end

    local frame_count = self.frame_count
    local samples = self.samples
    local result = {}

    local index = channel - 1 -- 0-based position in the interleaved buffer
    for frame = 1, frame_count do
        result[frame] = samples[index]
        index = index + channels
    end

    return result
end

--- [SHARED AND MENU]
---
--- Replace the samples of a single channel with a separate (deinterleaved) Lua table;
--- the reverse of `PCM:getChannel`.
---
--- `samples` must have exactly one sample per frame.
--- Values are rounded and clamped the same way as in `PCM:setSample`.
---
--- Every value is checked before anything is written, so on error the audio object is left unchanged.
---@param channel integer
---@param samples number[] The new values of the channel, one per frame.
function PCM:setChannel(channel, samples)
    if not std.isInteger(channel) then
        error(TypeError(2, channel, "integer", "channel", "setChannel"), 2)
    end

    local channels = self.channels
    if not (channel >= 1 and channel <= channels) then
        error(ValueError(channel, string.format("channel must be in range from 1 to %d", channels)), 2)
    end

    if std.raw.type(samples) ~= "table" then
        error(TypeError(3, samples, "table", "samples", "setChannel"), 2)
    end

    local frame_count = self.frame_count
    if #samples ~= frame_count then
        error(
            ValueError(samples, string.format("samples must have exactly %d values, got %d", frame_count, #samples)),
            2
        )
    end

    local sample_format = self.sample_format

    -- first pass: validate and normalize, so a bad value can't leave the channel half-written
    local normalized = {}
    for frame = 1, frame_count do
        local value = samples[frame]
        if std.raw.type(value) ~= "number" or value ~= value then -- `value ~= value` is true only for NaN
            error(ValueError(samples, string.format("sample #%d must be a number, got %s", frame, tostring(value))), 2)
        end

        normalized[frame] = normalize(value, sample_format, 3)
    end

    -- second pass: write into the 0-based interleaved buffer
    local target = self.samples
    local index = channel - 1
    for frame = 1, frame_count do
        target[index] = normalized[frame]
        index = index + channels
    end
end

--- Checks the parameters and fills the missing ones with defaults.
---@param params? dreamwork.std.audio.PCM.Parameters
---@param level integer The error level that points at the user's code, counted from this function.
---@return integer sample_rate
---@return integer channels
---@return dreamwork.std.audio.PCM.SampleFormat sample_format
local function parse_params(params, level)
    if params == nil then
        return 48000, 1, "int16"
    end

    local sample_rate = params.sample_rate or 48000
    if not (std.isInteger(sample_rate) and sample_rate > 0) then
        std.error("parameter `sample_rate` must be a positive integer", level)
    end

    local channels = params.channels or 1
    if not (std.isInteger(channels) and channels > 0) then
        std.error("parameter `channels` must be a positive integer", level)
    end

    local sample_format = params.sample_format or "int16"
    if BYTES_PER_SAMPLE[sample_format] == nil then
        std.error(
            string.format(
                'parameter `sample_format` must be "uint8", "int16", "int24", "int32" or "float32"; got: "%s"',
                sample_format
            ),
            level
        )
    end

    return sample_rate, channels, sample_format
end

---@param params? dreamwork.std.audio.PCM.Parameters
---@protected
function PCM:__init(params)
    -- parse_params -> __init -> class.init -> class __call -> user
    self.sample_rate, self.channels, self.sample_format = parse_params(params, 5)
    self.frame_count = 0
end

--- Functions that turn the bytes of a single sample into its value.
---@type table<dreamwork.std.audio.PCM.SampleFormat, fun(...: integer): number>
local DECODERS = {
    uint8 = bytepack.readUInt8,
    int16 = bytepack.readInt16LE,
    int24 = bytepack.readInt24LE,
    int32 = bytepack.readInt32LE,
    float32 = bytepack.readFloatLE,
}

--- Functions that turn the value of a single sample into its bytes.
---@type table<dreamwork.std.audio.PCM.SampleFormat, fun(value: number): ...: integer>
local ENCODERS = {
    uint8 = bytepack.writeUInt8,
    int16 = bytepack.writeInt16LE,
    int24 = bytepack.writeInt24LE,
    int32 = bytepack.writeInt32LE,
    float32 = bytepack.writeFloatLE,
}

-- C arrays can be copied into a string as they are, if their memory layout is the same as the byte layout
local CAN_COPY_BUFFER = ffi ~= nil and ffi.string ~= nil and ffi.abi("le")

--- [SHARED AND MENU]
---
--- Get all samples as a byte string, in the sample format of the audio object.
---
--- The bytes are little-endian and interleaved, `frame_count * bytes_per_frame` bytes in total.
--- It is the reverse of `PCM.fromBytes`.
---@return string bytes
---@nodiscard
function PCM:toBytes()
    local sample_count = self.frame_count * self.channels
    if sample_count == 0 then
        return ""
    end

    local sample_format = self.sample_format
    local samples = self.samples

    -- `int24` is stored as `int32_t`, so it always has to be encoded
    if CAN_COPY_BUFFER and sample_format ~= "int24" then
        return ffi.string(samples, sample_count * BYTES_PER_SAMPLE[sample_format])
    end

    local encode = ENCODERS[sample_format]

    local parts = {}
    for i = 1, sample_count do
        parts[i] = string_char(encode(samples[i - 1]))
    end

    return table_concat(parts, "", 1, sample_count)
end

--- [SHARED AND MENU]
---
--- Write all samples into a `BinaryWriter` at its current position and move the cursor past them.
---
--- Writes the same bytes as `PCM:toBytes`, without the parameters or the number of frames.
--- It is the reverse of `PCM.fromReader`.
---@param writer dreamwork.std.BinaryWriter The writer, its cursor doesn't have to be aligned to a byte.
function PCM:toWriter(writer)
    if not std.isInstance(writer, std.BinaryWriter) then
        error(TypeError(2, writer, "BinaryWriter", "writer", "toWriter"), 2)
    end

    writer:write(self:toBytes())
end

--- [SHARED AND MENU]
---
--- Get all samples as an interleaved Lua table.
---
--- The table holds `frame_count * channels` samples: `[L1 R1 L2 R2 ...]` for 2 channels.
--- It is a new plain Lua table on every storage backend, changing it does not affect the audio object.
--- It is the reverse of `PCM.fromTable`.
---@return number[] samples
---@nodiscard
function PCM:toTable()
    local samples = self.samples
    local result = {}

    for i = 1, self.frame_count * self.channels do
        result[i] = samples[i - 1]
    end

    return result
end

--- Copies a range of frames into a new audio object with the same parameters.
---@param pcm dreamwork.std.audio.PCM
---@param start_frame integer
---@param frame_count integer
---@return dreamwork.std.audio.PCM
---@nodiscard
local function copy_frames(pcm, start_frame, frame_count)
    local channels = pcm.channels
    local sample_count = frame_count * channels
    local source = pcm.samples
    local target = new_buffer(sample_count, pcm.sample_format)

    local offset = (start_frame - 1) * channels
    for i = 0, sample_count - 1 do
        target[i] = source[offset + i]
    end

    local copy = class.new(PCM)
    copy.sample_rate, copy.channels, copy.sample_format = pcm.sample_rate, channels, pcm.sample_format
    copy.samples = target
    copy.frame_count = frame_count
    return copy
end

--- [SHARED AND MENU]
---
--- Create an independent copy of the audio object with the same parameters and samples.
---
--- Samples are copied as they are, without rounding or clamping. `std.copy` does the same.
---@return dreamwork.std.audio.PCM
---@nodiscard
function PCM:clone()
    return copy_frames(self, 1, self.frame_count)
end

--- [SHARED AND MENU]
---
--- Copy the frames from `start_frame` to `end_frame` into a new independent audio object with the same parameters.
---
--- Both frames are included.
--- Frames outside of the audio object and an `end_frame` before `start_frame` are errors.
---@param start_frame integer The first frame to copy.
---@param end_frame integer The last frame to copy.
---@return dreamwork.std.audio.PCM
---@nodiscard
function PCM:slice(start_frame, end_frame)
    if not std.isInteger(start_frame) then
        error(TypeError(2, start_frame, "integer", "start_frame", "slice"), 2)
    end

    local frame_count = self.frame_count
    if start_frame < 1 or start_frame > frame_count then
        error(ValueError(start_frame, string.format("start_frame must be in range from 1 to %d", frame_count)), 2)
    end

    if not std.isInteger(end_frame) then
        error(TypeError(3, end_frame, "integer", "end_frame", "slice"), 2)
    end

    if end_frame < start_frame or end_frame > frame_count then
        error(
            ValueError(end_frame, string.format("end_frame must be in range from %d to %d", start_frame, frame_count)),
            2
        )
    end

    return copy_frames(self, start_frame, end_frame - start_frame + 1)
end

---@return dreamwork.std.audio.PCM
---@nodiscard
---@protected
function PCM:__copy()
    return self:clone()
end

--- [SHARED AND MENU]
---
--- Add the frames of another audio object to the end of this one. `other` is not changed.
---
--- Sample rate, number of channels and sample format of both objects must be equal, nothing is converted.
---
--- The internal buffer grows with spare space, so it is cheap to append incoming chunks one by one (e.g. voice).
---@param other dreamwork.std.audio.PCM
function PCM:append(other)
    if not std.isInstance(other, PCMClass) then
        error(TypeError(2, other, "PCM", "other", "append"), 2)
    end

    local channels = self.channels
    local sample_format = self.sample_format

    if other.sample_rate ~= self.sample_rate then
        error(
            ValueError(
                other,
                string.format("sample rate must be %d Hz, got %d Hz", self.sample_rate, other.sample_rate)
            ),
            2
        )
    end

    if other.channels ~= channels then
        error(ValueError(other, string.format("number of channels must be %d, got %d", channels, other.channels)), 2)
    end

    if other.sample_format ~= sample_format then
        error(
            ValueError(other, string.format("sample format must be %s, got %s", sample_format, other.sample_format)),
            2
        )
    end

    -- `other` can be the same object, so its values are read before anything is changed
    local source = other.samples
    local source_count = other.frame_count * channels
    if source_count == 0 then
        return
    end

    local sample_count = self.frame_count * channels
    local new_count = sample_count + source_count
    local target = self.samples

    -- C arrays can't grow, so a bigger one is allocated; at least doubling it keeps such copies rare
    if target == nil or (ffi ~= nil and new_count > (self.capacity or sample_count)) then
        local capacity = math_max(new_count, sample_count * 2)
        local buffer = new_buffer(capacity, sample_format)

        for i = 0, sample_count - 1 do
            buffer[i] = target[i]
        end

        target = buffer
        self.samples = buffer
        self.capacity = capacity
    end

    for i = 0, source_count - 1 do
        target[sample_count + i] = source[i]
    end

    self.frame_count = self.frame_count + other.frame_count
end

--- [SHARED AND MENU]
---
--- Convert the samples to another sample format, returns a new audio object.
---
--- Integer formats are scaled by powers of two around silence: `int16` to `float32` divides by 32768,
--- `float32` to `int16` multiplies by 32768. Results are rounded to the nearest value and clamped
--- to the range of the new format, NaN becomes silence.
---
--- Converting to a wider integer format and back is lossless, same for `uint8`, `int16` and `int24`
--- to `float32` and back. If the format is already the same, the samples are copied as they are.
---@param sample_format dreamwork.std.audio.PCM.SampleFormat
---@return dreamwork.std.audio.PCM
---@nodiscard
function PCM:toFormat(sample_format)
    if std.raw.type(sample_format) ~= "string" then
        error(TypeError(2, sample_format, "string", "sample_format", "toFormat"), 2)
    end

    if BYTES_PER_SAMPLE[sample_format] == nil then
        error(ValueError(sample_format, 'sample_format must be "uint8", "int16", "int24", "int32" or "float32"'), 2)
    end

    local source_format = self.sample_format
    if source_format == sample_format then
        return self:clone()
    end

    local source = self.samples
    local sample_count = self.frame_count * self.channels
    local target = new_buffer(sample_count, sample_format)

    local factor = SCALES[sample_format] / SCALES[source_format]
    local source_offset = SILENCE_VALUE[source_format]
    local target_offset = SILENCE_VALUE[sample_format]

    for i = 0, sample_count - 1 do
        local value = source[i]
        if value ~= value then -- true only for NaN
            value = source_offset
        end

        target[i] = normalize((value - source_offset) * factor + target_offset, sample_format)
    end

    local pcm = class.new(PCM)
    pcm.sample_rate, pcm.channels, pcm.sample_format = self.sample_rate, self.channels, sample_format
    pcm.samples = target
    pcm.frame_count = self.frame_count
    return pcm
end

--- [SHARED AND MENU]
---
--- Convert mono audio to stereo, returns a new audio object with the samples duplicated into both channels.
---
--- Stereo audio is copied as it is, audio with more than 2 channels can't be converted.
---@return dreamwork.std.audio.PCM
---@nodiscard
function PCM:toStereo()
    local channels = self.channels
    if channels == 2 then
        return self:clone()
    elseif channels ~= 1 then
        error(ValueError(channels, "only mono and stereo audio can be converted to stereo"), 2)
    end

    local frame_count = self.frame_count
    local source = self.samples
    local target = new_buffer(frame_count * 2, self.sample_format)

    for frame = 0, frame_count - 1 do
        local value = source[frame]
        target[frame * 2] = value
        target[frame * 2 + 1] = value
    end

    local pcm = class.new(PCM)
    pcm.sample_rate, pcm.channels, pcm.sample_format = self.sample_rate, 2, self.sample_format
    pcm.samples = target
    pcm.frame_count = frame_count
    return pcm
end

--- [SHARED AND MENU]
---
--- Convert stereo audio to mono, returns a new audio object where each sample is the average of both channels.
---
--- Averages are rounded to the nearest value of the sample format, NaN becomes silence.
--- Mono audio is copied as it is, audio with more than 2 channels can't be converted.
---@return dreamwork.std.audio.PCM
---@nodiscard
function PCM:toMono()
    local channels = self.channels
    if channels == 1 then
        return self:clone()
    elseif channels ~= 2 then
        error(ValueError(channels, "only mono and stereo audio can be converted to mono"), 2)
    end

    local frame_count = self.frame_count
    local sample_format = self.sample_format
    local source = self.samples
    local target = new_buffer(frame_count, sample_format)

    -- an average can't be out of the range of its samples, so it is only rounded and never clamped
    if sample_format ~= "float32" then
        for frame = 0, frame_count - 1 do
            target[frame] = math_floor((source[frame * 2] + source[frame * 2 + 1]) / 2 + 0.5)
        end
    else
        for frame = 0, frame_count - 1 do
            local value = (source[frame * 2] + source[frame * 2 + 1]) / 2
            if value ~= value then -- true only for NaN
                value = 0
            elseif ffi == nil then
                -- a C array rounds to a 32-bit float by itself
                value = bytepack.readFloatLE(bytepack.writeFloatLE(value))
            end

            target[frame] = value
        end
    end

    local pcm = class.new(PCM)
    pcm.sample_rate, pcm.channels, pcm.sample_format = self.sample_rate, 1, sample_format
    pcm.samples = target
    pcm.frame_count = frame_count
    return pcm
end

--- [SHARED AND MENU]
---
--- Get the samples of a single channel as a byte string, in the sample format of the audio object.
---
--- The bytes are little-endian, one sample per frame, `frame_count * bytes_per_sample` bytes in total.
--- It is the deinterleaved counterpart of the raw bytes `PCM.fromBytes` takes, meant for consumers
--- that take each channel as its own buffer (e.g. Steam Audio).
---@param channel integer
---@return string bytes
---@nodiscard
function PCM:getChannelBytes(channel)
    local channels = self.channels
    if not (std.isInteger(channel) and channel >= 1 and channel <= channels) then
        std.error(string.format("channel must be an integer from 1 to %d, got %s", channels, tostring(channel)))
    end

    local frame_count = self.frame_count
    local samples = self.samples
    local encode = ENCODERS[self.sample_format]

    local parts = {}

    local index = channel - 1 -- 0-based position in the interleaved buffer
    for frame = 1, frame_count do
        parts[frame] = string_char(encode(samples[index]))
        index = index + channels
    end

    return table_concat(parts, "", 1, frame_count)
end

--- [SHARED AND MENU]
---
--- Replace the samples of a single channel with a byte string; the reverse of `PCM:getChannelBytes`.
---
--- `bytes` must be in the sample format of the audio object, little-endian, one sample per frame:
--- exactly `frame_count * bytes_per_sample` bytes. Like `PCM.fromBytes`, the decoded values are stored as they are.
---@param channel integer
---@param bytes string
function PCM:setChannelBytes(channel, bytes)
    local channels = self.channels
    if not (std.isInteger(channel) and channel >= 1 and channel <= channels) then
        std.error(string.format("channel must be an integer from 1 to %d, got %s", channels, tostring(channel)))
    end

    if std.raw.type(bytes) ~= "string" then
        std.error(string.format("bytes must be a string, got %s", std.raw.type(bytes)))
    end

    local frame_count = self.frame_count
    local bytes_per_sample = BYTES_PER_SAMPLE[self.sample_format]
    local expected = frame_count * bytes_per_sample

    if #bytes ~= expected then
        std.error(
            string.format(
                "bytes must be exactly %d bytes long (%d frames of %s), got %d",
                expected,
                frame_count,
                self.sample_format,
                #bytes
            )
        )
    end

    -- decoding can't fail once the length is right, so the buffer is written in one pass
    local target = self.samples
    local decode = DECODERS[self.sample_format]
    local string_byte = string.byte

    local index = channel - 1 -- 0-based position in the interleaved buffer
    local position = 1
    for _ = 1, frame_count do
        target[index] = decode(string_byte(bytes, position, position + bytes_per_sample - 1))
        index = index + channels
        position = position + bytes_per_sample
    end
end

--- [SHARED AND MENU]
---
--- Create a new audio object from a byte string; the reverse of `PCM:toBytes`.
---
--- Values are stored as they are, without clamping. The length must be a multiple of the frame size.
---@param bytes string Little-endian interleaved samples in the given sample format.
---@param params? dreamwork.std.audio.PCM.Parameters The sample rate, number of channels and sample format.
---@return dreamwork.std.audio.PCM pcm
---@nodiscard
function PCMClass.fromBytes(bytes, params)
    local pcm = class.new(PCM)
    pcm.sample_rate, pcm.channels, pcm.sample_format = parse_params(params, 3)

    local bytes_per_sample = BYTES_PER_SAMPLE[pcm.sample_format]
    local bytes_per_frame = bytes_per_sample * pcm.channels
    local byte_count = #bytes

    if byte_count % bytes_per_frame ~= 0 then
        std.error("byte length must be a multiple of frame size")
    end

    local sample_count = byte_count / bytes_per_sample
    local samples = new_buffer(sample_count, pcm.sample_format)
    local decode = DECODERS[pcm.sample_format]

    local position = 1
    for i = 0, sample_count - 1 do
        samples[i] = decode(string.byte(bytes, position, position + bytes_per_sample - 1))
        position = position + bytes_per_sample
    end

    pcm.samples = samples
    pcm.frame_count = byte_count / bytes_per_frame

    return pcm
end

--- [SHARED AND MENU]
---
--- Create a new audio object from the next frames of a `BinaryReader`.
---
--- Reads little-endian interleaved samples at the current position and moves the cursor past them.
--- The cursor is not moved on error. It is the reverse of `PCM:toWriter`.
---
--- Throws `EndOfFileError` if there are fewer frames left than `frame_count`.
---@param reader dreamwork.std.BinaryReader The reader, its cursor doesn't have to be aligned to a byte.
---@param frame_count? integer Number of frames to read. Defaults to all whole frames left.
---@param params? dreamwork.std.audio.PCM.Parameters The sample rate, number of channels and sample format.
---@return dreamwork.std.audio.PCM pcm
---@nodiscard
function PCMClass.fromReader(reader, frame_count, params)
    if not std.isInstance(reader, std.BinaryReader) then
        error(TypeError(1, reader, "BinaryReader", "reader", "fromReader"), 2)
    end

    local _, channels, sample_format = parse_params(params, 3)
    local bytes_per_frame = BYTES_PER_SAMPLE[sample_format] * channels
    local bytes_left = reader:remaining(true)

    if frame_count == nil then
        frame_count = math.floor(bytes_left / bytes_per_frame)
    elseif not std.isInteger(frame_count) then
        error(TypeError(2, frame_count, "integer", "frame_count", "fromReader"), 2)
    elseif frame_count < 0 then
        error(ValueError(frame_count, "frame_count must not be negative"), 2)
    end

    -- checked here and not in `reader:read`, so the error is blamed on the caller
    local byte_count = frame_count * bytes_per_frame
    if byte_count > bytes_left then
        error(EndOfFileError(reader:tell(true), byte_count), 2)
    end

    return PCMClass.fromBytes(reader:read(byte_count), params)
end

--- [SHARED AND MENU]
---
--- Create a new audio object from a table of numbers; the reverse of `PCM:toTable`.
---
--- Values are rounded and clamped the same way as in `PCM:setSample`.
--- The number of values must be a multiple of the number of channels. The table is copied.
---@param samples number[] Interleaved samples: `[L1 R1 L2 R2 ...]` for 2 channels.
---@param params? dreamwork.std.audio.PCM.Parameters The sample rate, number of channels and sample format.
---@return dreamwork.std.audio.PCM pcm
---@nodiscard
function PCMClass.fromTable(samples, params)
    local pcm = class.new(PCM)
    pcm.sample_rate, pcm.channels, pcm.sample_format = parse_params(params, 3)

    local sample_count = #samples

    if sample_count % pcm.channels ~= 0 then
        std.error("not enough samples to form full frames")
    end

    local range = RANGES[pcm.sample_format]
    local min, max = range[1], range[2]
    local is_integer_format = pcm.sample_format ~= "float32"

    pcm.samples = new_buffer(sample_count, pcm.sample_format)
    for i = 1, sample_count do
        local value = samples[i]
        if type(value) ~= "number" or value ~= value then -- `value ~= value` is true only for NaN
            std.error(string.format("sample #%d is not a number", i))
        end

        if is_integer_format then
            value = math.floor(value + 0.5)
        end

        -- pcm.samples[i - 1] = math.clamp(value, min, max)
        pcm.samples[i - 1] = normalize(value, pcm.sample_format)
    end
    pcm.frame_count = sample_count / pcm.channels

    return pcm
end

--- [SHARED AND MENU]
---
--- Create a silent audio object with a length defined in frames.
---@param frames integer The number of frames, 0 creates an empty object.
---@param params? dreamwork.std.audio.PCM.Parameters The sample rate, number of channels and sample format.
---@return dreamwork.std.audio.PCM pcm
---@nodiscard
function PCMClass.silenceFrames(frames, params)
    if not (std.isInteger(frames) and frames >= 0) then
        std.error("frames must be a non-negative integer")
    end

    local pcm = class.new(PCM)
    pcm.sample_rate, pcm.channels, pcm.sample_format = parse_params(params, 3)

    local sample_num = frames * pcm.channels
    local silence_value = SILENCE_VALUE[pcm.sample_format]

    pcm.samples = new_buffer(sample_num, pcm.sample_format)
    for i = 0, sample_num - 1 do
        pcm.samples[i] = silence_value
    end

    pcm.frame_count = frames
    return pcm
end

--- [SHARED AND MENU]
---
--- Create a silent audio object with a length defined in seconds, rounded to the nearest frame.
---@param seconds number The duration, must not be negative.
---@param params? dreamwork.std.audio.PCM.Parameters The sample rate, number of channels and sample format.
---@return dreamwork.std.audio.PCM pcm
---@nodiscard
function PCMClass.silenceSecs(seconds, params)
    local sample_rate = parse_params(params, 3)
    return PCMClass.silenceFrames(math.floor(seconds * sample_rate + 0.5), params)
end
