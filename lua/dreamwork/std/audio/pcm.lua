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

    --- TODO: add value validation
    local sample_rate = params.sample_rate or 48000
    local channels = params.channels or 1
    local sample_format = params.sample_format or "int16"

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

-- local test = PCMClass.fromTable({ 0, 0, 1200, -1200 }, { channels = 2 })
-- std.print(test)
