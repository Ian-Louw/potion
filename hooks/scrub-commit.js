#!/usr/bin/env node
// Potion PreToolUse secret scrubber.
// Blocks `git commit` when uncommitted .potion/ content carries a
// secret-shaped string, or when a verify-env.local path would be committed.
// Deliberate block = exit 2 with the reason on stderr (fed back to Claude).
// Everything else — parse errors, non-Bash tools, non-commit commands,
// non-repo cwd, git failures — fails OPEN with exit 0. No agent-usable
// bypass: the override is the human committing manually.

const { execSync } = require("child_process");
const fs = require("fs");
const path = require("path");
const { loadDeclaredSecrets, findLeakedFiles } = require(path.join(
  __dirname,
  "declared-secrets.js"
));

const PATTERNS = [
  { name: "openai-style key (sk-…)", re: /sk-[A-Za-z0-9_-]{16,}/ },
  { name: "supabase key (sbp_…)", re: /sbp_[A-Za-z0-9]{16,}/ },
  { name: "AWS access key (AKIA…)", re: /AKIA[0-9A-Z]{16}/ },
  { name: "private key block", re: /-----BEGIN [A-Z ]*PRIVATE KEY-----/ },
  {
    name: "JWT",
    re: /eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/,
  },
];

const SIZE_CAP_BYTES = 256 * 1024;

// Remedy sentence for a declared-value block. Names the KEY, never the value.
function declaredRemedy(key) {
  return (
    ` Remedy: refer to it by name ('${key} in .potion/verify-env.local') ` +
    "instead of pasting the value. If this value is public or already " +
    "committed elsewhere, it should not be declared in verify-env.local — " +
    "remove the declaration (public values belong in verify-env.md)."
  );
}

function block(patternName, file, remedy = "") {
  process.stderr.write(
    `POTION SCRUB: blocked — ${patternName} in ${file}. ` +
      "Secrets never enter .potion/ commits. If this is a false positive, " +
      "the human can commit manually." +
      remedy +
      "\n"
  );
  process.exit(2);
}

function blockOversize(file, bytes) {
  process.stderr.write(
    `POTION SCRUB: blocked — ${file} is ${Math.round(bytes / 1024)} KB ` +
      `(cap ${SIZE_CAP_BYTES / 1024} KB). Trim evidence to the relevant ` +
      "window — raw multi-MB logs never enter .potion/. If the full file " +
      "is genuinely needed, the human can commit manually." +
      " Remedy: this whole command was rejected before any part of it " +
      "ran — shrink or trim the file in a separate command, then commit.\n"
  );
  process.exit(2);
}

function git(args, cwd) {
  // Any git failure (not a repo, no HEAD yet) → empty string, fail open.
  try {
    return execSync(`git ${args}`, {
      cwd,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
      maxBuffer: 16 * 1024 * 1024,
    });
  } catch {
    return "";
  }
}

// Split unified diff output into { file, text } chunks for attribution.
function diffChunks(diffText) {
  const chunks = [];
  const parts = diffText.split(/^diff --git /m);
  for (const part of parts) {
    if (!part.trim()) continue;
    const m = part.match(/^\+\+\+ b\/(.+)$/m);
    const file = m ? m[1] : "(unknown file in diff)";
    chunks.push({ file, text: part });
  }
  return chunks;
}

// Only ADDED lines can introduce a secret. A diff that REMOVES a hardcoded
// value necessarily carries that value on its `-` line, so scanning whole
// hunks makes cleaning a leak impossible — the fix blocks itself, and the
// only way out is the bypass this hook exists to prevent. Scan the `+` side
// only, dropping the `+++` header (which is a filename, never content).
function addedLines(text) {
  return text
    .split("\n")
    .filter((l) => l.startsWith("+") && !l.startsWith("+++"))
    .join("\n");
}

function scanChunk(chunk) {
  if (/(^|\/)verify-env\.local$/.test(chunk.file)) {
    block("verify-env.local (file must never be committed)", chunk.file);
  }
  const added = addedLines(chunk.text);
  for (const p of PATTERNS) {
    if (p.re.test(added)) block(p.name, chunk.file);
  }
}

