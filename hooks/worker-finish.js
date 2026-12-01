#!/usr/bin/env node
// Potion SubagentStop guard for potion-worker — ONE-SHOT, FAIL-OPEN.
//
// A worker that stops with a DONE-type status while its SUMMARY draft still
// holds template placeholders is told so ITSELF, once, with the draft path.
// (Before this hook the missing-SUMMARY nag landed on the orchestrator's Stop
// hook instead, which absorbed it over and over on the worker's behalf.)
//
// One-shot: the retry stop carries stop_hook_active:true and always passes.
// Fail-open: any parse error, missing field, unreadable file or thrown
// exception exits 0 with no output — instrumentation never traps a worker.
//
// Blocking uses the JSON decision on stdout (`{"decision":"block","reason"}`
// with exit 0), NOT exit 2. The JSON form is the documented way to keep a
// subagent running and deliver `reason` to it as its next instruction; where
// exit-2 stderr is routed on SubagentStop is not confirmed, so it is not
// relied on here.
//
// When it blocks, pending background work this worker started is also named
// in the reason: the payload's background_tasks (in-flight work) when present,
// filtered to the tasks the worker's transcript shows it started; otherwise
// the transcript tail is scanned for a background command, Monitor or agent
// with no completion notice. A worker that ends its turn to wait for its own
// background work is stopping, and in a headless session that stop can end
// the process and the job. A return is exempt from the nudge only when its status block's STATUS:
// line (plain, or markdown-bold `**STATUS:** X`) is CHECKPOINT, BLOCKED or
// NEEDS_CONTEXT — on both paths, the last assistant message and a final
// SubagentHandback (the payload omits last_assistant_message then); a status
// word elsewhere in the prose never exempts it.

const fs = require("fs");
const path = require("path");

const WORKER_TYPE = "potion:potion-worker";
const TRANSCRIPT_HEAD_BYTES = 262144;
const TRANSCRIPT_TAIL_BYTES = 4194304;

