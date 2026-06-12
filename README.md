
# Figura TTS

A scrappy little bridge between [Figura](https://modrinth.com/mod/figura) and [DECtalk](https://github.com/dectalk/dectalk).

https://github.com/user-attachments/assets/664d599e-23ee-47c0-8ed4-5d07223e52a5

(↑ remember to unmute the video ↑)

(Yes, that's the same DECtalk from [Moonbase Alpha](https://www.youtube.com/watch?v=Hv6RbEOlqRo))


## Setup instructions

This avatar (in it's current state) probably only works on Linux because it relies on a Bash script that uses `inotifywait` to hear messages from Figura. There's a chance it could work on WSL2, but I have no idea. You're on your own if you're on Windows or MacOS. (Or if you have a fix, consider submitting a pull request!)

This does mean that, **unlike typical Avatars, you will need to run un-sandboxed code on your computer to make this one work.** So stay safe out there, internet traveler.

With that out of the way, here's the install instructions.

1. Install from your package manager `ffmpeg` and `inotify-tools`.
  - FFMPEG is a crazy powerful Swiss army knife for all sorts of media. I use it to convert and compress the audio into Minecraft's ogg format.
  - inotify-tools gives us tools to listen for changes on the file system and respond to them. Specifically I use the `inotifywait` command.
2. Download [a recent DECtalk release](https://github.com/dectalk/dectalk/releases). The `ubuntu-latest.tar.gz` build worked great for me, even though I'm on Fedora Linux. You could also compile it yourself I guess.
3. Download [a recent release of this avatar](https://github.com/charliemikels/Figura_TTS/releases).
4. Unzip the avatar and move it into your avatars folder.
5. In game, equip the avatar. It should create a `[figura root]/data/Moonbase_TTS` for you.
6. Link, move, or copy the `message_to_tts_ogg.sh` shell script into the `Moonbase_TTS` folder.
7. Find the `say` executable inside the DECtalk release you downloaded.
8. Link (or maybe copy? I haven't tested.) the `say` executable into the `Moonbase_TTS` folder.
9. In a terminal, navigate to the Moonbase_TTS folder and run the shell script. It should print something like `Watches established.` and stay running.
10. In game, use the action wheel to enable the TTS.
11. Type something in chat
12. …
13. Profit.

If you already have an avatar and you want to add this script to it, follow the setup steps above, then you can copy the `moonbase_tts.lua` into your avatar's scripts. When you `require()` it, the `require()` will give you an Action that you can add to your Action Wheel. Take a look at the action_wheel. 


## Other notes

This is a very ping-heavy avatar and it makes use of a dropped-ping detecter (which just listens for the "toast popup" sound). If another part of your avatar is using a lot of pings, then it will be competing with this script for resources.

On viewers, this script is able to run at low permissions, so it should be light enough to fit into most other avatars.
