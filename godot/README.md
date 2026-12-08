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
- **Left Click / Right Click** — Alternate Left & Right Ice Picks cleanly (glides smoothly upward when pressed; steer camera yaw/pitch while hanging to traverse or aim your pull)
- **R** — Drive Piton on Grass, Dirt/Soil slopes, or Granite Rock Fissures / Unclip near piton or **Tap R rapidly (2–4x)** from a ledge to yank the line upward and pop the piton free (resets if you stop tapping)
- **Mouse Wheel** — Tighten or loosen Rope Belay length while anchored, or **Scroll Up** to reel a popped piton back into hand (slows against headwind)
- **H** — Toggle Controls Reference
- **Tab / O** — Open Settings & Quick Presets (auto-saves to `user://ascent_settings.json`)
- **Esc** — Pause to menu / Press **Esc** again to resume climb
- **G** — Toggle Dev Mode (**F** Fly, **V** Cycle Speed `1x/4x/12x`, **1–4** Warp to Stage I–IV)
- **F11** — Toggle Fullscreen / Windowed
