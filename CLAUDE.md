# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

A parkour prototype in **Godot 4.7**, rebuilt against *measurements of Mirror's
Edge (2008)* rather than against remembered feel. The movement code is ordinary;
the **provenance of every number** is the point.

**First person is the default view, not the only one.** A full third-person
camera exists (`V`, and `CameraRig` treats it as a saved viewing preference, with
wheel zoom, shoulder cycling and a collision probe). Both views share **one**
movement stack and **one** animation set — there is no third-person branch in the
moves. What differs is the camera: several offsets in `CameraConfig` were tuned
against the first-person eye, so a change that improves third-person framing may
be paying for it in first person. Check both before calling a camera change done.

## The three versions: PKG, ME, DF

Feel is compared between three versions of the player, by these names. "Like
PKG" is a request about feel; read that version's code before answering it.

| name | what | where |
|---|---|---|
| **PKG** | hand-tuned, capsule collider, before the decompiled logic was ported | commit `90db1a8`, `scripts/player/` |
| **ME** | port of the original's decompiled state machine and physics, box collider | port begins at `13c8d57`; `scripts/player/` today, kept as the reference and not tuned further |
| **DF** | PKG refined in `dfish-game-kit` (dfgk), ported back here; the one being worked on | begins at `1552a82`; `scripts/player_df/`, spec `docs/superpowers/specs/2026-12-22-df-player-design.md` |

ME and DF are both in the current build, chosen in settings or with
`PARKOUR_PLAYER_MODEL=me|df`. PKG is read with `git show 90db1a8:<path>`.
`[PKG ...]` in DF's comments names a value or rule that came from PKG.

## Commands

The engine binary is untracked and lives in `.engine/` (on macOS, inside the
`.app` bundle: `.engine/Godot_*.app/Contents/MacOS/Godot`).

**Use that binary, never whatever `godot` is on PATH.** `.engine/` exists to pin
the engine version: Godot's 4.x line ships breaking changes at a rate that makes
"whichever 4.x is installed" a real source of silent drift. This project stays on
**4.7**; upgrading is a deliberate decision to take separately, not something to
do in passing because a newer build happened to be handy.

```sh
# Tests — ALWAYS use this, not a raw gut_cmdln invocation. It refreshes the
# global script class cache first (without it every test dies on
# 'Identifier "Xxx" not declared') and runs with --fixed-fps 60, which is the
# difference between minutes and seconds.
bun tools/run_tests.ts                 # whole suite
bun tools/run_tests.ts slide crouch    # only tests/test_*<needle>*.gd

# Private assets (models, paid animation packs) — see docs/author-notes.md
git submodule update --init
bun tools/link_private.ts --install-hooks   # once per machine; also builds the links

# Play
<engine> --path . res://scenes/ui/main_menu.tscn

# In the editor: the "从这里试跑" toolbar button (addons/playtest_here) runs the
# open scene from the viewport camera, in noclip. A scene with no player of its
# own is instanced into base_level first, so a bare .scn is playable as it is.

# Referential integrity: catches a .tres that silently lost an ext_resource
<engine> --headless --script res://tools/check_references.gd

# df player vs dfgk, tick by tick (needs the dfgk checkout): see tools/df_parity/README.md
bun tools/df_parity/run.ts

# Screenshot a scene without hijacking the desktop (note: NO --headless)
<engine> --path . --resolution 960x540 --quit-after 300 \
    --script res://tools/capture.gd -- <scene_path> <output_png> [settle_frames]

# Screenshot the df figure through scripted arena scenarios (third person + eye)
PARKOUR_PLAYER_MODEL=df <engine> --path . --resolution 960x540 --fixed-fps 60 \
    --script res://tools/capture_df_anim.gd -- <scenario|all|camera|ik> <output_dir>
# camera: the cam_* scenarios through the player's own camera, first and third person
# ik: the figure's IK contacts (stairs, slope, sprint, hang, ladder, beam, swing, zipline, ledge, lying), outside and eye, with the IK's per-frame cost

# Screenshot the df death ragdoll (fall, hazard, wall, the impact lab's bullet and blast, the
# ragdoll lab's drops, the ragdoll head view) and print the ragdoll's per-tick cost
PARKOUR_PLAYER_MODEL=df <engine> --path . --resolution 960x540 --fixed-fps 60     --script res://tools/capture_df_ragdoll.gd -- <scenario|all> <output_dir>

# Screenshot every page of the df F1 panel and the overlays it switches
PARKOUR_PLAYER_MODEL=df <engine> --path . --resolution 1280x900 --fixed-fps 60 \
    --script res://tools/capture_df_panel.gd -- <output_dir>
```

