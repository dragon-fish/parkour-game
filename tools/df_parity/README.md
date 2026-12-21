# df parity harness

The acceptance tool for "the df player moves like dfgk". The same scripted
input runs through dfgk's own `Character` headless (Havok, in bun) and through
the df player's `DfCharacter` headless (Jolt, in Godot), on the same boxes, and
the two traces are compared tick by tick.

```sh
bun tools/df_parity/run.ts                    # every scenario: trace both, compare
bun tools/df_parity/run.ts slide_flat ...     # only these
bun tools/df_parity/run.ts --diff-only        # compare the traces already in out/
bun tools/df_parity/inspect.ts <scenario> <tick> [radius]   # both traces side by side
```

It needs the dfgk checkout at `E:/GitRepositories/dfish-game-kit` with its
dependencies installed (`bun install` there), and this project's `.engine/`.
dfgk is imported by absolute path (`shared.ts` `DFGK`) and never modified.
Traces and `report.md` go to `out/`, which is not tracked.

## Files

| File | Does |
|---|---|
| `scenarios.json`, `scenarios/*.json` | The scenarios, shared by both sides: the ground and air moves in `scenarios.json`, one file per later move family in `scenarios/`. A name is unique across all of them. |
| `shared.ts` | The schema, the trace row, and how a step drives scripted input. |
| `dfgk_trace.ts` | dfgk's side: dfgk's test fixture world (`packages/parkour/test/world-fixture.ts`), `Character` ticked by hand at 1/60 s. |
| `df_trace.gd` | The df side, the same world and the same steps on `DfCharacter`. Run by `run.ts` as `<engine> --headless --path . --script res://tools/df_parity/df_trace.gd -- <scenarios.json> <out dir> [names]`. |
| `run.ts` | Runs both, compares, prints and writes the table. |
| `inspect.ts` | Reads one scenario's two traces around a tick, and lists the moves each went through. |

## Scenario schema

```jsonc
{
  "name": "slide_flat",
  "shape": "cylinder",                 // optional, the config's default (cylinder)
  "start": {"feet": [x, y, z], "yaw": 0},   // teleport(feet, yaw)
  "boxes": [{"centre": [x, y, z], "size": [w, h, d], "tilt_x": 0, "turn_y": 0, "tags": ["soft_landing"]}],
  "ramps": [{"foot": z, "degrees": 25, "length": 12, "width": 40, "x": 0, "tags": []}],   // world-fixture's ramp()
  "pillars": [{"x": 0, "z": 0, "radius": 1, "height": 4}],
  "steps": [{"ticks": 60, "move": [strafe, forward], "jump": "press" | "release",
             "crouch": "press" | "release", "walk": true, "turn": true, "look": [px, py]}]
}
```

Every world has the fixture's 400 x 1 x 400 floor with its top at y = 0. A step
applies its holds and presses once as it begins (`move`, `jump`, `crouch`,
`walk`, `turn`), then runs `ticks` ticks, handing `look` (mouse pixels) to the
input before each. One trace row per tick, after it: footing, velocity,
grounded, current move, yaw, pitch, body height.

`run.ts` reports, per scenario, the largest divergence of each kind and the
first tick past a centimetre, a centimetre a second, 1e-4 rad, or a differing
ground state or move.

## What the physics backend leaves behind

Measured against Havok in dfgk and built into `DfShapeSweeper`
(`scripts/player_df/body/df_shape_sweeper.gd`, whose header says how each gap
is closed):

- **Havok rounds every box and cylinder by a convex radius of about 0.015 m**,
  keeping the outer size: measured with a sphere swept at a box's vertical
  edge and up into a static cylinder's rim, and with the body's base lowered
  onto a top's edge at overlaps of 1 to 40 mm. Jolt rounds a convex shape by
  its margin the same way, so the df body's shapes and the harness's boxes
  have margin 0.015. Levels built in Godot keep Godot's default box margin
  (0.04) unless they set it.
- **Jolt caps a margin at 8 % of the shape's shortest half-extent**
  (`physics/jolt_physics_3d/collisions/collision_margin_fraction`), so a box
  thinner than 0.375 m has sharper edges than dfgk's. The project setting is
  not raised for this: it changes every shape the ME player meets.
- **Positions are single precision in Godot** (`Vector3`), doubles in dfgk. A
  speed read back from a tick's displacement carries about 1e-4 m/s of
  rounding at tens of metres from the origin.
- **A ray started exactly on a surface and going into it** hits at distance 0
  in Havok and misses in Jolt. No query here starts on a surface.

## Results

`bun tools/df_parity/run.ts`, all scenarios:

| scenario | ticks | moves | max pos m | max vel m/s | grounded / move diffs |
|---|---|---|---|---|---|
| flat_sprint_turn | 370 | Walking (run, turn, strafe, walk key, brake) | 0.00030 | 0.00021 | 0 / 0 |
| jump_chain | 314 | Jump, Falling, Walking x4 | 0.00002 | 0.00010 | 0 / 0 |
| coil_landing | 187 | Jump, Coil, Falling, Crouch, Walking | 0.00278 | 0.16668 | 0 / 0 |
| hard_landing | 280 | Falling, Landing (lockout), Walking | 0.00284 | 0.00063 | 0 / 0 |
| roll_landing | 155 | Falling, SkillRoll, Walking | 0.00008 | 0.00019 | 0 / 0 |
| slide_flat | 310 | Slide (with a look against its reach), Walking | 0.00140 | 0.00191 | 0 / 0 |
| slide_down_ramp | 220 | Slide, Crouch, Walking | 0.00034 | 0.00029 | 0 / 0 |
| crouch_low_ceiling | 251 | Crouch under a slab, Walking | 0.00024 | 0.00057 | 0 / 0 |
| step_up_stairs | 170 | Walking up 0.2 x 0.3 m steps | 0.00477 | 0.16674 | 0 / 0 |
| step_up_thick | 190 | Walking up 0.3 and 0.6 m steps | 0.00002 | 0.00045 | 0 / 0 |
| walk_off_ledge | 150 | Falling, Walking | 0.00001 | 0.00009 | 0 / 0 |
| ramp_slide_chute | 195 | RampSlide down a tagged 40 degree chute, Walking | 0.00160 | 0.01306 | 0 / 0 |
| uncontrolled_fall | 260 | Falling, FallUncontrolled, Landing, Walking | 0.00010 | 0.00019 | 0 / 0 |
| soft_landing_pad | 190 | Falling, SoftLanding, FallUncontrolled, Landing | 0.00010 | 0.00019 | 0 / 0 |
| wall_slide_angled | 240 | Walking along a wall met at an angle | 0.00005 | 0.00131 | 0 / 0 |

Look (yaw and pitch) agrees exactly in every scenario.

The three past a limit, read with `inspect.ts`:

- `coil_landing` and `step_up_stairs`: one tick each of 0.17 m/s, a body
  stopped against a wall creeping 2.78 mm into its 4 mm skin. dfgk does it too:
  a stopped body whose rebuilt velocity is a hair forward (1e-5 m/s) runs
  rather than walks on the next tick, and the run's first push (0.17 m/s) is
  shorter than the skin, so the sweep misses and the body moves. Which tick
  that hair appears on is float rounding (Havok's time of impact, Godot's
  single-precision position), so the creep lands on a different tick on each
  side. Not a port error; both settle at the same place. The stairs also carry
  the thin-box edge difference above (their treads are 0.3 m deep).
- `ramp_slide_chute`: 0.013 m/s for a few ticks after coming off the chute
  onto the floor, where the chute's lower end is buried in it: the junction of
  two rounded boxes, read 1.3 mm apart.
