# Peak of Eternity — Running in Godot 4.4.1

Setup, launch instructions, and controls for the **Godot 4.4.1-stable (64-bit, Forward+)** project inside `/godot`.

For an overview of the game, story premise, and inspiration, see the [root README](../README.md).

## Project Structure
- `scenes/Main.tscn` — Main world scene with `Atmosphere`, `MountainWorld` (`@tool` live editor preview), `Player` (`Player.tscn`), `ClimbingGear`, `AudioEngine`, and `HUD`.
- `scenes/Player.tscn` — Player controller + `Camera3D`.
- `scenes/props/` — Reusable 3D prop scenes (`PineTree.tscn`, `Boulder.tscn`, `ExpeditionFlag.tscn`, `MonolithRuin.tscn`).

## How to Load & Run
1. Open **Godot 4.4.1-stable (64-bit)**.
2. Click **Import**, select `project.godot` in this `godot/` folder, and click **Import & Edit**.
3. Open `scenes/Main.tscn` to preview the starter mountain, sky, lighting, pines, and boulders directly in the 3D viewport, then press **F5** to play.
   *(To launch directly into fullscreen from the editor instead of the embedded window, click the three-dots menu next to Play/Stop in the top-right toolbar and uncheck **Embed Game on Next Play**.)*

## Controls
- **WASD / Arrow Keys** — Move | **Shift** — Sprint | **C / Ctrl** — Crouch & Shelter
- **Space** — Jump / Wall-Lunge (while holding with picks)
- **Q / 1** — Draw or Sheathe Ice Picks
- **Left Click / Right Click** — Alternate Left & Right Ice Picks to scale steep cliffs
- **R** — Drive / Retrieve Rope Piton (`14 m` tether; double-tap **R** to force detach)
- **H** — Toggle Controls Reference
- **Tab / O** — Open Settings & Quick Presets (auto-saves to `user://ascent_settings.json`)
- **G** — Toggle Dev Mode (**F** Fly, **V** Cycle Speed `1x/4x/12x`, **1–4** Warp to Stage I–IV)
- **F11** — Toggle Fullscreen / Windowed
