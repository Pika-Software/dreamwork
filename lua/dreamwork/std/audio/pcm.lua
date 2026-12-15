---@class dreamwork.std
local std = dreamwork.std

local class = std.class
local bytepack = std.bytepack
local string = std.string
local math = std.math
local ffi = std.ffi

---@class dreamwork.std.audio
local audio = {}
std.audio = audio

--- [SHARED AND MENU]
---
--- A single intermediate format for audio. TODO: expand the docs.
---
---@class dreamwork.std.audio.PCM : dreamwork.std.Object
---@field __class dreamwork.std.audio.PCMClass
---@field protected samples dreamwork.std.audio.PCM.Buffer Samples stored as numbers interleaved per channel. ([L R L R ...] for channels=2)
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
local PCMClass = class.create(PCM)
audio.PCM = PCMClass

---@return integer frames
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

function PCM:getSampleRate()
    return self.sample_rate
end

function PCM:getChannelCount()
    return self.channels
end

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

function PCM:getBytesPerSample()
    return BYTES_PER_SAMPLE[self.sample_format]
end

function PCM:getBytesPerFrame()
    return BYTES_PER_SAMPLE[self.sample_format] * self.channels
end

function PCM:getFrameCount()
    return self.frame_count
end

---@return number
function PCM:getDuration()
    return self.frame_count / self.sample_rate
end

---@param params? dreamwork.std.audio.PCM.Parameters
local function parse_params(params)
    if params == nil then
        return 48000, 1, "int16"
    end

    local sample_rate = params.sample_rate or 48000
    if not (sample_rate % 1 == 0 and sample_rate > 0) then
        std.error("parameter `sample_rate` must be a positive integer")
    end

    local channels = params.channels or 1
    if not (channels % 1 == 0 and channels > 0) then
        std.error("parameter `channels` must be a positive integer")
    end

    local sample_format = params.sample_format or "int16"
    if BYTES_PER_SAMPLE[sample_format] == nil then
        std.error(
            string.format(
                'parameter `sample_format` must be "uint8", "int16", "int24", "int32" or "float32"; got: "%s"',
                sample_format
            )
        )
    end

    return sample_rate, channels, sample_format
end

---@param params? dreamwork.std.audio.PCM.Parameters
---@protected
function PCM:__init(params)
    self.sample_rate, self.channels, self.sample_format = parse_params(params)
    self.frame_count = 0
end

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

---@type table<dreamwork.std.audio.PCM.SampleFormat, fun(...: integer): number>
local DECODERS = {
    uint8 = bytepack.readUInt8,
    int16 = bytepack.readInt16LE,
    int24 = bytepack.readInt24LE,
    int32 = bytepack.readInt32LE,
    float32 = bytepack.readFloatLE,
}

--- [SHARED AND MENU]
---
--- Create a new audio object from a sequence of bytes.
---@param bytes string
---@param params dreamwork.std.audio.PCM.Parameters
---@return dreamwork.std.audio.PCM
function PCMClass.fromBytes(bytes, params)
    local pcm = PCMClass(params)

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

---@type table<dreamwork.std.audio.PCM.SampleFormat, number[]>
local RANGES = {
    uint8 = { 0, 255 },
    int16 = { -32768, 32767 },
    int24 = { -8388608, 8388607 },
    int32 = { -2147483648, 2147483647 },
    float32 = { -1.0, 1.0 },
}

--- [SHARED AND MENU]
---
--- Create a new audio object from a table of numbers. Values outside of type range are clamped.
---@param samples number[]
---@param params? dreamwork.std.audio.PCM.Parameters
---@return dreamwork.std.audio.PCM
function PCMClass.fromTable(samples, params)
    local pcm = PCMClass(params)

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

        pcm.samples[i - 1] = math.clamp(value, min, max)
    end
    pcm.frame_count = sample_count / pcm.channels

    return pcm
end

---@type table<dreamwork.std.audio.PCM.SampleFormat, number>
local SILENCE_VALUE = {
    -- silence is on the middle of all format ranges
    uint8 = 128,
    int16 = 0,
    int24 = 0,
    int32 = 0,
    float32 = 0.0,
}

--- [SHARED AND MENU]
---
--- Create a silent audio object with a length defined in frames.
---@param frames integer
---@param params? dreamwork.std.audio.PCM.Parameters
---@return dreamwork.std.audio.PCM
function PCMClass.silenceFrames(frames, params)
    if not (std.isInteger(frames) and frames >= 0) then
        std.error("frames must be a non-negative integer")
    end

    local pcm = PCMClass(params)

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
--- Create a silent audio object with a length defined in seconds.
---@param seconds number
---@param params? dreamwork.std.audio.PCM.Parameters
---@return dreamwork.std.audio.PCM
function PCMClass.silenceSecs(seconds, params)
    local sample_rate = (params and params.sample_rate) or 48000
    return PCMClass.silenceFrames(math.floor(seconds * sample_rate + 0.5), params)
end

-- local test = PCMClass.silenceFrames(32, { channels = 2, sample_format = "float32" })
-- std.print(test)
-- std.printf("duration: %.4fs", test:getDuration())
-- std.printf("frame num: %d", test:getFrameCount())
-- std.printf("total size: %d bytes", test:getBytesPerFrame() * test:getFrameCount())
