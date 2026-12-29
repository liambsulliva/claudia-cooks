// scores build/tool-call-check/<name>.jsonl against cases.json, and writes its "sets" runs to build/edits-<name>.json for sample-model/score.mjs
// usage: node scripts/tool-call-check/score.mjs name [name ...] [--failures]
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const root = join(import.meta.dirname, "../..");
const { cases } = JSON.parse(readFileSync(join(import.meta.dirname, "cases.json"), "utf8"));
const names = process.argv.slice(2).filter((name) => !name.startsWith("--"));
const showsFailures = process.argv.includes("--failures");

const lists = ["ingredient", "step", "tip"];
const letters = { ingredient: "I", step: "P", tip: "K" };
const required = (name) => {
  if (name === "scale_servings") return ["servings"];
  if (name === "set_units") return ["system"];
  if (/^set_(title|summary)$/.test(name)) return ["to"];
  const section = name.match(/^(add|replace|remove)_section$/);
  if (section) return section[1] === "remove" ? ["heading"] : ["heading", "to"];
  const line = name.match(/^(add|replace|remove)_(ingredient|step|tip)$/);
  if (!line) return null;
  return { add: ["to"], replace: ["index", "to"], remove: ["index"] }[line[1]];
};

const isWhole = (value) => /^\d+$/.test(String(value).trim());
const isValid = ({ name, arguments: args }) => {
  const keys = required(name);
  if (!keys || keys.some((key) => args[key] === undefined || String(args[key]).trim() === "")) return false;
  if (args.index !== undefined && lists.some((list) => name.endsWith(list)) && !isWhole(args.index)) return false;
  return (args.servings === undefined || isWhole(args.servings)) && (args.system === undefined || /^(metric|US)$/.test(args.system));
};

const hasRightArguments = ({ name, arguments: args }, [, target, text]) => {
  const place = args.servings ?? args.system ?? args.heading ?? args.index ?? null;
  const wanted = Array.isArray(target) ? target : [target];
  const isPlace = /^set_(title|summary)$/.test(name) || wanted.some((item) => String(item) === String(place).trim());
  return isPlace && (!text || new RegExp(text, "i").test(args.to ?? ""));
};

const read = (recipe) => {
  const page = { T: "", S: "", I: [], P: [], K: [], X: [], N: "" };
  let list = "";
  for (const line of recipe.split("\n")) {
    const [, mark, rest] = line.match(/^([TSIPKXN]):\s*(.*)$/) ?? [];
    if (mark) list = mark;
    if (mark === "X") page.X.push(rest);
    else if (mark && !Array.isArray(page[mark])) page[mark] = rest;
    else if (!mark && /^\d+\. /.test(line) && Array.isArray(page[list])) page[list].push(line.replace(/^\d+\. /, ""));
  }
  return page;
};

// the recipe has to end up with each expected change and no other
const isApplied = ({ before, after }, { calls }) => {
  if (!after) return false;
  const old = read(before);
  const now = read(after);
  const matches = (line, wanted) => (wanted instanceof RegExp ? wanted.test(line ?? "") : line === wanted);
  const isSame = (lines, wanted) => lines.length === wanted.length && wanted.every((item, place) => matches(lines[place], item));
  const settings = calls.filter(([name]) => name === "scale_servings" || name === "set_units");
  for (const [name, value] of settings) {
    if (name === "scale_servings" && !now.N.startsWith(`${value} servings`)) return false;
    if (now.I.length !== old.I.length || now.I[0] === old.I[0]) return false;
    if (name === "set_units" && now.I.some((line) => /\b(lb|oz|cups?)\b/.test(line))) return false;
  }
  const title = calls.find(([name]) => name === "set_title");
  const summary = calls.find(([name]) => name === "set_summary");
  if (!matches(now.T, title ? new RegExp(title[2], "i") : old.T) || !matches(now.S, summary ? new RegExp(summary[2], "i") : old.S)) return false;
  for (const list of lists) {
    const letter = letters[list];
    if (settings.length && !calls.some(([name]) => name.endsWith(list))) {
      if (now[letter].length !== old[letter].length) return false;
      continue;
    }
    const wanted = [...old[letter]];
    const removed = [];
    let added;
    for (const [name, place, text] of calls.filter(([name]) => name.endsWith(list))) {
      if (name.startsWith("replace")) wanted[place - 1] = new RegExp(text, "i");
      if (name.startsWith("remove")) removed.push(place - 1);
      if (name.startsWith("add")) added = [Array.isArray(place) && place.length > 2, new RegExp(text, "i")];
    }
    const left = wanted.filter((_, place) => !removed.includes(place));
    const lines = [...now[letter]];
    if (added) {
      const place = added[0] ? lines.findIndex((line) => added[1].test(line)) : lines.length - 1;
      if (place < 0 || !added[1].test(lines[place])) return false;
      lines.splice(place, 1);
    }
    if (!isSame(lines, left)) return false;
  }
  const sections = [...old.X];
  for (const [name, heading, text] of calls.filter(([name]) => name.endsWith("section"))) {
    const place = sections.findIndex((line) => typeof line === "string" && line.startsWith(`${heading}:`));
    if (name === "remove_section") sections.splice(place, 1);
    else sections.splice(place < 0 ? sections.length : place, 1, new RegExp(`^${heading}:.*${text}`, "i"));
  }
  return isSame(now.X, sections);
};