`tests/legacy/` is archived and deliberately outside the run.

## Architecture

### Movement: the original's structure, ported

The movement layer is a port of the original's own logic, read out of the
shipped binaries (`docs/superpowers/specs/2026-10-12-me-faithful-port-design.md`,
`docs/mirrors-edge-deep-research/15-原版逻辑反编译.md`). Every player move is
ported, including the original's quirks; the speedrun glitches are meant to
emerge from that logic, never to be written as rules. The camera (eye, FOV,
bob, sensitivity, anything in third person) is this project's own design and
not part of the port; only look constraints that change a movement result are.

- `scripts/player/player.gd` (`Player`, `CharacterBody3D`) holds the
  original's pawn state under its own names (`physics`, `acceleration`,
  `enter_falling_height`, `movement_state` / `old_movement_state` /
  `pending_movement_state`, `move_action_hint`, `sprint_energy`, …) and the
  controller (`_controller_tick()`: raw-axis input hint, PlayerWalking's
  acceleration through `PawnAcceleration`, CheckCrouch / CheckJumpPressed /
  LookBehind / AttackPress as `MA_*` actions).
- `scripts/player/pawn_physics.gd` (`PawnPhysics`) is the native physics:
  `phys_walking` (CalcVelocity, sub-steps, step-up, floor snap at 2.15 uu,
  walk-off), `phys_falling` (the integrator that doubles gravity), landing,
  slide vector. Built on `move_and_collide()`; the collider is the original's
  extent, an axis-aligned box 0.60 x 1.80 x 0.60 that never turns with the
  body's yaw (`Player.align_collider()`).
