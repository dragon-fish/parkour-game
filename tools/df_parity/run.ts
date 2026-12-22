#!/usr/bin/env bun
/**
 * The parity harness: the same scripted input through dfgk headless (Havok) and
 * through the df player in Godot (Jolt), on the same boxes, compared tick by
 * tick. See README.md.
 *
 *   bun tools/df_parity/run.ts                  every scenario
 *   bun tools/df_parity/run.ts slide_flat ...   only these
 *   bun tools/df_parity/run.ts --diff-only      re-compare the traces on disk
 */
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { spawnSync } from "node:child_process";
import type { Scenario, TraceRow } from "./shared.ts";

const HERE = import.meta.dir;
const ROOT = join(HERE, "..", "..");
const OUT = join(HERE, "out");
const SCENARIOS = join(HERE, "scenarios.json");
/** More scenario files, one per move family, read after scenarios.json in name order. */
const SCENARIO_DIR = join(HERE, "scenarios");

/** Every scenario: scenarios.json's, then each file's in scenarios/. A name must be unique across them. */
function loadScenarios(): Scenario[] {
  const extra = existsSync(SCENARIO_DIR)
    ? readdirSync(SCENARIO_DIR).filter((f) => f.endsWith(".json")).sort().map((f) => join(SCENARIO_DIR, f))
    : [];
  const all: Scenario[] = [SCENARIOS, ...extra].flatMap((f) => JSON.parse(readFileSync(f, "utf8")).scenarios as Scenario[]);
  const seen = new Set<string>();
  for (const s of all) {
    if (seen.has(s.name)) throw new Error(`scenario ${s.name} is named twice`);
    seen.add(s.name);
  }
  return all;
}

/** Divergence worth a look: a centimetre, a centimetre a second, a tenth of a milliradian. */
export const LIMITS = { position: 0.01, velocity: 0.01, angle: 1e-4, height: 0.01 };

function findGodot(): string {
  const engine = join(ROOT, ".engine");
  const entries = existsSync(engine) ? readdirSync(engine) : [];
  const name = process.platform === "win32"
    ? entries.find((e) => e.endsWith("_console.exe")) ?? entries.find((e) => e.endsWith(".exe"))
    : entries.find((e) => e.endsWith(".app")) ? `${entries.find((e) => e.endsWith(".app"))}/Contents/MacOS/Godot`
    : entries.find((e) => e.includes("linux") || e.endsWith(".x86_64"));
  if (!name) throw new Error(`no Godot binary in ${engine}`);
  return join(engine, name);
}

interface Report {
  name: string;
  ticks: number;
  position: number;
  velocity: number;
  angle: number;
  height: number;
  groundedMismatch: number;
  moveMismatch: number;
  firstBeyond: string;
}

/** The largest divergence of each kind between two traces of one scenario, and where it first went past LIMITS. */
export function compare(name: string, a: TraceRow[], b: TraceRow[]): Report {
  const report: Report = { name, ticks: Math.min(a.length, b.length), position: 0, velocity: 0, angle: 0, height: 0,
    groundedMismatch: 0, moveMismatch: 0, firstBeyond: "" };
  if (a.length !== b.length) report.firstBeyond = `length ${a.length} vs ${b.length}`;
  for (let i = 0; i < report.ticks; i++) {
    const x = a[i]!, y = b[i]!;
    const position = Math.hypot(x[1] - y[1], x[2] - y[2], x[3] - y[3]);
    const velocity = Math.hypot(x[4] - y[4], x[5] - y[5], x[6] - y[6]);
    const angle = Math.max(Math.abs(x[9] - y[9]), Math.abs(x[10] - y[10]));
    const height = Math.abs(x[11] - y[11]);
    report.position = Math.max(report.position, position);
    report.velocity = Math.max(report.velocity, velocity);
    report.angle = Math.max(report.angle, angle);
    report.height = Math.max(report.height, height);
    if (x[7] !== y[7]) report.groundedMismatch++;
    if (x[8] !== y[8]) report.moveMismatch++;
    if (!report.firstBeyond) {
      const what = position > LIMITS.position ? `position ${position.toFixed(4)} m`
        : velocity > LIMITS.velocity ? `velocity ${velocity.toFixed(4)} m/s`
        : angle > LIMITS.angle ? `look ${angle.toExponential(2)} rad`
        : height > LIMITS.height ? `height ${height.toFixed(4)} m`
        : x[7] !== y[7] ? `grounded ${x[7]} vs ${y[7]}`
        : x[8] !== y[8] ? `move ${x[8]} vs ${y[8]}` : "";
      if (what) report.firstBeyond = `tick ${x[0]} (${x[8]}): ${what}`;
    }
  }
  return report;
}

function table(reports: Report[]): string {
  const head = ["scenario", "ticks", "max pos m", "max vel m/s", "max look rad", "max height m", "grounded diff", "move diff", "first past the limits"];
  const lines = reports.map((r) => [r.name, String(r.ticks), r.position.toFixed(5), r.velocity.toFixed(5), r.angle.toExponential(2),
    r.height.toFixed(5), String(r.groundedMismatch), String(r.moveMismatch), r.firstBeyond || "-"]);
  const all = [head, ...lines];
  return all.map((row, i) => "| " + row.join(" | ") + " |" + (i === 0 ? "\n|" + head.map(() => "---").join("|") + "|" : "")).join("\n");
}

if (import.meta.main) {
  const args = process.argv.slice(2);
  const diffOnly = args.includes("--diff-only");
  const names = args.filter((a) => !a.startsWith("--"));
  const all = loadScenarios();
  const scenarios = names.length ? all.filter((s) => names.includes(s.name)) : all;
  if (scenarios.length === 0) throw new Error(`no scenario named ${names.join(", ")}`);
  mkdirSync(OUT, { recursive: true });

  if (!diffOnly) {
    const { traceDfgk } = await import("./dfgk_trace.ts");
    for (const scenario of scenarios) {
      const trace = await traceDfgk(scenario);
      writeFileSync(join(OUT, `${scenario.name}.dfgk.json`), JSON.stringify({ name: scenario.name, trace }));
      console.log(`dfgk_trace: ${scenario.name}, ${trace.length} ticks`);
    }
    // df_trace.gd reads one file: hand it the scenarios being run, gathered.
    const gathered = join(OUT, `scenarios.run.${process.pid}.json`);
    writeFileSync(gathered, JSON.stringify({ scenarios }));
    const result = spawnSync(findGodot(), ["--headless", "--path", ROOT, "--script", "res://tools/df_parity/df_trace.gd", "--",
      gathered, OUT, ...scenarios.map((s) => s.name)], { stdio: ["ignore", "inherit", "inherit"] });
    rmSync(gathered);
    if (result.status !== 0) throw new Error(`df_trace.gd exited with ${result.status}`);
  }

  const reports = scenarios.map((s) => {
    const a: TraceRow[] = JSON.parse(readFileSync(join(OUT, `${s.name}.dfgk.json`), "utf8")).trace;
    const b: TraceRow[] = JSON.parse(readFileSync(join(OUT, `${s.name}.df.json`), "utf8")).trace;
    return compare(s.name, a, b);
  });
  const text = table(reports);
  writeFileSync(join(OUT, "report.md"), text + "\n");
  console.log("\n" + text);
}
