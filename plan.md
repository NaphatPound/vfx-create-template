---
title: Build Plan — VFX Create Template
type: plan
created: 2026-05-10
tags: [godot, plan, vfx, particles, sandbox]
related: [info.md, logs.md]
---

# plan.md — Implementation Plan

This plan turns `info.md` into concrete buildable steps. The Godot project lives in `G:\game-godot-template\vfx-create-template\game\`. Every step lists files touched and an exit check.

> Convention: every relative path is relative to the **project root** (`game/`), i.e. the folder containing `project.godot`.

---

## Phase 0 — Project bootstrap *(Task #4)*

**Goal:** an openable Godot 4.3 project at `game/`, identical in *behavior* to the starter template, but with the rigged anime player and the new input map.

### 0.1 Copy starter template

| From | To |
|---|---|
| `C:\Users\napha\Downloads\GeneratedCharacterTemplate\*` | `game\*` |

Skip `.godot/` from the source — Godot will regenerate it on first open. Keeping it would carry over a stale UID cache.

### 0.2 Add player models

1. Copy `mixamo_for_mixamo.fbx` (project root) → `game\assets\models\character_rigged.fbx`.
2. Copy `model\character00.fbx` → `game\assets\models\character00.fbx` (kept as alternate skin, not the primary loader target).
3. Edit `game\character_config.json`:
   - `"model_path"` = `"res://assets/models/character_rigged.fbx"`.
   - Update `hitboxes[0].bone_attachment` from `"mixamorig:RightHandThumb4"` → `"mixamorig_RightHandThumb4"` (Godot 4 rewrites `:` to `_` — see `cell-shade-template/logs.md` LOG-0014).

### 0.3 Wire input map

Append to `game\project.godot` `[input]` block:

| Action | Binding | Purpose |
|---|---|---|
| `cast_1` | `1` | Select + cast preset slot 1 |
| `cast_2` | `2` | Select + cast preset slot 2 |
| `cast_3` | `3` | Select + cast preset slot 3 |
| `cast_4` | `4` | Select + cast preset slot 4 |
| `cast_5` | `5` | Select + cast preset slot 5 |
| `cast_6` | `6` | Select + cast preset slot 6 |
| `toggle_panel` | `F1` | Open/close VFXParamPanel |
| `save_preset` | `S` *(only routed to panel; player ignores while panel is closed)* | Save current preset |
| `load_preset` | `L` | Reload preset from disk |
| `reset_preset` | `R` | Reset preset to factory defaults |

### 0.4 Project settings tweaks

In `project.godot`:
- `application/config/name = "VFXCreateTemplate"`.
- `rendering/renderer/rendering_method.web = "gl_compatibility"` (required for `GPUParticles3D` on Web).

### 0.5 Sanity launch

```powershell
godot --path game --editor --headless --quit
godot --path game --headless --quit-after 100
```

Expected: zero `ERROR:` lines, project boots, `.import` files generated for FBXes.

**Exit check:** `game/project.godot` exists, two commands above exit 0 in DEBUG.

---

## Phase 1 — VFX engine + parameter UI *(Task #5)*

**Goal:** six built-in VFX presets; a panel that edits their uniforms live; saves to disk.

### 1.1 Particle shader

`game\shaders\vfx_particle.gdshader` — `shader_type particles;` (core API works in both Forward+ and Compatibility renderers):

- Standard `start()` / `process()` blocks.
- Reads uniforms: `emission_color : vec4`, `gradient_lit : sampler2D` (1×N ramp), `lifetime : float`, `start_scale : float`, `end_scale : float`, `gravity : vec3`, `spread_radians : float`, `noise_strength : float`.
- `process()` writes `COLOR = textureLod(gradient_lit, vec2(LIFETIME, 0.0), 0.0) * emission_color`, lerps `TRANSFORM` scale from `start_scale` to `end_scale`, applies `VELOCITY += gravity * DELTA`, and adds `simplex(NOISE_TIME) * noise_strength` to velocity.

`game\shaders\lightning_bolt.gdshader` — `shader_type spatial; render_mode unshaded;` for a procedural zig-zag mesh (used by the `lightning` preset only).

### 1.2 VFXFactory autoload

`game\scripts\vfx_factory.gd` — registered as autoload `VFXFactory` in `project.godot`.

```gdscript
class_name VFXFactoryClass
extends Node

signal preset_changed(id: String)

const PRESET_DIR := "user://presets"

var _builders: Dictionary = {}        # id -> Callable(uniforms)->Node3D
var _defaults: Dictionary = {}        # id -> Dictionary of factory uniforms
var _current: Dictionary = {}         # id -> live uniform dict (defaults overlaid with disk)
var _live_emitters: Dictionary = {}   # id -> WeakRef of latest GPUParticles3D

