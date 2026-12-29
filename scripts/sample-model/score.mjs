// scores build/edits-<label>.json against the checks in edit-sets.json, for each label given
// usage: node scripts/sample-model/score.mjs before after [--replies]
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = join(import.meta.dirname, "../..");
const sets = JSON.parse(readFileSync(join(import.meta.dirname, "edit-sets.json"), "utf8"));
const labels = process.argv.slice(2).filter((label) => !label.startsWith("--"));

const rows = (recipe, start, end) => (recipe.split(`\n${start}:\n`)[1] ?? "").split(`\n${end}:`)[0].split("\n").filter((row) => /^\d+\. /.test(row));
const ingredients = (recipe) => rows(recipe, "I", "P").map((row) => row.replace(/^\d+\. /, "").split("|").map((cell) => cell.trim()));
const steps = (recipe) => rows(recipe, "P", "K");
const number = (text) => {
  const [, whole, over, under] = text.match(/^(\d+(?:\.\d+)?(?!\s*\/|\d))?\s*(?:(\d+)\/(\d+))?/);
  return Number(whole ?? 0) + (over ? over / under : 0);
};
// scaling can change the unit, as in 2 tbsp to 1/4 cup or 12 oz to 1 1/2 lb, so sizes are in ml or grams
const units = { ml: 1, l: 1000, tsp: 5, tbsp: 15, cup: 240, cups: 240, g: 1, kg: 1000, oz: 28.35, lb: 453.6, lbs: 453.6 };
const size = (amount) => number(amount) * (units[amount.match(/[a-z]+/i)?.[0].toLowerCase()] ?? 1);
// scaling can change a food's number too, as in 1 bay leaf to 2 bay leaves
const stem = (food) => food.toLowerCase().replace(/ves?\b/g, "f").replace(/s\b/g, "").replace(/e\b/g, "").replace(/y\b/g, "i");
const repeated = (items) => items.find((item, index) => items.indexOf(item) !== index);

// the line that hands a change of servings or units to the app
const handsOver = ({ reply }, check) => check.line && new RegExp(check.line, "im").test(reply) && !/^replace I\d/m.test(reply);

const faults = ({ before, after }, check) => {
  if (!after) return ["nothing applied"];
  const found = [];
  // the app shows no serving count for a recipe without nutrition
  const isCount = check.has?.startsWith("N:") && !/^N:/m.test(before);
  if (check.has && !isCount && !new RegExp(check.has, "im").test(after)) found.push(`lacks ${check.has}`);
  const extra = check.lacks && after.match(new RegExp(check.lacks, "i"));
  if (extra) found.push(`still has "${extra[0]}"`);
  const name = repeated(ingredients(after).map((cells) => cells[1].toLowerCase()));
  if (name && !repeated(ingredients(before).map((cells) => cells[1].toLowerCase()))) found.push(`lists ${name} twice`);
  const step = repeated(steps(after).map((row) => row.replace(/^\d+\. /, "")));
  if (step && !repeated(steps(before).map((row) => row.replace(/^\d+\. /, "")))) found.push("repeats a step");
  if (check.steps && steps(after).length !== steps(before).length + check.steps) found.push(`went from ${steps(before).length} to ${steps(after).length} steps`);
  if (check.isOnlyTitle && before.replace(/^T:.*/, "") !== after.replace(/^T:.*/, "")) found.push("changed more than the title");
  if (check.lessSalt) {
    const isSalt = (cells) => /^(\S+ )?salt\b/i.test(cells[1]);
    const [old, now] = [ingredients(before), ingredients(after)];
    const amount = (list) => list.filter(isSalt).reduce((sum, cells) => sum + size(cells[0]), 0);
    const salty = (recipe) => steps(recipe).filter((row) => /salt|sodium/i.test(row)).join();
    // a recipe with salt only in its steps has no amount to compare
    if (old.some(isSalt) ? amount(now) >= amount(old) : salty(before) === salty(after) && !/low.sodium|unsalted/i.test(after)) found.push("salt did not go down");
    if (old.filter((cells) => !isSalt(cells)).some((cells) => !now.some((other) => stem(other[1]).includes(stem(cells[1]).split(" ").at(-1))))) found.push("lost another ingredient");
  }
  if (check.scale) {
    const old = ingredients(before);
    const left = [...old];
    const wrong = ingredients(after).filter(([amount, food]) => {
      const index = left.findIndex((cells) => stem(cells[1]) === stem(food));
      if (index < 0) return true;
      const was = size(left.splice(index, 1)[0][0]);
      if (was === 0) return size(amount) !== 0;
      const ratio = size(amount) / was / check.scale;
      return ratio < 0.8 || ratio > 1.25;
    });
    if (wrong.length || left.length) found.push(`scaled wrong: ${wrong.map((cells) => cells[1]).join(", ") || "lost a line"}`);
  }
  return found;
};

for (const label of labels) {
  const edits = JSON.parse(readFileSync(join(root, `build/edits-${label}.json`), "utf8"));
  const total = (pick) => edits.reduce((sum, edit) => sum + pick(edit), 0);
  let right = 0;
  let handedOver = 0;
  // what the second request about leftover lines did to the score
  const second = { sent: 0, changed: 0, saved: 0, broke: 0, seconds: 0 };
  for (const edit of edits) {
    const set = sets.find(({ base }) => base === edit.base);
    const check = set.checks[set.requests.indexOf(edit.request)];
    const isHandedOver = faults(edit, check).length > 0 && handsOver(edit, check);
    const found = isHandedOver ? [] : faults(edit, check);
    if (edit.secondReply != null) {
      const wasRight = faults({ ...edit, after: edit.afterFirst }, check).length === 0;
      const isRight = faults(edit, check).length === 0;
      second.sent += 1;
      second.seconds += edit.secondRun.seconds;
      if (edit.after !== edit.afterFirst) second.changed += 1;
      if (isRight && !wasRight) second.saved += 1;
      if (!isRight && wasRight) second.broke += 1;
    }
    if (isHandedOver) handedOver += 1;
    else if (!found.length) right += 1;
    console.log(`${isHandedOver ? "NO-OP" : found.length ? "WRONG" : "right"}  ${edit.base}: "${edit.request}"${edit.isRewrite ? ", rewrite" : ""}${edit.secondReply != null ? ", asked again" : ""}, ${edit.run.seconds} s, ${edit.run.completionTokens} tokens${found.map((fault) => `\n         ${fault}`).join("")}`);
    if (process.argv.includes("--replies")) console.log(`${edit.reply}\n${edit.secondReply != null ? `asked again:\n${edit.secondReply}\n` : ""}`);
  }
  const times = edits.map((edit) => edit.run.seconds).sort((a, b) => a - b);
  console.log(
    `${label}: ${right} of ${edits.length} right${handedOver ? ` + ${handedOver} right commands the app did nothing with` : ""}, ${edits.filter((edit) => edit.isRewrite).length} rewrites, ${(total((edit) => edit.run.seconds) / edits.length).toFixed(1)} s mean, ` +
      `${times[Math.floor(times.length / 2)]} s median, ${times.at(-1)} s longest, ${(total((edit) => edit.run.firstTokenSeconds) / edits.length).toFixed(1)} s to the first token, ` +
      `${Math.round(total((edit) => edit.run.completionTokens) / edits.length)} tokens written, ${edits.filter((edit) => edit.run.finish !== "stop").length} cut off, ` +
      `${second.sent} asked again, which changed ${second.changed}, made ${second.saved} right and ${second.broke} wrong, and took ${second.seconds.toFixed(1)} s in all\n`,
  );
}
