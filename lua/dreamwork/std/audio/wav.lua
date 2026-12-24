local std = dreamwork.std

local pack = std.pack
local readUInt16LE, readUInt32LE = pack.readUInt16LE, pack.readUInt32LE
local writeUInt16LE, writeUInt32LE = pack.writeUInt16LE, pack.writeUInt32LE

local string = std.string
local string_sub = string.sub
local string_format = string.format

local error = std.error
local TypeError = std.TypeError
local DecodeError = std.DecodeError
local EncodeError = std.EncodeError

---@class dreamwork.std.audio
local audio = std.audio

local PCM = audio.PCM

--- [SHARED AND MENU]
---
--- The codec of WAV (RIFF) files with uncompressed samples. Currently in proof-of-concept state.
---
--- Every sample format of `PCM` is supported, samples are stored without any conversion.
--- Compressed files (ADPCM, A-law, ...) are not supported.
---
--- ```lua
--- local pcm = std.audio.wav.decode( bytes )
--- local bytes = std.audio.wav.encode( pcm )
--- ```
---
---@class dreamwork.std.audio.wav : dreamwork.std.audio.Codec
local wav = {}
audio.wav = wav

local FORMAT_INTEGER = 0x0001
local FORMAT_FLOAT = 0x0003
local FORMAT_EXTENSIBLE = 0xFFFE

--- The end of the sub-format identifier in extensible headers, its first 2 bytes are the real format.
local SUBFORMAT_SUFFIX = "\0\0\0\0\16\0\128\0\0\170\0\56\155\113"

--- The sample formats by the format and the number of bits in the file.
---@type table<integer, table<integer, dreamwork.std.audio.PCM.SampleFormat>>
local SAMPLE_FORMATS = {
    [FORMAT_INTEGER] = { [8] = "uint8", [16] = "int16", [24] = "int24", [32] = "int32" },
    [FORMAT_FLOAT] = { [32] = "float32" },
}

local MAX_UINT16 = 0xFFFF
local MAX_UINT32 = 0xFFFFFFFF

--- Reads the `fmt ` chunk, errors are blamed on the caller of `wav.decode`.
---@param bytes string
---@param position integer The position of the first byte of the chunk data.
---@param size integer The size of the chunk data.
---@return dreamwork.std.audio.PCM.Parameters params
---@return integer bytes_per_frame
local function read_format(bytes, position, size)
    if size < 16 then
        error(
            DecodeError(string_format("format chunk is too short, expected at least 16 bytes, got %d", size), position),
            3
        )
    end

    local format = readUInt16LE(bytes, position)
    local channels = readUInt16LE(bytes, position + 2)
    local sample_rate = readUInt32LE(bytes, position + 4)
    local bytes_per_frame = readUInt16LE(bytes, position + 12)
    local bits = readUInt16LE(bytes, position + 14)

    if format == FORMAT_EXTENSIBLE then
        if size < 40 then
            error(
                DecodeError(
                    string_format("extensible format chunk is too short, expected 40 bytes, got %d", size),
                    position
                ),
                3
            )
        end

        if string_sub(bytes, position + 26, position + 39) ~= SUBFORMAT_SUFFIX then
            error(DecodeError("unknown extensible sub-format", position + 24), 3)
        end

        format = readUInt16LE(bytes, position + 24)
    end

    if channels == 0 then
        error(DecodeError("number of channels must not be 0", position + 2), 3)
    end

    if sample_rate == 0 then
        error(DecodeError("sample rate must not be 0", position + 4), 3)
    end

    local formats = SAMPLE_FORMATS[format]
    local sample_format = formats ~= nil and formats[bits] or nil
    if sample_format == nil then
        error(
            DecodeError(string_format("unsupported format 0x%04X with %d bits per sample", format, bits), position),
            3
        )
    end

    if bytes_per_frame ~= channels * bits / 8 then
        error(
            DecodeError(
                string_format("frame size must be %d bytes, got %d", channels * bits / 8, bytes_per_frame),
                position + 12
            ),
            3
        )
    end

    return { sample_rate = sample_rate, channels = channels, sample_format = sample_format }, bytes_per_frame
end

