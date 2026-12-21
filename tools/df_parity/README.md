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
- **Havok's cylinder is a 16-sided prism**; Jolt's `CylinderShape3D` is
  round. Measured in dfgk by sweeping the body cylinder at plates turned about
  Y and tilted, and plates at static pillars turned by their mesh: its reach in
  every direction is that of a 16-gon core with its corners on a circle of
  radius - 0.015, one corner on the shape's local +X, rounded by the 0.015
  convex radius, with flat caps (to 1e-5 m; 7.4 mm short of the radius at
  11.25 degrees). A pillar's facets turn with its transform; the body's stay
  world-fixed, its queries having identity rotation. `DfHavokCylinder`
  (`scripts/player_df/body/df_havok_cylinder.gd`) builds that prism as a
  `ConvexPolygonShape3D`, and the body, the harness's and the tests' pillars
  and the arena's pillars all use it. Jolt's margin cap (above) rounds one
  narrower or shorter than 0.375 m less: the arena's 0.15 m tufts are off by
  0.06 mm at a corner and 1.3 mm at the rim.
- **Jolt's contact for shapes that overlap is the shortest way out**, not the
  normal at the time of impact Havok reports. For a corner met by a corner (the
  faceted body round a faceted pillar) the two differ by several degrees, so
  `DfShapeSweeper` reads the contact again where the shapes are just apart.
- **A ray started exactly on a surface and going into it** hits at distance 0
  in Havok and misses in Jolt. No query here starts on a surface.

## Results

`bun tools/df_parity/run.ts`, all scenarios:

| scenario | ticks | moves | max pos m | max vel m/s | grounded / move diffs |
|---|---|---|---|---|---|
| flat_sprint_turn | 370 | Walking (run, turn, strafe, walk key, brake) | 0.00030 | 0.00021 | 0 / 0 |
| jump_chain | 314 | Jump, Falling, Walking x4 | 0.00002 | 0.00010 | 0 / 0 |
| coil_landing | 187 | Jump, Coil, Falling, Crouch, Walking | 0.00278 | 0.16668 | 0 / 0 |
| hard_landing | 280 | Falling, Landing (lockout), Walking | 0.00287 | 0.00063 | 0 / 0 |
| roll_landing | 155 | Falling, SkillRoll, Walking | 0.00008 | 0.00019 | 0 / 0 |
| slide_flat | 310 | Slide (with a look against its reach), Walking | 0.00140 | 0.00191 | 0 / 0 |
| slide_down_ramp | 220 | Slide, Crouch, Walking | 0.00034 | 0.00029 | 0 / 0 |
| crouch_low_ceiling | 251 | Crouch under a slab, Walking | 0.00024 | 0.00057 | 0 / 0 |
| step_up_stairs | 170 | Walking up 0.2 x 0.3 m steps | 0.00475 | 0.16667 | 0 / 0 |
| step_up_thick | 190 | Walking up 0.3 and 0.6 m steps | 0.00002 | 0.00045 | 0 / 0 |
| walk_off_ledge | 150 | Falling, Walking | 0.00001 | 0.00009 | 0 / 0 |
| ramp_slide_chute | 195 | RampSlide down a tagged 40 degree chute, Walking | 0.00160 | 0.01295 | 0 / 0 |
| uncontrolled_fall | 260 | Falling, FallUncontrolled, Landing, Walking | 0.00010 | 0.00019 | 0 / 0 |
| soft_landing_pad | 190 | Falling, SoftLanding, FallUncontrolled, Landing | 0.00010 | 0.00019 | 0 / 0 |
| wall_slide_angled | 240 | Walking along a wall met at an angle | 0.00005 | 0.00131 | 0 / 0 |
| dodge_jump_left | 241 | DodgeJump with a look during it, Falling, Walking | 0.00012 | 0.00013 | 0 / 0 |
| dodge_jump_right | 242 | DodgeJump twice (diagonal, then pure strafe) | 0.00006 | 0.00016 | 0 / 0 |
| spring_board_tiers | 233 | SpringBoard from a run, Falling, Walking | 0.00012 | 0.00019 | 0 / 0 |
| spring_board_standstill_look | 165 | SpringBoard from a standstill, with a look | 0.00001 | 0.00005 | 0 / 0 |
| grab_hang_pull_up | 227 | Jump, WallClimb, IntoGrab, Grab (hang, look), pull-up, Walking | 0.00001 | 0.00004 | 0 / 0 |
| grab_pull_up_turned_exit | 198 | Grab, pull-up with the view turned 80 degrees, Walking, Falling | 0.00003 | 0.00010 | 0 / 0 |
| grab_shimmy_outside_corner | 517 | Grab, shimmy, outside corner, pull-up, Walking, Falling | 0.00002 | 0.00006 | 0 / 0 |
| grab_shimmy_inside_corner | 377 | Grab, shimmy, inside corner, strafe back | 0.00000 | 0.00000 | 0 / 0 |
| grab_wall_end_and_glance | 347 | Grab on a thin wall, shimmy stopped at its end, view closed back in | 0.00000 | 0.00000 | 0 / 0 |
| grab_back_jump | 238 | Grab, turned 150 degrees, push-off, Falling, Walking | 0.00000 | 0.00000 | 0 / 0 |
| grab_drop | 178 | Grab, crouch, Falling, Walking | 0.00000 | 0.00000 | 0 / 0 |
| grab_hard_catch | 310 | Falling from 8.7 m, IntoGrab, Grab (lockout), pull-up, Walking | 0.00001 | 0.00003 | 0 / 0 |
| vault_over_thin | 195 | Jump, SpeedVault over a 1.3 m wall, Walking | 0.00002 | 0.00005 | 0 / 0 |
| vault_onto_deep | 175 | Jump, SpeedVault onto 1.0 m, Walking | 0.00002 | 0.00008 | 0 / 0 |
| vault_step_up_at_speed | 175 | SpeedVault (step up) onto 0.7 m | 0.00089 | 0.00008 | 0 / 0 |
| vault_over_high | 215 | SpeedVault (over high) past a 1.7 m wall | 0.00018 | 0.00036 | 0 / 0 |
| vault_onto_high | 215 | SpeedVault (onto high) onto 1.7 m | 0.00013 | 0.00026 | 0 / 0 |
| vault_air_rescue | 290 | Jump, Falling, SpeedVault rescue onto 1.0 m | 0.00063 | 0.00176 | 0 / 0 |
| wallrun_flat | 241 | Jump, WallRun along a flat wall to the floor, Walking | 0.00007 | 0.00021 | 0 / 0 |
| wallrun_pillar | 238 | Jump, WallRun round a pillar, Walking | 0.00053 | 0.00558 | 0 / 0 |
| wallrun_curved_faces | 238 | Jump, WallRun round a ring of turned boxes, Walking | 8.27690 | 11.98331 | 18 / 44 |
| wallrun_kick_at_once | 186 | WallRun, kick with the view still into the wall | 0.00002 | 0.00019 | 0 / 0 |
| wallrun_kick_along | 202 | WallRun, kick looking along the wall | 0.00002 | 0.00011 | 0 / 0 |
| wallrun_kick_off_45 | 202 | WallRun, kick looking 45 degrees off | 0.00004 | 0.00024 | 0 / 0 |
| wallrun_kick_off_80 | 202 | WallRun, kick looking 80 degrees off | 0.00002 | 0.00013 | 0 / 0 |
| wallrun_turn_key_kick | 200 | WallRun, turn key, kick square off | 0.00002 | 0.00007 | 0 / 0 |
| wallclimb_turn_kick | 237 | WallClimb, Turn180 (wall), kick, Jump | 0.00008 | 0.00019 | 0 / 0 |
| wallclimb_turn_drop | 232 | WallClimb, Turn180 (wall), no kick, Falling | 0.00008 | 0.00019 | 0 / 0 |
| turn180_ground | 240 | Turn180 on the ground, Walking | 0.00035 | 0.00034 | 0 / 0 |
| turn180_air | 223 | Jump, Turn180 in the air, LayOnGround | 0.00007 | 0.00005 | 0 / 0 |
| turn180_air_standing | 93 | Jump, Turn180 in a standing jump, Walking | 0.00000 | 0.00000 | 0 / 0 |

Look (yaw and pitch) agrees exactly in every scenario but
`wallrun_curved_faces`.

The four past a limit, read with `inspect.ts`:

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
- `wallrun_curved_faces`: single precision, not the walls. The 14 m run-up
  leaves the df body 0.5 mm ahead of dfgk's (positions are `Vector3`, above),
  and at tick 163 dfgk's tracked ray passes 0.2 mm from the corner where one
  box's face meets the next box's end: dfgk's ray stays on the face, df's is
  past the corner and finds the end, takes it for the wall and runs along it
  into a fall. Started 0.5 mm further back, to cancel the drift, the df run
  matches dfgk to 0.5 mm and 0.0006 m/s with the same moves throughout, every
  face change on the same tick. A ring of faces is this sensitive at every
  junction: started 1 to 3 cm either side of the scenario's start, five of
  eight runs stay within the limits and the rest part at some later corner.