const answer = (raw) => raw.split("</think>").at(-1);
const attempts = (raw) => Math.max(answer(raw).split("<tool_call>").length, answer(raw).split("<function=").length) - 1;
const middle = (values) => values.toSorted((a, b) => a - b)[Math.floor(values.length / 2)] ?? 0;
const sum = (values) => values.reduce((total, value) => total + value, 0);

const speed = (runs) => {
  const replies = runs.flatMap((run) => run.replies);
  const peak = Math.max(...runs.map((run) => run.peakMemory));
  return `median ${middle(runs.map((run) => run.seconds)).toFixed(1)} s, longest ${Math.max(...runs.map((run) => run.seconds)).toFixed(1)} s, ` +
    `${(sum(replies.map((reply) => reply.replyTokens)) / sum(replies.map((reply) => reply.replySeconds))).toFixed(1)} tokens/s, ` +
    `median ${middle(replies.map((reply) => reply.replyTokens))} tokens${peak ? `, peak ${(peak / 1e9).toFixed(1)} GB` : ""}, ` +
    `${replies.filter((reply) => reply.stop === "length").length} cut off, ${replies.filter((reply) => reply.replyTokens > reply.cap).length} over the app's cap`;
};

for (const name of names) {
  const runs = readFileSync(join(root, `build/tool-call-check/${name}.jsonl`), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line));
  const edits = runs.filter((run) => run.kind !== "recipes" && run.replies.length);
  const allCalls = edits.flatMap((run) => run.replies[0].calls.map((call) => call.function));
  console.log(`\n${name}: ${runs.length} runs`);
  if (edits.length) {
    const tried = sum(edits.map((run) => attempts(run.replies[0].raw)));
    console.log(`  every edit: ${edits.filter((run) => attempts(run.replies[0].raw)).length}/${edits.length} replies call a tool, ` +
      `${allCalls.length}/${tried} calls parse, ${allCalls.filter(isValid).length}/${tried} are valid, ${edits.filter((run) => run.outcome === "applied").length}/${edits.length} replies change the recipe`);
  }

  const scored = runs.filter((run) => run.kind === "cases").map((run) => {
    const item = cases.find(({ id }) => id === run.id);
    const calls = run.replies[0]?.calls.map((call) => call.function) ?? [];
    const spare = calls.filter(isValid);
    const take = (test) => {
      const place = spare.findIndex(test);
      return place < 0 ? undefined : spare.splice(place, 1)[0];
    };
    let tools = 0;
    let right = 0;
    const missing = [];
    for (const wanted of item.calls) {
      const found = take((call) => call.name === wanted[0] && hasRightArguments(call, wanted));
      if (found) right += 1;
      if (found || take((call) => call.name === wanted[0])) tools += 1;
      else missing.push(wanted[0]);
    }
    return { run, wanted: item.calls.length, tools, right, missing, extra: spare.map((call) => call.name), isApplied: isApplied(run, item) };
  });
  if (scored.length) {
    const wanted = sum(scored.map((item) => item.wanted));
    const count = (test) => `${scored.filter(test).length}/${scored.length}`;
    console.log(`  cases: right tool ${sum(scored.map((item) => item.tools))}/${wanted}, right arguments ${sum(scored.map((item) => item.right))}/${wanted}, ` +
      `applied correctly ${count((item) => item.isApplied)}, with a missing call ${count((item) => item.missing.length)}, with an extra call ${count((item) => item.extra.length)}`);
    for (const { id } of cases) {
      const own = scored.filter((item) => item.run.id === id);
      if (!own.length) continue;
      const total = sum(own.map((item) => item.wanted));
      const notes = [["missing", "missing"], ["extra", "extra"]].flatMap(([label, key]) => {
        const found = [...new Set(own.flatMap((item) => item[key]))];
        return found.length ? [`${label} ${found.join(" ")}`] : [];
      });
      console.log(`    ${id.padEnd(19)} tool ${sum(own.map((item) => item.tools))}/${total}  args ${sum(own.map((item) => item.right))}/${total}  applied ${own.filter((item) => item.isApplied).length}/${own.length}  ${notes.join(", ")}`);
    }
    if (showsFailures) {
      const seen = new Set();
      for (const { run } of scored.filter((item) => !item.isApplied)) {
        const reply = run.replies[0] ? answer(run.replies[0].raw).trim() : "";
        if (seen.has(run.id + reply)) continue;
        seen.add(run.id + reply);
        console.log(`\n--- ${run.id} "${run.request}" #${run.round}: ${run.outcome}\n${reply}`);
      }
    }
  }

  const recipes = runs.filter((run) => run.kind === "recipes");
  if (recipes.length) {
    console.log(`  recipes: ${recipes.filter((run) => run.outcome === "parsed").length}/${recipes.length} parsed, ${speed(recipes)}`);
    recipes.filter((run) => run.outcome !== "parsed").forEach((run) => console.log(`    ${run.id}: ${run.outcome}\n${run.replies.at(-1)?.raw}`));
  }
  if (edits.length) console.log(`  edits: ${speed(edits)}`);

  const sets = runs.filter((run) => run.kind === "sets");
  if (sets.length) {
    writeFileSync(join(root, `build/edits-${name}.json`), JSON.stringify(sets.map((run) => {
      const [reply] = run.replies;
      return {
        base: run.id, request: run.request, isRewrite: false, before: run.before, after: run.after, reply: reply ? answer(reply.raw) : "",
        run: { seconds: Math.round(run.seconds * 10) / 10, firstTokenSeconds: reply?.promptSeconds ?? 0, completionTokens: reply?.replyTokens ?? 0, finish: reply?.stop === "length" ? "length" : "stop" }
      };
    })));
  }
}
