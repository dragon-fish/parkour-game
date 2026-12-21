#!/usr/bin/env bun
/**
 * Prints both traces of one scenario side by side around a tick:
 *   bun tools/df_parity/inspect.ts <scenario> <tick> [radius]
 * and the moves each passed through, for reading a divergence the report flags.
 */
import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { TraceRow } from "./shared.ts";

const [name, at = "1", radius = "4"] = process.argv.slice(2);
const OUT = join(import.meta.dir, "out");
const a: TraceRow[] = JSON.parse(readFileSync(join(OUT, `${name}.dfgk.json`), "utf8")).trace;
const b: TraceRow[] = JSON.parse(readFileSync(join(OUT, `${name}.df.json`), "utf8")).trace;
const moves = (t: TraceRow[]) => t.filter((r, i) => i === 0 || r[8] !== t[i - 1]![8]).map((r) => `${r[0]}:${r[8]}`).join(" ");
console.log("dfgk moves:", moves(a));
console.log("df   moves:", moves(b));
const f = (v: number) => v.toFixed(5).padStart(10);
for (let i = Math.max(0, +at - 1 - +radius); i < Math.min(a.length, +at + +radius); i++) {
  const x = a[i]!, y = b[i]!;
  console.log(`${String(x[0]).padStart(4)} dfgk ${f(x[1])}${f(x[2])}${f(x[3])} v${f(x[4])}${f(x[5])}${f(x[6])} g${x[7]} ${String(x[8]).padEnd(12)} h${x[11]}`);
  console.log(`     df   ${f(y[1])}${f(y[2])}${f(y[3])} v${f(y[4])}${f(y[5])}${f(y[6])} g${y[7]} ${String(y[8]).padEnd(12)} h${y[11]}`);
}
