# LAST STOP (Godot 4 project)

A small open-world exploration/mystery game for Android (and desktop for testing).
You arrive at the abandoned town of a bus line that stopped running. Your brother Eli went missing here.

**Everything is generated or scripted: no third-party assets.** Textures and sounds come from
`tools/generate_assets.py`; the town, terrain, forest, buildings, car and UI are built in GDScript at load time.

## Latest: Vulkan, shaders and culling
- **Vulkan:** the project now uses Godot's **Mobile renderer (Vulkan)**. If a phone has no Vulkan support it falls back to OpenGL automatically (`rendering_device/fallback_to_opengl3`). The current renderer is printed to the log at start.
- **Heavy shaders (with quality control):**
  - *Cinematic post-process* (`scripts/world/post_fx.gd`): grading, vignette, film grain, chromatic aberration, bloom and rain drops on the lens.
  - *Wet road* (`Mats.ROAD_SHADER`): puddles, animated rain ripples and reflections that react to the rain toggle.
  - *Wind-swaying trees*.
  - Pause menu -> **SHADER FX** (Off / Light / Full). If the game cannot hold ~60 FPS even at minimum resolution, it lowers the FX level by itself.
- **Culling / optimization:**
  - Frustum culling per chunk: terrain (64 chunks), props (90 m chunks), trees (100 m chunks), every building.
  - **Occlusion culling:** every building is an occluder, so things hidden behind buildings are not drawn.
  - Distance culling (`visibility_range`), lights switched off beyond ~60 m, GPU rain particles, trees cast shadows only on High.
  - Adaptive 3D resolution with **FSR** upscaling (Mobile renderer) keeps ~60 FPS.
- The GitHub workflow now defaults to **2k** textures (lighter, much faster on phones). Choose 4k in *Run workflow* if your phone handles it.

## What's new in the previous version
- **Car fixed:** it now drives forward (the car's front is +Z, the way Godot's VehicleBody3D expects). Old saves are converted automatically.
- **60 FPS:** frame cap/vsync at 60, and an automatic resolution governor (`scripts/game.gd`) that lowers/raises the 3D render scale to hold ~60 FPS. The pause menu has an **FPS COUNTER** toggle so you can check it.
- **Game pad support** (Xbox/PlayStation/generic, also on Android): left stick move/steer, right stick look, RT gas, LT brake, A jump/handbrake, RB handbrake, X use/enter/exit, Y flashlight/headlights, LB or L3 run, Start pause, Back journal. Menus work with D-pad + A, B = back. The touch buttons hide automatically while a pad is used.
- **Door sounds:** new opening (latch, hinge creak, soft stop) and closing (swish, slam, latch snap) sounds, plus lock rattle and key unlock. Doors ease open and slam shut with a small rebound.
- **Rusty, dirty car:** new detailed model (raked glass, wheel arches, rusty bumpers/rims, mud band, exhaust), faded rusty paint texture, brake lights, exhaust smoke, engine shake. Wrecks use the same paint.
- **Animation:** first-person hand + flashlight (walk sway, look inertia, sprint lowering), head bob, sprint FOV kick, landing dip, trees swaying in the wind, animated title screen, menu fades.
- **Textures:** 4096x4096 albedo + normal maps for every surface (brick, siding, plaster, roof, metal, concrete, asphalt, bark, grass, car paint).

### Texture quality / performance
`assets/textures/4k` and `assets/textures/2k` both ship in the project. The game uses 4K if that folder exists, otherwise 2K. In the GitHub workflow you pick one when you press *Run workflow* (default 4k).
4K textures use roughly 4x the GPU memory of 2K and make the APK much bigger. If a phone is below 60 FPS or runs out of memory, re-run the workflow with **2k**. For different/better looking textures, drop your own (for example free CC0 sets from ambientCG) into those folders using the same file names.

> **Status:** this project was written without access to the Godot editor, so it has NOT been run yet.
> Expect to possibly fix a few small errors on first launch (see Troubleshooting). Errors appear in
> the editor's Output / Debugger panel; send them back and they are quick to fix.

## 1. Open and run
1. Install **Godot 4.2 or newer** (the standard build, not .NET).
2. Project Manager -> **Import** -> select `project.godot`.
3. Wait for the first import (textures/audio). Press **F5**. Main scene: `scenes/title.tscn`.

