#!/bin/sh
# Piped-payload tests for hooks/stop-drift.js and hooks/worker-finish.js.
# Builds throwaway git repos under $(mktemp -d), pipes synthetic hook JSON
# into each hook, prints one `PASS|FAIL name` line per case, exits 1 on any
# FAIL. POSIX sh; runs under Git Bash on Windows.
#
#   sh scripts/hooks-test.sh

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SD="$ROOT/hooks/stop-drift.js"
WF="$ROOT/hooks/worker-finish.js"

T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT INT TERM

FAILS=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1 — $2"; FAILS=$((FAILS + 1)); }

# A path node understands: `pwd -W` gives C:/... on Git Bash, plain pwd elsewhere.
npath() { (cd "$1" && (pwd -W 2>/dev/null || pwd)); }

# run <hook.js> <payload>: sets CODE; stdout in $T/out, stderr in $T/err.
run() {
  printf '%s' "$2" | node "$1" >"$T/out" 2>"$T/err"
  CODE=$?
}

commit() {
  git -C "$1" -c user.name=t -c user.email=t@example.invalid \
    -c commit.gpgsign=false commit -q -m "$2"
}

# ---------------------------------------------------------------- stop-drift

R="$T/sd"
PH="$R/.potion/phases/02-alpha"
mkdir -p "$PH"
git init -q "$R"
echo "plan" >"$PH/PLAN-01.md"
state() { printf '# State\n\n%s\n- Status: executing\n' "$1" >"$R/.potion/STATE.md"; }
state '- Phase: 2 of 5 — 02-alpha'
git -C "$R" add .potion
commit "$R" "feat(02-alpha-01): x"
RN=$(npath "$R")
SD_PAYLOAD='{"cwd":"'"$RN"'"}'
MSG='PLAN-01 has commits but no SUMMARY-01'

# expect_drift <name> [<stderr substring>]
expect_drift() {
  run "$SD" "$SD_PAYLOAD"
  if [ "$CODE" -ne 2 ]; then
    fail "$1" "exit $CODE, wanted 2"
  elif [ -n "$2" ] && ! grep -qF "$2" "$T/err"; then
    fail "$1" "stderr lacks '$2'"
  else
    pass "$1"
  fi
}
expect_exit0() {
  run "$1" "$2"
  if [ "$CODE" -ne 0 ]; then fail "$3" "exit $CODE, wanted 0"; else pass "$3"; fi
}

# (a) NN of M — NN-slug
expect_drift "a stop-drift: 'N of M — NN-slug' phase line blocks" "$MSG"

# (b) NN (slug) — no slug on the line, resolved from the phases directory
state '- Phase: 2 (alpha) — discussed'
expect_drift "b stop-drift: 'N (slug)' phase line blocks" "$MSG"

# (p) NN (slug) with a trailing date — the date is never taken as the slug
state '- Phase: 2 (alpha) — discussed 2026-11-20'
expect_drift "p stop-drift: 'N (slug) — discussed <date>' phase line blocks" "$MSG"

# (q) no phase on the line, only a date → nothing resolves, check skipped
state '- Phase: wrapping up 2026-11-20'
expect_exit0 "$SD" "$SD_PAYLOAD" "q stop-drift: date-only phase line passes"

# (c) bare NN-slug
state '- Phase: 02-alpha'
expect_drift "c stop-drift: 'NN-slug' phase line blocks" "$MSG"

# (d) a draft is not a SUMMARY
echo "draft" >"$PH/SUMMARY-01.draft.md"
expect_drift "d stop-drift: SUMMARY-01.draft.md does not satisfy the check" "$MSG"

# (g) one-shot: the same failing repo passes once stop_hook_active is set
expect_exit0 "$SD" '{"cwd":"'"$RN"'","stop_hook_active":true}' \
  "g stop-drift: stop_hook_active passes a failing repo"

# (e) the real SUMMARY clears it
echo "summary" >"$PH/SUMMARY-01.md"
expect_exit0 "$SD" "$SD_PAYLOAD" "e stop-drift: SUMMARY-01.md present passes"

