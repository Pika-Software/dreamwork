---@meta dreamwork.std.audio

--- How a single sample is stored: unsigned 8-bit, signed 16, 24 and 32-bit integers or 32-bit floats.
---@alias dreamwork.std.audio.PCM.SampleFormat "uint8"|"int16"|"int24"|"int32"|"float32"

--- The internal 0-indexed storage of samples: a plain table or a C array if FFI is available.
---@alias dreamwork.std.audio.PCM.Buffer number[] | ffi.cdata*

--- The parameters of a new audio object, missing ones get their defaults.
---@class dreamwork.std.audio.PCM.Parameters
---@field sample_rate? integer Sample rate in Hz. Defaults to 48000 Hz.
---@field channels? integer Number of channels. Defaults to 1 (mono).
---@field sample_format? dreamwork.std.audio.PCM.SampleFormat Sample format. Defaults to int16.

--- The interface of audio codecs. A codec keeps no state between calls.
---
--- Both functions throw `TypeError` if an argument has a wrong type, errors are blamed on the caller.
---@class dreamwork.std.audio.Codec
--- Decodes a complete file into a new audio object, with the sample rate and the number of channels of the file
--- and the closest sample format.
---
--- Throws `DecodeError` if the data is malformed or not supported.
---@field decode fun( bytes: string ): dreamwork.std.audio.PCM
--- Encodes the audio object into a complete file. The audio object is not changed.
---
--- Audio is never converted silently: `EncodeError` is thrown if its sample rate, number of channels
--- or sample format can't be stored, use `PCM:toFormat`, `PCM:toMono` or `PCM:toStereo` first.
---@field encode fun( pcm: dreamwork.std.audio.PCM, options: table? ): string
