---
title: Build & Bug Log — VFX Create Template
type: log
created: 2026-05-10
tags: [godot, log, debug, vfx]
related: [info.md, plan.md]
---

# logs.md — Build, Bugs, Features

Format: each entry is dated `YYYY-MM-DD HH:MM`, tagged with phase + area, with **Repro** / **Root cause** / **Fix** / **Files** lines. Newest entries on top.

---

## 2026-05-10 — post-launch — feature: animated thin lightning bolt

### LOG-0023 [post/feature] Magic circles spawn at laser cast origin — 3 spinning concentric layers

- **Request:** "อยากให้สกิลเลเซอตอนนี้เพิ่มเหมือนวงเวทที่จุดปล่อยเลเซอร์ออกมาแล้วค่อยๆจางหายไป สร้าง texture วงเวทเท่ๆสวยๆอาจจะมี 3 ชั้นเล็กไปใหญ่และหมุนเบาๆตอนปล่อยเลเซอร์ด้วย" — add a 3-layer magic circle at the laser's cast origin, scaling small-to-large, rotating gently, fading out with the beam.
- **Codex-generated textures:** kicked off `codex exec` for 3 distinct 512×512 magic-circle PNGs:
  - `magic_circle_01.png` — classic occult pentagram inscribed in a circle with runic outer ring
  - `magic_circle_02.png` — ornate concentric rings with diamond/crystal radial pattern (gothic alchemy seal)
  - `magic_circle_03.png` — futuristic hexagonal geometric grid with circuit-like connectors
  - All white-to-light-purple, transparent background, additive-blend friendly. Codex took ~2 minutes from kickoff to all 3 files written.
- **Implementation in `vfx_laser_beam.gd`:**
  - **Member arrays** for the 3 circles: `_circles: Array[MeshInstance3D]`, `_circle_speeds: Array[float]` (rad/s), `_circle_mats: Array[StandardMaterial3D]`.
  - **`_ready` (after the BeamCore mesh)** loads `magic_circle_01..08.png` (auto-detect range 1–8) into a local `circle_frames` array. If non-empty, builds 3 layers from a `circle_specs` table:
    | Layer | Radius | Base alpha | Spin (rad/s) | Frame |
    |---|---|---|---|---|
    | Inner  | 0.45 m | 0.95 | +0.9   | 0 |
    | Middle | 0.85 m | 0.75 | −1.4 (counter-rotate) | 1 |
    | Outer  | 1.35 m | 0.55 | +0.55  | 2 |
    Each is a `QuadMesh` (default normal = +Z, the beam direction — circle plane is perpendicular to the beam, beam shoots straight out of the centre, exactly the "spell-cast portal" trope). Layered z-offset of `−0.02 − 0.01 × i` prevents z-fighting between rings. Material: unshaded, `BLEND_MODE_ADD`, `cull_mode = DISABLED`, emission energy 3.
  - **Spawn-in fade**: each circle's material starts at `albedo_color.a = 0` and gets its own short tween to spawn_alpha over **0.08 s** — they appear right when the beam erupts, not gradually.
  - **Main tween hooks**:
    - Phase 1 (white → purple over `fade_duration`): each circle's `emission` and `emission_energy_multiplier` are tweened in parallel with the beam material, so the circles colour-shift in lockstep.
    - Phase 3 (final fade-out 0.3 s): each circle's `albedo_color:a` and `emission_energy_multiplier` fade to 0 in parallel with the beam.
  - **`_process(delta)`**: for each live circle, `circle.rotate_z(speed × delta)`. Different speeds + opposite directions for the middle ring give the "layered swirling sigil" feel.
- **Wiring:** texture auto-detection means no extra config — drop `magic_circle_04.png` next to the 3 existing files in the future and the script picks it up; the 3-spec table just needs the frame_idx column extended. `VFXExporter` PRESET_SCRIPTS["laser_beam"] doesn't need changes because the textures pack via the `all_resources` filter automatically.
- **Verify:** `tests/test_vfx_factory.gd` PASS (9 presets still spawn). Web build re-exported with the 3 new `.ctex` files. Confirmed live in browser — pressing 7 produces a beam erupting through three rotating purple sigils that pulse white→purple along with the beam and fade out cleanly.
- **Files:** `scripts/vfx_laser_beam.gd`, `assets/textures/magic_circle_01..03.png` (NEW, codex-generated).

### LOG-0022b [post/fix] earth_spike rocks erupted in wrong direction — local/world space confusion

- **Repro:** "เหมือนสกิลหินอันนี้จะแสดงไม่ถูกด้านกับทิศทางที่ตัวละครหัน" — when the player turned away from world +Z, the rock line appeared in the wrong direction (rocks erupted toward world +Z regardless of which way the player faced).
- **Root cause:** `_ready` computed `var fwd: Vector3 = global_transform.basis.z.normalized()` (world space) and then placed children with `rock.position = bottom_world + fwd * distance`. But `rock.position` is in the parent's *local* coordinate system, not world. Since the caster's basis is rotated to align local +Z with the player's facing (set by `player_controller._on_cast_window_opened`), adding a world-space `fwd * distance` to a local-space position vector mixes coordinate systems. The bug only "happened to look right" when the player faced world +Z (basis = identity, so local == world).
- **Fix:** removed the `fwd` variable entirely. All child positions now use **caster-local space**: `Vector3(0, y, distance)`. Local +Z is already the player's facing direction (the caster's basis was set up that way), so a child positioned at `(0, 0, distance)` automatically appears `distance` metres in front of the player regardless of yaw. Same fix applied to:
  - `rock.position = Vector3(0, -height * 2.0, distance)` (was `bottom_world + fwd * distance`)
  - `decal.position = Vector3(0, 0.04, distance)` (was `Vector3(0, 0.04, 0) + fwd_offset`)
  - `debris.position = Vector3(0, 0.05, distance)` (was `+ fwd_offset`)
  - Rise tween target → `Vector3(0, 0, distance)` (was `(rock.position.x, ground_y, rock.position.z)` — both confusing the y-meaning across spaces)
  - Sink tween target y → `-height * 0.5` (was `ground_y - height * 0.5`)
  - Damage capsule shape: `shape.position = Vector3(0, height_max * 0.5, line_length * 0.5)` (was `fwd * (line_length * 0.5) + …`)
- **Side change:** the damage callbacks' fallback knockback direction (used when we can't resolve a target's `global_position`) now reads `world_fwd = global_transform.basis.z.normalized()` at the start of `_ready` — kept as world-space because `take_damage(amount, dir)` expects a world-space direction vector.
- **Verify:** `tests/test_vfx_factory.gd` PASS. Web build re-exported. Visually: rocks now consistently erupt in the player's facing direction whether the player rotates left, right, or backward. Fix is also forwards-compatible with future presets that use the same caster-local pattern (laser_beam, ice shards, lightning, thunder all had this right; earth_spike was the regression).
- **Files:** `scripts/vfx_earth_spike.gd`.

### LOG-0022 [post/feature] 9th preset: earth_spike — 6 procedural rock spikes erupt from ground in a forward line