func register_preset(id: String, defaults: Dictionary, builder: Callable) -> void
func spawn(id: String, xform: Transform3D, parent: Node = null) -> Node3D
func update_live(id: String, key: String, value: Variant) -> void
func save_preset(id: String) -> void
func load_preset(id: String) -> void
func reset_preset(id: String) -> void
func get_uniforms(id: String) -> Dictionary
func get_preset_ids() -> Array[String]
```

The autoload registers all six built-ins in `_ready()`.

### 1.3 Builder fns

`game\scripts\vfx_presets\` (one file per preset):

| File | id | Emission shape |
|---|---|---|
| `preset_fire.gd` | `fire` | `BOX` upward-cone at `(0, 0.5, 0)` |
| `preset_ice.gd` | `ice` | `SPHERE` r=0.5 |
| `preset_lightning.gd` | `lightning` | `LINE_SHAPE` (custom, raycast-driven endpoint) — falls back to `POINT` if no target in 8 m |
| `preset_poison.gd` | `poison` | `SPHERE` r=0.7, gravity_y = -2 |
| `preset_smoke.gd` | `smoke` | `BOX` cone, lifetime=2.5 |
| `preset_magic_burst.gd` | `magic_burst` | `SPHERE_SURFACE` r=0.3, radial outward |

Each script exposes `static func defaults() -> Dictionary` and `static func build(uniforms: Dictionary) -> Node3D`. The autoload calls `register_preset(id, defaults(), build)` once per file.

### 1.4 VFXParamPanel UI

`game\scenes\VFXParamPanel.tscn` (CanvasLayer → MarginContainer → VBoxContainer) — controlled by `game\scripts\vfx_param_panel.gd`.

Children:

- `SlotRow: HBoxContainer` — six `Button` toggles, current-slot highlighted via `theme_override_styles`.
- `NameRow: LineEdit` — display-only for V1; rename V1.1.
- `ParamGrid: GridContainer (2 cols)` — auto-built from the current preset's uniform dict.
  - `vec4` → `ColorPickerButton`.
  - `float` → `HSlider` + `Label` showing the current numeric value.
  - `vec3` → three `HSlider`s.
- `ButtonRow: HBoxContainer` — `Save`, `Load`, `Reset`, `Cast test`.

Slider value-changed signal pipes into `VFXFactory.update_live(...)`.

`Cast test` button calls `VFXFactory.spawn(current_id, $TestEmitterMarker.global_transform, get_tree().current_scene)` — useful when you want to iterate without facing a zombie.

### 1.5 Wire panel toggling

In `player_controller.gd::_unhandled_input`:

```gdscript
if event.is_action_pressed("toggle_panel"):
    var panel := get_tree().current_scene.find_child("VFXParamPanel", true, false)
    if panel:
        panel.visible = not panel.visible
        if panel.visible:
            Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
        else:
            Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
```

Player input also early-returns when the panel is visible (so digit keys go to the panel's slot picker, not double-fire a cast).

**Exit check:** running the project, pressing F1, moving the `lifetime` slider for `fire` — the next LMB cast visibly uses the new lifetime. Pressing `S` writes `user://presets/fire.json`.

---

## Phase 2 — Cast pipeline + zombie targets *(Task #6, part A)*

**Goal:** pressing `1..6` selects a preset; LMB casts it from the right-hand bone; nearby zombies take damage.

### 2.1 Player cast wiring

Extend `player_controller.gd`:

- `var current_preset_id := "fire"` — public; defaults to slot 1.
- `_unhandled_input`: actions `cast_1..cast_6` set `current_preset_id` and (if panel closed) immediately call `_fire_cast()`.
- `_fire_cast()`: starts the existing `Standing Melee Attack Horizontal` animation through `combat_manager.start_attack(...)`.

### 2.2 Hijack the existing hitbox window

Extend `combat_manager.gd`:

- Add `signal cast_window_opened(bone_xform: Transform3D)`.
- In `_process`, when `attack_timer` first crosses `start_time_sec`, emit `cast_window_opened(bone_attach.global_transform)` *once*. Continue to use the original overlap detection only for VFX *target acquisition* — the actual hit is done by the spawned VFX's own `Area3D`.

`player_controller.gd` connects to `cast_window_opened` and calls:

```gdscript
VFXFactory.spawn(current_preset_id, bone_xform, get_tree().current_scene)
```

### 2.3 VFX → damage volume

Each builder returns a `Node3D` with two children:

- `GPUParticles3D` (`one_shot = true`, `emitting = true`).
- `Area3D` "DamageVolume" — collision shape sized for the preset (sphere for area, capsule along the trajectory for lightning). `monitoring = true` for `0.4 s`, then `queue_free()` of the parent.