// The plan path as it appears in the worker's transcript (its prompt names
// it). The transcript is JSON, so Windows backslashes arrive doubled; each
// separator is therefore `/`, `\` or `\\`.
const PLAN_RE =
  /([A-Za-z]:)?[^\s"']*(?:[\\/]|\\\\)\.potion(?:[\\/]|\\\\)phases(?:[\\/]|\\\\)[^\\/\s"']+(?:[\\/]|\\\\)PLAN-(\d+)\.md/;

const UNFILLED_MARKERS = ["{2-4 sentences", "{hash}", "{Anything the verifier"];

function readHead(file, max) {
  const fd = fs.openSync(file, "r");
  try {
    const buf = Buffer.alloc(max);
    const n = fs.readSync(fd, buf, 0, max, 0);
    return buf.toString("utf8", 0, n);
  } finally {
    fs.closeSync(fd);
  }
}

// The last `max` bytes; a partial first line is dropped.
function readTail(file, max) {
  const fd = fs.openSync(file, "r");
  try {
    const size = fs.fstatSync(fd).size;
    const start = Math.max(0, size - max);
    const buf = Buffer.alloc(size - start);
    const n = fs.readSync(fd, buf, 0, size - start, start);
    let text = buf.toString("utf8", 0, n);
    if (start > 0) {
      const i = text.indexOf("\n");
      text = i < 0 ? "" : text.slice(i + 1);
    }
    return text;
  } finally {
    fs.closeSync(fd);
  }
}

// One {raw, obj} per JSON line; api-request-blob lines replay history.
function parseLines(text) {
  const out = [];
  for (const raw of text.split("\n")) {
    if (!raw || raw.startsWith('{"type":"api-request-blob"')) continue;
    try {
      const obj = JSON.parse(raw);
      if (obj && obj.type !== "api-request-blob") out.push({ raw, obj });
    } catch {}
  }
  return out;
}

function blocksOf(obj) {
  const c = obj && obj.message && obj.message.content;
  return Array.isArray(c) ? c : [];
}

function resultText(block) {
  const c = block.content;
  if (typeof c === "string") return c;
  if (Array.isArray(c)) return c.map((x) => (x && x.text) || "").join("\n");
  return "";
}

// The background commands, Monitors and agents the transcript shows this
// worker starting, and the tool_use / task ids that have since ended (a
// completion notice, or a TaskStop).
function backgroundStarts(lines) {
  const starts = new Map(); // tool_use id -> task id (or null)
  const endedUse = new Set();
  const endedTask = new Set();
  for (const { raw, obj } of lines) {
    if (raw.includes("<task-notification>")) {
      for (const m of raw.matchAll(/<task-id>([^<]+)<\/task-id>/g)) endedTask.add(m[1]);
      for (const m of raw.matchAll(/<tool-use-id>([^<]+)<\/tool-use-id>/g)) endedUse.add(m[1]);
    }
    for (const b of blocksOf(obj)) {
      if (!b || typeof b !== "object") continue;
      if (obj.type === "assistant" && b.type === "tool_use") {
        const input = b.input || {};
        const bg =
          b.name === "Monitor" ||
          ((b.name === "Bash" || b.name === "Agent") && input.run_in_background === true);
        if (bg) starts.set(b.id, null);
        if (b.name === "TaskStop" && input.task_id) endedTask.add(String(input.task_id));
      } else if (b.type === "tool_result" && starts.has(b.tool_use_id)) {
        if (b.is_error) {
          starts.delete(b.tool_use_id);
          continue;
        }
        const m = resultText(b).match(/with ID: (\w+)|task (\w+)/);
        if (m) starts.set(b.tool_use_id, m[1] || m[2]);
      }
    }
  }
  return { starts, endedUse, endedTask };
}

// Labels of background commands, Monitors and agents that have no completion
// notice and were not stopped with TaskStop.
function pendingBackground(lines) {
  const { starts, endedUse, endedTask } = backgroundStarts(lines);
  const pending = [];
  for (const [useId, taskId] of starts) {
    if (endedUse.has(useId) || (taskId && endedTask.has(taskId))) continue;
    pending.push(taskId || useId);
  }
  return pending;
}

// The payload's background_tasks is the session's in-flight work (the
// harness schema: "running/pending + backgrounded … empty array when nothing
// is in flight"; entries {id,type,status,description,command?,agent_type?}).
// It is session-wide, so only tasks this worker's transcript shows it started
// count — never the worker itself, a sibling worker or the orchestrator.
// A start whose task id the transcript does not show is judged by the
// transcript as before.
const DONE_STATUS = /^(completed|failed|killed|stopped|cancelled)$/i;
function pendingFromPayload(tasks, lines) {
  const { starts, endedUse } = backgroundStarts(lines);
  const live = new Set();
  for (const t of tasks) {
    if (t && typeof t === "object" && !DONE_STATUS.test(String(t.status || ""))) {
      live.add(String(t.id));
    }
  }
  const pending = [];
  for (const [useId, taskId] of starts) {
    if (taskId) {
      if (live.has(taskId)) pending.push(taskId);
    } else if (!endedUse.has(useId)) {
      pending.push(useId);
    }
  }
  return pending;
}

// The statuses that legitimately leave the draft unfilled.
const EXEMPT = ["CHECKPOINT", "BLOCKED", "NEEDS_CONTEXT"];

// The status of a CORE status block: the value on the LAST line that starts
// with `STATUS:`, plain or markdown-bold (`**STATUS:** X`, `**STATUS: X**`).
// The block ends the message, so the last such line is the block's. A status
// word anywhere else in the prose is never a status. '' when there is none.
function blockStatus(text) {
  let status = "";
  for (const m of String(text || "").matchAll(/^[ \t]*(?:\*\*)?STATUS:(?:\*\*)?[ \t]*(?:\*\*)?([A-Z_]+)/gm)) {
    status = m[1];
  }
  return status;
}

function main() {
  // 1. Parse; honour the one-shot rule; only potion-worker is guarded.
  let payload;
  try {
    payload = JSON.parse(fs.readFileSync(0, "utf8"));
  } catch {
    process.exit(0);
  }
  if (!payload || typeof payload !== "object") process.exit(0);
  if (payload.stop_hook_active) process.exit(0);
  if (payload.agent_type !== WORKER_TYPE) process.exit(0);

  // 2. Find the plan this worker was pointed at.
  if (!payload.agent_transcript_path) process.exit(0);
  const head = readHead(payload.agent_transcript_path, TRANSCRIPT_HEAD_BYTES);
  const m = head.match(PLAN_RE);
  if (!m) process.exit(0);
  const nn = m[2];
  const planPath = path.resolve(
    payload.cwd || process.cwd(),
    m[0].replace(/\\\\/g, "/").replace(/\\/g, "/")
  );
  const phaseDir = path.dirname(planPath);

  // 3. Only an existing draft with no final SUMMARY is of interest.
  const draft = path.join(phaseDir, `SUMMARY-${nn}.draft.md`);
  if (fs.existsSync(path.join(phaseDir, `SUMMARY-${nn}.md`))) process.exit(0);
  if (!fs.existsSync(draft)) process.exit(0);

  // 4. These returns legitimately leave the draft unfilled.
  const last = String(payload.last_assistant_message || "");
  if (EXEMPT.includes(blockStatus(last))) process.exit(0);

  // The transcript tail, read lazily and at most once.
  let lines;
  const tailLines = () => {
    if (!lines) lines = parseLines(readTail(payload.agent_transcript_path, TRANSCRIPT_TAIL_BYTES));
    return lines;
  };

  // 4b. A status returned through SubagentHandback: only the FINAL assistant
  // line counts (an earlier handback followed by more work is no exemption).
  let handedBack = false;
  try {
    let lastAssistant = null;
    for (const { obj } of tailLines()) if (obj.type === "assistant") lastAssistant = obj;
    const hb = blocksOf(lastAssistant).find(
      (b) => b && b.type === "tool_use" && b.name === "SubagentHandback"
    );
    const msg = hb ? String((hb.input && hb.input.message) || "") : "";
    handedBack = hb !== undefined && EXEMPT.includes(blockStatus(msg));
  } catch {
    handedBack = false; // old behaviour: go on to step 5
  }
  if (handedBack) process.exit(0);

  // 5. Block once if any template placeholder survives.
  const body = fs.readFileSync(draft, "utf8");
  if (!UNFILLED_MARKERS.some((marker) => body.includes(marker))) process.exit(0);

  // A scan error may only cost the extra sentence, never the block.
  let pending;
  try {
    pending = Array.isArray(payload.background_tasks) ? pendingFromPayload(payload.background_tasks, tailLines()) : pendingBackground(tailLines());
  } catch {
    pending = [];
  }
  let extra = "";
  if (pending.length === 1) {
    extra =
      ` You ended your turn while background task ${pending[0]} is still running. ` +
      "Do not end your turn to wait for it: poll it in this turn with a bounded wait, then finish.";
  } else if (pending.length > 1) {
    extra =
      ` You ended your turn while background tasks ${pending.join(", ")} are still running. ` +
      "Do not end your turn to wait for them: poll them in this turn with a bounded wait, then finish.";
  }

  const shown = draft.replace(/\\/g, "/");
  process.stdout.write(
    JSON.stringify({
      decision: "block",
      reason:
        `POTION: your SUMMARY draft is not filled: ${shown}. Read it, replace ` +
        "every placeholder with the Edit tool (never Write), make the metadata " +
        "commit, then return your status. If the plan is not actually finished, " +
        "return CHECKPOINT or BLOCKED instead." +
        extra,
    }) + "\n"
  );
  process.exit(0);
}

try {
  main();
} catch {
  process.exit(0); // fail open — never trap a worker on instrumentation
}