# (f) byte cap: 10 lines, one of them 13000 chars (SUMMARY still present, so
# the byte cap is the only possible defect)
{
  printf '# State\n\n- Phase: 02-alpha\n- Status: executing\n'
  head -c 13000 /dev/zero | tr '\0' 'x'
  printf '\nl6\nl7\nl8\nl9\nl10\n'
} >"$R/.potion/STATE.md"
STATE_LINES=$(wc -l <"$R/.potion/STATE.md" | tr -d ' ')
run "$SD" "$SD_PAYLOAD"
if [ "$STATE_LINES" -ne 10 ]; then
  fail "f stop-drift: byte cap" "fixture has $STATE_LINES lines, wanted 10"
elif [ "$CODE" -ne 2 ]; then
  fail "f stop-drift: byte cap" "exit $CODE, wanted 2"
elif ! grep -qF 'bytes (cap 12000)' "$T/err"; then
  fail "f stop-drift: byte cap" "stderr lacks 'bytes (cap 12000)'"
elif grep -qF 'lines (cap' "$T/err"; then
  fail "f stop-drift: byte cap" "line cap fired on a 10-line file"
else
  pass "f stop-drift: 10-line STATE over 12000 bytes blocks"
fi

# (h) not a potion project
mkdir -p "$T/plain"
expect_exit0 "$SD" '{"cwd":"'"$(npath "$T/plain")"'"}' \
  "h stop-drift: cwd without .potion passes"

# Once per session per kind (r–w). STATE is still the (f) byte-cap fixture
# with SUMMARY-01.md present, so state-bytes is the only defect. Every call
# points TMPDIR/TEMP/TMP at the test's own dir — the real temp dir is never
# touched and runs never leak into each other.
mkdir -p "$T/tmp"
TMPN=$(npath "$T/tmp")
# run_tmp <tmpdir> <hook.js> <payload>: like run, with the temp env isolated.
run_tmp() {
  printf '%s' "$3" | TMPDIR="$1" TEMP="$1" TMP="$1" node "$2" >"$T/out" 2>"$T/err"
  CODE=$?
}
sess() { printf '{"cwd":"%s","session_id":"%s"}' "$RN" "$1"; }

# (r) first stop in sess-a blocks, and the marker records the kind
run_tmp "$TMPN" "$SD" "$(sess sess-a)"
if [ "$CODE" -ne 2 ]; then
  fail "r stop-drift: first stop in a session" "exit $CODE, wanted 2"
elif ! grep -qF 'bytes (cap 12000)' "$T/err"; then
  fail "r stop-drift: first stop in a session" "stderr lacks 'bytes (cap 12000)'"
elif ! grep -qF 'state-bytes' "$T/tmp/potion-stop-drift/sess-a.json" 2>/dev/null; then
  fail "r stop-drift: first stop in a session" "marker sess-a.json missing or lacks state-bytes"
else
  pass "r stop-drift: first stop in a session blocks and writes the marker"
fi

# (s) second fresh stop in sess-a (no stop_hook_active) passes silently
run_tmp "$TMPN" "$SD" "$(sess sess-a)"
if [ "$CODE" -ne 0 ]; then
  fail "s stop-drift: kind already reported" "exit $CODE, wanted 0"
elif [ -s "$T/err" ]; then
  fail "s stop-drift: kind already reported" "stderr not empty: $(cat "$T/err")"
else
  pass "s stop-drift: a kind already reported this session passes silently"
fi

# (t) same session, a new kind still blocks — listing only the new kind
mv "$PH/SUMMARY-01.md" "$T/SUMMARY-01.md.bak"
run_tmp "$TMPN" "$SD" "$(sess sess-a)"
if [ "$CODE" -ne 2 ]; then
  fail "t stop-drift: new kind in the same session" "exit $CODE, wanted 2"
elif ! grep -qF "$MSG" "$T/err"; then
  fail "t stop-drift: new kind in the same session" "stderr lacks '$MSG'"
elif grep -qF 'bytes (cap' "$T/err"; then
  fail "t stop-drift: new kind in the same session" "already-reported state-bytes was reported again"
else
  pass "t stop-drift: a new kind in the same session blocks with only that kind"
