

local moonbase_file_root = "Moonbase_TTS/"
local moonbase_text_output_path = moonbase_file_root.."message.txt"
local moonbase_audio_input_path = moonbase_file_root.."output.ogg"

if host:isHost() then file:mkdirs(moonbase_file_root) end


---@alias MB_Bytes integer[]    -- must be below 255
---@alias MB_ByteString string

---@class MB_MessagePacket
---@field message_id integer
---@field message_packet_index integer
---@field message_packet_count integer
---@field message_packet_data MB_ByteString

local pings_per_second = 3 --6
local data_bytes_per_second = 400

-- In bytes. (-2 because storing data as a string adds 2 bytes to encode the string's length)
local max_packet_data_length = math.floor(data_bytes_per_second / pings_per_second) - 2
-- How long the ping system should try to wait before sending another packet.
-- (Tick event adds 50ms (1/20th of a second) of possible drift to account for.)
local target_milliseconds_between_packets = math.ceil(1000 / pings_per_second)


---@param message string
---@return string
local function forward_chat_message_to_file(message)
    if host:isHost() then
        file:writeString(moonbase_text_output_path, message, "ascii")   -- Setting it to Ascii purges unicode characters
    end
    return message
end



-- Audio to packets --------------------------------------------------------------------------------------

---@param bytes MB_Bytes
---@return MB_ByteString
local function byte_list_to_string(bytes)
    local data_string = string.char(table.unpack(bytes))
    return data_string
end


local next_message_id = 1

---@param path string
local function import_audio_file_and_dispatch_to_ping_system(path)
    local file_read_stream = file:openReadStream(moonbase_audio_input_path)

    local this_message_id = next_message_id
    next_message_id = next_message_id + 1

    -- copy data into our own spot
    local packet_data_strings = {}  ---@type MB_ByteString[]
    local current_data_list = {} ---@type MB_Bytes

    while file_read_stream:available() > 0 do
        table.insert(current_data_list, file_read_stream:read())
        if #current_data_list >= max_packet_data_length then
            table.insert(packet_data_strings, byte_list_to_string(current_data_list))
            current_data_list = {}
        end
    end
    if #current_data_list > 0 then
        table.insert(packet_data_strings, byte_list_to_string(current_data_list))
        current_data_list = {}
    end

    file_read_stream:close()

    printTable(packet_data_strings)
end



local function look_for_audio_files()
    if not host:isHost() then return end

    if file:exists(moonbase_audio_input_path) then
        import_audio_file_and_dispatch_to_ping_system(moonbase_audio_input_path)

        -- delete the file so we don't try to double-send
        -- file:delete(moonbase_audio_input_path)
        events.TICK:remove(look_for_audio_files)    -- TODO: Instead of deleting the file during dev, we'll just kill the loop
    end
end


local tts_toggle_action = action_wheel:newAction()
    :setTitle("Enable TTS")
    :setToggleTitle("Disable TTS")
    :setItem("minecraft:sculk_shrieker")
    :onToggle(function()
        print("Starting TTS listeners")
        events.CHAT_SEND_MESSAGE:register(forward_chat_message_to_file)
        events.TICK:register(look_for_audio_files)
    end)
    :onUntoggle(function (state, self)
        print("Stopping TTS")
        events.CHAT_SEND_MESSAGE:remove(forward_chat_message_to_file)
        events.TICK:remove(look_for_audio_files)
    end)





-- debug: auto start TTS
tts_toggle_action:setToggled(true)
tts_toggle_action.toggle()

return tts_toggle_action
