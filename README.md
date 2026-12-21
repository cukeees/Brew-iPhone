# Brew for iPhone

The iPhone app of [Brew](https://cukees.com), a cosy, free player for the music files you already own:
word-by-word lyrics, playlists, listening together, and likes and lyrics that follow you to your PC.

Made by cookie · [cukees.com](https://cukees.com) · [Discord](https://discord.gg/cukees)

## Building it

You need a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

    python3 preview.py
    xcodegen generate
    open Brew.xcodeproj

The Discord Social SDK isn't in this repository, because Discord's terms only allow sharing it as part of an app. Brew
builds and runs without it; only the Discord status is missing then. To add it, download the SDK from the Discord
Developer Portal and run `python3 discord_sdk.py fetch <folder>`, then `python3 discord_sdk.py apply project.yml`.

The code is here to read and learn from. No licence is granted to publish it as your own app.