fi
mv "$T/SUMMARY-01.md.bak" "$PH/SUMMARY-01.md"

# (u) another session reports the same defect again
run_tmp "$TMPN" "$SD" "$(sess sess-b)"
if [ "$CODE" -ne 2 ]; then
  fail "u stop-drift: another session" "exit $CODE, wanted 2"
elif ! grep -qF 'bytes (cap 12000)' "$T/err"; then
  fail "u stop-drift: another session" "stderr lacks 'bytes (cap 12000)'"
else
  pass "u stop-drift: another session reports the same defect again"
fi

# (v) an unsafe session_id is treated as absent: every fresh stop blocks,
# and no marker file escapes the marker dir
V_OK=1
run_tmp "$TMPN" "$SD" "$(sess ../evil)"; [ "$CODE" -eq 2 ] || V_OK=0
V1=$CODE
run_tmp "$TMPN" "$SD" "$(sess ../evil)"; [ "$CODE" -eq 2 ] || V_OK=0
V2=$CODE
if [ "$V_OK" -ne 1 ]; then
  fail "v stop-drift: unsafe session_id" "exits $V1,$V2, wanted 2,2"
elif [ -n "$(find "$T" \( -name evil -o -name evil.json \) -print)" ]; then
  fail "v stop-drift: unsafe session_id" "a file named evil/evil.json was written"
else
  pass "v stop-drift: unsafe session_id blocks every stop and writes no file"
fi

# (w) marker dir cannot be created (a plain FILE named potion-stop-drift):
# old behaviour, every fresh stop blocks; exit is only ever 0 or 2
mkdir -p "$T/tmp2"
echo "not a dir" >"$T/tmp2/potion-stop-drift"
TMP2N=$(npath "$T/tmp2")
W_OK=1
run_tmp "$TMP2N" "$SD" "$(sess sess-c)"; [ "$CODE" -eq 2 ] || W_OK=0
W1=$CODE
run_tmp "$TMP2N" "$SD" "$(sess sess-c)"; [ "$CODE" -eq 2 ] || W_OK=0
W2=$CODE
if [ "$W_OK" -eq 1 ]; then
  pass "w stop-drift: unwritable marker falls back to blocking every stop"
else
  fail "w stop-drift: unwritable marker" "exits $W1,$W2, wanted 2,2"
fi

# ------------------------------------------------------------- worker-finish

W="$T/wf"
WPH="$W/.potion/phases/02-alpha"
mkdir -p "$WPH"
echo "plan" >"$WPH/PLAN-01.md"
WN=$(npath "$W")
PLAN="$WN/.potion/phases/02-alpha/PLAN-01.md"
DRAFT="$WPH/SUMMARY-01.draft.md"

unfilled() {
  # The real template when available, so the markers are never hand-copied.
  if [ -f "$ROOT/templates/SUMMARY.md" ]; then
    cp "$ROOT/templates/SUMMARY.md" "$DRAFT"
  else
    printf '## Built\n\n{2-4 sentences: x}\n\n| 1. t | {hash} | x |\n' >"$DRAFT"
  fi
}
filled() {
  printf '# Summary — plan 01\n\n## Built\n\nA thing.\n\n## Task → commit\n\n| Task | Commit | One line |\n|---|---|---|\n| 1. x | abc1234 | did x |\n\n## Deviations\n\nNone.\n\n## Concerns\n\nNone\n' >"$DRAFT"
}

# Fake subagent transcript: first line is a JSON object naming the plan path.
TR="$T/transcript.jsonl"
printf '{"type":"user","message":{"role":"user","content":"read your plan at %s and execute it"}}\n' "$PLAN" >"$TR"
TRN="$(npath "$T")/transcript.jsonl"