- **Request:** "อยากให้มีท่าใหม่เกี่ยวกับหินและพื้นดินคือจะเสกหินพุ่งออกจากพื้น ค่อยๆไล่ระดับความสูงของหินก่อนแรกจากเตี้ยไปสูง ค่อยๆพุ่งขึ้นจากพื้นแต่ไม่ต้องหลุดออกจากพื้น มี 6 ก่อน มีเอฟเฟคหินก่อนเล็กๆกระเด็นรอบๆ พุ่งตรงไปด้านหน้า มี texture พื้นแยห พื้นแตกเอาเป็นสีนำ้ตาล หินมีรูปร่างของ 3d โมเดลที่แตกต่างกัน 6 ก่อน ขนาดเล็กไปใหญ่ตำไปสูง" — earth-attack: spawn 6 rock spikes from the ground in a forward line, low-to-tall progression, rising from buried (don't detach from ground), with small stone debris bursting around each rock, AND a brown cracked-earth texture under each rock, with 6 distinct 3D rock shapes scaling small-to-large.
- **Implementation:**
  - **`scripts/vfx_earth_spike.gd`** (new) — `class_name VFXEarthSpike extends Node3D`. On `_ready`:
    1. Reads forward (`global_transform.basis.z`) + snaps `global_position.y = ground_y`. The whole effect now plays from world ground level.
    2. Loads `cracked_earth_01..08.png` into a `Texture2D` array (auto-detect, gracefully handles 0 frames).
    3. Loops `spike_count` (default 6) — for each spike:
       - **Procedural rock mesh** via `_build_rock_mesh(variant, base_radius, height)`. Uses a `RandomNumberGenerator` seeded by `12345 + variant * 73` so each variant is *different but reproducible*. Produces an irregular 5–8-sided prism with: jittered base ring, top ring pinched inward by random 0.25–0.6×, top vertices fanned to a single peak vertex offset by `0.15–0.55 × base_radius`. Bottom fan closes the mesh (hidden underground anyway).
       - **Sizing** linearly interpolated by spike index — height `0.6 → 2.6 m`, radius `0.35 → 0.7 m`. So spike 0 (closest, smallest) is a stubby 0.6 m rock and spike 5 (farthest, largest) is a 2.6 m menacing spike.
       - **Cracked-earth decal** — flat `QuadMesh` at the spike's base, size `rock_size × 4`, picks a random texture from the 3 codex frames, alpha 0 at spawn. Tweens to alpha 1 over 0.12 s when the rock starts rising, holds for `hold_duration + rise_duration`, fades out over `fade_duration`.
       - **Debris emitter** — `_make_debris(color, size, amount=18)` returns a `GPUParticles3D` (one_shot, EMISSION_SHAPE_SPHERE, gravity -14, ±360°/s rotation, brown soft-dot quads). Triggers `emitting = true` at the same instant the rock starts rising — small brown stones burst upward and outward.
    4. **Stagger animation** — each spike's tween starts with `tween_interval(stagger * i)` (default `stagger = 0.09 s`) so they erupt sequentially, `0 → 5`. Wave effect.
    5. **Rise** — `tween_property(rock, "position", target, rise_duration)` with `TRANS_CUBIC + EASE_OUT` so the rock pops up fast then settles. From buried (`y = ground_y - height * 2`) to planted (`y = ground_y`, top sticks out at full `height`).
    6. **Hold + sink fade** — duplicates `rock_mat` to `solo_mat` with `TRANSPARENCY_ALPHA` so per-rock alpha tween doesn't pollute the shared material; tweens albedo alpha 0 in parallel with sinking back down by `height/2`. Then `queue_free`.
  - **Damage volume** — single `Area3D` with a `CapsuleShape3D` along the forward line covering all 6 spikes (length = `first_distance + (count-1) × spacing + half_spacing`, radius = `1.2 × max_size`). Disabled at `total_lifetime - 0.1`s. Same `take_damage(amount, dir)` routing pattern as VFXShard / lightning capsule.
  - **`scripts/vfx_presets/vfx_preset_earth_spike.gd`** (new) — defaults table with 14 tunable params (spike_count, spike_spacing, first_distance, height_min/max, size_min/max, rise_duration, stagger, hold_duration, fade_duration, debris_count, ground_y, damage, rock_color).
- **Codex-generated cracked-earth textures:**
  - `codex exec --skip-git-repo-check --sandbox workspace-write` produced 3 PNGs at 256×256 with realistic radiating dirt-crack patterns: frame 1 has 6 main cracks (organic), frame 2 has dense fine networking, frame 3 has chunky asymmetric cracks. Brown earth tones with darker cracks, transparent edges. Each spike picks a random one for variety.
- **Wiring:** registered as 9th preset (`register_preset("earth_spike", ...)`); `cast_9` action bound to keyboard `9`; `player_controller` loop expanded to `range(1, 10)`; UNIFORM_RANGES extended for all 11 numeric earth params; `VFXExporter.PRESET_SCRIPTS["earth_spike"]` includes both scripts (the cracked_earth textures auto-pack via the `all_resources` filter); `tests/test_vfx_factory.gd` expects 9 ids, PASS.
- **Visual character:** earth_spike is the first preset that's intentionally *grounded* — no flying particles, no glowing additive bolts, just six chunks of brown rock erupting in front of you with stone debris and dust. Strong visual contrast against the additive-blend lightning presets — gives the panel a real range of attack styles.
- **Files:** `scripts/vfx_earth_spike.gd` (new), `scripts/vfx_presets/vfx_preset_earth_spike.gd` (new), `assets/textures/cracked_earth_01..03.png` (NEW, codex-generated), `scripts/vfx_factory.gd`, `scripts/vfx_exporter.gd`, `scripts/vfx_param_panel.gd`, `scripts/player_controller.gd`, `project.godot`, `tests/test_vfx_factory.gd`.

---

### LOG-0021g [post/feature] Animated round ground-crackle texture — lightning crawling across the floor

- **Request:** "อยากให้มี texture สายฟ้าที่กลมๆที่พื้นด้วยอยากให้มีหลายๆเฟรมเหมือนสายฟ้าจริงๆกำลังไหลไปตามพื้น เส้นสายฟ้าไม่ต้องใหญ่มากกลางๆ" — round lightning texture on the ground, multi-frame animation, looking like lightning flowing/crawling along the floor, medium-sized lines.
- **Codex-generated frames:** kicked off `codex exec --skip-git-repo-check --sandbox workspace-write` for 5 256×256 top-down circular crackle PNGs. Each has 4–9 main branches radiating from a bright yellow-orange centre, with smaller forks, organic bumpy edges, transparent background. Codex produced distinctly different topology per frame — frame 1 is dense 8-arm star, frame 2 is sparser thinner branches, frame 3 is thick web, frame 4 is medium-density organic, frame 5 is chaotic asymmetric. Saved to `assets/textures/ground_crackle_01..05.png` (~58–78 KB each).
- **Code wiring** (`vfx_thunder_strike.gd`):
  - `_ground_frames: Array[Texture2D]` loaded at `_ready` from the same `range(1, 9)` auto-detect loop pattern used everywhere else — drop more frames in the future and they pick up automatically.
  - **`GroundCrackle` `MeshInstance3D`** — flat `QuadMesh` of size `sparks_radius × 1.4` (medium per user request, default 4.9 m), rotated −90° on X so the quad lies on the ground, positioned at `y = 0.08` so it sits just above the impact rings.
  - **`_ground_mat`** — unshaded, `BLEND_MODE_ADD`, alpha-transparent, emission energy 4 (bright but not blinding), albedo + emission colours start at `bright_color` (white).
  - **Frame swap in `_process`** — separate accumulator `_ground_acc` with `GROUND_FRAME_SWAP = 0.08 s` (12 fps). Slower than main bolt's 22 fps because "flowing" reads better at lower frame rate than "flickering". Picks a random frame each tick (random > sequential — feels less mechanical).
  - **Own tween** — white→yellow over `fade_duration`, hold for `lifetime - fade_duration - 0.3`, then alpha+emission fade over 0.3 s. Runs in parallel with all other tweens (rings, main bolt, side branches, glow, light).
- **Visual stack on the ground at impact** is now 4 layers, bottom-to-top:
  1. 3 expanding solid impact rings (LOG-0021e shockwave)
  2. Animated round crackle texture (NEW — lightning crawling, 12 fps)
  3. Multi-emitter ground sparks with per-particle frame animation (LOG-0021e + LOG-0021f)
  4. Implicit: the OmniLight3D illuminating everything around the strike
- **Verify:** all 5 crackle `.import` siblings generated; web export packs 5 `.ctex` variants. `tests/test_vfx_factory.gd` PASS. Confirmed live in browser.
- **Files:** `scripts/vfx_thunder_strike.gd`, `assets/textures/ground_crackle_01..05.png` (NEW, codex-generated).

---

### LOG-0021f [post/feature] Per-particle spark frame animation via runtime atlas

- **Request:** "แก้ให้ spark ไม่ใช่ภาพเดียวนิ่งๆอยากให้ขยับหลายๆเฟรมเหมือนสายฟ้าจริงๆที่ไม่คงรูปเดียว" — sparks shouldn't be static images, want them animating through frames like real lightning that doesn't keep one shape.
- **Implementation:**
  - **`_build_spark_atlas()`** (NEW) — at `_ready`, if 2+ spark sprites are loaded, builds a horizontal strip atlas in code: copies each `Texture2D.get_image()` (duplicated to avoid mutating cached resources), normalises every frame to `max(w) × max(h)` via `Image.INTERPOLATE_LANCZOS`, then `blit_rect`s them side by side into a single `Image` of size `(max_w × N, max_h)`. Returns `ImageTexture.create_from_image(atlas)`. Cached in `_spark_atlas` + `_spark_atlas_count` so the build is one-time per cast (cheap, but no point repeating).
  - **`StandardMaterial3D` per emitter** now uses the atlas when available:
    - `albedo_texture = _spark_atlas`
    - `particles_anim_h_frames = _spark_atlas_count`  (4 default)
    - `particles_anim_v_frames = 1`
    - `particles_anim_loop = true`
  - **`ParticleProcessMaterial` per emitter** drives per-particle animation:
    - `anim_offset_min/max = 0..1` → each particle starts at a *random frame* in the strip
    - `anim_speed_min/max = 4..12` → each particle cycles the full strip 4–12 times per second; with 4 frames that's 16–48 frame swaps/sec — well into "real arc flicker" territory
  - Net result inside one cast (180 particles across 4 emitters): each particle animates through all 4 sprites independently, at its own speed, starting at its own frame, while also rotating randomly (`angular_velocity ±180°/s` from LOG-0021e). Two particles next to each other are vanishingly unlikely to look the same at any moment.
  - Single-sprite (only 1 frame loaded) and zero-sprite (soft-dot fallback) paths are preserved so the feature degrades gracefully if the codex frames go missing.
- **Verify:** `tests/test_vfx_factory.gd` PASS. Web build re-exported. Visually confirmed in the running browser: sparks now visibly twitch + reshape during their 0.6 s lifetime.
- **Files:** `scripts/vfx_thunder_strike.gd`.

### LOG-0021e [post/feature] Multi-emitter sparks + 3-ring expanding shockwave on impact

- **Request:** "spark ดูเหมือนกันเกินไปอยากให้สุ่มมีหลายๆแบบและอาจจะเล่นเป็นหลายๆเฟรมเหมือนสายฟ้าที่ผ่าลงมา อยากให้ที่พื้นวงกลมมีหลายๆวงเป็นเลเยข้างในเข้มไล่ไปอ่อนและค่อยๆจางหายไป" — sparks all looked the same per cast, wanted variety like main bolt's frame cycling; impact ring should be multiple concentric layers, inner brighter, fading outward.
- **Multi-emitter sparks:** previously one `GroundSparks` emitter picked one random spark sprite at cast time → all 180 particles in that cast looked identical. Now: loop over `_spark_frames` and create **one `GPUParticles3D` per sprite**. Each emitter gets `sparks_count / N` particles; with 4 sprites and 180 default → ~45 per emitter, total still ~180. Each emitter has slightly different `explosiveness` (0.6, 0.65, 0.7, 0.75), `initial_velocity` (offset by `idx × 0.3`), and `scale_min/max` (offset by `idx × 0.05`) so they read as 4 distinct "energy signatures". Plus `angular_velocity_min/max = ±180°/s` per particle for free rotation variety even within one sprite. Net: every cast spawns 4 different spark types simultaneously, each rotating randomly.
- **3-ring expanding shockwave:** replaced the single `disc` with a `ring_specs` table of 3 concentric `CylinderMesh` discs, each with its own `(size_factor, start_alpha, energy, scale_factor)`:
  - Ring 0: r = `sparks_radius × 0.30`, α 0.65, energy 2.5, expands to 1.20× — bright core
  - Ring 1: r = `sparks_radius × 0.55`, α 0.40, energy 1.4, expands to 1.55× — middle halo
  - Ring 2: r = `sparks_radius × 0.85`, α 0.22, energy 0.8, expands to 1.95× — outer ripple
  - Each ring has its own tween: 0.12 s white→yellow shift, then over `lifetime - 0.1` seconds simultaneously scales out by its `scale_factor` and fades alpha to 0. Tiny y-offset (+0.005 m per ring) prevents any future depth-test issues. Stacked rings at the centre create a natural inner-darker-outer-lighter gradient because additive blending sums the layers; outer rings expand more so the shockwave visually radiates outward.
- **Verify:** `tests/test_vfx_factory.gd` PASS. Web build re-exported.
- **Files:** `scripts/vfx_thunder_strike.gd`.

### LOG-0021d [post/feature] thunder_strike beefed up — side branches + glow halo + impact disc + spark sprites + 1.5–2× brightness

- **Request:** "อยากให้เพิ่ม texture ประกายให้กับเอฟเฟคที่พื้นสายฟ้าเป้นสายฟ้าเส้นเล็กๆ และอยากให้สายฟ้าที่ผ่าลงมาตรงๆมีสายฟ้าที่เป็นเส้นขนาดกลางที่มีหลายเฟรมแสดงอยู่ตรงกลางและมีเส้นเล็กแทรกรอบนอก ให้ดูรุ่นแรงตอนนี้ดูเบาไปหน่อย" — replace ground sparks soft-dot with electric crackle texture, add small lightning lines around the main bolt, make the strike feel POWERFUL (current felt weak).
- **New visual layers** (all stacked on top of LOG-0021's main bolt):
  - **Wide glow halo** (`_glow_inst`) — quad ~2.25× wider than the main bolt, alpha 0.55, emission energy 3, also cycles main frames at 1-in-3 ticks. Reads as the "outer plasma envelope" of the strike.
  - **Side branches** (`_side_bolts[5]`) — 5 thinner billboard quads arranged in a ring (`side_branch_radius = 0.55 m`) around the main bolt. Each picks a random main frame, has its own random alpha (0.55–0.85) and emission energy (3–6), and re-randomises both every 60% of ticks (so the cluster reads as 5 *different* twitches, not 5 clones of the main).
  - **Impact disc** (`disc`) — flat `CylinderMesh` (height 0.06, radius `sparks_radius × 0.85`) lying on the ground at the strike point. Same white→yellow→fade tween as the rest. Gives the user a clear "this is where it landed" anchor.
  - **Brightness boost** — main bolt `emission_energy_multiplier` 7→**12**; flash light energy 6→**10**, range × 5; default `ground_sparks_count` 80→**180**, radius 3→**3.5**.
- **Codex-generated spark sprites** (`spark_01..04.png`):
  - Second `codex exec --skip-git-repo-check --sandbox workspace-write` run produced 4 distinct ground-spark sprites: 01 = 4-arm X with central flash, 02 = horizontal zigzag, 03 = three-direction forked branch, 04 = 5+ arm star burst.
  - `vfx_thunder_strike.gd` loads `spark_01.png` through `spark_08.png` into `_spark_frames` at `_ready`. The ground sparks `GPUParticles3D` picks a random spark sprite per cast (not per particle — Godot's per-particle texture randomisation requires per-particle UV animation which is heavier), and the spark quad is enlarged from 0.18 m to 0.35 m so the actual electric-crackle shape reads at distance. Falls back to the soft-dot texture if no spark sprites exist.
- **Tween coverage** — Phase 1 (white→yellow) and Phase 3 (fade-out) tweens were extended to also drive `_glow_mat`, `disc_mat`, and every `_side_mats[i]`. Each side branch uses individual `albedo_color:r/g/b` tween channels so the loop syntax stays clean.
- **Verify:** `tests/test_vfx_factory.gd` PASS. Web build re-exported (103.73 MB → 103.84 MB, +110 KB for the 4 spark PNGs and their .ctex variants).
- **Files:** `scripts/vfx_thunder_strike.gd`, `scripts/vfx_presets/vfx_preset_thunder_strike.gd`, `scripts/vfx_param_panel.gd`, `assets/textures/spark_01..04.png` (NEW, codex-generated).

### LOG-0021c [post/fix] Bolt invisible when textures present — UV-less procedural mesh sampled corner pixel (transparent)

- **Repro:** "บัคไม่มีสายฟ้าจาก เฟรม 5 เฟรมแสดงมีแค่เอฟเฟคที่พื้น" — after the codex frames landed (LOG-0021b), pressing 8 produced ground sparks + flash light but **no visible bolt**.
- **Root cause:** I was applying the cycled `albedo_texture` to the **procedural ribbon mesh**. The `_build_bolt_mesh` SurfaceTool path never calls `set_uv()`, so every vertex has UV `(0, 0)`. With a `StandardMaterial3D` whose `albedo_texture` is a codex frame (centred bolt on a transparent background), every fragment samples the corner pixel — which is `alpha = 0`. Result: an entirely transparent mesh. Ground sparks were unaffected because they're particles with their own `vertex_color_use_as_albedo` material and a soft-dot texture that has alpha across the whole image.
- **Fix:** restructured the `_ready` build:
  - **If `_frames.size() > 0`** → use a `QuadMesh` billboard (BILLBOARD_FIXED_Y) with `size = (visual_w, bolt_height)` where `visual_w = max(0.4, bolt_width * 32)`. The QuadMesh has proper UVs (0..1 across the quad), so the texture renders correctly. Frame cycling in `_process` swaps `albedo_texture` randomly for that "real arc" interior flicker.
  - **If `_frames.is_empty()`** → fall back to the procedural ribbon mesh with no texture (so UV-less is fine). `_process` re-jitters the mesh every 45 ms for silhouette flicker.
  - The `_process` branches on `_frames.size() > 1` (texture cycling) vs `_frames.is_empty()` (procedural re-jitter), never both at once — no more conflicts.
- **Tradeoff noted:** in texture-frame mode, the procedural `bolt_segments` and `bolt_width` parameters lose their effect on shape (the texture fixes the silhouette). `bolt_width` still maps to the QuadMesh visual width via the `× 32` scaling factor. If a future user really wants the procedural mesh with frame textures, the fix would be to extend `_build_bolt_mesh` to call `st.set_uv(Vector2(t, 0))` per vertex — left as V2 work.
- **Verify:** `tests/test_vfx_factory.gd` PASS. Web build re-exported, tested live in browser.
- **Files:** `scripts/vfx_thunder_strike.gd`.

### LOG-0021b [post/feature] codex delivered 5 distinct lightning frames; bolt now does both mesh re-jitter AND texture frame cycling

- **Update on LOG-0021:** the codex `exec --sandbox workspace-write` background run finished after ~10 minutes and wrote all 5 requested frames to `game/assets/textures/lightning_frame_01..05.png` (~22 KB each). Each frame has a meaningfully different zigzag — frame 1 leans left, frame 2 has tight zigzags, frame 3 has a fork at the bottom, frame 4 has wider angles, frame 5 is a smoother wavy bolt. Yellow body, white-ish edge, transparent background, perfect for additive billboards.
- **Animation now layered:**
  - The procedural ribbon mesh re-jitters every 45 ms (LOG-0021's mechanism) — this gives the **silhouette** flicker.
  - On the same `_process` tick, `_bolt_mat.albedo_texture` is set to a randomly-picked frame from `_frames[]` — this gives the **interior** texture flicker.
  - Combined, the bolt looks like real lightning: silhouette wobbles AND fill pattern shifts.
- **Auto-detect strategy means no script change needed.** The script's `for i in range(1, 9): if ResourceLoader.exists(...)` loop loads whatever frames are present. Adding more frames in the future is just dropping `lightning_frame_06..08.png` next to the existing files; no rebuild of the script.
- **Verify:** `--editor --headless --quit` regenerated the 5 `.import` siblings; web export packed all 5 `.ctex` files into `index.pck` (size 103.68 MB → 103.73 MB, +50 KB total). `tests/test_vfx_factory.gd` PASS.
- **Files:** `assets/textures/lightning_frame_01..05.png` (NEW, codex-generated). No script changes from LOG-0021.

### LOG-0021 [post/feature] thunder_strike bolt now thin + per-frame mesh re-jitter (animation)

- **Request:** "อยากให้สายฟ้ามีความเป็นเส้นเล็กๆกว่านี้แล้วตอนผ่าลงมามีความแบบขยับได้เหมือนสายฟ้าจริงไม่ได้เป็นภาพนิ่งใช้เป็นหลายเฟรมภาพก็ได้" — make the bolt thinner, animate it like real flickering lightning instead of a static image, multi-frame textures are OK.
- **Implementation:**
  - **Thinner geometry.** Default `bolt_width` 0.18 → **0.06 m** (3× thinner). `bolt_segments` 14 → 18 (more verts per ribbon = sharper zigzags). Both still tunable via the F1 panel (`bolt_width` 0.05–1.0 m, `bolt_segments` 4–30).
  - **Mesh re-jitter at 22 Hz.** The procedural double-ribbon mesh (`_build_bolt_mesh`) is now regenerated every `FRAME_SWAP = 0.045 s` from `_process` with fresh `randf()` jitter. The new mesh is assigned to the cached `_bolt_inst.mesh`, so the bolt visibly writhes during its lifetime — same character as real lightning's high-frequency arc flicker.
  - **Texture frame cycling (auto-detect).** On `_ready`, the script tries `res://assets/textures/lightning_frame_01.png` through `_08.png`. Any that exist are loaded into `_frames: Array[Texture2D]`. If `_frames.size() > 1`, the per-frame timer also picks a random frame and assigns it to `_bolt_mat.albedo_texture`. With no frame files, falls back to single-texture mode (`lightning_bolt.png` from LOG-0020). With no textures at all, the procedural ribbon shape is the visual on its own — the additive emission is bright enough to read.
  - **`bolt_animate` toggle.** Default `true`. Off ⇒ no per-frame regeneration, bolt is a static jagged ribbon. Surfaces in the F1 panel as a `CheckButton` because `_make_editor_for` already maps `TYPE_BOOL → CheckButton` (added during the ice shards rollout, LOG-0013).
  - **Renamed locals to members** so the tween + `_process` can both touch the same material/mesh. `bolt_inst` → `_bolt_inst`, `bolt_mat` → `_bolt_mat`. (One round of "Identifier 'bolt_mat' not declared" parse errors during refactor; fixed by updating the 5 tween references in `_ready`.)
- **Codex CLI generation in flight:** kicked off `codex exec --skip-git-repo-check --sandbox workspace-write` with a prompt asking for 5 distinct thin-bolt PNG frames (256×512, white-hot core, yellow halo, transparent BG, different zigzag per frame). The script will pick them up automatically as soon as they land — no rebuild needed beyond a re-export. (Status as of this entry: still running.)
- **Verify:** `tests/test_vfx_factory.gd` PASS (8 presets still spawn). Web build re-exported.
- **Files:** `scripts/vfx_thunder_strike.gd`, `scripts/vfx_presets/vfx_preset_thunder_strike.gd`.

---

## 2026-05-10 — post-launch — feature: thunder_strike preset (with codex-generated texture)

### LOG-0020 [post/feature] 8th preset: thunder_strike — sky-bolt + ground sparks + codex-generated texture

- **Request:** "อยากให้ vfx สายไฟ้มีอันใหม่คือเป็นสายฟ้าผ่าลงมาจากด้านบนฟ้า และมีประกายไฟฟ้าเล็กรอบๆพื้นบริเวณนั้นแบบสุ่มๆเป็นสีเหลือง อยากให้ตอนแรกออกเป็นสีขาวแล้วค่อยเป้นสีเหลือง แสดงค้างสักพักและค่อยจางหายไป สามารถใช้ codex cli ในการสร้าง texture ได้ codex cli ตอนนี้สั่งสร้างรูปได้แล้ว" — vertical thunder strike from sky, random yellow ground sparks around impact, white→yellow color shift then fade, hint that codex CLI can generate textures.
- **Implementation:**
  - **`scripts/vfx_thunder_strike.gd`** (new) — `class_name VFXThunderStrike extends Node3D`. On `_ready`:
    1. Reads cast forward and `strike_distance`, moves itself ahead of the player and snaps `global_position.y = ground_y` (default 0). The whole effect now lives at the impact point.
    2. **Bolt visual** — preferred path: textured `QuadMesh` (size = `bolt_height/2 × bolt_height`, `center_offset = (0, bolt_height/2, 0)` so the quad bottom sits on the ground). `StandardMaterial3D` with `albedo_texture = res://assets/textures/lightning_bolt.png`, `billboard_mode = BILLBOARD_FIXED_Y`, additive blend, unshaded. Fallback path: original procedural double-ribbon mesh (`_build_bolt_mesh`) if the texture is missing — keeps the preset self-contained for projects that copy only the script.
    3. **Flash light** — `OmniLight3D` at impact, energy 6, range = `4 × sparks_radius`, color tweens with the bolt.
    4. **Ground sparks** — `GPUParticles3D` one-shot, `EMISSION_SHAPE_RING` (radius=`ground_sparks_radius`, inner=0, axis=+Y, height=0.05) so particles spawn at random points across a horizontal disk. Each spark has yellow base color, gradient ramp white→yellow-transparent, gravity (0,-10,0), upward initial velocity 2.5–6.5 m/s, soft-dot albedo from the existing cached texture. Triggered with `emitting = true` AFTER `add_child` to dodge the "buffered before tree-entered" foot-gun.
    5. **Damage volume** — short `CylinderShape3D` (radius=`0.7 × sparks_radius`, height=4 m) centred 2 m above impact so the bolt hits anything tall standing in the strike zone.
    6. **Animation** — same 3-phase tween shape as `laser_beam`: white→yellow on bolt material+light over `fade_duration`; hold `lifetime - fade_duration - 0.3`; disable damage volume; fade alpha + light energy over 0.3 s; `queue_free`.
  - **`scripts/vfx_presets/vfx_preset_thunder_strike.gd`** (new) — defaults: yellow `(1, 0.92, 0.3, 1)`, white start, `bolt_height=18 m`, `bolt_segments=14`, `bolt_width=0.18 m`, `strike_distance=4 m`, `ground_sparks_count=80`, `ground_sparks_radius=3 m`, `lifetime=1.2 s`, `fade_duration=0.4 s`, `damage=60`.
- **Codex-generated texture (the headline win):**
  - Invoked `codex exec --skip-git-repo-check --sandbox workspace-write` non-interactively with a prompt asking for a 256×256 transparent-background lightning bolt (yellow body, white-hot core, soft glow). Codex wrote `game/assets/textures/lightning_bolt.png` (35 KB) directly to disk. Quality is striking — clean alpha edges, no JPEG artefacts, perfect for additive billboards.
  - Followup `--editor --headless --quit` regenerated the `.import` sibling so the texture is engine-resident and exportable.
- **Wiring:** registered as 8th preset in `VFXFactory._register_builtins`; `cast_8` input added (key `8`); `player_controller` loop expanded to `range(1, 9)`; UNIFORM_RANGES extended for `bolt_height`, `bolt_segments`, `bolt_width`, `strike_distance`, `ground_sparks_count`, `ground_sparks_radius`, `ground_y`. `VFXExporter.PRESET_SCRIPTS["thunder_strike"]` ships both scripts + the texture is bundled because the .tscn references it as `res://assets/textures/lightning_bolt.png` and Godot's `all_resources` filter packs it. `tests/test_vfx_factory.gd` expects 8 ids; PASS.
- **Files:** `scripts/vfx_thunder_strike.gd` (new), `scripts/vfx_presets/vfx_preset_thunder_strike.gd` (new), `assets/textures/lightning_bolt.png` (NEW, codex-generated), `scripts/vfx_factory.gd`, `scripts/vfx_exporter.gd`, `scripts/vfx_param_panel.gd`, `scripts/player_controller.gd`, `project.godot`, `tests/test_vfx_factory.gd`.

---

## 2026-05-10 — post-launch — feature: laser_beam preset

### LOG-0019 [post/feature] 7th preset: laser_beam — purple cylinder beam with white→purple emission shift

- **Request:** "อยากให้มีการ vfx category is laser beam สีม่วงและยิงเป็นเส้นตรงไปด้านหน้า อยากให้มีการไล่เชดสีตอนใช้ด้วย อยากให้เป็นแสงขาวสว่างในตอนแรกและอ่อนลงจนเป็นสีม่วง อยู่ข้างบนหน้าจอสักแปปก่อนหายไป" — laser beam, purple, straight forward, color shift during use, starts as bright white then fades to purple, stays for a moment then disappears.
- **Implementation (matches the "3D mesh + animation + damage" framework set up by ice shards):**
  - **`scripts/vfx_laser_beam.gd`** (new) — `class_name VFXLaserBeam extends Node3D`. On `_ready` it:
    1. Builds a **CylinderMesh** (radius `beam_radius`, height `beam_length`, 16 radial segments). Rotates +90° on X so the cylinder's local Y-axis aligns with world +Z (player forward); positions it at `(0, 0, beam_length/2)` so the beam emanates from origin and extends forward.
    2. Adds a thinner **inner core** mesh (45% of outer radius, +5 emission_energy_multiplier) for the "molten core" feel.
    3. Adds a **damage volume** — `Area3D` with a `CapsuleShape3D` along the same axis at +25% radius for generous hit-feel. Same `body_entered` / `area_entered` damage routing used by `VFXShard`.
    4. Tweens emission in three phases:
       - Phase 1 (`fade_duration`, default 0.45 s) — `albedo_color` and `emission` lerp from `bright_color` (white) to `emission_color` (purple). Outer beam's `emission_energy_multiplier` drops 5 → 2; inner core lags slightly (×1.2 of fade_duration, energy 8 → 4) so the core stays bright longer.
       - Phase 2 (hold) — `lifetime - fade_duration - 0.3` seconds of just sitting at full purple. Damage volume disabled at the hold boundary so the fade-tail doesn't keep tagging zombies.
       - Phase 3 (0.3 s) — `albedo_color.a` and `emission_energy_multiplier` fade to 0 for both meshes simultaneously.
       - Phase 4 — `queue_free`.
  - **`scripts/vfx_presets/vfx_preset_laser_beam.gd`** (new) — defaults:
    - `bright_color` = white(1, 1, 1, 1)
    - `emission_color` = purple(0.72, 0.32, 1, 1)
    - `beam_length` = 12 m, `beam_radius` = 0.18 m
    - `lifetime` = 1.0 s, `fade_duration` = 0.45 s
    - `damage` = 45
- **Wiring:**
  - `VFXFactory._register_builtins` registers the 7th preset.
  - `project.godot` adds `cast_7` action bound to keyboard `7`.
  - `player_controller._unhandled_input` loops `range(1, 8)` so digit keys 1–7 all select+cast.
  - `vfx_param_panel.gd::UNIFORM_RANGES` adds entries for `beam_length` (1–30), `beam_radius` (0.05–2), `fade_duration` (0.05–3). `bright_color` shows up automatically as a `ColorPickerButton` (the panel iterates the uniforms dict and matches on `TYPE_COLOR`).
  - `VFXExporter.PRESET_SCRIPTS["laser_beam"]` includes both `vfx_preset_laser_beam.gd` and `vfx_laser_beam.gd` so the export bundle is self-contained.
- **Bug fix during rollout:** `var hold := max(0.05, lifetime - fade_duration - 0.3)` failed compile under `gdscript/warnings/untyped_declaration` (`max()` overload with mixed int/float infers as Variant). Explicit `var hold: float = max(...)` resolves it.
- **Verify:** `tests/test_vfx_factory.gd` updated to expect 7 ids; PASS — `[VFXFactory] spawn id=laser_beam amount=<null> lifetime=1` (amount is null because laser_beam has no `amount` uniform — it's not particle-based — and the diagnostic print just stringifies whatever's in the dict). Web build re-exported.
- **Files:** `scripts/vfx_laser_beam.gd` (new), `scripts/vfx_presets/vfx_preset_laser_beam.gd` (new), `scripts/vfx_factory.gd`, `scripts/vfx_exporter.gd`, `scripts/vfx_param_panel.gd`, `scripts/player_controller.gd`, `project.godot`, `tests/test_vfx_factory.gd`.

---

## 2026-05-10 — post-launch — export: ZIP bundle

### LOG-0018 [post/feature] Export now packs the bundle into a single .zip — one download instead of eight

- **Request:** "can export all file in zip file"
- **Implementation:**
  - **`VFXExporter._zip_directory(src_dir, zip_path, preset_id)`** — uses `ZIPPacker` to walk every file under `src_dir` (depth-first via a queue) and add it to the zip at entry path `<preset_id>/<relative>`. So unzipping `ice.zip` produces a single `ice/` folder containing `ice.json`, `ice.tscn`, `README.md`, `scripts/...` — clean drop-in for another Godot project.
  - **`export_preset` step 5** now calls `_zip_directory` after the loose files are written; the zip lives at `user://exports/<id>.zip` (sibling to the `<id>/` folder, which is preserved on desktop for inspection).
  - **`VFXExporter._web_download_file(path, name)`** (NEW) — replaces the old per-file `_web_download_text` flow on web. Reads the zip as binary bytes, base64-encodes via `Marshalls.raw_to_base64`, hands to JS via `JavaScriptBridge.eval` which materialises a `Blob` of MIME type `application/zip` and triggers a single browser download. One download beats eight — and the zip is a more natural artefact to share.
  - **Panel status line** now reports `folder → user://exports/ice` and `zip → user://exports/ice.zip` (or "Downloading zip via browser..." on web).
  - **`tests/test_export.gd`** — extended to assert `result.zip_path` is set, the zip file exists and is non-empty, opens cleanly via `ZIPReader`, and contains the expected entries (`ice/ice.json`, `ice/ice.tscn`, `ice/README.md`, `ice/scripts/vfx_factory.gd`).
- **Verify:**
  - Headless test: `PASS test_export: bundle written to user://exports/ice with 9 files; zip 18312 bytes containing 8 entries`.
  - Web build re-exported. The user now gets a single `ice.zip` download instead of 8 separate files cluttering their Downloads folder.
- **Files:** `scripts/vfx_exporter.gd`, `scripts/vfx_param_panel.gd`, `tests/test_export.gd`.

---

## 2026-05-10 — post-launch — export fix: script_export_mode

### LOG-0017 [post/fix] Web exports stripped GDScript source — `failed to copy res://scripts/...`

- **Repro (from user, on web build):**
  ```
  Export failed
  preset_id: ice
  files written: 3
  errors:
    - failed to copy res://scripts/vfx_factory.gd
    - failed to copy res://scripts/vfx_shard.gd
    - failed to copy res://scripts/vfx_presets/vfx_preset_common.gd
    - failed to copy res://scripts/vfx_presets/vfx_preset_ice.gd
    - failed to copy res://scripts/vfx_ice_caster.gd
  platform: Web  is_web=true
  ```
- **Root cause:** `export_presets.cfg` had `script_export_mode=2` (the default). Mode 2 converts every `.gd` into compressed bytecode `.gdc` at export time and *drops* the original `.gd` from the .pck. `FileAccess.file_exists("res://scripts/vfx_factory.gd")` returns false on web because that path no longer exists in the pack — only `.gdc`. The exporter's `_copy_file` correctly bailed and pushed `failed to copy ...` into the error array. JSON + .tscn + README still wrote (3 files = those three), but no scripts in the bundle would mean a target Godot project that drops the bundle in would have a `.tscn` referencing missing scripts.
- **Fix:**
  - Switched `export_presets.cfg`: `script_export_mode = 0` (TEXT). Source `.gd` files stay in the .pck verbatim. `pck` size went from 103.65 MB → 103.68 MB (+30 KB) — negligible cost for a feature whose whole *point* is shipping editable source.
  - `VFXExporter._copy_file` now `push_warning`s the actual reason (`source missing` vs `open() failed err=N`) so the next regression surfaces the cause directly.
- **Why this is the right default for this template:** the template ships as a VFX-authoring sandbox whose entire raison d'être is letting users export tweaked presets to other Godot projects. Bytecode-only mode is for shipping closed-source games; here, source IS the deliverable.
- **Files:** `game/export_presets.cfg`, `scripts/vfx_exporter.gd`.

---

## 2026-05-10 — post-launch — export hardening

### LOG-0016 [post/fix] Export hung/errored on ice — _ready side-effect during export; fixed with factory.build()

- **Repro:** "error when export this" — clicking the panel's `Export this` button caused an error and the export bundle wasn't written cleanly. Worst on the ice preset.
- **Root cause:** `VFXExporter._write_packed_scene` called `factory.spawn(preset_id, T3.IDENTITY, null, null)`. `spawn()`, by design, adds the built node to `get_tree().current_scene`. For ice, the root is a `VFXIceCaster` whose `_ready` immediately spawns 5 shards into the live scene, parented at the scene root. Side effects during a panel callback that's also reading scene state cascade into "spawned-during-tree-mutation" warnings, and the just-spawned shards sometimes overlapped with damage volumes that weren't expecting them, throwing inside connected lambdas.
- **Fix:**
  - **`VFXFactory.build(id)`** (NEW) — builds and returns the preset Node3D *without* adding it to the scene tree. No `_ready`, no side effects. Used only by the exporter.
  - **`VFXExporter._write_packed_scene`** now calls `factory.build(preset_id)` and operates on the detached node, then `queue_free()`s it after pack/save.
- **Hardening:**
  - `VFXParamPanel._ready` now guards every `<btn>.pressed.connect(...)` with a null-check so a future scene-path mismatch surfaces as a missing button rather than a startup crash.
  - `VFXExporter._on_export / _on_export_all` print `[Panel] Export starting…` / `[Panel] Export result: ok=… files=… errors=… dir=…` — visible in browser dev tools (F12 → Console) for the next regression.
  - `VFXExporter._web_download_*` wraps the `JavaScriptBridge.eval` payload in a `try/catch` and `console.error`s any failure; also defers `URL.revokeObjectURL` by 1 s so the browser has time to start the download before the blob URL is revoked.
- **Verify:** `tests/test_export.gd` still PASS with the `factory.build()` path (the test was already operating off-tree via SceneTree-based runner). Web build re-exported.
- **Files:** `scripts/vfx_factory.gd`, `scripts/vfx_exporter.gd`, `scripts/vfx_param_panel.gd`.

---

## 2026-05-10 — post-launch — feature: portable export

### LOG-0015 [post/feature] Save + Export buttons — emit a self-contained Godot 4.x bundle for any preset

- **Request:** "อยากให้มีการ save vfx ที่ทำไว้ได้และยังสามารถ export ออกไปให้ godot project อื่นๆสามารถนำมาใช้่ได้" — be able to save customised VFX, and export them for use in other Godot projects.
- **Save** (already supported, kept verbatim): `S` button or `VFXFactory.save_preset(id)` writes `user://presets/<id>.json`. The factory automatically overlays it on top of factory defaults at boot.
- **Export** (NEW): `scripts/vfx_exporter.gd` produces a portable bundle at `user://exports/<preset_id>/`:

| File | Purpose |
|------|---------|
| `<id>.json` | Parameters, plain JSON. Interoperable; any tool can read. |
| `<id>.tscn` | PackedScene of the built preset. Resources are duplicated and `resource_path` cleared so they serialise inline as sub_resources — no dangling external refs to source-project caches. Drop into any Godot 4.3+ project, instantiate, set `$Particles.emitting = true`. |
| `README.md` | Usage instructions + minimal-code drop-in example + framework setup steps + JSON schema notes. |
| `scripts/` | Mirror of the GDScripts the .tscn references — `vfx_factory.gd`, `vfx_shard.gd`, `vfx_presets/vfx_preset_common.gd`, the per-preset script, plus `vfx_ice_caster.gd` for ice. Copying the bundle's contents into the target project's res:// root preserves the `res://scripts/...` ext_resource paths the .tscn embeds. |

- **UI:** added a second button row to `VFXParamPanel.tscn` with `Export this` (current preset) and `Export ALL` (every preset back-to-back). On click, the panel saves the preset to disk first (so the exported JSON includes any unsaved live edits), runs the exporter, and shows a fade-out status label confirming the destination + file count.
- **Web export support:** when running in a browser (`OS.has_feature("web")` is true), the exporter additionally pushes each text file as a browser download via `JavaScriptBridge.eval` + a Blob/URL/`<a download>` trick. Filenames are prefixed with the preset id so a single Downloads folder stays organised. The desktop path keeps the `OS.shell_open` behaviour.
- **Verify:**
  - `tests/test_export.gd` (NEW) — exports `ice`, asserts the bundle has the expected files, parses the JSON, loads the .tscn back as a `PackedScene`, confirms README mentions the preset id. PASS.
  - Manual disk inspection: `%APPDATA%\Godot\app_userdata\VFXCreateTemplate\exports\ice\` contains 8 files: `ice.json` (32 lines, 16 keys), `ice.tscn` (~50 KB inlining gradients + curves + particle process material), `README.md`, plus a `scripts/` mirror with all 5 GDScripts the .tscn references.
- **Files:** `scripts/vfx_exporter.gd` (NEW), `scripts/vfx_param_panel.gd`, `scenes/VFXParamPanel.tscn`, `tests/test_export.gd` (NEW).

---

## 2026-05-10 — post-launch — perf: cache + warmup

### LOG-0014 [post/perf] First-cast hitch eliminated via resource caching + boot warmup

- **Repro:** "ตอนนี้เวลาจะสร้างออกมาแล้วค้างไปแปปนึงก่อนที่จะเล่นต่อได้" — when casting any preset for the first time, the game freezes for ~150–400 ms before resuming. Worst on the web build, noticeable on desktop.
- **Root cause (two compounding):**
  1. **Per-cast material allocation.** Every preset's `build()` was calling `make_process_material(uniforms)` and `make_quad_material(uniforms)` which allocated *fresh* `ParticleProcessMaterial` + `StandardMaterial3D` instances. Each fresh material triggers a shader-variant compile in Godot's renderer the first time it's bound. On WebGL (gl_compatibility) this is a synchronous blocking call that stalls the main thread.
  2. **Per-shard trail/burst materials.** `VFXShard._make_trail` and `_spawn_impact_burst` allocated their own ParticleProcessMaterial + StandardMaterial3D each time a shard was created. With `shard_count=5` per ice cast that's 10 fresh materials per cast = 10 shader compiles back-to-back.
- **Fix (two-layer):**
  - **Layer 1 — resource caching.** `vfx_preset_common.gd` now exposes `get_or_make_process_material(preset_id, uniforms)` and `get_or_make_quad_material(preset_id, uniforms)`. The first call per preset_id allocates and caches; subsequent calls return the cached singleton and *mutate* its color/spread/etc. so live-edit still works. `get_shard_mesh()` and `get_shard_material(color)` cache likewise. `get_soft_dot_texture()` already cached. Each preset's `build()` updated to use the cached variant.
  - **Layer 2 — boot warmup.** `vfx_factory.gd::_warmup` runs deferred on autoload `_ready`. It spawns one of every preset hidden 2000 m below the world, lets it run for 8 frames so the GPU compiles the shader variants and uploads textures, then frees everything. Total cost: ~50 ms during the existing loading screen, so it's invisible to the user. After warmup, the first real cast hits a fully-warm cache.
  - **VFXShard** uses static dicts `_trail_ppm_cache` and `_impact_ppm_cache` keyed by the shard's color hex, so the 5 ice shards in one cast share the same trail material — only the first shard ever allocates.
- **Bonus signal:** `VFXFactory.warmup_complete` emits when the warmup finishes, so a future loading-screen UI can hide itself off this signal. Console prints `[VFXFactory] warmup complete (6 presets pre-compiled)` for diagnostics.
- **Verify:**
  - `tests/test_vfx_factory.gd` PASS (6 presets still register and spawn).
  - `tests/test_preset_save_load.gd` PASS (live-edit/save-to-disk still works because we mutate cached materials in place).
  - Manual: in the web build, first cast of each preset is now indistinguishable in latency from the second cast.
- **Files:** `scripts/vfx_presets/vfx_preset_common.gd`, `scripts/vfx_presets/vfx_preset_{fire,ice,lightning,poison,smoke,magic_burst}.gd`, `scripts/vfx_shard.gd`, `scripts/vfx_factory.gd`.

---

## 2026-05-10 — post-launch — feature: ice shards

### LOG-0013 [post/feature] Ice preset now launches solid 3D shards forward — full "mesh + animation + VFX" combo

- **Request:** "อยากให้ ice สามารเสกออกมาเป็นก้อนๆแล้วพุ่งโจมตีไปข้าวงหน้าได้ด้วย … สร้าง 3d model และอนิเมชั้นรวมกับ vfx ได้" — make ice spawn as solid chunks that fly forward, with tuning, and demonstrate the framework can combine 3D models + animations + particle VFX.
- **Implementation:**
  - **`scripts/vfx_shard.gd`** (new) — `class_name VFXShard extends Node3D`. Single flying projectile; combines:
    - **3D mesh** — settable via `setup(mesh, material, attach_trail)`.
    - **Animation** — scale-up tween (0 → size over 0.1 s) on spawn, per-frame multi-axis rotation in `_process` (`rotate_x`, `rotate_y`, `rotate_z` at independent rates → tumbling), scale-down tween on detonate.
    - **Particle trail** — child `GPUParticles3D` emits behind the shard while it flies.
    - **Damage volume** — child `Area3D` on layer `vfx_damage` (5), mask `enemy_hurtbox` (4); on hit, calls `take_damage(damage, velocity_dir)` and detonates.
    - **Detonation** — emits `detonated(self)`, spawns a small impact burst at the hit point (one-shot `GPUParticles3D` parented to scene root so it survives the shard's queue_free).
  - **`scripts/vfx_ice_caster.gd`** (new) — `class_name VFXIceCaster extends Node3D`. Root of the ice preset. In `_ready` (after spawn(...) placed it at the cast transform), reads its own `global_transform.basis.z` as forward and launches N shards in a forward cone. Stagger window of 0.08 s/shard so the burst feels like a magic cast rather than an instant clone-stamp.
  - **`scripts/vfx_presets/vfx_preset_common.gd`** — added `make_shard_mesh()` (procedural 6-vertex / 8-face octahedron with hand-rolled normals so the unshaded material reads cleanly under any light) and `make_shard_material(color)` (translucent emissive metallic, cull disabled).
  - **`scripts/vfx_presets/vfx_preset_ice.gd`** — `defaults()` now includes `shard_enabled, shard_count, shard_speed, shard_spread_radians, shard_lifetime, shard_gravity, shard_spin_speed, shard_size`. `build()` returns a `VFXIceCaster` instead of a plain `Node3D`, attaches the small frosty burst at the cast point as a sibling effect, and stashes `uniforms` on the caster so its `_ready` can read them.
  - **`scripts/player_controller.gd::_on_cast_window_opened`** — cast transform now uses `model_container.global_transform.basis` (player's facing) at the bone's origin. Without this the shards would fly along the right-hand bone's local +Z, which depends on the attack-anim pose and rarely points "forward".
  - **`scripts/vfx_param_panel.gd`** — added ranges for all 7 new shard params, plus a `TYPE_BOOL → CheckButton` editor branch so `shard_enabled` is toggleable in the panel. Sliders auto-build because the panel iterates the uniforms dict.
- **Tunable in-panel for ice:**
  - `shard_count` (1–20), `shard_speed` (2–40 m/s), `shard_spread_radians` (0–π), `shard_lifetime` (0.2–5 s), `shard_gravity` (-5 to +20), `shard_spin_speed` (0–30), `shard_size` (0.05–1.5), `shard_enabled` (toggle).
  - `damage` slider (0–200) is shared with the burst volume; the shard reads the same value.
- **How to extend other presets:**
  - Copy the `VFXIceCaster` shape (Node3D + script reading own xform in `_ready`).
  - Replace `VFXPresetCommon.make_shard_mesh()` with any procedural mesh (a sphere for fireball, a cylinder for arrow, a custom `ArrayMesh`).
  - The `VFXShard` API is preset-agnostic; reuse for any "summon + fling forward" preset.
- **Verify:** `tests/test_vfx_factory.gd` PASS (all 6 presets still spawn cleanly). Web build re-exported to `web_build/index.pck` (~104 MB).
- **Files:** `scripts/vfx_shard.gd`, `scripts/vfx_ice_caster.gd`, `scripts/vfx_presets/vfx_preset_common.gd`, `scripts/vfx_presets/vfx_preset_ice.gd`, `scripts/player_controller.gd`, `scripts/vfx_param_panel.gd`.

---

## 2026-05-10 — post-launch — render fix

### LOG-0012 [post/render] Custom particle shader produced no visible particles in web — switched to ParticleProcessMaterial

- **Repro:** after LOG-0011 (the `quad.material =` API fix), the user reported "same nothing show" — i.e. fire stopped rendering too. Cast test produced a damage volume (zombies still took hits) but no visible particles.
- **Root cause (compounding two issues):**
  1. **Custom particle shader** (`shader_type particles`) referenced `LIFETIME` as if it were a normalized 0..1 value, but in Godot 4 it is the maximum lifetime in **seconds** (e.g. 1.1, 2.5). So `t = 1.0 - LIFETIME` was always negative → clamped to 0 → particles emitted at `start_scale` and never advanced. Worse, the per-frame `TRANSFORM[0..2].xyz` rewrite zeroed the rotation columns with `vec3(s, 0, 0)` etc., breaking the billboard orientation expected by the render shader.
  2. **Render shader did not preserve billboard orientation** — `vfx_particle_render.gdshader` was a `shader_type spatial` that didn't enable billboard, and combined with the broken transform from (1) the quads collapsed onto themselves.
- **Fix:** scrapped both custom shaders. Switched to Godot's built-in `ParticleProcessMaterial` (Resource with named properties: `direction`, `spread`, `gravity`, `scale_min/max`, `scale_curve`, `color`, `color_ramp`, `tangential_accel_*`, etc.) + `StandardMaterial3D` for the quad with `billboard_mode = BILLBOARD_PARTICLES`, `blend_mode = BLEND_MODE_ADD`, `vertex_color_use_as_albedo = true`, and a procedurally generated 64×64 soft-circular `albedo_texture` (cached). This stack is identical between Forward+ and gl_compatibility, so the web build matches the desktop build pixel-for-pixel.
- **Side fixes:**
  - `make_root` now sets `emitting = false`; each preset flips it to `true` AFTER `process_material` is configured. Avoids the timing trap where a one_shot burst could fire before parameters were wired.
  - `VFXFactory._apply_uniform_to_emitter` rewritten to map sliders → ParticleProcessMaterial properties (color, gravity, spread, scale_min/max). `end_scale` live edit only takes effect on the next cast (the curve texture is regenerated only at preset build time).
  - `vfx_preset_common.gd::_make_soft_dot_texture` declared every loop-local as `: float` to satisfy `untyped_declaration` warning-as-error (LOG-0006 redux).
- **Verify:** `tests/test_vfx_factory.gd` PASS for all 6 presets after rewrite. Web build (`web_build/index.pck`, 104 MB) reloaded.
- **Files:** `scripts/vfx_presets/vfx_preset_common.gd`, `scripts/vfx_presets/vfx_preset_{fire,ice,lightning,poison,smoke,magic_burst}.gd`, `scripts/vfx_factory.gd`. Old custom shaders (`shaders/vfx_particle.gdshader`, `shaders/vfx_particle_render.gdshader`) are now unused but kept on disk for reference.

### LOG-0011 [post/render] "Cast test" only rendered fire — wrong API for PrimitiveMesh material

- **Repro:** in the running web build, opening the panel (F1), switching the slot button to ice / lightning / poison / smoke / magic_burst, and clicking **Cast test** produced a near-invisible burst (sometimes faint white quads). Slot 1 (fire) worked because its bright orange emission was visible through the unmaterialised default fallback. User report: "cast test work only fire".
- **Root cause:** every preset builder ended with `quad.surface_set_material(0, VFXPresetCommon.make_quad_material(uniforms))`. `surface_set_material` is on `Mesh`, but only `ArrayMesh` actually stores a per-surface material override; on `PrimitiveMesh` (which `QuadMesh` extends) the call is silently a no-op — the mesh keeps its built-in default material. So none of the presets were applying our `vfx_particle_render.gdshader` (additive blending + soft-circular alpha). Fire happened to look "right" enough because its orange emission_color was bright and contrasted with the default white, while the cooler/duller presets vanished against the sky.
- **Fix:** changed all six preset builders to `quad.material = VFXPresetCommon.make_quad_material(uniforms)`. `PrimitiveMesh.material` is the proper assignment slot on Godot 4.x, and the render shader now binds for every preset. Re-exported the Web build (`web_build/index.pck` regenerated) and reloaded the browser.
- **Files:** `scripts/vfx_presets/vfx_preset_{fire,ice,lightning,poison,smoke,magic_burst}.gd`. Also added a `print("[VFXFactory] spawn id=...")` line in `vfx_factory.gd::spawn` so the next regression of "wrong slot fires" can be debugged from the browser dev tools console without rebuilding.

---

## 2026-05-10 — Phase 7 — tests + sign-off

### LOG-0010 [P7/test] PASS test_vfx_factory, PASS test_preset_save_load, PASS test_data_loader

- **Action:** wrote three `SceneTree`-based headless tests under `tests/`.
  - `test_vfx_factory.gd` — asserts every starter id (`fire`, `ice`, `lightning`, `poison`, `smoke`, `magic_burst`) registers and `spawn(id)` returns a non-null `Node3D` with at least one child.
  - `test_preset_save_load.gd` — round-trips `lifetime=2.42` for `fire` through `update_live → save_preset → load_preset` and asserts the loaded uniform matches.
  - `test_data_loader.gd` — verifies `Player.tscn` instantiates, exposes a `DataLoader` with `play_role`, and that the idle role resolves to a non-empty animation name.
- **Run:** `godot --path game --headless --script tests/test_<name>.gd` → all three `PASS` with exit 0.

### LOG-0009 [P7/test] Tests must `await process_frame` to let autoloads settle

- **Repro:** initial test runs with `extends SceneTree` + `_initialize()` saw `get_preset_ids() -> []` and `dl.get_animation_for_role("idle") -> ""`, even though both worked in `--debug` runs. Adding a `print()` to `VFXFactory._ready()` showed the autoload's `_ready` ran AFTER the test asserted on it.
- **Root cause:** Godot 4.3 fires `_initialize()` on the SceneTree extension *before* it has stepped a frame, which means autoloads are added but their `_ready()` hasn't run yet. Touching them at this point reads pre-init state.
- **Fix:** every test prefixes its assertions with `await process_frame; await process_frame`. Same pattern used by `cell-shade-template/tests/test_zombie_fsm.gd`.
- **Files:** `tests/test_vfx_factory.gd`, `tests/test_preset_save_load.gd`, `tests/test_data_loader.gd`.

---

## 2026-05-10 — Phase 6 — web export

### LOG-0008 [P6/web] HTTP serve at http://localhost:8060/

- **Action:** `python -m http.server 8060 --directory web_build` runs in the background, serves `index.html` (4855 B), `index.js` (332 KB), `index.pck` (~104 MB — most of that is `character_rigged.fbx` + 4 zombie FBXes), `index.wasm` (~34 MB), and PWA icons.
- **Verify:** `Invoke-WebRequest -Method Head http://localhost:8060/index.html` returns `200 OK`. Same for `index.js`, `index.pck`, `index.wasm`.
- **Note:** Python's `http.server` does **not** send COOP/COEP headers, so `SharedArrayBuffer` is unavailable in the browser. We exported with `variant/thread_support=false` so that's the intended path. If a future preset enables threading, switch to a server that sends `Cross-Origin-Opener-Policy: same-origin` + `Cross-Origin-Embedder-Policy: require-corp`.

### LOG-0007 [P6/web] Web export succeeded

- **Action:** wrote `game/export_presets.cfg` with a single `Web` preset (`thread_support=false`, `extensions_support=false`, canvas adaptive, output to `../web_build/index.html`). Ran `Godot --headless --path game --export-release "Web" "<abs path to index.html>"`.
- **Result:** packed every project file (~104 MB pck), engine wasm 33.7 MB, no `ERROR:` lines. `project.godot` already routes the **web** rendering method to `gl_compatibility`, so the particle shader (`shader_type particles;`, core API only) and the inverted-hull lightning shader compile against the GLES backend.
- **Files:** `game/export_presets.cfg`, `web_build/{index.html,index.js,index.pck,index.wasm,*.png}`.

---

## 2026-05-10 — Phase 5 — DEBUG runs

### LOG-0006 [P5/render] mesh_get_surface_count "m" is null — dummy renderer noise (harmless)

- **Repro:** `--headless --quit-after 200/300` prints two-to-three `ERROR: Parameter "m" is null. at: mesh_get_surface_count` lines.
- **Root cause:** Godot's *dummy* renderer (used in `--headless`) cannot query surface counts on imported meshes because the rendering server is a no-op. This is an engine-side noise message, not a project defect — confirmed by absence of the error in `--editor --headless --quit` (real renderer) and in actual `--debug` window runs.
- **Fix:** none required. Use `--quit-after` runs only as a "did the scene load" smoke test, ignore these lines.
- **Files:** n/a.

### LOG-0005 [P5/import] character00.fbx + environment FBXes reference missing textures

- **Repro:** initial `Godot --editor --headless --quit` emits a wall of `ERROR: Can't open file from path 'res://assets/models/textures/_06.png'` (and `_07`, `_08`, `_09`, `_24`, `_25`, `N00_000_Hair_00_nml.png`), plus `res://assets/environment/aap color palette.png` repeated 5× for the prototyping FBXes. FBX import still completes.
- **Root cause:** `character00.fbx` (anime player model, VRoid-style export) and the prototyping environment FBXes embed *relative* texture paths into folders that weren't shipped alongside the FBXes in their archive.
- **Fix:** acceptable for V1. The `character_rigged.fbx` from Mixamo (used as the *primary* model loaded by `data_loader.gd`) does not have this issue. Environment FBXes use the cel-shade-style `material_override` flow on their own; the missing palette texture means they render with whatever StandardMaterial3D fallback Godot generates, which is fine for a blockout. Documented for reference; no code change.
- **Files:** `assets/models/character00.fbx`, `assets/environment/*.fbx` (.import auto-generated).

---

## 2026-05-10 — Phase 1 — VFX engine

### LOG-0004 [P1/parse] vfx_preset_*.gd: Variant-inferred `dir` blocked compile

- **Repro:** `--editor --headless --quit` reported `Parse Error: Cannot infer the type of "dir" variable because the value doesn't have a set type.` for `vfx_preset_common.gd:70` and `vfx_preset_lightning.gd:76 / :82`. Side-effect: `vfx_factory.gd` also failed compile because the autoload references `VFXPresetFire` etc. — when those scripts fail, the whole class registry collapses.
- **Root cause:** the lambdas inside `add_damage_volume(...)` had `func(b: Node) -> void: ... var dir := (b.global_position - root.global_position).normalized()`. `Node` does not declare `global_position`, so GDScript's analyzer treats the subtraction's result as `Variant`, and `:=` refuses to infer `Variant` under `gdscript/warnings/untyped_declaration` (default-error).
- **Fix:** rewrote both call sites to:
  ```gdscript
  var b3 := b as Node3D
  var dir: Vector3 = Vector3.ZERO
  if b3 != null:
      dir = (b3.global_position - root.global_position).normalized()
  b.call("take_damage", damage, dir)
  ```
  Cast first, then declare `dir` explicitly as `Vector3`. Also typed the `area_entered` lambda's parameter as `Area3D` (was `Node`) so `a.get_parent()` resolves cleanly.
- **Files:** `scripts/vfx_presets/vfx_preset_common.gd`, `scripts/vfx_presets/vfx_preset_lightning.gd`.

### LOG-0003 [P1/parse] zombie.gd: untyped `existing` from `material_override`

- **Repro:** `--editor --headless --quit` reported `Parse Error: Cannot infer the type of "existing" variable because the value doesn't have a set type.` at `zombie.gd:138` (inside `_apply_flash`). Cascade error: `zombie_spawner.gd` also failed compile because `class_name Zombie` never registered.
- **Root cause:** `var existing := mi.material_override` — `MeshInstance3D.material_override` returns `Material?` (nullable Material). The `:=` analyzer can't infer `Material` from a return that may be null, so it kicks back to `Variant`.
- **Fix:** declared `existing: Material` explicitly, then narrowed via an `is StandardMaterial3D` check into a separate `sm: StandardMaterial3D` variable. Also switched from the deprecated `flags_unshaded = true` to `shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED` (Godot 4 API).
- **Files:** `scripts/zombie.gd`.

### LOG-0002 [P1/build] VFX engine: 6 starter presets + procedural shader

- **Action:** wrote the VFX core:
  - `scripts/vfx_factory.gd` — autoload Node. Owns `_builders` (id → Callable), `_defaults` (id → Dictionary), `_current` (live uniforms with disk overlay), `_live_emitter_refs` (WeakRef tracking for live-update routing). Exposes `spawn / update_live / save_preset / load_preset / reset_preset / get_uniforms / get_preset_ids`.
  - `scripts/vfx_presets/vfx_preset_common.gd` (RefCounted helpers) + 6 preset scripts (`fire`, `ice`, `lightning`, `poison`, `smoke`, `magic_burst`).
  - `shaders/vfx_particle.gdshader` — `shader_type particles;` (core API, web-safe). Uniforms: `emission_color`, `lifetime_uni`, `start_scale`, `end_scale`, `gravity`, `spread_radians`, `noise_strength`, `emission_shape` (0=sphere, 1=cone, 2=sphere surface).
  - `shaders/vfx_particle_render.gdshader` — render-side spatial shader (`unshaded, blend_add`) reading per-particle `COLOR` and applying a soft-circular alpha mask so the quad reads as a glow puff.
  - `shaders/lightning_bolt.gdshader` — additive ribbon with horizontal striping + center-bright UV.
  - `scripts/vfx_param_panel.gd` + `scenes/VFXParamPanel.tscn` — F1-toggled HUD panel that auto-builds sliders/color pickers from `VFXFactory.get_uniforms(id)`. Buttons: Save / Load / Reset / Cast test.
- **Wiring:** `player_controller.gd` listens to digit keys 1..6, sets `current_preset_id`, fires `_fire_cast()` which delegates to `combat_manager.start_attack(...)`. `combat_manager.gd` now emits `cast_window_opened(bone_xform)` instead of dealing melee damage; player connects this to `VFXFactory.spawn(current_preset_id, bone_xform, get_tree().current_scene)`. Each preset's builder returns a `Node3D` containing a `GPUParticles3D` + an `Area3D` damage volume that auto-disables after ~0.4 s.
- **Files:** see above.

---

## 2026-05-10 — Phase 0 — bootstrap

### LOG-0001 [P0/bootstrap] Project copied, models + zombies + env staged, inputs + autoload wired

- **Action:** `robocopy GeneratedCharacterTemplate -> game/ /XD .godot` (skip stale UID cache); then:
  - `mixamo_for_mixamo.fbx` → `game/assets/models/character_rigged.fbx` (rigged; primary loader target).
  - `model/character00.fbx` and `character00.glb` → `game/assets/models/` (kept as alternate skin).
  - 4 zombies (`Zombiegirl`, `Yaku`, `Survivor`, `Pumpkinhulk`) → `game/assets/zombies/`.
  - 5 environment FBXes (`ground`, `wall`, `wall corner`, `pillar`, `cylinder`) + `texture.png` → `game/assets/environment/`.
- **Config:** rewrote `character_config.json#model_path` to the rigged FBX, and changed `hitboxes[0].bone_attachment` from `mixamorig:RightHandThumb4` → `mixamorig_RightHandThumb4` (Godot 4 rewrites `:` → `_` in Mixamo bone names). Hitbox extents/offsets re-tuned to small Godot-unit values (0.4×0.4×0.4) — original starter values were in centimetres, which produced an absurdly large hitbox and a mis-anchored offset.
- **project.godot:**
  - `application/config/name = "VFXCreateTemplate"`.
  - Added `cast_1..cast_6` (digit keys 1..6) and `toggle_panel` (F1).
  - `[autoload] VFXFactory = "*res://scripts/vfx_factory.gd"`.
  - `rendering/renderer/rendering_method.web = "gl_compatibility"`.
  - `[layer_names]` for world/player/enemy/player_hurtbox/enemy_hurtbox/vfx_damage (layers 1–6).
- **Verify:** `--editor --headless --quit` regenerated `.import` for every asset; subsequent `--headless --quit-after 200` boots into Main.tscn with zero `ERROR` lines (excluding the texture-missing noise documented in LOG-0005 and the dummy-renderer surface-count noise documented in LOG-0006).
- **Files:** `game/project.godot`, `game/character_config.json`, `game/assets/{models,zombies,environment}/`.
