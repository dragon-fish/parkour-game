# df player

A GDScript port of dfish-game-kit's parkour character (dfgk `master`,
`packages/parkour` and the lines mod), selected in the main menu's settings
(动作模型 = DF). The spec is
`docs/superpowers/specs/2026-12-22-df-player-design.md`.

## What it must keep

- **The shared contract.** Everything outside the two players talks to a player
  through `scripts/player_shared/player_contract.gd` only. `player_df.gd`
  implements all of it; `tests/test_player_contract.gd` fails when a member is
  missing.
- **The origin is the body's centre**, half the standing height above the soles,
  as the contract requires. dfgk's character origin is at the feet; convert at
  the boundary, not in the level.
- **The root is a `CharacterBody3D`**, so volumes (`Area3D.body_entered`) see it
  and a typed `CharacterBody3D` export holds either player. Movement does not use
  `move_and_slide`: the body is moved by its own shape casts (spec decision 7).
- **No imports from the ME player.** Nothing under `scripts/player/` except the
  shared utilities listed below.

## Layout

| Path | Holds |
|---|---|
| `player_df.gd` | The root: the contract, and the wiring between the parts below. Ticks them in dfgk's engine order once per 60 Hz physics frame: the character, the level rules, the view rig. Mirrors the body's place onto the node; never moves it itself. |
| `df_character.gd` | dfgk `character.ts`: the tick order, the view direction and its reach (look limits, closing-in, sweep, carry), the input buffers (coyote 0.12, jump 0.12, crouch 1.0, turn 0.12, spent by the first move that takes them), velocity, speed ceiling, the wall last left, render interpolation records. |
| `df_locomotion.gd`, `df_posture.gd`, `df_fall_tracker.gd`, `df_telemetry.gd`, `df_level_rules.gd` | The speed model, who owns the body's height, the fall depth, the per-tick trace, and the body's half of dfgk's level rules (health, regeneration, landing damage). |
| `body/` | The kinematic body: flat-bottomed upright cylinder (r 0.4, h 1.8) built as Havok builds it, a 16-sided prism (`DfHavokCylinder`); sweep, step up, ground probe, hover, slide along walls. `DfShapeSweeper` is dfgk's sweep layer on Jolt shape queries; its header says where Jolt differs from Havok and how that is closed. |
| `perception/` | The probe rig and every detection query dfgk's moves read, including the lines mod's moves. |
| `moves/` | The move framework (`DfMove`, `DfMoveMachine`, `DfAirborneMove`, `DfScriptedMove`), the offer order tables (`DfAffordances`), the move set (`DfMoveRegistry`), and one file per move. Adding a move is its file and its line in `DfMoveRegistry.parkour()`: the order tables already name every dfgk move, and an unregistered one is not asked. The lines mod's moves are the exception: see `moves/lines/`. |
| `moves/lines/` | dfgk's lines mod (Ladder, Balance, LedgeWalk, Swing, Zipline). `DfLines` is its one install point: one CLAIMED move per kind of line the level has, never in `DfMoveRegistry.parkour()` or `DfAffordances`. `DfLevelLines` reads a level's lines (`DfLevelData` records, and PKG `InterestLine` nodes mapped onto dfgk's conventions); `PlayerDf.refresh_level_lines()` installs and rereads them. |
| `config/` | The config resources, one per dfgk config class, dfgk's numbers; `config/moves/` has every move's config, the lines mod's moves included. |
| `input/` | dfgk's input: `DfMoveInput`, the scripted source tests and the parity harness drive, the keyboard source, dfgk's channels and its key map (`DfBindings`). |
| `view/` | The camera, dfgk's sandbox camera. `DfViewRig` (parkour `view.ts`: eye height, step smoothing, crouch eye, landing dip, speed FOV), ticked with the body. `DfEye` (engine `PlayerView`) places the camera every rendered frame between ticks and drives the figure's frame: `DfViewNod` (nods and banks), `DfFirstPersonEye` (the eye riding the figure's head, its wall run, slide and lying corrections, collar and wall clearance with the figure moved back), `DfFirstPersonMotion` (the sandbox's gait damping, pitch arc, run roll, slide wing hold), `DfChaseFraming` (the chase view's shoulder, drag, wheel and V, kept in `user://df_camera_prefs.cfg`), `DfDamageCamera`, `DfDeathCamera` (death clip choice, swing to the shoulder, orbit, the no-figure fall), `DfDoll` (F9) and `DfLevelShake` (the contract's `add_camera_shake`). A death ragdoll is `DfEye.ragdoll`: once its doll has the body the chase view orbits its pelvis and the eye view (`ragdoll_eye`, or a fatal fall from the eye) rides its head (`DfDeathRagdoll.follow()`). |
| `anim/` | The figure (dfgk `body/mannequin.ts`), drawn from the logic and never driving it. `DfFigure` is dfgk's invisible UAL mannequin, posed each frame by `DfEye`: body yaw and head look, clip choice and blending, one-shots, play rates, clip offsets, the lift cancel, the swing offset, the arm overlay, the vault bank. `DfClipPolicy` is dfgk's `clip-select.ts`, `DfClipTuning` its `clip-tuning.ts` read from PKG's tuning JSON, `DfBonePoses` its `bone-pose.ts`, `DfWornBody` is `beriul.ts`: the profile's model drawn in the figure's place, its pose copied from the figure's, its arm splay and springs. `DfSprings` is `springs.ts` with the slide-time wing hold. `DfPoseBuffer` holds the frame's pose apart from the skeleton and writes it once; `DfClip` is one clip's clock and tracks. |
| `ik/` | dfgk's IK (`leg-ik.ts`, `stride-warp.ts`, `foot-placement.ts`, `hand-grip.ts`, `line-pose.ts`, the IK parts of `mannequin.ts`), on the figure's `DfPoseBuffer`, never on a `Skeleton3D` and not `TwoBoneIK3D`. `DfLegRig` is the analytic two-bone solver (soft straighten, the clip's own knee kept, floating chains, finger batching); `DfFigureIk` runs it all once a frame for the figure (stride warp, foot placement, the hang grip with shimmy, shuffle, corner and hang turn, one-handed plants with the chest leaned to reach, the lying prop, the line contacts); `DfWornBody` re-reaches the same targets with its own limbs. `DfFigureGround` is what the feet stand on and the hands grip (see its header for colliders against drawn boxes). |
| `debug/` | dfgk's sandbox F1 panel and the aids around it, made by `setup_for_level()` as `PlayerDf.debug_tools`. `DfDials` is dfgk's dials registry (switches, choices, actions, pages of dials read off live objects; kept controls in `user://df_panel_prefs.cfg`, never read or written in a headless run); `DfPanelDials` registers what dfgk's sandbox registers, in its order; `DfDebugPanel` lays it out (F1, taken before ME's TuningPanel sees it); `DfDebugTools` owns the overlays (F3 collision through `TriggerDebug`, F4 paths, F6 body, F7 probes in `DfCharacterDebug` on `DfDebugDraw`, F8 history in `DfHistoryView`, F9 doll), the last ten seconds saved to `user://replays` (F5, `DfReplayLog`), pause (P: the level's root disabled, not the tree), single step (N) and the time scale (tick rate and engine time scale together, so a tick stays 1/60 s). The presentation dials dfgk keeps as shared objects (STRIDE, FEET, HANDS, NOD, CHASE, BERIUL) are static vars on their owners. `tools/capture_df_panel.gd` shoots every page. |
| `ragdoll/` | dfgk's ragdoll (`body/ragdoll.ts` and around it). `DfRagdollModel` is a skinned body a doll can pose (its rest in the root's frame, dfgk's part names onto humanoid bones, the mannequin or Beriul fit; `take()`/`give_back()`); `DfRagdollPose` the sixteen parts, their capsules, masses, hit capsules and joint limits, from rest or live; `DfRagdoll` the bodies and 6DoF joints (its header says where Jolt differs from Havok and how that is closed), stepped once a tick, turns written back, frozen once asleep and settled; `DfRagdollSprings` the body's spring chains on the doll, one-way contact with its capsules and the scene; `DfDeathRagdoll` the death that hands the worn body over (at once for a blow, a fatal landing or in the air; from the death clip on the ground) and its camera; `DfDeathMotion`, `DfImpact`, `DfRagdollDebug` (F3). `PlayerDf.begin_death()`/`clear_death()` own it, `ragdoll_death` is the F1 switch, `strike()`/`pose()` are what the arena's impact lab shoots. |

Tests for this player's logic layer go in `tests/` as `test_df_*.gd`, apart from
the ME tests, built on `tests/df_world.gd` (dfgk's `world-fixture.ts`).
`tools/df_parity/` runs the same input through dfgk and through this player and
compares them tick by tick.

## The figure

`PlayerDf.adopt_body_profile()` (or a profile the level scene named, at
`setup_for_level()`) mounts `DfFigure` with the ME player's `BodyProfile`, as
dfgk's sandbox draws its player:

- **The figure** is the UAL mannequin (the first of the profile's clip packs
  with a skeleton), its neck at the body's eye height (`scale_factor`, about
  1.12), on the logic's feet, facing the body yaw. It plays the clips and takes
  every turn and correction, and is never drawn. The eye follows ITS head.
- **The worn body** (`DfWornBody`) is the profile's model, drawn in its place
  as dfgk wears Beriul: each bone given the figure's change from rest, its hips
  where the figure's are scaled by the two hips' heights. Its size: the
  model's own tuning file's `mount_scale` times body height / 1.8 (beriul:
  2.1, as dfgk); a model with no tuning file of its own falls back to the
  figure's rule, its neck at the eye height. 0.9 of that while seen from
  outside. Its own file's `eye_forward` (times height / 1.8) is the eye's
  offset; without one, `eye_forward` is null. dfgk's per-model head scale
  (beriul 0.85) is kept in `DfWornBody.HEAD_SCALES`.

No profile, or no pack with a skeleton, no figure; nothing in the simulation
reads it.

What later tasks use, on `DfFigure`:

| Member | Is |
|---|---|
| `head_displacement` | The FIGURE's head bone's place this frame against its rest on a body standing at the feet, in the world (dfgk `headDisplacement`). The clip offset is part of it (`clip_offset`). What a first-person eye riding the head adds. |
| `collar()` | The worn body's neck and head joints in the world, this frame (dfgk `collar()`). |
| `vault_bank`, `pelvis_lean()` | The one-handed vault's pelvis swing, 0..1 signed by side, null off those clips; the pelvis lean measured now (dfgk `measureLean`/`pelvisLean`). |
| `bone(name)`, `bone_world_position(i)`, `pose` | Bones by humanoid name; `pose` is the frame's `DfPoseBuffer`. |
| `worn` | The `DfWornBody`: its `pose`, `skeleton`, `model`, `mount_scale`, `stride_share`. After copying the figure's pose it re-reaches every target the figure's IK reached with its own limbs, its hips sunk for shorter legs. |
| `ik` | The `DfFigureIk`: its switches `hand_grip`, `foot_placement`, `stride_warp` (dfgk's panel switches, plain bools here); `rig`/`arm_rig` (whose feet are "after IK"), `stride.ratio`, `placement`, `hands`, `hangs`. `ik_usec` on the figure is what the last frame's IK cost, the worn body's pass included. |
| `ik_pass` | Callables run with the figure after its own IK, before anything is measured or written: further IK writes into `pose` there. Batch the writes, then read: never read a global pose between writes in a loop. |
| `posed` | Signal after the figure's pose is written and copied onto the worn body: the eye places itself here, and may `shift()` both. |
| `update()`, `pose_frame()` | The frame, in two halves, called by `DfEye`: where the body is drawn, faces and looks (with the death clip family while dying), then the posing. Nothing else drives it. |
| `body_yaw`, `clip`, `clip_time`, `scale_factor`, `mannequin_scale`, `eye_forward`, `pelvis` | As dfgk's mannequin (`eye_forward` as its `wornEyeForward`). `mannequin_scale` equals `scale_factor`. |

With foot placement on, `DfEye` draws the figure's feet at the view's eased
step height (`DfViewRig.feet_height`), as dfgk's sandbox does. Swimming
(dfgk's `Swim` mixing and head-at-eye) is out of scope.

## Shared utilities it may reuse

Generic, not ME rules, and read in place rather than copied:

- Not `scripts/player/input/`: the df player reads dfgk's own key map (walk is
  Ctrl and C, keys named by position as dfgk names them) through
  `input/DfBindings`, and dfgk's channel rules through `DfMovementChannels`.
  The ME input source reads ME's InputBindings table through statics, so it
  could not serve a second table.
- `scripts/camera/screen_effects.gd`, `scripts/ui/toast.gd`,
  `scripts/ui/subtitle.gd` -- the screen-space layers the contract exposes.
- `scripts/player_shared/` -- the contract, `MoveNames` (the names this player
  reports, dfgk's own), and `PlayerSwap`.

- The body pieces of `scripts/player/`, read-only and only those parts that
  touch no ME movement state: `BodyProfile` and `BodyTuning` (which model, which
  packs, the tracked tuning JSON); `HeadlessVariant`'s split methods, called
  directly because its own `_ready()` looks for the ME player; the body scene's
  own `BoneSplice` and `BlinkController` nodes, which run as they are
  (`set_held_closed()` for death); `SpringChains` nodes, read for their groups
  and switched off for `DfSprings`; `BoneSplay` nodes, read for their numbers
  and switched off (`DfFigure` applies the splay); `ClipScopedModifier`
  correctives (`BonePoseOffset`) switched off, `DfBonePoses` in their place.

Everything else under `scripts/player/` and `scripts/camera/camera_rig.gd` is
the ME player's and stays out.