# wf_payload <agent_type> <stop_hook_active> <last message> [<transcript>]
wf_payload() {
  printf '{"cwd":"%s","stop_hook_active":%s,"agent_type":"%s","agent_id":"a1","agent_transcript_path":"%s","last_assistant_message":"%s"}' \
    "$WN" "$2" "$1" "${4:-$TRN}" "$3"
}
# expect_silent <name> <payload>
expect_silent() {
  run "$WF" "$2"
  if [ "$CODE" -ne 0 ]; then
    fail "$1" "exit $CODE, wanted 0"
  elif [ -s "$T/out" ]; then
    fail "$1" "stdout not empty: $(cat "$T/out")"
  else
    pass "$1"
  fi
}
blocks() {
  run "$WF" "$1"
  [ "$CODE" -eq 0 ] && grep -qF '"decision":"block"' "$T/out" &&
    grep -qF 'SUMMARY-01.draft.md' "$T/out"
}

# (i) unfilled draft + DONE → block. On Windows also prove the transcript's
# native shape: backslash separators, doubled by JSON encoding.
unfilled
I_OK=1
blocks "$(wf_payload potion:potion-worker false 'status: DONE')" || I_OK=0
case "$PLAN" in
  [A-Za-z]:/*)
    BS_PLAN=$(printf '%s' "$PLAN" | sed 's|/|\\\\|g')
    printf '{"type":"user","message":{"role":"user","content":"read your plan at %s and execute it"}}\n' "$BS_PLAN" >"$T/transcript-bs.jsonl"
    blocks "$(wf_payload potion:potion-worker false 'status: DONE' "$(npath "$T")/transcript-bs.jsonl")" || I_OK=0
    ;;
esac
if [ "$I_OK" -eq 1 ]; then
  pass "i worker-finish: unfilled draft + DONE blocks with the draft path"
else
  fail "i worker-finish: unfilled draft + DONE" "exit $CODE, stdout: $(cat "$T/out")"
fi

# (k) unfilled draft, CHECKPOINT return
expect_silent "k worker-finish: unfilled draft + CHECKPOINT passes" \
  "$(wf_payload potion:potion-worker false 'Paused at task 2.\nSTATUS: CHECKPOINT')"

# (l) some other agent type
expect_silent "l worker-finish: agent_type Explore passes" \
  "$(wf_payload Explore false 'status: DONE')"

# (m) one-shot
expect_silent "m worker-finish: stop_hook_active passes" \
  "$(wf_payload potion:potion-worker true 'status: DONE')"

# (o) garbage stdin
expect_silent "o worker-finish: garbage stdin passes" 'not json {{{'

# (n) final SUMMARY already exists (draft still unfilled beside it)
echo "summary" >"$WPH/SUMMARY-01.md"
expect_silent "n worker-finish: SUMMARY-01.md already exists passes" \
  "$(wf_payload potion:potion-worker false 'status: DONE')"
rm "$WPH/SUMMARY-01.md"

# (j) filled draft
filled
expect_silent "j worker-finish: filled draft passes" \
  "$(wf_payload potion:potion-worker false 'status: DONE')"

# Background work the worker ended its turn to wait for (x–z) and a status
# returned only through SubagentHandback (aa, ab). (j) left the draft filled.
unfilled
TN=$(npath "$T")
# wf_transcript <file>: first line names the plan; the rest comes from stdin.
wf_transcript() {
  printf '{"type":"user","message":{"role":"user","content":"read your plan at %s and execute it"}}\n' "$PLAN" >"$T/$1"
  cat >>"$T/$1"
}

# (x) a background Bash start with no notice → the reason names it
wf_transcript tr-x.jsonl <<'EOF'
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_bg1","name":"Bash","input":{"command":"sleep 90 && echo ok > done.txt","run_in_background":true}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_bg1","content":"Command running in background with ID: bx1. You will be notified when it completes."}]}}
not json {{
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"I'll wait for its completion notice."}]}}
EOF
X_MSG="I'll wait for its completion notice."
if blocks "$(wf_payload potion:potion-worker false "$X_MSG" "$TN/tr-x.jsonl")" &&
  grep -qF 'still running' "$T/out" && grep -qF 'bx1' "$T/out"; then
  pass "x worker-finish: pending background command is named in the reason"
else
  fail "x worker-finish: pending background command" "exit $CODE, stdout: $(cat "$T/out")"
fi
expect_silent "x worker-finish: pending background + stop_hook_active passes" \
  "$(wf_payload potion:potion-worker true "$X_MSG" "$TN/tr-x.jsonl")"

# (y) the same start with its completion notice → old reason, unchanged
cp "$T/tr-x.jsonl" "$T/tr-y.jsonl"
cat >>"$T/tr-y.jsonl" <<'EOF'
{"type":"attachment","attachment":{"type":"queued_command","prompt":"<task-notification>\n<task-id>bx1</task-id>\n<tool-use-id>toolu_bg1</tool-use-id>\n<status>completed</status>\n</task-notification>","commandMode":"task-notification"}}
EOF
if blocks "$(wf_payload potion:potion-worker false "$X_MSG" "$TN/tr-y.jsonl")" &&
  ! grep -qF 'still running' "$T/out" &&
  grep -q 'return CHECKPOINT or BLOCKED instead\."}$' "$T/out"; then
  pass "y worker-finish: notified background work leaves the old reason"
else
  fail "y worker-finish: notified background work" "exit $CODE, stdout: $(cat "$T/out")"
fi

# (z) a Monitor with no notice → named by its task id
wf_transcript tr-z.jsonl <<'EOF'
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_m2","name":"Monitor","input":{"command":"until [ -f done.txt ]; do sleep 1; done","description":"wait for done.txt"}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_m2","content":[{"type":"text","text":"Monitor started (task bm2, expires in 15m unless the source ends first)"}]}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Waiting for the monitor."}]}}
EOF
if blocks "$(wf_payload potion:potion-worker false 'Waiting for the monitor.' "$TN/tr-z.jsonl")" &&
  grep -qF 'still running' "$T/out" && grep -qF 'bm2' "$T/out"; then
  pass "z worker-finish: pending Monitor is named in the reason"
else
  fail "z worker-finish: pending Monitor" "exit $CODE, stdout: $(cat "$T/out")"
fi

# (aa) a CHECKPOINT returned only through SubagentHandback passes; the same
# transcript handing back STATUS: DONE still blocks.
for st in CHECKPOINT DONE; do
  wf_transcript "tr-aa-$st.jsonl" <<EOF
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Resetting the database."}]}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_hb1","name":"SubagentHandback","input":{"message":"Plan 01 is paused at task 2.\\nSTATUS: $st"}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_hb1","content":"ok"}]}}
EOF
done
expect_silent "aa worker-finish: CHECKPOINT via SubagentHandback passes" \
  "$(wf_payload potion:potion-worker false 'Resetting the database.' "$TN/tr-aa-CHECKPOINT.jsonl")"
if blocks "$(wf_payload potion:potion-worker false 'Resetting the database.' "$TN/tr-aa-DONE.jsonl")"; then
  pass "aa worker-finish: DONE via SubagentHandback still blocks"
else
  fail "aa worker-finish: DONE via SubagentHandback" "exit $CODE, stdout: $(cat "$T/out")"
fi

# (ab) a DONE handback whose prose mentions BLOCKED and NEEDS_CONTEXT still
# blocks: only the status block's STATUS: line exempts a handback.
wf_transcript tr-ab.jsonl <<'EOF'
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_hb2","name":"SubagentHandback","input":{"message":"Task 2 was BLOCKED by a stale lock file until I removed it; no NEEDS_CONTEXT.\nSTATUS: DONE\nPLAN: 01\nCOMMITS: abc1234\nVERIFY: pass - tests green\nDEVIATIONS: 0\nCONCERNS: 0\nNEEDS: none"}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_hb2","content":"ok"}]}}
EOF
if blocks "$(wf_payload potion:potion-worker false 'Handing back.' "$TN/tr-ab.jsonl")"; then
  pass "ab worker-finish: DONE handback mentioning BLOCKED in prose still blocks"
else
  fail "ab worker-finish: DONE handback mentioning BLOCKED in prose" "exit $CODE, stdout: $(cat "$T/out")"
fi

# (ac) a DONE return whose prose mentions BLOCKED and NEEDS_CONTEXT still
# blocks: only the status block's STATUS: line exempts a return.
if blocks "$(wf_payload potion:potion-worker false 'Task 2 was BLOCKED by a stale lock until I removed it; no NEEDS_CONTEXT.\nSTATUS: DONE')"; then
  pass "ac worker-finish: DONE return mentioning BLOCKED in prose still blocks"
else
  fail "ac worker-finish: DONE return mentioning BLOCKED in prose" "exit $CODE, stdout: $(cat "$T/out")"
fi

# (ad) a markdown-bold **STATUS:** BLOCKED handback passes
wf_transcript tr-ad.jsonl <<'EOF'
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_hb3","name":"SubagentHandback","input":{"message":"Stuck on the migration lock.\n**STATUS:** BLOCKED\nPLAN: 01\nCOMMITS: none\nVERIFY: n/a - blocked\nDEVIATIONS: 0\nCONCERNS: 1\nNEEDS: the lock owner"}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_hb3","content":"ok"}]}}
EOF
expect_silent "ad worker-finish: **STATUS:** BLOCKED via SubagentHandback passes" \
  "$(wf_payload potion:potion-worker false 'Handing back.' "$TN/tr-ad.jsonl")"

# (ae) markdown-bold status lines in the last message pass
expect_silent "ae worker-finish: **STATUS:** NEEDS_CONTEXT last message passes" \
  "$(wf_payload potion:potion-worker false 'Missing the API key.\n**STATUS:** NEEDS_CONTEXT')"
expect_silent "ae worker-finish: **STATUS: CHECKPOINT** last message passes" \
  "$(wf_payload potion:potion-worker false 'Paused at task 2.\n**STATUS: CHECKPOINT**')"

# wf_payload_bg <transcript> <background_tasks JSON>: a stop whose payload
# carries the harness's background_tasks array.
wf_payload_bg() {
  printf '{"cwd":"%s","stop_hook_active":false,"agent_type":"potion:potion-worker","agent_id":"a1","agent_transcript_path":"%s","last_assistant_message":"%s","background_tasks":%s}' \
    "$WN" "$1" "$X_MSG" "$2"
}

# (af) the payload says nothing is in flight: bx1 (started, no notice in the
# transcript) is not named — the payload wins over the transcript
if blocks "$(wf_payload_bg "$TN/tr-x.jsonl" '[]')" &&
  ! grep -qF 'still running' "$T/out" &&
  grep -q 'return CHECKPOINT or BLOCKED instead\."}$' "$T/out"; then
  pass "af worker-finish: empty background_tasks leaves the old reason"
else
  fail "af worker-finish: empty background_tasks" "exit $CODE, stdout: $(cat "$T/out")"
fi

# (ag) the payload lists bx1 in flight although the transcript has its
# notice; it also lists the worker itself and a job this worker never started
BG_AG='[{"id":"a1","type":"subagent","status":"running","description":"the worker itself","agent_type":"potion:potion-worker"},{"id":"bx1","type":"shell","status":"running","description":"sleep 90","command":"sleep 90"},{"id":"bz9","type":"shell","status":"running","description":"another agent job","command":"sleep 5"}]'
if blocks "$(wf_payload_bg "$TN/tr-y.jsonl" "$BG_AG")" &&
  grep -qF 'background task bx1 is still running' "$T/out" &&
  ! grep -qF 'bz9' "$T/out" && ! grep -qF 'background tasks' "$T/out"; then
  pass "ag worker-finish: background_tasks names only the worker's own in-flight task"
else
  fail "ag worker-finish: background_tasks ownership" "exit $CODE, stdout: $(cat "$T/out")"
fi

# (ah) a background agent whose task id the transcript never shows is
# still judged by the transcript (no notice → named by its tool_use id)
wf_transcript tr-ah.jsonl <<'EOF'
{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_ag1","name":"Agent","input":{"prompt":"run the slow probe","run_in_background":true}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_ag1","content":"Async agent launched."}]}}
EOF
if blocks "$(wf_payload_bg "$TN/tr-ah.jsonl" '[]')" && grep -qF 'toolu_ag1' "$T/out"; then
  pass "ah worker-finish: a start with no task id falls back to the transcript"
else
  fail "ah worker-finish: start with no task id" "exit $CODE, stdout: $(cat "$T/out")"
fi

if [ "$FAILS" -gt 0 ]; then
  echo "$FAILS FAILED"
  exit 1
fi
echo "all passed"
