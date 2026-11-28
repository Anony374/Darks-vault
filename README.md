# Crystal Rush 3D — Roblox Experience

A Roblox Studio starter project for a neon sci-fi crystal-collecting obby.

## Features
- Runtime-generated 3D arena and floating parkour platforms
- Collectible crystals with leaderboard counter
- Temporary speed boost pads
- Hazard floor that resets characters
- Crimson HUD with crystal and level display

## Install in Roblox Studio
1. Open Roblox Studio and create a Baseplate experience.
2. Add a Script named `CrystalRushServer` under **ServerScriptService**.
3. Copy `ServerScriptService/GameServer.server.lua` into that Script.
4. Add a LocalScript named `CrystalRushHUD` under **StarterPlayer > StarterPlayerScripts**.
5. Copy `StarterPlayer/StarterPlayerScripts/HUD.client.lua` into that LocalScript.
6. Press **Play** to test, then use **File > Publish to Roblox** to publish the actual Roblox experience.

## Controls
- WASD / arrow keys: move
- Space: jump
- Touch crystals to collect them
- Step on red pads for a temporary speed boost

## Important
This repository hosts the game's source files and setup instructions. GitHub Pages cannot run a Roblox place file or host a live Roblox server. To make it playable as a Roblox experience, publish it from Roblox Studio. Player progress is not persisted between sessions in this starter version.