- Transitions come from three places, as in the original: **actions**
  (`MoveManager.handle_move_action()`: the current move first, then
  TdPlayerMoveManager's table, first `can_do_move()` wins), **automatic
  transitions** (`check_auto_moves()` then `pre_physics()`, before the
  physics; `PhysicsMove` is TdPhysicsMove) and **physics events**
  (`landed()`, `hit_wall()`, `reached_precise_location()`).
- `MoveManager.set_move()` is TdPawn.SetMove: Pending written first, old
  move's `exit()`, Old/MovementState updated, `post_exit()`, new move's
  `enter()`. Re-entrant (Landing sets Walking from its own `enter()`), and
  `move_changed` is emitted in switch order once the chain has finished.
- The frame (`Player._physics_process`): controller, Actor timers
  (`tick_timers`), `perform_physics` (auto moves and PrePhysics only while
  the pawn has a physics mode, as the original; then `PawnPhysics.perform`), then
  `tick_special` (TickSpecial: timers, the uncontrolled slide, `tick_move`).
- Move name constants live on `Move`, not on `Player`. GDScript resolves
  `class_name` globals at parse time, so `Player -> moves -> Move` must stay
  one-directional; `Move.player` is untyped for the same reason.
- The **grounded-declaration invariant** still holds: `Player.grounded` is
  *declared*, never inferred from `is_on_floor()`; the ported moves' physics
  declares it for them. A state that forgets gets a `push_error`.
- Cross-move data travels on one-shot fields on `Player` (`pending_vault_variant`,
  `pending_ledge`, …). The reader clears them.

### Config: one aggregate, one resource per move

`MovementConfig` (`scripts/player/movement_config.gd`) is an aggregate root that
holds nothing itself. It composes `PawnConfig` (Pawn-wide, mirrors the original's
`TdPawn` CDO), `CameraConfig`, and one `MoveConfig` subclass per move under
`scripts/player/config/moves/`. `Arena` owns the single instance and injects it
into Player / CameraRig / Probes / TuningPanel, so a preset is one `.tres`.

`MoveConfig` defaults are **deliberately neutral** — declaring a value is how a
move opts into being different. Per-move behaviour switches (`check_for_grab`,
`allows_turn`, `freeze_visual_yaw`, look constraints) are data on the config, not
branches in the state.

### Supporting systems

| Path | Role |
|---|---|
| `scripts/player/probes.gd` | All environment queries. Converts feet-relative config heights to world Y so states never think about the capsule origin. |
| `scripts/camera/camera_rig.gd` | Everything the camera does beyond sitting on the head, first and third person both. Fed *values* (speed, grounded, wall side, head offset), never scene references. Owns no movement logic. `_apply_body_layers()` is what swaps the body's first/third-person render layers — see `headless_variant.gd` for how that split is built. |
| `scripts/player/character_animator.gd` | Reads movement state, puts a clip on screen. Every mapping is a **priority list**, because `body_scene` is optional and no clip may be assumed to exist. |
| `scripts/player/body_profile.gd` + `body_tuning.gd` | A body is described by one `BodyProfile` resource. The *binding* (which .vrm/.glb) is machine-local and untracked; the *tuning* (mount offsets, clip offsets/timings) is tracked as JSON in `scenes/player/tuning/`, keyed by model filename with `default.json` as fallback. |
| `scripts/player/input/` | `InputSource` seam: `KeyboardInputSource` reads physical keycodes (no InputMap actions exist); `ScriptedInputSource` is what tests drive. |
| `scripts/player_shared/` | `PlayerContract` (the only surface code outside a player may use on one), `MoveNames`, and the `PlayerSwap` autoload that puts the df player (`scripts/player_df/`) where a level placed the ME one when settings choose df. Tests are pinned to ME via `PARKOUR_PLAYER_MODEL=me` in `tools/run_tests.ts`. |
| `scripts/level/arena.gd` | Owns the config instance, respawn, checkpoints, fog. `DeathSequence` is a level concern, not a Move. |
| `scripts/ui/` | UI is **built in code**, not laid out in `.tscn` (`pause_ui.gd` is an autoload, so every level including debug whiteboxes gets pause for free). |

### Generated vs. hand-authored scenes

`scenes/main.tscn`, `scenes/player/player.tscn`,
`scenes/generated/calibration_course.tscn` and `scenes/generated/df_arena.tscn` are **generated** by `tools/build_*.gd`
from `tools/arena_builder.gd` / `player_builder.gd`. For the first two,
`tests/test_generated_scenes.gd` re-runs the builder in memory and compares
node-by-node against the committed file — change a builder without re-running its
script and the suite fails. `scenes/generated/df_arena.tscn` (`tools/build_df_arena.gd`, from
`tools/df_arena_builder.gd`) has its own guard in `tests/test_df_arena_scene.gd`. (It compares in memory on purpose: re-running the
generator would repair the drift as a side effect of measuring it.) `templates/base_level.tscn` is hand-authored and outside that
pipeline (see `docs/level-templates.md`).

## Conventions that bite

- **Code comments in English, and no emoji in them.** A glyph carries no
  definition with it: this project defined a five-level evidence scale in
  emoji, and the code grew to thirteen different symbols, two of the five
  levels went unused, and four fifths of the ✅ ended up tagging design
  decisions the scale never covered. Anything that looks decorative gets
  deleted as noise by the next reader, human or model.
- **Never quote a conversation in a comment.** Not the owner's words, not who
  asked for what, not the exchange a decision came out of. This one is specific
  to agents — a person writing this code would not think to quote themselves —
  and it is the rule that keeps being broken. Write the constraint the quote was
  evidence FOR, then delete the quote:

  | | |
  | --- | --- |
  | wrong | `## The owner: "give the over-shoulder camera a bit of easing."` |
  | right | `## EASED, not snapped. It matters most for the wall run, which swaps sides on its own -- a shot that jumps across the body reads as a cut.` |

  A quotation reads as evidence, so no later reader dares delete it, and every
  session adds another. That is how a file ends up carrying more attribution
  than constraint. What the next reader needs is the constraint; where it came
  from is in git.
- **The only marked claims are claims about the original game**, and they use
  ASCII tags — the same five levels as
  `docs/mirrors-edge-deep-research/01-方法论与可信度分级.md`, so a value's
  grade survives being carried from the corpus into the code:

  | tag | meaning |
  | --- | --- |
  | `[ME:CONFIRMED]` | read from the original's `.ini`/CDO, or measured frame-by-frame |
  | `[ME:DERIVED]` | computed from confirmed values by a formula that is shown |
  | `[ME:INFERRED]` | read off naming and context, not verified |
  | `[ME:COMMUNITY]` | speedrun-community measurement or consensus, not first-hand |
  | `[ME:UNKNOWN]` | not found, or the sources disagree |

  An optional source goes inside: `[ME:CONFIRMED 02 §2.4]`. Nothing else gets a
  tag. A hazard is a sentence beginning "DO NOT"; emphasis is the sentence
  itself.
- **A comment exists so a mistake is not repeated, not so the history can be
  read.** Constraints, potholes and what they cost, prohibitions; no dates, no
  before/after. Rewrite a comment when the logic changes instead of appending to
  it: it should read as though written in one sitting. An evidence tag is a
  *constraint*, not a quotation — "[ME:CONFIRMED 02 §2.4] gravity is 16.0; the
  ini's 800 is wrong, do not put it back" — and stays. Lessons learned go to
  `.claude/skills/`, derivations to `docs/`, history to git.
- **`docs/feel-backlog.md`** is the standing record of known-wrong feel with root
  causes already derived. Read it before "fixing" a movement value.
- **`.claude/skills/`** holds practices this project learned the hard way — each
  exists because ignoring it cost a session. Consult the matching one *before*
  hand-editing `.tscn`/`.tres`/`.import`, syncing assets, building UI from code,
  verifying visuals headlessly, adding a rule where a dial belongs, or naming
  config fields.
- **Never create a folder named `local` or `local_*`** in this repo. Those names
  belong to the `.private` submodule and are symlinked into place by
  `tools/link_private.ts`; `.gitignore` enforces it.
- **The editor strips `;` comments from `.tscn` on re-save** — warnings about a
  scene's values live in the code that drives them (see `Arena.COLD_AMBIENT_TINT`).
- **Tuning values do not get unit tests.** Structural invariants do. See
  `.claude/skills/tuning-dials-not-rules`.
- Commit messages: Conventional Commits, English.
- No character models or paid animation packs in this repo — `Player.body_scene`
  is an optional runtime mount point and the whole suite passes with nothing
  attached.

## Reference docs

`docs/mirrors-edge-deep-research/` is the measurement corpus every ✅ cites
(`02-速度系统`, `05-动作库总览`, `06-Move状态机架构`, `09-Godot移植指南`, …).
Cross-cutting principles: `docs/camera-authority.md` (who moves the body decides
whether the camera lags), `docs/contact-drives-movement.md` (a direction change
means a hand or foot touched something), `docs/capsule-leads-presentation.md`
(the capsule's path is simple; camera and animation follow it),
`docs/seamless-loading.md` (no frame may exceed budget while the player cannot
act), `docs/music-transitions.md` (enter on the approach the composer wrote,
not on the section itself). Specs and plans live under `docs/superpowers/`.
