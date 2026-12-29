// runs run.sh's jobs against a GGUF file, with a llama-server of its own that stops when they are done
// usage: node scripts/tool-call-check/gguf.mjs file.gguf report-name job [job ...]
// SHARDS is how many edits run at once, 4 when unset, and 1 is the setting to time
import { spawn } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as wait } from "node:timers/promises";

const root = join(import.meta.dirname, "../..");
const [file, name, ...jobs] = process.argv.slice(2);
const shards = Number(process.env.SHARDS ?? 4);
const room = process.env.THINK === "1" ? 11264 : 6144;
const address = "http://127.0.0.1:8099";
const reports = join(root, "build/tool-call-check");

if (await fetch(`${address}/health`).catch(() => null)) throw new Error("something else is already using port 8099");
const server = spawn("llama-server", [
  "-m", file, "--host", "127.0.0.1", "--port", "8099", "-c", String(room * shards), "-np", String(shards), "-ngl", "99", "--jinja",
]);
let log = "";
server.stderr.on("data", (data) => (log += data));
server.stdout.on("data", (data) => (log += data));

const finished = (child) => new Promise((resolve) => child.on("close", resolve));
const isUp = async () => (await fetch(`${address}/health`).catch(() => null))?.ok;
const start = Date.now();
try {
  while (!(await isUp())) {
    if (server.exitCode !== null) throw new Error(`llama-server stopped:\n${log.slice(-3000)}`);
    if (Date.now() - start > 120000) throw new Error("llama-server took more than 2 minutes to load");
    await wait(500);
  }
  console.log(`loaded in ${((Date.now() - start) / 1000).toFixed(1)} s`);
  const parts = Array.from({ length: shards }, (_, shard) => `${name}-part${shard}`);
  const codes = await Promise.all(parts.map((part, shard) => finished(spawn("sh", [join(root, "scripts/tool-call-check/run.sh"), "gguf/file", part, ...jobs], {
    stdio: "inherit", env: { ...process.env, SERVER: address, SHARD: String(shard), SHARDS: String(shards), BUILD: "0" },
  }))));
  writeFileSync(join(reports, `${name}.jsonl`), parts.map((part) => readFileSync(join(reports, `${part}.jsonl`), "utf8")).join(""));
  const memory = spawn("footprint", [String(server.pid)]);
  let text = "";
  memory.stdout.on("data", (data) => (text += data));
  await Promise.race([finished(memory), new Promise((resolve) => memory.on("error", resolve))]);
  console.log(text.split("\n").filter((line) => /Footprint|phys_footprint/.test(line)).join("\n"));
  process.exitCode = Math.max(...codes);
} finally {
  server.kill();
  writeFileSync(join(reports, `${name}-server.log`), log);
}
