#!/bin/sh
# field-evidence-test.sh — fixture test for scripts/field-evidence.js.
# Prints `PASS|FAIL name` per assertion; exits 1 on any FAIL.
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/field-evidence.js"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FAILS=0

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAILS=$((FAILS + 1)); }
check() { # name, exit status of the assertion
  if [ "$2" -eq 0 ]; then pass "$1"; else fail "$1"; fi
}

ROOT="$T/root"
TR="$T/transcripts"

# repoA: 01-a discussed only; 02-b two plans, one summary, one draft
mkdir -p "$ROOT/repoA/.potion/phases/01-a" "$ROOT/repoA/.potion/phases/02-b"
echo "# State" > "$ROOT/repoA/.potion/STATE.md"
echo "# Discussion" > "$ROOT/repoA/.potion/phases/01-a/DISCUSSION.md"
for f in PLAN-01.md PLAN-02.md SUMMARY-01.md SUMMARY-02.draft.md; do
  echo "# $f" > "$ROOT/repoA/.potion/phases/02-b/$f"
done

# repoB: nested one level deeper; one phase, plan + summary, no verification, metrics
mkdir -p "$ROOT/group/repoB/.potion/phases/01-x"
echo "# State" > "$ROOT/group/repoB/.potion/STATE.md"
echo "# plan" > "$ROOT/group/repoB/.potion/phases/01-x/PLAN-01.md"
echo "# summary" > "$ROOT/group/repoB/.potion/phases/01-x/SUMMARY-01.md"
cat > "$ROOT/group/repoB/.potion/metrics.jsonl" <<'EOF'
{"stage":"execute","workers":2,"ts":"2026-11-01"}
{"stage":"execute","workers":4,"ts":"2026-11-02"}
EOF

# repoA: 03-c discussed only, but checked [x] in PROJECT.md — closed, not skipped
mkdir -p "$ROOT/repoA/.potion/phases/03-c"
echo "# Discussion" > "$ROOT/repoA/.potion/phases/03-c/DISCUSSION.md"
cat > "$ROOT/repoA/.potion/PROJECT.md" <<'EOF'
# Project

## Phases

- [ ] 01-a — discussed
- [x] 03-c — closed by a research doc
EOF

# worker worktree copy — must be ignored
cp -R "$ROOT/repoA" "$ROOT/repoA-wt-01"

# transcripts: one project, one file
mkdir -p "$TR/proj-one"
cat > "$TR/proj-one/session.jsonl" <<'EOF'
{"type":"user","timestamp":"2026-11-20T10:00:00Z","message":{"content":"<command-name>/potion:execute</command-name>"}}
{"type":"user","timestamp":"2026-11-20T10:05:00Z","message":{"content":"<command-name>/clear</command-name>"}}
{"type":"user","timestamp":"2026-11-20T10:06:00Z","message":{"content":"<command-name>/potion:execute</command-name>"}}
{"type":"user","timestamp":"2026-11-20T10:07:00Z","message":{"content":[{"type":"tool_result","content":"Subagents should return findings as text, not files."}]}}
{"type":"user","timestamp":"2026-11-20T10:08:00Z","message":{"content":"Stop hook feedback: POTION DRIFT: STATE.md position is stale"}}
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:09:00Z","message":{"content":"<command-name>/potion:plan</command-name>"}}
{"type":"api-request-blob","timestamp":"2026-11-20T10:09:30Z","body":"<command-name>/potion:execute</command-name> replayed"}
{"type":"system","subtype":"stop_hook_summary","timestamp":"2026-11-20T10:08:00Z","content":"POTION DRIFT: STATE.md position is stale"}
EOF

