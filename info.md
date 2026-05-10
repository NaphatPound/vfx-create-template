---
title: VFX Create Template — Reference & Design Brief
type: research
created: 2026-05-10
tags: [godot, vfx, particles, sandbox, generator, tooling]
related: [plan.md, logs.md]
---

# info.md — Auto-Gen VFX Sandbox (Godot 4.x)

> Goal: a 3D Godot template that lets the player **walk around with a character, fire VFX at zombies, and tweak every VFX parameter from an in-game panel** — so the user can author and export new VFX presets without leaving play mode.

This is **not** a souls-like, a shooter, or a "game" in the traditional sense. It is a *VFX authoring playground* dressed as a tiny arena, designed to:

- Stress-test particle/shader presets against real third-person camera framing.
- Iterate on emission, lifetime, scale, color, gravity, spread, and shader uniforms in real time.
- Save tweaked presets back to disk as JSON so the work survives a restart.
- Play 1:1 in browser via Godot Web export so presets can be demoed without an install.

---

## 1. Pillars

1. **Procedural-first VFX** — every effect is built from `GPUParticles3D` + a `ShaderMaterial`-driven `QuadMesh`/`Trail`/`Mesh` at runtime, **never** from pre-baked `.tscn` files. New presets register from a single GDScript factory.
2. **Live parameter authoring** — a HUD panel (toggle: `F1`) exposes every numeric/colour uniform of the current preset. Sliders update the running emitter on the next frame.
3. **Hotkey casting** — keys `1..6` bind to six built-in starter presets (fire, ice, lightning, poison, smoke, magic-burst). Six is enough to stress every common emitter shape; users can override the slot mapping in the panel.
4. **Targets that react** — zombies from the asset pack are instanced as test dummies. They take VFX damage on overlap, flash, knock-back, and die. Lets the user see hit-feedback feel.
5. **Non-destructive saving** — pressing `S` in the panel writes `presets/<slot>.json` with the current uniforms; `L` reloads from disk. The 6 starters are only the *defaults*, never overwritten.

---

## 2. What we are NOT building (V1 scope)

- No spell logic / cooldowns / mana — every cast is free, instant, and infinite.
- No quests, no UI menus beyond the VFX panel + a tiny HUD (HP, current preset).
- No save/load of player state. Presets save; the world resets on launch.
- No multiplayer.
- No GPU-accelerated voxel/fluid sims. We stay in `GPUParticles3D` + shader space — anything more exotic is V2.
- No mobile/console export. Desktop + Web only.

---

## 3. Available assets (input to plan.md)

### Main character (player) — `./model/`

Copied from the same source as `cell-shade-template`. The folder contains a Blender-source-and-export bundle:

| File | Size | Role |
|---|---|---|
| `character00.fbx` | 2.8 MB | VRoid-style anime mesh; **textures referenced are missing** (the FBX expects a sibling `textures/` with `_06.png` etc. — we accept the warnings and rely on the cel/material fallback) |
| `character00.glb` | 10 MB | glTF version of the same mesh — preferred for Godot import |
| `character01.fbx`, `character02.fbx` | variants | available as alternate skins |
| `character.blend` | 14 MB | Blender source — not loaded at runtime |
| `mixamo_for_mixamo.fbx` (project root) | 9 MB | **rigged + animation-bound version** of `character00`, run through Mixamo's auto-rigger; bone names are `mixamorig_*` (note: Godot 4 rewrites Mixamo's `:` to `_`) |

**Decision:** the runtime player model is `mixamo_for_mixamo.fbx` (rigged) so animations drive the skeleton. `character00.*` files are kept around but not the primary loader target — same lesson learned in `cell-shade-template/logs.md` LOG-0015.

### Animations (from starter template, Mixamo, +Z facing)