function main() {
  let raw = "";
  try {
    raw = fs.readFileSync(0, "utf8");
  } catch {
    process.exit(0);
  }

  let payload;
  try {
    payload = JSON.parse(raw);
  } catch {
    process.exit(0);
  }

  if (!payload || payload.tool_name !== "Bash") process.exit(0);
  const command =
    (payload.tool_input && payload.tool_input.command) || "";
  if (!/\bgit\b[\s\S]*\bcommit\b/.test(command)) process.exit(0);

  const cwd =
    payload.cwd && fs.existsSync(payload.cwd) ? payload.cwd : process.cwd();

  // (a) staged, (b) unstaged-vs-HEAD — covers `git add X && git commit`
  // compound commands where nothing is staged when the hook fires.
  for (const args of [
    'diff --cached -- ".potion/"',
    'diff HEAD -- ".potion/"',
  ]) {
    for (const chunk of diffChunks(git(args, cwd))) scanChunk(chunk);
  }

  // Declared values from verify-env.local are literal scrub patterns,
  // scanned over the WHOLE-REPO diffs (no .potion pathspec) — human-shaped
  // passwords can leak into any file. Exact literal matching only; the
  // block message names the KEY, never the value. Absent/unreadable file
  // → empty list → zero behavior change.
  const declared = loadDeclaredSecrets(cwd);
  if (declared.length > 0) {
    for (const args of ["diff --cached", "diff HEAD"]) {
      for (const chunk of diffChunks(git(args, cwd))) {
        // Added lines only, same rule as scanChunk: a diff REMOVING a leaked
        // value carries it on its `-` line, and blocking that would block
        // the cleanup itself (bit 2026-08-17: un-hardcoding a fixture
        // password in a comment was unremovable).
        const chunkAdded = addedLines(chunk.text);
        for (const s of declared) {
          if (chunkAdded.includes(s.value)) {
            block(
              `declared secret ${s.key} (value from verify-env.local)`,
              chunk.file,
              declaredRemedy(s.key)
            );
          }
        }
      }
    }
  }

  // Retro-scan leg: standing leaks in committed HEAD quarantine their files.
  // A commit touching a leaked file is blocked until the file is cleaned;
  // commits touching only unaffected files proceed. Values never printed.
  if (declared.length > 0) {
    const leaked = findLeakedFiles(cwd, declared);
    if (leaked.length > 0) {
      const touched = new Set();
      const staged = new Set();
      for (const args of ["diff --cached --name-only", "diff HEAD --name-only"]) {
        for (const line of git(args, cwd).split("\n")) {
          const t = line.trim();
          if (!t) continue;
          touched.add(t);
          if (args.includes("--cached")) staged.add(t);
        }
      }
      for (const l of leaked) {
        if (!touched.has(l.file)) continue;
        // The commit touching a leaked file may BE the cleanup — same
        // self-block rule as the added-lines scan above (bit 2026-08-17:
        // the commit deleting a hardcoded password was quarantined by the
        // HEAD blob it was deleting). Block only if the INCOMING content
        // still carries the value: the staged copy when the file is staged,
        // else the working tree (in the `git add X && git commit` compound
        // the index still mirrors HEAD's leaky blob when this hook fires —
        // the add has not run yet). Unreadable content blocks conservatively.
        let incoming = staged.has(l.file)
          ? git(`show :"${l.file}"`, cwd)
          : null;
        if (!incoming) {
          try {
            incoming = fs.readFileSync(path.join(cwd, l.file), "utf8");
          } catch {
            incoming = null;
          }
        }
        const stillLeaks =
          incoming === null ||
          declared.some(
            (s) => l.keys.includes(s.key) && incoming.includes(s.value)
          );
        if (stillLeaks) {
          block(
            `standing leak — ${l.file} contains declared secret ` +
              `${l.keys.join(", ")} (retro-scan; clean the file before ` +
              "committing to it)",
            l.file,
            declaredRemedy(l.keys.join(", "))
          );
        }
      }
    }
  }

  // (c) untracked .potion files — read each one directly.
  // Untracked scanning stays .potion-scoped (scanning every untracked file
  // repo-wide is unbounded); declared values are checked here too.
  const untracked = git(
    'ls-files --others --exclude-standard -- ".potion/"',
    cwd
  );
  for (const line of untracked.split("\n")) {
    const rel = line.trim();
    if (!rel) continue;
    if (/(^|\/)verify-env\.local$/.test(rel)) {
      block("verify-env.local (file must never be committed)", rel);
    }
    let content = "";
    try {
      content = fs.readFileSync(path.join(cwd, rel), "utf8");
    } catch {
      continue;
    }
    for (const p of PATTERNS) {
      if (p.re.test(content)) block(p.name, rel);
    }
    for (const s of declared) {
      if (content.includes(s.value)) {
        block(
          `declared secret ${s.key} (value from verify-env.local)`,
          rel,
          declaredRemedy(s.key)
        );
      }
    }
  }

  // Evidence-hygiene size leg (F-22): oversize .potion/ files block like
  // secrets do. Working-tree stat, not diff text — binary diffs truncate.
  const sizeCandidates = new Set();
  for (const args of [
    'diff --cached --name-only -- ".potion/"',
    'diff HEAD --name-only -- ".potion/"',
  ]) {
    for (const line of git(args, cwd).split("\n")) {
      const t = line.trim();
      if (t) sizeCandidates.add(t);
    }
  }
  // Untracked .potion/ files too: in `git add X && git commit` the add has
  // not run when this hook fires, so a new file is in neither diff (the
  // secret legs above already read these files).
  for (const line of untracked.split("\n")) {
    const t = line.trim();
    if (t) sizeCandidates.add(t);
  }
  for (const name of sizeCandidates) {
    try {
      const st = fs.statSync(path.join(cwd, name));
      if (st.isFile() && st.size > SIZE_CAP_BYTES) blockOversize(name, st.size);
    } catch {
      // Deleted/renamed file: fail open, per-file.
      continue;
    }
  }

  process.exit(0);
}

try {
  main();
} catch (err) {
  // process.exit(2) inside block() throws nothing — this catch only sees
  // genuine instrumentation errors. Fail open.
  process.exit(0);
}
