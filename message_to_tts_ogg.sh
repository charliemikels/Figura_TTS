#!/bin/bash

# This avatar was built for linux people. But I suspect you can tweak it to make it work on Windows and MacOS too.
#
# Rough Setup:
#
# 1. Install `inotify-tools` and `ffmpeg`
# 2. Download DECtalk from https://github.com/dectalk/dectalk/releases (it says "Ubuntu" but it still worked on my Fedora box)
# 3. Link the `say` executable to `[Figura_root]/Data/Moonbase_TTS`
# 4. Copy/Link this bash script to `[Figura_root]/Data/Moonbase_TTS`
# 5. Run this script.
#
# Then in Figura, equip the TTS avatar and enable the feature.
# Figura should create a "message.txt" file, and will look for a output.ogg file.



message_file="message.txt"

function generate_audio_from_message () {
    # attempt to detect phoneme commands. If we find any, prepend the phoneme mode
    if grep -qE '\[.*<[0-9]+,[0-9]+>.*\]' $message_file; then
        ./say -pre "[:phoneme on]" -fi "$message_file" -fo "output.wav"
    else
        ./say -fi "$message_file" -fo "output.wav"
    fi

    trim_silence_filter="areverse,atrim=start=0.2,silenceremove=start_periods=1:start_silence=0.1:start_threshold=0.02,areverse,atrim=start=0.2,silenceremove=start_periods=1:start_silence=0.1:start_threshold=0.02,"

    ffmpeg -i output.wav \
    -af "$trim_silence_filter" \
    -c:a libvorbis -b:a 8k -ar 8k -ac 1 -application voip \
    tmp_output.ogg

    #   libopus makes WAY WAY smaller files than libvorbis, but it seems Minecraft only knows libvorbis??
    # ffmpeg -i output.wav \
    # -af "$trim_silence_filter" \
    # -c:a libopus -b:a 8k -ar 8k -ac 1 -application voip \
    # tmp_output.ogg


    RESULT=$?
    if [ $RESULT -eq 0 ]; then
        cp "tmp_output.ogg" "test_output.ogg"
        mv "tmp_output.ogg" "output.ogg"
    fi

    rm "tmp_output.ogg"
    rm "output.wav"
}


rm "$message_file"    # preemptive delete, that way we know whatever shows up next is fresh.
inotifywait -m --format "%e %w%f" -e create . \
| while read changed; do
    echo $changed
    if [[ "$changed" == *"CREATE ./$message_file"* ]]; then

        generate_audio_from_message
        rm "$message_file"
    fi

    # generate_audio_from_message
done
