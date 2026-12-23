import { mkdirSync } from "node:fs";
import { resolve } from "node:path";
const dir = resolve("node_modules/.build-temp");
mkdirSync(dir, { recursive: true });
process.env.TEMP = process.env.TMP = process.env.TMPDIR = dir;
process.env.GOMAXPROCS = process.env.RAYON_NUM_THREADS = "2";
const { build } = await import("vite");
await build();