Inherited from `C:\Users\napha\Downloads\GeneratedCharacterTemplate\assets\animations\`:

- `Idle.fbx`, `Walking.fbx`, `Fast Run.fbx`, `Jumping.fbx`, `Standing Melee Attack Horizontal.fbx`
- Roles wired via `character_config.json`: `idle / walk / run / jump / attack_1`
- Hitbox pre-authored on the right hand for the attack clip (frames 23–30) — we reuse it as the **VFX cast trigger** (when the attack lands, fire the currently selected preset from the right hand bone).

### Test dummies — Zombies (`G:\game-godot-template\zombie-asset-template\model\zombie\*.fbx`)

8 FBX rigs, each with embedded Mixamo animations:

- `Zombiegirl W Kurniawan.fbx`, `Yaku J Ignite.fbx`, `Survivor A Lusth.fbx`, `Warzombie F Pedroso.fbx`, `Skeletonzombie T Avelange.fbx`, `Parasite L Starkie.fbx`, `Pumpkinhulk L Shaw.fbx`, `copzombie_l_actisdato.fbx`

Loader strategy is identical to `cell-shade-template`: pick `idle`/`walk`/`attack`/`death` from a fixed candidate list, fall back to first-found.

### Modular environment (`G:\game-godot-template\zombie-asset-template\Free 3D Modular Game Assets For Prototyping\Pieces\*.fbx`)

90+ blockout pieces — `ground.fbx`, `wall.fbx`, `wall corner.fbx`, `pillar.fbx`, `ramp.fbx`, `stairs.fbx`, etc. Plus `rock/`, `tree/`, `Sample 1..5/` (pre-built scene samples).

V1 uses: ground tiles + wall ring + 4 corner pillars + 1 central pedestal (cast platform).

---

## 4. Starter template — what we inherit

`C:\Users\napha\Downloads\GeneratedCharacterTemplate` is a Godot 4.3 Forward+ project with:

- `player_controller.gd` — `CharacterBody3D`; WASD/Space/Shift/LMB; lerped yaw turning; attack-interlock flag.
- `data_loader.gd` — config-driven model + animation library loader. Reads `character_config.json`, instantiates `model_path`, then walks every `animation_files` entry and copies its clips into the player's default library by file stem.
- `combat_manager.gd` — `Area3D` hitbox attached to a configured bone; activated on a time window keyed off the attack clip; emits overlap → damage. We **repurpose this**: instead of dealing melee damage, the active hitbox window also triggers `VFXFactory.spawn(current_preset, bone_attach.global_transform)`.
- `Player.tscn`, `Main.tscn` — player + ground + dummy.

The starter contract stays intact. We extend; we do not rewrite.

---

## 5. VFX engine plan (Godot 4.x)

### 5.1 Authoring layers

```
+-------------------------------------------+
|  HUD: VFXParamPanel (F1 toggle)           |
|  - Slider per uniform                     |
|  - Color picker per color uniform         |
|  - Save (S) / Load (L) / Reset (R)        |
+----------------+--------------------------+
                 v
+-------------------------------------------+
|  VFXFactory (autoload Node)               |
|  - register_preset(id, builder_fn)        |
|  - spawn(id, transform) -> Node3D         |
|  - update_live(id, key, value)            |
|  - export_preset_json(id)                 |
+----------------+--------------------------+
                 v
+-------------------------------------------+
|  Builder fns (one per preset id)          |
|  - return GPUParticles3D + ShaderMaterial |
|    pre-wired with default uniform values  |
+-------------------------------------------+
```

### 5.2 Six starter presets

| Slot | Id | Emitter shape | Key visuals |
|---|---|---|---|
| 1 | `fire` | Cone, upward | Additive flame quads, warm-to-yellow gradient over life, ember sub-emit |
| 2 | `ice` | Sphere | Translucent crystals, blue→white, slow gravity, sparkle trail |
| 3 | `lightning` | Line (origin→target) | Procedural zig-zag mesh + bloom-flash quad billboard |
| 4 | `poison` | Sphere, ground-spread | Bubbling green orbs, downward gravity, fade-out |
| 5 | `smoke` | Cone, slow | Soft alpha puffs, large lifetime, dampened velocity |
| 6 | `magic_burst` | Sphere, radial outward | Impulse ring + radial spark streaks, color tinted by uniform |

Each builder returns a `GPUParticles3D` whose `process_material: ShaderMaterial` wraps a single `vfx_particle.gdshader` parameterised by:

- `emission_color : vec4`
- `gradient_lit : sampler2D` *(small 1×N color ramp, regenerated when the panel edits the gradient)*
- `lifetime : float`
- `start_scale : float`, `end_scale : float`
- `gravity : vec3`
- `spread_radians : float`
- `noise_strength : float`

These uniforms are exactly the ones the panel exposes.

### 5.3 Live updates

Sliders bind to `VFXFactory.update_live(preset_id, uniform_name, value)`. The factory keeps a registry of live-instantiated emitters by preset id (most recent wins) and pushes the new value into both:

1. The running `ShaderMaterial` (so the *current* burst reflects the change for late-spawned particles).
2. The preset's stored default dict (so the *next* cast inherits the new value).

### 5.4 Persisting presets

Save path: `user://presets/<id>.json` (Godot's user-writable scratch). The JSON is:

```json
{
  "id": "fire",
  "uniforms": {
    "emission_color": [1.0, 0.4, 0.05, 1.0],
    "lifetime": 1.2,
    "start_scale": 0.6,
    "end_scale": 0.05,
    "gravity": [0.0, 0.5, 0.0],
    "spread_radians": 0.6,
    "noise_strength": 0.3
  },
  "saved_at": "2026-05-10T13:00:00Z"
}
```

Load order on boot: factory defaults → if `user://presets/<id>.json` exists, overlay it. Reset (R) deletes the user file and falls back to factory defaults.

---

## 6. Cast → hit pipeline

