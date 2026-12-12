---@class dreamwork.std
local std = dreamwork.std

local class = std.class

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
---@overload fun(params?: dreamwork.std.audio.PCM.Parameters): dreamwork.std.audio.PCM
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

---@param data number[]
---@param params? dreamwork.std.audio.PCM.Parameters
function PCMClass.fromTable(data, params)
    local pcm = PCMClass(params)

    pcm.samples = std.table.copy(data)
    -- TODO: validate whole table
    pcm.frame_count = #pcm.samples / pcm.channels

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

--- Create a silent audio object with a length defined in seconds.
---@param seconds number
---@param params? dreamwork.std.audio.PCM.Parameters
function PCMClass.silenceSecs(seconds, params)
    local pcm = PCMClass(params)

    local sample_num = seconds * pcm.sample_rate * pcm.channels
    local silence_value = SILENCE_VALUE[pcm.sample_format]

    pcm.samples = {}
    for i = 1, sample_num do
        pcm.samples[#pcm.samples + 1] = silence_value
    end

    pcm.frame_count = #pcm.samples / pcm.channels
    return pcm
end

--- Create a silent audio object with a length defined in frames.
---@param frames integer
---@param params? dreamwork.std.audio.PCM.Parameters
function PCMClass.silenceFrames(frames, params)
    local pcm = PCMClass(params)

    local sample_num = frames * pcm.channels
    local silence_value = SILENCE_VALUE[pcm.sample_format]

    pcm.samples = {}
    for i = 1, sample_num do
        pcm.samples[#pcm.samples + 1] = silence_value
    end

    pcm.frame_count = #pcm.samples / pcm.channels
    return pcm
end

-- local test = PCMClass.silenceFrames(5000, { channels = 2, sample_format = "uint8" })
-- std.print(test)
-- std.printf("duration: %.4fs, expected: 5s", test:getDuration())
-- std.printf("frame num: %d", test:getFrameCount())
-- std.printf("total size: %d bytes", test:getBytesPerFrame() * test:getFrameCount())

local test = PCMClass.silenceSecs(5, { channels = 2, sample_format = "uint8" })
std.print(test)
std.printf("duration: %.4fs, expected: 5s", test:getDuration())
std.printf("frame num: %d", test:getFrameCount())
std.printf("total size: %d bytes", test:getBytesPerFrame() * test:getFrameCount())
