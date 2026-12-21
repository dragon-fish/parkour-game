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
| `player_df.gd` | The root: the contract, and the wiring between the parts below. Its current walk/jump/noclip is a placeholder and goes once `body/` and `moves/` land. |
| `body/` | The kinematic body: flat-bottomed upright cylinder (r 0.4, h 1.8), sweep, step up, ground probe, hover, slide along walls, velocity from displacement. Jolt shape queries. |
| `moves/` | The moves and the move set: dfgk's default twenty, the lines mod (Ladder, Balance, LedgeWalk, Swing, Zipline), the offer order tables, input buffering, vault tiers, speed model. |
| `config/` | The config resources, one per dfgk config class, dfgk's numbers. |
| `view/` | The camera: first-person eye and smoothing, nod and roll, over-the-shoulder third person, hit and death cameras, the fps gait damping, pitch arc, collar and near-wall avoidance. |
| `anim/` | Clip selection, playback rate, clip offsets, corrective poses, layered body yaw easing. |
| `ik/` | The analytic two-bone solver on a `SkeletonModifier3D` and every contact IK built on it. |
| `ragdoll/` | Ragdoll and ragdoll-taken death (optional in the spec). |

Tests for this player's logic layer go in `tests/` as `test_df_*.gd`, apart from
the ME tests.

## Shared utilities it may reuse

Generic, not ME rules, and read in place rather than copied:

- `scripts/player/input/` -- `InputSource`, `KeyboardInputSource`,
  `ScriptedInputSource`, `MoveInput`, `InputBindings`, `InputNames`. They read
  the player's own key bindings from the settings, so both players obey one
  bindings page, and `ScriptedInputSource` is how tests drive a body.
- `scripts/camera/screen_effects.gd`, `scripts/ui/toast.gd`,
  `scripts/ui/subtitle.gd` -- the screen-space layers the contract exposes.
- `scripts/player_shared/` -- the contract, `MoveNames` (the names this player
  reports, dfgk's own), and `PlayerSwap`.

Everything else under `scripts/player/` and `scripts/camera/camera_rig.gd` is
the ME player's and stays out.
