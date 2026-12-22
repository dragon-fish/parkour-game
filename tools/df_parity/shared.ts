/**
 * What both halves of the parity harness agree on: where dfgk is, the scenario
 * schema (README.md), how a step drives the scripted input, and the trace row.
 * tools/df_parity/df_trace.gd implements applyStepStart/applyStepTick the same
 * way for the df player; change one, change the other.
 */
export const DFGK = "E:/GitRepositories/dfish-game-kit";

export interface Box {
  centre: number[];
  size: number[];
  tilt_x?: number;
  turn_y?: number;
  tags?: string[];
}

export interface Ramp {
  foot: number;
  degrees: number;
  length?: number;
  width?: number;
  x?: number;
  tags?: string[];
}

export interface Pillar {
  x: number;
  z: number;
  radius: number;
  height: number;
}

export interface Step {
  ticks?: number;
  move?: [number, number];
  jump?: "press" | "release";
  crouch?: "press" | "release";
  walk?: boolean;
  turn?: boolean;
  look?: [number, number];
}

export interface Scenario {
  name: string;
  shape?: "cylinder" | "box";
  start: { feet: [number, number, number]; yaw: number };
  boxes?: Box[];
  ramps?: Ramp[];
  pillars?: Pillar[];
  /** dfgk InterestLine records, installed as the lines mod (installLines / DfLines.install) before the start. */
  lines?: Record<string, unknown>[];
  steps: Step[];
}

/** [tick, feet x, y, z, velocity x, y, z, grounded 0/1, move, yaw, pitch, body height] */
export type TraceRow = [number, number, number, number, number, number, number, number, string, number, number, number];

export const FIELDS = ["tick", "fx", "fy", "fz", "vx", "vy", "vz", "grounded", "move", "yaw", "pitch", "height"];

interface ScriptedInput {
  setMove(strafe: number, forward: number): void;
  pressJump(): void;
  releaseJump(): void;
  pressCrouch(): void;
  releaseCrouch(): void;
  pressTurn(): void;
  look(x: number, y: number): void;
  state: { walkHeld: boolean };
}

/** What a step does once, as it begins: the holds and presses it names. */
export function applyStepStart(step: Step, input: ScriptedInput): void {
  if (step.move) input.setMove(step.move[0], step.move[1]);
  if (step.jump === "press") input.pressJump();
  if (step.jump === "release") input.releaseJump();
  if (step.crouch === "press") input.pressCrouch();
  if (step.crouch === "release") input.releaseCrouch();
  if (step.walk !== undefined) input.state.walkHeld = step.walk;
  if (step.turn) input.pressTurn();
}

/** What a step does before each of its ticks: the mouse travel it names, pixels. */
export function applyStepTick(step: Step, input: ScriptedInput): void {
  if (step.look) input.look(step.look[0], step.look[1]);
}