### 2.4 Zombie scene

`game\scenes\Zombie.tscn`:
- Root: `CharacterBody3D` with `zombie.gd`.
- `CollisionShape3D` (capsule, 0.4 r × 1.7 h).
- `ModelContainer: Node3D` (offset y=-0.85).
- `Hurtbox: Area3D` (capsule, layer=`enemy_hurtbox`, mask=`vfx_damage`).
- `NavigationAgent3D` (idle V1 — zombies are passive test dummies).

`zombie.gd`:

```gdscript
@export var hp := 60
signal died(self)
func take_damage(amount: int, knock_dir: Vector3) -> void
```

On `take_damage`: subtract HP, flash the body via shader uniform, apply `velocity = knock_dir * 4`. At `hp <= 0` → emit `died`, `queue_free()` after 2 s death anim (or fall-over if no death clip).

### 2.5 Spawner + 4 starter zombies

`game\scripts\zombie_spawner.gd` — `@export zombie_fbx_path: String`, `@export spawn_marker: Marker3D`. On `_ready` → `call_deferred("spawn")` (avoid LOG-0009 from `cell-shade-template`). Spawns one Zombie.tscn, assigns the FBX path, parents to scene root.

**Exit check:** in `Main.tscn`, a single Zombiegirl walks idle in front of the player. Pressing `1` then LMB causes a fire emitter at the right hand, the zombie takes damage, dies after a few hits.

---

## Phase 3 — Arena scene *(Task #6, part B)*

**Goal:** a tidy arena around the player, with multiple zombies and a clearly visible "cast pedestal" centerpiece.

### 3.1 Geometry

`Main.tscn` rebuilt:

- Ground tiles: 5×5 of `ground.fbx` (covers a 25 m × 25 m arena).
- Wall ring: `wall.fbx` along the 4 edges, `wall corner.fbx` at corners.
- 4 corner pillars: `pillar.fbx`.
- Central cast pedestal: `cylinder.fbx` (scaled 1.5×) with a `OmniLight3D` glowing soft cyan above it — purely cosmetic, marks the "lab" feel.
- Skybox: `WorldEnvironment` with low-saturation grey sky, mild fog, tonemap=Filmic, glow=ON (low) so additive VFX read clearly.

### 3.2 Spawners

4 `ZombieSpawner` nodes parented to `Main`, each with a different zombie FBX:

| Marker | FBX |
|---|---|
| `Marker_NW` | Zombiegirl W Kurniawan.fbx |
| `Marker_NE` | Yaku J Ignite.fbx |
| `Marker_SE` | Survivor A Lusth.fbx |
| `Marker_SW` | Pumpkinhulk L Shaw.fbx |

### 3.3 HUD

`game\scenes\HUD.tscn` (CanvasLayer):

- `HPBar: ProgressBar` (top-left, 200×16).
- `PresetLabel: Label` — "PRESET: fire" — updates on `VFXFactory.preset_changed`.
- `FrameLabel: Label` — `"%.1f ms / %d FPS"` updated each second.
- `Hint: Label` (bottom-left) — `"1-6 cast · F1 panel · LMB attack"`.

### 3.4 Camera

`game\scripts\camera_rig.gd` — third-person spring arm:
- `Camera3D` is child of `SpringArm3D`, parented to a `Pivot: Node3D` parented to the player.
- Mouse delta rotates `Pivot` (yaw) + `SpringArm3D` (pitch, clamped −45°..+30°).
- Mouse mode flips between captured/visible based on panel visibility.

**Exit check:** start the project, walk into the arena, four zombies idle in the corners, HUD shows current preset, F1 toggles the panel, pressing 1..6 + LMB visibly casts each preset against the nearest zombie.

---

## Phase 4 — *(folded into Phase 3 above; no separate phase needed)*

> The original cell-shade-template phase 4 was about gameplay loop (Branch checkpoint, multiple spawners). Here the loop is just "cast and observe" — no checkpoint needed.

---

## Phase 5 — DEBUG runs and bug fixing *(Task #7)*

**Goal:** zero errors at boot, no missing-resource warnings, every preset works.

### 5.1 Editor scan (registers `class_name`)

```powershell
godot --path "G:\game-godot-template\vfx-create-template\game" --editor --headless --quit
```

This regenerates `.godot/global_script_class_cache.cfg`. Mandatory after introducing every new `class_name` (lesson from `cell-shade-template/logs.md` LOG-0005).

### 5.2 Headless smoke test

```powershell
godot --path "G:\game-godot-template\vfx-create-template\game" --headless --quit-after 200
```

Expected output:
- Zero `ERROR:` lines.
- The two known-noisy `mesh_get_surface_count parameter "m" is null` lines from the dummy renderer are tolerable (LOG-0002 in cell-shade-template).
- No "missing animation" warnings on the player.