Desktop test controls: WASD move, Shift run, Space jump, E use, F flashlight/headlights, I journal,
Esc pause. Mouse emulates touch: drag on the right half to look. Driving: W/S gas/brake, A/D steer, Space handbrake.

## 2. Touch controls
Left half: floating joystick. Right half: drag to look. Buttons: JUMP, RUN, USE, LIGHT, BAG (journal), II (pause).
In the car: joystick left/right steers, GAS, BRAKE, HAND (handbrake), USE = EXIT. Android Back opens the pause menu.

## 3. How to play (spoiler-light)
Follow the yellow diamond / objective text. Missions: find fuel -> refuel the car -> find a key ->
unlock the gas station office -> find the chapel key -> open the chapel -> follow the east road to LAST STOP.
Also collect 8 old coins and read all clues (Journal). Progress autosaves on each objective; manual save in the pause menu.

## 4. Folder structure
```
project.godot            project settings (GL Compatibility renderer, landscape, touch emulation)
export_presets.cfg       Android export preset (arm64-v8a, immersive, com.laststop.game)
icon.svg
scenes/    title.tscn  game.tscn  player.tscn  vehicle.tscn
scripts/
  game.gd                      builds world, spawns player/car, wires systems
  core/    game_state.gd (autoload: missions, inventory, clues, flags, save/load, input map)
           mats.gd (all materials)  audio_bank.gd (sound helper)
  world/   world_builder.gd (terrain, roads, town, station, chapel, bus stop, props, forest)
           mesh_builder.gd (merges boxes into one mesh)  atmosphere.gd (sky, fog, rain, lightning, audio)
  player/  player.gd  vehicle.gd
  interact/ interactable.gd  pickup.gd  door.gd
  ui/      hud.gd  touch_controls.gd  title.gd
assets/textures/*.png  assets/audio/*.wav   (generated)
tools/generate_assets.py                     regenerate all textures/sounds (needs numpy)
```

## 5. Export an APK
1. Editor -> **Manage Export Templates** -> Download and Install (matching your Godot version).
2. Install **JDK 17** and the **Android SDK** (Android Studio, or command-line tools) with: Platform-Tools,
   Build-Tools 34.0.0, Android platform 34, CMake 3.10.2.4988404, NDK 23.2.8568313 (SDK Manager).
3. Editor -> **Editor Settings -> Export -> Android**: set *Java SDK Path* and *Android SDK Path*, and a *Debug Keystore*.
   To make a debug keystore:
   `keytool -keyalg RSA -genkeypair -alias androiddebugkey -keypass android -keystore debug.keystore -storepass android -dname "CN=Android Debug,O=Android,C=US" -validity 9999 -deststoretype pkcs12`
4. **Project -> Export -> Android** (preset already included; the "Android" preset may show red until step 3 is done).
5. Click **Export Project**, save as `.apk` (untick *Export With Debug* for release; for release also set a release keystore in the preset).
   Or connect a phone with USB debugging and use the one-click Android button (top right) to run directly.

## 6. Performance (target 30-60 FPS on mid-range phones)
- Renderer: **Mobile (Vulkan)**. To force OpenGL instead, set Project Settings -> Rendering -> Renderer to *Compatibility* (shaders and effects still work).
- Pause menu -> **Graphics** cycles Low / Medium / High (3D render scale 60/80/100%, shadows, rain density, glow).
- Geometry is merged per building/prop set; trees use chunked MultiMeshes with distance culling; fog hides far terrain.
- Further knobs: `WORLD_CELLS` / tree count (`world_builder.gd`), `rain.amount` (`atmosphere.gd`), fog density.

## 7. Troubleshooting
- **Car feels too fast/slow:** tune `ENGINE_POWER` / `MAX_SPEED` at the top of `scripts/player/vehicle.gd`.
- **Textures look too repetitive or heavy:** see 'Texture quality' above, or set `USE_NORMAL_MAPS := false` in `scripts/core/mats.gd`.
- **Some walls/roofs invisible:** set `FORCE_DOUBLE_SIDED := true` in `scripts/core/mats.gd`.
- **Car handling too loose/stiff:** tune the wheel properties in `scenes/vehicle.tscn` and the constants at the top of `vehicle.gd`.
- **Too dark:** raise `ambient_light_energy` / `MOON_ENERGY` in `atmosphere.gd`, or use the flashlight (F / LIGHT).
- **Regenerate assets:** `python3 tools/generate_assets.py all` (needs numpy + Pillow; `textures --only brick` for one).
