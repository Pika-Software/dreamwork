---@meta dreamwork.std.audio

---@alias dreamwork.std.audio.PCM.SampleFormat "uint8"|"int16"|"int24"|"int32"|"float32"
---@alias dreamwork.std.audio.PCM.Buffer number[] | ffi.cdata*

---@class dreamwork.std.audio.PCM.Parameters
---@field sample_rate? integer Sample rate in Hz. Defaults to 48000Hz.
---@field channels? integer Number of channels. Defaults to 1 (mono.)
---@field sample_format? dreamwork.std.audio.PCM.SampleFormat Sample format. Defaults to int16.