# worker transcripts: subagents of proj-one's session
SA="$TR/proj-one/session/subagents"
mkdir -p "$SA"
echo '{"agentType":"potion:potion-worker","description":"plan 02"}' > "$SA/agent-a.meta.json"
cat > "$SA/agent-a.jsonl" <<'EOF'
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:00:00Z","message":{"content":"Execute PLAN-02."}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-11-20T10:10:00Z","message":{"content":[{"type":"tool_use","id":"toolu_a1","name":"Edit","input":{"file_path":"/r/.potion/phases/02-b/SUMMARY-02.draft.md","old_string":"x","new_string":"y"}}]}}
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:10:05Z","message":{"content":[{"type":"tool_result","tool_use_id":"toolu_a1","content":"The file has been updated successfully."}]}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-11-20T10:11:00Z","message":{"content":[{"type":"tool_use","id":"toolu_a2","name":"Write","input":{"file_path":"/r/.potion/phases/02-b/SUMMARY-02.md","content":"z"}}]}}
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:11:05Z","message":{"content":[{"type":"tool_result","tool_use_id":"toolu_a2","is_error":true,"content":[{"type":"text","text":"<tool_use_error>Subagents should return findings as text, not files.</tool_use_error>"}]}]}}
{"type":"api-request-blob","timestamp":"2026-11-20T10:12:00Z","message":{"content":[{"type":"tool_use","id":"toolu_blob","name":"Edit","input":{"file_path":"/r/.potion/phases/02-b/SUMMARY-02.draft.md"}}]}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-11-20T10:20:00Z","message":{"content":[{"type":"text","text":"STATUS: DONE"}]}}
EOF
echo '{"agentType":"potion:potion-worker","description":"plan 03"}' > "$SA/agent-b.meta.json"
cat > "$SA/agent-b.jsonl" <<'EOF'
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:15:00Z","message":{"content":"Execute PLAN-03."}}
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:25:00Z","message":{"content":"Stop hook feedback:\nPOTION: your SUMMARY draft is not filled: /r/.potion/phases/02-b/SUMMARY-03.draft.md"}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-11-20T10:27:00Z","message":{"content":[{"type":"tool_use","id":"toolu_b1","name":"Edit","input":{"file_path":"/r/.potion/phases/02-b/SUMMARY-03.draft.md","old_string":"x","new_string":"y"}}]}}
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:27:05Z","message":{"content":[{"type":"tool_result","tool_use_id":"toolu_b1","content":"ok"}]}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-11-20T10:30:00Z","message":{"content":[{"type":"text","text":"STATUS: DONE"}]}}
EOF
echo '{"agentType":"potion:potion-worker","description":"plan 04"}' > "$SA/agent-c.meta.json"
cat > "$SA/agent-c.jsonl" <<'EOF'
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:40:00Z","message":{"content":"Execute PLAN-04."}}
{"type":"api-request-blob","timestamp":"2026-11-20T10:16:00Z","message":{"content":[{"type":"tool_use","id":"toolu_cblob","name":"Edit","input":{"file_path":"/r/.potion/phases/02-b/SUMMARY-04.draft.md","old_string":"x","new_string":"y"}}]}}
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:44:00Z","message":{"content":"Stop hook feedback:\nPOTION: your SUMMARY draft is not filled: /r/.potion/phases/02-b/SUMMARY-04.draft.md"}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-11-20T10:45:00Z","message":{"content":[{"type":"text","text":"STATUS: DONE"}]}}
EOF
echo '{"agentType":"potion:potion-verifier","description":"verify"}' > "$SA/agent-d.meta.json"
cat > "$SA/agent-d.jsonl" <<'EOF'
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:00:00Z","message":{"content":"Verify the phase."}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-11-20T10:05:00Z","message":{"content":[{"type":"text","text":"STATUS: DONE"}]}}
EOF
cat > "$SA/agent-e.jsonl" <<'EOF'
{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:00:00Z","message":{"content":"Something."}}
{"type":"assistant","isSidechain":true,"timestamp":"2026-11-20T10:01:00Z","message":{"content":[{"type":"text","text":"done"}]}}
EOF

# scratchpad and temp transcript folders (Windows %TEMP%, Linux /tmp) —
# not projects: their execute line and worker run must count nowhere
for tp in "C--Users-x-AppData-Local-Temp-claude-abc-scratchpad-probe" "-tmp-claude-1000-scratchpad-probe"; do
  mkdir -p "$TR/$tp/s/subagents"
  echo '{"type":"user","timestamp":"2026-11-20T10:00:00Z","message":{"content":"<command-name>/potion:execute</command-name>"}}' > "$TR/$tp/s.jsonl"
  echo '{"agentType":"potion:potion-worker","description":"plan 09"}' > "$TR/$tp/s/subagents/agent-z.meta.json"
  echo '{"type":"user","isSidechain":true,"timestamp":"2026-11-20T10:00:00Z","message":{"content":"Execute PLAN-09."}}' > "$TR/$tp/s/subagents/agent-z.jsonl"
done
# a real project whose folder name merely contains "tmp" — still a project
mkdir -p "$TR/C--Develop-tmp-tools"
echo '{"type":"user","timestamp":"2026-11-20T09:00:00Z","message":{"content":"hello"}}' > "$TR/C--Develop-tmp-tools/s.jsonl"

BEFORE=$(cd "$T" && find . | sort)
OUT=$(node "$SCRIPT" --root "$ROOT" --transcripts "$TR")
STATUS=$?
OUT2=$(node "$SCRIPT" --root "$ROOT" --transcripts "$TR" --until 2026-11-20T10:20:00Z)
AFTER=$(cd "$T" && find . | sort)

has() { printf '%s\n' "$OUT" | grep -qF -- "$1"; }
hasline() { printf '%s\n' "$OUT" | grep -qFx -- "$1"; }

# (a) both repos listed, the -wt- copy not
[ "$STATUS" -eq 0 ] && has "| repoA |" && has "| repoB |" && ! has "repoA-wt-01"
check "a-repos-listed-worktree-ignored" $?

# (b) repoA row: 3 phases, 2 plans, 0 runbooks, 1 summary, 1 draft
has "| repoA | 3 | 2 | 0 | 1 | 1 |"
check "b-repoA-row-counts" $?

# (c) discussed, never planned names 01-a
hasline "- repoA: 01-a — discussed, never planned"
check "c-discussed-never-planned" $?

# (d) plans ahead of summaries names 02-b
has "- repoA: 02-b — plans ahead of summaries (2 plans/runbooks, 1 summaries)"
check "d-plans-ahead-of-summaries" $?

# (e) no verification names repoB's phase
hasline "- repoB: 01-x — no verification"
check "e-no-verification" $?

# (f) metrics: workers median 3, max 4
has "| execute | 2 | workers | 2 | 3 | 4 |"
check "f-metrics-median-max" $?

# (g) transcripts: execute=2, plan=0, clear=1, clear-then-potion=1, stop blocks=1.
# The api-request-blob line (a third execute) and the stop_hook_summary line
# (a second drift block) are both skipped, so these counts pin both skips.
hasline "- typed /potion:execute: 2" && ! has "potion:plan" && hasline "- typed potion commands: 2" \
  && hasline "- /clear: 1" && hasline "- /clear then potion: 1" \
  && hasline "- stop-drift blocks: 1" && ! has "SUMMARY write refusals"
check "g-transcript-counts" $?

# (h) read-only: fixture listing identical before and after both runs
[ -n "$BEFORE" ] && [ "$BEFORE" = "$AFTER" ]
check "h-read-only" $?

# (i) a phase checked [x] in PROJECT.md is not "discussed, never planned"; 01-a still is
! hasline "- repoA: 03-c — discussed, never planned" && hasline "- repoA: 01-a — discussed, never planned"
check "i-closed-phase-not-skipped" $?

# (j) worker runs by agentType; agent-e has no meta file
hasline "- worker runs: 3 (other subagents: 1, unknown type: 1)"
check "j-worker-runs" $?

# (k) SUMMARY writes by tool; the api-request-blob tool_use is not counted
hasline "- SUMMARY writes by workers: 3 attempted, 1 refused (Edit 2/0, Write 1/1)"
check "k-summary-writes" $?

# (l) nudges: agent-b edited after, agent-c never
hasline "- worker-finish nudges: 2 (draft edited after: 1, never: 1)"
check "l-nudges" $?

# (m) proj-one row: a and b overlap 10:15-10:20, so the peak is 2
hasline "| proj-one | 3 | 3 | 1 | 2 | 2 | 1 |"
check "m-worker-row" $?

# (n) --until 10:20Z: agent-b's later lines drop out, agent-c entirely
has2() { printf '%s\n' "$OUT2" | grep -qFx -- "$1"; }
has2 "- until: 2026-11-20T10:20:00Z" \
  && has2 "- worker runs: 2 (other subagents: 1, unknown type: 1)" \
  && has2 "- worker-finish nudges: 0 (draft edited after: 0, never: 0)"
check "n-until-window" $?

# (o) agent-c's api-request-blob line (10:16Z, a replayed SUMMARY Edit) is
# skipped. Counted, it would open agent-c at 10:16, overlapping a and b
# (peak 3) and putting agent-c inside the --until 10:20 window (3 workers).
hasline "| proj-one | 3 | 3 | 1 | 2 | 2 | 1 |" \
  && has2 "- worker runs: 2 (other subagents: 1, unknown type: 1)"
check "o-worker-blob-skipped" $?

# (p) temp folders are skipped and counted under Limits
hasline "- projects: 2" && ! has "scratchpad-probe" \
  && hasline "- Scratchpad and temp transcript folders skipped, not counted as projects: 2"
check "p-temp-folders-not-projects" $?

# (q) a project whose name merely contains tmp is still listed
has "| C--Develop-tmp-tools | 1 |"
check "q-tmp-named-project-kept" $?

if [ "$FAILS" -gt 0 ]; then
  echo "---- report output ----"
  printf '%s\n' "$OUT"
  echo "---- --until run output ----"
  printf '%s\n' "$OUT2"
  exit 1
fi
exit 0
