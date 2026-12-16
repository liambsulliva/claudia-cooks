// sends the app's own requests to a TurboFieldfare server one at a time and saves each reply as a fixture
// usage: node scripts/sample-model/sample.mjs build/model-requests.json [--url http://127.0.0.1:8080/v1] [--minutes 5] [--only name,name] [--again]
// MEMORY_CHECK holds a command that prints the Mac's free memory as a percentage, run before each request
import { execSync } from "node:child_process";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { parseArgs } from "node:util";

const { values, positionals } = parseArgs({
  allowPositionals: true,
  options: { url: { type: "string", default: "http://127.0.0.1:8080/v1" }, minutes: { type: "string", default: "5" }, only: { type: "string" }, again: { type: "boolean" } },
});
const folder = join(import.meta.dirname, "../../test/fixtures/model-output");
const runsPath = join(folder, "runs.json");
const runs = existsSync(runsPath) ? JSON.parse(readFileSync(runsPath, "utf8")) : {};
const requests = JSON.parse(readFileSync(positionals[0] ?? "build/model-requests.json", "utf8"));
const only = values.only?.split(",");
const leastFreeMemory = 15;

const baseUrl = values.url;
const headers = { "Content-Type": "application/json" };

const freeMemory = () => {
  if (!process.env.MEMORY_CHECK) return 100;
  const found = execSync(process.env.MEMORY_CHECK, { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).match(/(\d+)%/);
  return found ? Number(found[1]) : 0;
};

const generate = async (body) => {
  const started = Date.now();
  const response = await fetch(`${baseUrl}/chat/completions`, {
    method: "POST", headers, body: JSON.stringify(body), signal: AbortSignal.timeout(300_000),
  });
  if (!response.ok) throw new Error(`HTTP ${response.status}: ${(await response.text()).slice(0, 300)}`);
  let text = "";
  let finish = null;
  let usage = {};
  let pending = "";
  const decoder = new TextDecoder();
  for await (const bytes of response.body) {
    pending += decoder.decode(bytes, { stream: true });
    const lines = pending.split("\n");
    pending = lines.pop();
    for (const line of lines) {
      const data = line.trim().replace(/^data:\s*/, "");
      if (!line.startsWith("data:") || data === "[DONE]") continue;
      const chunk = JSON.parse(data);
      if (chunk.error) throw new Error(JSON.stringify(chunk.error).slice(0, 300));
      text += chunk.choices?.[0]?.delta?.content ?? "";
      finish = chunk.choices?.[0]?.finish_reason ?? finish;
      usage = chunk.usage ?? usage;
    }
  }
  if (!text || !finish) throw new Error("the reply ended early");
  return { text, finish, promptTokens: usage.prompt_tokens, completionTokens: usage.completion_tokens, seconds: Math.round((Date.now() - started) / 1000) };
};

try {
  const response = await fetch(`${baseUrl}/models`, { headers, signal: AbortSignal.timeout(8000) });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
} catch (error) {
  console.error(`the server does not answer: ${error.cause?.code ?? error.message}`);
  process.exit(3);
}

const end = Date.now() + Number(values.minutes) * 60_000;
const waiting = requests.filter(({ name }) => (!only || only.includes(name)) && (values.again || !existsSync(join(folder, `${name}.txt`))));
for (const [index, { name, body }] of waiting.entries()) {
  if (Date.now() > end) {
    console.log(`${waiting.length - index} left for the next batch`);
    break;
  }
  const free = freeMemory();
  if (free < leastFreeMemory) {
    console.error(`stopped, since the Mac has ${free}% of its memory free`);
    process.exit(4);
  }
  const { text, seconds, ...run } = await generate(body);
  writeFileSync(join(folder, `${name}.txt`), text);
  runs[name] = run;
  writeFileSync(runsPath, `${JSON.stringify(runs, null, 2)}\n`);
  console.log(`${name}: ${run.completionTokens} tokens in ${seconds} s, ${run.finish}, ${free}% of memory free`);
}