--- [SHARED AND MENU]
---
--- Decodes a WAV file. Chunks other than the format and the samples (titles, cue points, ...) are skipped.
---
--- Throws `DecodeError` if the file is malformed, cut off or has an unsupported format.
---@param bytes string The content of the file.
---@return dreamwork.std.audio.PCM pcm
---@nodiscard
function wav.decode(bytes)
    if std.raw.type(bytes) ~= "string" then
        error(TypeError(1, bytes, "string", "bytes", "decode"), 2)
    end

    if string_sub(bytes, 1, 4) ~= "RIFF" or string_sub(bytes, 9, 12) ~= "WAVE" then
        error(DecodeError("invalid WAV signature", 1), 2)
    end

    local length = #bytes

    ---@type dreamwork.std.audio.PCM.Parameters | nil
    local params
    local bytes_per_frame = 0

    -- the size in the RIFF header is often wrong, so only the sizes of chunks are used
    local position = 13
    while position + 7 <= length do
        local name = string_sub(bytes, position, position + 3)
        local size = readUInt32LE(bytes, position + 4)
        local start = position + 8

        if size > length - start + 1 then
            error(
                DecodeError(
                    string_format("chunk '%s' is cut off, expected %.0f bytes, got %d", name, size, length - start + 1),
                    position
                ),
                2
            )
        end

        if name == "fmt " then
            params, bytes_per_frame = read_format(bytes, start, size)
        elseif name == "data" then
            if params == nil then
                error(DecodeError("samples are placed before the format", position), 2)
            end

            if size % bytes_per_frame ~= 0 then
                error(
                    DecodeError(
                        string_format("size of samples must be a multiple of %d bytes, got %d", bytes_per_frame, size),
                        position + 4
                    ),
                    2
                )
            end

            return PCM.fromBytes(string_sub(bytes, start, start + size - 1), params)
        end

        -- chunks of odd size are followed by a padding byte
        position = start + size + size % 2
    end

    error(DecodeError(params == nil and "format chunk is missing" or "samples are missing", length + 1), 2)
end

--- [SHARED AND MENU]
---
--- Encodes audio into a WAV file, samples are written in the sample format of the audio object.
---
--- Throws `EncodeError` if the audio does not fit into a WAV file, the limit is 4 GiB.
---@param pcm dreamwork.std.audio.PCM
---@return string bytes The content of the file.
---@nodiscard
function wav.encode(pcm)
    if not std.isInstance(pcm, PCM) then
        error(TypeError(1, pcm, "PCM", "pcm", "encode"), 2)
    end

    local channels = pcm:getChannelCount()
    local sample_rate = pcm:getSampleRate()
    local bytes_per_frame = pcm:getBytesPerFrame()
    local is_float = pcm:getSampleFormat() == "float32"

    if bytes_per_frame > MAX_UINT16 then
        error(EncodeError(string_format("too many channels for a WAV file: %d", channels), pcm), 2)
    end

    if sample_rate * bytes_per_frame > MAX_UINT32 then
        error(EncodeError(string_format("sample rate is too high for a WAV file: %.0f Hz", sample_rate), pcm), 2)
    end

    local format = writeUInt16LE(is_float and FORMAT_FLOAT or FORMAT_INTEGER)
        .. writeUInt16LE(channels)
        .. writeUInt32LE(sample_rate)
        .. writeUInt32LE(sample_rate * bytes_per_frame)
        .. writeUInt16LE(bytes_per_frame)
        .. writeUInt16LE(pcm:getBytesPerSample() * 8)

    local frame_count = pcm:getFrameCount()
    local data_size = frame_count * bytes_per_frame
    local padding = data_size % 2 == 0 and "" or "\0"

    -- any format other than integers must have the size of extra parameters and the `fact` chunk
    local fact = ""
    if is_float then
        format = format .. "\0\0"
        fact = "fact" .. writeUInt32LE(4) .. writeUInt32LE(frame_count)
    end

    -- "WAVE", the headers of `fmt ` and `data`, then the content
    local file_size = 4 + 8 + #format + #fact + 8 + data_size + #padding
    if file_size > MAX_UINT32 then
        error(EncodeError("audio is too long for a WAV file", pcm), 2)
    end

    return "RIFF"
        .. writeUInt32LE(file_size)
        .. "WAVEfmt "
        .. writeUInt32LE(#format)
        .. format
        .. fact
        .. "data"
        .. writeUInt32LE(data_size)
        .. pcm:toBytes()
        .. padding
end
