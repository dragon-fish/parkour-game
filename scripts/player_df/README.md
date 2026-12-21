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
| `view/` | The camera. Now: `DfViewRig` (dfgk `view.ts`: eye height, step smoothing, crouch eye, landing dip, FOV) and `DfEye`, the first-person eye placed every frame between ticks. To come: nod and roll, over-the-shoulder third person, hit and death cameras, the fps gait damping, pitch arc, collar and near-wall avoidance. |
| `anim/` | Clip selection, playback rate, clip offsets, corrective poses, layered body yaw easing. |
| `ik/` | The analytic two-bone solver on a `SkeletonModifier3D` and every contact IK built on it. |
| `ragdoll/` | Ragdoll and ragdoll-taken death (optional in the spec). |

Tests for this player's logic layer go in `tests/` as `test_df_*.gd`, apart from
the ME tests, built on `tests/df_world.gd` (dfgk's `world-fixture.ts`).
`tools/df_parity/` runs the same input through dfgk and through this player and
compares them tick by tick.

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

Everything else under `scripts/player/` and `scripts/camera/camera_rig.gd` is
the ME player's and stays out.
