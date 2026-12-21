/**
 * The dfgk half of the parity harness: runs each scenario of scenarios.json
 * through dfgk's own Character on Havok, headless, and writes one trace per
 * scenario. dfgk is imported from its checkout by absolute path and never
 * modified; Babylon and Havok come from its parkour package's node_modules, so
 * the classes are the very ones dfgk's own code uses.
 *
 * The world is dfgk's test fixture (packages/parkour/test/world-fixture.ts):
 * a 400 x 1 x 400 floor with its top at y = 0, static boxes, Havok stepped once
 * after building. The character is ticked by hand at 1/60 s, as dfgk's engine
 * Player.tick() ticks it; the view, the rules and the figure take no part in
 * the movement and are not run.
 */
import { readFileSync } from "node:fs";
import { DFGK, type Scenario, type TraceRow, applyStepStart, applyStepTick } from "./shared.ts";

const MOD = `${DFGK}/packages/parkour/node_modules`;
const { NullEngine } = await import(`${MOD}/@babylonjs/core/Engines/nullEngine`);
const { Scene } = await import(`${MOD}/@babylonjs/core/scene`);
const { Vector3 } = await import(`${MOD}/@babylonjs/core/Maths/math.vector`);
const { MeshBuilder } = await import(`${MOD}/@babylonjs/core/Meshes/meshBuilder`);
const { PhysicsShapeType } = await import(`${MOD}/@babylonjs/core/Physics/v2/IPhysicsEnginePlugin`);
const HavokPhysics = (await import(`${MOD}/@babylonjs/havok`)).default;
const core = await import(`${DFGK}/packages/core/src/index.ts`);
const parkour = await import(`${DFGK}/packages/parkour/src/index.ts`);

const TICK = 1 / 60;

let havok: unknown = null;
async function loadHavok(): Promise<unknown> {
  if (havok) return havok;
  // Node's fetch cannot read file: URLs; hand the module its own wasm.
  const bytes = readFileSync(`${MOD}/@babylonjs/havok/lib/esm/HavokPhysics.wasm`);
  havok = await HavokPhysics({ wasmBinary: bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) });
  return havok;
}

/** One scenario through dfgk: the trace, one row per tick, taken after the tick. */
export async function traceDfgk(scenario: Scenario): Promise<TraceRow[]> {
  const engine = new NullEngine();
  const scene = new Scene(engine);
  const world = new core.PhysicsWorld(scene, await loadHavok());
  let count = 0;
  const box = (centre: number[], size: number[], tiltX = 0, turnY = 0, tags: string[] = []) => {
    const mesh = MeshBuilder.CreateBox(`box${count++}`, { width: size[0], height: size[1], depth: size[2] }, scene);
    mesh.position.set(centre[0], centre[1], centre[2]);
    mesh.rotation.set(tiltX, turnY, 0);
    const aggregate = world.addStatic(mesh);
    if (tags.length) core.setSurfaceTags(aggregate.body, tags);
  };
  box([0, -0.5, 0], [400, 1, 400]);
  for (const b of scenario.boxes ?? []) box(b.centre, b.size, b.tilt_x ?? 0, b.turn_y ?? 0, b.tags ?? []);
  for (const r of scenario.ramps ?? []) {
    const a = (r.degrees * Math.PI) / 180;
    const length = r.length ?? 12, width = r.width ?? 40, x = r.x ?? 0;
    box([x, (Math.sin(a) * length) / 2 - Math.cos(a) * 0.25, r.foot - (Math.cos(a) * length) / 2 - Math.sin(a) * 0.25], [width, 0.5, length], a, 0, r.tags ?? []);
  }
  for (const p of scenario.pillars ?? []) {
    const mesh = MeshBuilder.CreateCylinder(`pillar${count++}`, { diameter: p.radius * 2, height: p.height }, scene);
    mesh.position.set(p.x, p.height / 2, p.z);
    world.addStatic(mesh, PhysicsShapeType.CYLINDER);
  }
  world.step(TICK);

  const config = new parkour.TraversalConfig();
  if (scenario.shape) config.body.shape = scenario.shape;
  const input = new parkour.ScriptedInputSource();
  const character = new parkour.Character(scene, world.sweeper, config, input);
  if (scenario.lines) parkour.installLines(character, scenario.lines);
  character.teleport(new Vector3(...scenario.start.feet), scenario.start.yaw);

  const rows: TraceRow[] = [];
  let tick = 0;
  for (const step of scenario.steps) {
    applyStepStart(step, input);
    for (let i = 0; i < (step.ticks ?? 0); i++) {
      applyStepTick(step, input);
      character.tick(TICK);
      tick++;
      const f = character.footing;
      const v = character.velocity;
      rows.push([tick, f.x, f.y, f.z, v.x, v.y, v.z, character.grounded ? 1 : 0, character.moves.currentName,
        character.yaw, character.pitch, character.body.shapeHeight]);
    }
  }
  character.dispose();
  world.dispose();
  scene.dispose();
  engine.dispose();
  return rows;
}