### 5.3 Editor DEBUG run

```powershell
godot --path "G:\game-godot-template\vfx-create-template\game" --debug
```

Manual sweep:

- [ ] Player walks/runs/jumps with anims.
- [ ] LMB attacks; the Mixamo right-hand bone emits the current preset.
- [ ] `1..6` switches preset; HUD label updates.
- [ ] `F1` opens the panel; sliders move; next cast reflects them.
- [ ] `S` writes `user://presets/<id>.json`; relaunch picks it up.
- [ ] Zombies take damage and die.

### 5.4 Logging discipline

Every distinct bug found gets one entry in `logs.md` with: ISO timestamp, area (shader/vfx/ui/import/export), reproduction, root cause, fix file:line.

**Exit check:** smoke test exits 0 with no `ERROR:`; manual sweep above is fully ticked.

---

## Phase 6 — Web build & localhost *(Task #8)*

**Goal:** the same template playable in a browser.

### 6.1 Export template install

If the export templates are missing for the current Godot version:

```powershell
godot --headless --install-export-templates
```

(or copy them into `%APPDATA%\Godot\export_templates\<version>` from the Godot website.)

### 6.2 Export preset

`game\export_presets.cfg` declares a single Web preset:

```
[preset.0]
name="Web"
platform="Web"
runnable=true
export_path="../web_build/index.html"

[preset.0.options]
variant/extensions_support=false
variant/thread_support=false
html/canvas_resize_policy=2
html/focus_canvas_on_start=true
```

### 6.3 Build

```powershell
godot --headless --path "game" --export-release "Web" "G:\game-godot-template\vfx-create-template\web_build\index.html"
```

Expected output: `index.html`, `index.js`, `index.pck`, `index.wasm`, PWA icons in `web_build/`.

### 6.4 Serve

```powershell
python -m http.server 8060 --directory "G:\game-godot-template\vfx-create-template\web_build"
```

Browser → `http://localhost:8060/`. Verify with:

```powershell
curl.exe -I http://localhost:8060/index.html
```

**Exit check:** loading bar fills, the arena renders, WASD + Space + LMB work, `1..6` casts, `F1` opens the panel.

---

## Phase 7 — Tests + logs *(Task #9)*

### 7.1 Lightweight tests

We do **not** add GUT (heavy for this scope). Three scripts under `game\tests\`:

- `test_data_loader.gd` — boots a headless scene, verifies `character_config.json` resolves, `Player.tscn` instantiates with a `DataLoader` exposing `play_role`. Exits 0 on PASS.
- `test_vfx_factory.gd` — instantiates the `VFXFactory` autoload directly, asserts all 6 preset ids are registered, `spawn("fire", Transform3D.IDENTITY)` returns a non-null `Node3D` with a `GPUParticles3D` child. Exits 0 on PASS.
- `test_preset_save_load.gd` — calls `update_live("fire", "lifetime", 2.0)`, `save_preset("fire")`, then `reset_preset("fire")`, then `load_preset("fire")` and asserts the `lifetime` round-trips back to `2.0`. Exits 0 on PASS.

Run via:

```powershell
godot --path game --headless --script tests/test_<name>.gd
```

Each script returns exit 0 on pass, prints a single PASS/FAIL line.

### 7.2 logs.md

Initialize with a header + skeleton table; append rows during Phase 0–6 and any post-launch fix.

**Exit check:** all three test scripts exit 0 on a clean run. `logs.md` exists and has at least one real entry per phase.

---

## Task → phase mapping

| Task | Phase | File outputs |
|---|---|---|
| #4 Bootstrap | 0 | `game/`, `character_config.json`, models copied |
| #5 VFX engine + UI | 1 | `vfx_factory.gd`, `vfx_presets/*.gd`, `shaders/*.gdshader`, `VFXParamPanel.tscn`, `vfx_param_panel.gd` |
| #6 Targets + arena | 2 + 3 | `Zombie.tscn`, `zombie.gd`, `zombie_spawner.gd`, `Main.tscn`, `HUD.tscn`, `hud.gd`, `camera_rig.gd` |
| #7 DEBUG | 5 | bug fixes recorded in `logs.md` |
| #8 Web | 6 | `export_presets.cfg`, `web_build/` |
| #9 Tests + logs | 7 | `tests/test_*.gd`, `logs.md` |

## Out-of-scope (V1.1+ candidates)

- Per-slot rename + persistent slot→id mapping.
- Sub-emitters (a fire spell that on hit spawns ember orbs).
- Custom mesh emitters (load any `.glb` as the particle quad).
- Recording: a "capture 3 s of cast" button that writes a video.
- Audio per preset.
- 12 preset slots instead of 6.
