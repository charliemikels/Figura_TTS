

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

---@class MB_Message
---@field id integer
---@field packets MB_MessagePacket[]
---@field original_text string?
---@field total_packets_collected integer?   -- used on receiving side
---@field already_played boolean

local pings_per_second = 2 --6
local data_bytes_per_second = 700

-- In bytes. (-2 because storing data as a string adds 2 bytes to encode the string's length)
local max_packet_data_length = math.floor(data_bytes_per_second / pings_per_second) - 2
-- How long the ping system should try to wait before sending another packet.
-- (Tick event adds 50ms (1/20th of a second) of possible drift to account for.)
local target_milliseconds_between_packets = math.ceil(1000 / pings_per_second)


-- Audio Build loop --------------------------------------------------------------------------------------------------

---@param message MB_Message
local function build_and_play_complete_message(message)
    if not player:isLoaded() then
        -- Host entity isn't even loaded. Let's scrap this message.
        message.already_played = true
        return
    end


    local sound_id = "tts_message_"..tostring(message.id)
    while sounds:isPresent(sound_id) do sound_id = sound_id .. "+" end  -- on the rare chance that we reuse a sound ID, this should catch it.

    local all_data_bytes = {}
    local packet_index = 1
    local function message_builder_loop()

        if packet_index > #message.packets then -- we processed the last packet last tick. Let's shut send the sound and clean up the loop.
            local pcall_success, pcall_return = pcall(sounds.newSound, sounds, sound_id, all_data_bytes)

            if pcall_success then
                if player:isLoaded() then
                    sounds[sound_id]
                        :setPos(player:getPos() + vec(0, 1, 0))
                        :setSubtitle(player:getName().." talks")
                        :play()
                    host:writeToLog("playing "..sound_id)
                    if host:isHost() then host:actionbar("playing "..sound_id) end
                end
            else
                if host:isHost() then
                    print("pcall(sounds.newSound …) failed \n"..pcall_return)
                end
            end

            events.TICK:remove(message_builder_loop)
            return
        end


        -- get next packet's data

        if host:isHost() then host:actionbar("Building sound "..message.id.." ("..packet_index.."/"..#message.packets..")") end
        local packet_bytes = table.pack(string.byte(message.packets[packet_index].message_packet_data, 1, -1))
        packet_bytes.n = nil
        for _, byte in ipairs(packet_bytes) do
            table.insert(all_data_bytes, byte)
        end

        packet_index = packet_index +1
    end

    events.TICK:register(message_builder_loop)

    -- message.already_played is used by the ping receiver to know if it needs to send the message to build_and_play_complete_message
    -- It is already here, so even though it hasn't literally played yet, set it to true so that it doesn't double-queue it.
    message.already_played = true
end


-- Ping receiving logic -----------------------------------------------------------------------------------------------

local incoming_messages = {}   ---@type MB_Message[]

---@param message_id integer
---@param packet_index integer
---@param total_num_packets integer
---@param data_string MB_ByteString
local function load_tts_data(message_id, packet_index, total_num_packets, data_string)
    -- print("received ", message_id, packet_index, total_num_packets, data_string)
    if not incoming_messages[message_id] then
        incoming_messages[message_id] = {
            id = message_id,
            packets = {},
            total_packets_collected = 0,
            already_played = false
        }
    end

    if not incoming_messages[message_id].packets[packet_index] then
        -- add packet (and avoid repeats)
        incoming_messages[message_id].packets[packet_index] = {
            message_id = message_id,
            message_packet_index = packet_index,
            message_packet_count = total_num_packets,
            message_packet_data = data_string
        }

        incoming_messages[message_id].total_packets_collected = incoming_messages[message_id].total_packets_collected + 1


        if incoming_messages[message_id].total_packets_collected == total_num_packets and not incoming_messages[message_id].already_played then

            -- we've received every packet. reassemble and play the audio.
            build_and_play_complete_message(incoming_messages[message_id])

        end
    end
end


-- Ping function ------------------------------------------------------------------------------------------------------

---@param message_id integer
---@param packet_index integer
---@param total_num_packets integer
---@param data_string MB_ByteString
function pings.load_tts_data(message_id, packet_index, total_num_packets, data_string)
    load_tts_data(message_id, packet_index, total_num_packets, data_string)
end


-- Ping sending event loop --------------------------------------------------------------------------------------------

local ping_loop_is_running = false

local outbound_message_queue = {}               ---@type MB_Message[]
local previous_message = nil                    ---@type MB_Message?
local current_message = nil                     ---@type MB_Message?
local current_message_next_packet_index = 1     ---@type integer

local time_since_last_ping = client.getSystemTime()

local backtrack_amount = 3
local time_of_last_backtrack = 0
---@type Event.OnPlaySound.func
local function dropped_ping_detector_and_backtracker(sound_id, pos, volume, pitch, loop, category, path)
    if sound_id == "minecraft:ui.toast.in" then
        -- ok, that was probably a dropped ping.

        time_since_last_ping = client:getSystemTime()   -- reset time in case we are too far ahead.

        if time_of_last_backtrack + (target_milliseconds_between_packets / 2) > client:getSystemTime() then
            -- it's way too soon since the last back track. No way. ignore this one.
            host:writeToLog("Ignoring backtrack signal. last one was only "..(client:getSystemTime() - time_of_last_backtrack).."ms ago.")
            return
        end
        time_of_last_backtrack = client:getSystemTime()

        host:writeToLog("backtracking from "..current_message_next_packet_index.." to "..(current_message_next_packet_index - backtrack_amount))

        -- backtrack the current message
        current_message_next_packet_index = current_message_next_packet_index - backtrack_amount


        if current_message_next_packet_index < 1 then
            -- we backtracked too far. Can we look to a previous message?
            host:writeToLog("  index too low: "..current_message_next_packet_index)
            -- print("  ", previous_message)

            if previous_message then
                table.insert(outbound_message_queue, 1, current_message)
                current_message = previous_message
                previous_message = nil

                local remaining_backtrack = current_message_next_packet_index * -1
                current_message_next_packet_index = #current_message.packets - remaining_backtrack
                host:writeToLog("  wrapping to "..current_message_next_packet_index.." (out of "..#current_message.packets..")")
            end

            -- regardless, let's make sure we stay in range
            if current_message_next_packet_index < 1 then
                host:writeToLog(" clamping to 1")
                current_message_next_packet_index = 1
            end
        end

        host:actionbar("Backtracking → ".. current_message.id .." ("..current_message_next_packet_index.."/"..#current_message.packets..")")
    end
end


local function ping_loop()
    if time_since_last_ping + target_milliseconds_between_packets < client.getSystemTime() then
        -- it's time to send a new ping

        if not current_message then
            if #outbound_message_queue == 0 then
                -- all messages sent.

                -- Let's do a short delay before cleaning up, just in case the "dropped ping" detection fires late
                if time_since_last_ping + (6*target_milliseconds_between_packets) < client.getSystemTime() then
                    -- it's been long enough, let's clean up

                    ping_loop_is_running = false
                    if host:isHost() then host:actionbar("All TTS messages sent.") end
                    events.TICK:remove(ping_loop)
                    events.ON_PLAY_SOUND:remove(dropped_ping_detector_and_backtracker)
                    return
                end
                return
            end

            -- do not update previous_message, it was set at the end of the last update in the last iteration, and
            current_message = table.remove(outbound_message_queue, 1)
            current_message_next_packet_index = 1
            -- print("Pinging new message: ", current_message)
        end

        local packet = current_message.packets[current_message_next_packet_index]

        -- pcall(function() print("ping", packet) end)
        -- print("ping", packet)    -- rare VM error when printing binary data??

        host:writeToLog("Pinging MB_TTS Message ".. packet.message_id .." ("..packet.message_packet_index.."/"..packet.message_packet_count..")")

        pings.load_tts_data(
            packet.message_id,
            packet.message_packet_index,
            packet.message_packet_count,
            packet.message_packet_data
        )

        if host:isHost() then
            host:actionbar("MB_TTS Message ".. packet.message_id .." ("..packet.message_packet_index.."/"..packet.message_packet_count..")")
        end

        -- Unlike the midi player, we're not buffering anything. We don't need to worry about drift.
        time_since_last_ping = client.getSystemTime()


        current_message_next_packet_index = current_message_next_packet_index + 1
        if not current_message.packets[current_message_next_packet_index] then
            -- this was the last ping. Reset and send the text message

            if current_message.original_text and not current_message.already_played then
                current_message.already_played = true
                host:sendChatMessage(current_message.original_text)
            end

            current_message_next_packet_index = 1
            previous_message = current_message
            current_message = nil
        end
    end
end


-- Audio to packets ---------------------------------------------------------------------------------------------------

---@param bytes MB_Bytes
---@return MB_ByteString
local function byte_list_to_string(bytes)
    local data_string = string.char(table.unpack(bytes))
    return data_string
end

local last_sent_chat_text = nil ---@type string?
local next_message_id = 1       ---@type integer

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

    local new_message = {   ---@type MB_Message
        id = this_message_id,
        packets = {},
        original_text = last_sent_chat_text,
        already_played = false
    }
    last_sent_chat_text = nil
    for data_index, data_string in ipairs(packet_data_strings) do
        local packet = {    ---@type MB_MessagePacket
            message_id = this_message_id,
            message_packet_index = data_index,
            message_packet_count = #packet_data_strings,
            message_packet_data = data_string
        }
        table.insert(new_message.packets, packet)
    end

    table.insert(outbound_message_queue, new_message)
    if not ping_loop_is_running then
        events.TICK:register(ping_loop)
        events.ON_PLAY_SOUND:register(dropped_ping_detector_and_backtracker)
    end
end


-- IO event loops (text out, audio in) --------------------------------------------------------------------------------

local function look_for_audio_files()
    if not host:isHost() then return end

    if file:exists(moonbase_audio_input_path) then
        import_audio_file_and_dispatch_to_ping_system(moonbase_audio_input_path)
        file:delete(moonbase_audio_input_path)  -- delete the file so we don't try to double-send
        -- events.TICK:remove(look_for_audio_files)    -- TODO: Instead of deleting the file during dev, we'll just kill the loop
    end
end

---@param message string
---@return string?
local function forward_chat_message_to_file(message)
    if host:isHost() then
        if message:sub(1, 1) == "/" then return message end             -- Ignore if this looks like a command

        file:writeString(moonbase_text_output_path, message, "ascii")   -- Setting it to Ascii purges unicode characters
        last_sent_chat_text = message
        print("Holding message:", last_sent_chat_text)
        return
    end
    return message
end


-- Action -------------------------------------------------------------------------------------------------------------

local tts_toggle_action = action_wheel:newAction()
    :setTitle("Enable TTS\nRight Click to clear queue")
    :setToggleTitle("Disable TTS\nRight Click to clear queue")
    :setItem("minecraft:sculk_shrieker")
    :onToggle(function()
        host:writeToLog("Starting TTS listeners")
        events.CHAT_SEND_MESSAGE:register(forward_chat_message_to_file)
        events.TICK:register(look_for_audio_files)
    end)
    :onUntoggle(function()
        host:writeToLog("Stopping TTS listeners")

        events.CHAT_SEND_MESSAGE:remove(forward_chat_message_to_file)
        events.TICK:remove(look_for_audio_files)
    end)
    :onRightClick(function()
        -- clear the packet queue
        host:writeToLog("Clearing TTS outbound queue")
        outbound_message_queue = {}
        current_message = nil
        current_message_next_packet_index = 1
        if host:isHost() then host:actionbar("TTS message queue cleared") end
    end)



return tts_toggle_action