```
key 1..6 pressed
  -> player_controller selects current_preset (or pressing fires immediately)
  -> Standing Melee Attack Horizontal animation plays
  -> combat_manager hits the start_time_sec window
  -> VFXFactory.spawn(current_preset, bone_attach.global_transform)
       returns a GPUParticles3D + an Area3D damage volume
  -> overlap on Zombie.Hurtbox -> Zombie.take_damage(preset.damage)
       + Zombie plays a flash + knock-back impulse
```

For **lightning** specifically the emitter shape is `LINE` from the bone to the nearest zombie within 8 m (raycast for line-of-sight); on hit, a one-shot impact emitter spawns at the zombie and a 0.05 s screen flash plays.

---

## 7. UX — VFXParamPanel (HUD)

`F1` toggles the panel. Layout (CanvasLayer → MarginContainer → VBoxContainer):

```
[Preset Slot] [ 1  2  3  4  5  6 ]    <- six toggle buttons, current is highlighted
[Slot Name]   [ "fire"            ]    <- LineEdit (rename the slot)

----- Emission -----
emission_color   [color picker]
lifetime         [slider 0.05 .. 5.0]
start_scale      [slider 0.05 .. 2.0]
end_scale        [slider 0.0  .. 2.0]
gravity_y        [slider -10 .. +10]
spread_radians   [slider 0    .. PI]
noise_strength   [slider 0    .. 2.0]

[Save (S)]  [Load (L)]  [Reset to defaults (R)]  [Cast test (T)]
```

Mouse capture: panel grabs mouse + releases the player camera control while open. `Esc` also closes the panel.

---

## 8. Visual / UX targets

- 60 FPS at 1080p in editor; 60 FPS at 720p web build (single-threaded).
- Each preset must be readable against both bright (sky-lit) and dark (shadowed) zombies — exposed via per-slot `tint_*` colour uniforms.
- HUD (top-left): HP bar, current-preset name, frame time.
- Audio is out of scope V1.

---

## 9. Web export constraints (Godot 4.3)

- Export preset: **Web** (HTML5). `gdscript` only — no C# (Mono Web is unsupported).
- COOP/COEP headers required for threads — Python's `http.server` does not send them, so **single-threaded export** is the safest default (`thread_support=false`).
- Output served from `web_build/` on `http://localhost:8060/`.
- `GPUParticles3D` requires GLES3 — `project.godot` `rendering/renderer/rendering_method.web="gl_compatibility"` confirms support; we test in the smoke run.

---

## 10. Risks & open questions

| Risk | Mitigation |
|---|---|
| `GPUParticles3D` shader differences between Forward+ and Compatibility (Web) | Write the particle shader against `shader_type particles;` core API only. Smoke-test the export early in Phase 6. |
| `character00.fbx` references missing textures | Accept the import warnings (logged in `cell-shade-template/logs.md` LOG-0003); use `mixamo_for_mixamo.fbx` for the rigged player. |
| Six concurrent preset instances at once = particle overdraw | Cap each emitter at `amount=200`. Auto-free emitters 2 s after `emission_finished`. |
| User-edited gradient saved as 1×N texture is platform-fragile | Persist gradient as 8 stops in JSON, regenerate the texture at load time on the target machine. |
| Live `update_live` race vs. emitter lifecycle | `update_live` early-returns if the target emitter has been queue_freed — the factory tracks instance ids in `WeakRef`. |

---

## 11. Acceptance — V1 is done when…

1. Project opens in Godot 4.3 with zero `ERROR` lines in the editor scan.
2. Player walks/runs/jumps; pressing `1..6` selects a preset; LMB casts it from the right hand.
3. At least one zombie spawns, takes VFX damage, and dies.
4. `F1` opens the param panel; moving any slider visibly changes the next cast.
5. `S` writes a preset JSON to `user://presets/`; relaunching the editor reloads it.
6. Web build runs in the browser at `http://localhost:8060/` at ≥30 FPS with all six presets.
7. `logs.md` records every bug-fix iteration along the way.

---

## 12. File outputs (preview of what plan.md will produce)

```
vfx-create-template/
├── info.md                       # this file
├── plan.md                       # build steps
├── logs.md                       # bug log, append-only
├── mixamo_for_mixamo.fbx         # rigged player source
├── model/                        # raw character source files
├── game/                         # the Godot 4.3 project (project.godot lives here)
│   ├── project.godot
│   ├── character_config.json
│   ├── export_presets.cfg
│   ├── assets/{models,animations,zombies,environment}/
│   ├── scenes/{Main,Player,HUD,VFXParamPanel,Zombie,Arena}.tscn
│   ├── scripts/{player_controller,data_loader,combat_manager,
│   │            vfx_factory,vfx_param_panel,zombie,zombie_spawner,
│   │            arena,hud,camera_rig}.gd
│   ├── shaders/vfx_particle.gdshader
│   ├── shaders/lightning_bolt.gdshader
│   ├── presets/{fire,ice,lightning,poison,smoke,magic_burst}.json
│   └── tests/test_vfx_factory.gd, test_data_loader.gd
├── tools/                        # helper scripts (build, export)
└── web_build/                    # output of godot --export-release "Web"
```
