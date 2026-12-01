#!/bin/sh
# interrupted-plan-test.sh — an interrupted planner's uncommitted PLAN /
# RUNBOOK files are routed to /potion:plan, never executed.
# Prints `PASS|FAIL name` per case; exits 1 on any FAIL. POSIX sh.
#
#   sh scripts/interrupted-plan-test.sh

ROOT=$(cd "$(dirname "$0")/.." && pwd)
NEXT="$ROOT/skills/next/SKILL.md"
EXEC="$ROOT/skills/execute/SKILL.md"
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT INT TERM
FAILS=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1 — $2"; FAILS=$((FAILS + 1)); }
commit() {
  git -C "$1" -c user.name=t -c user.email=t@example.invalid \
    -c commit.gpgsign=false commit -q -m "$2"
}

# (a) next has a route row that runs git ls-files --others and routes to /potion:plan
ROW=$(grep -n 'git ls-files --others --exclude-standard' "$NEXT" | grep -F '/potion:plan' | head -1)
if [ -n "$ROW" ]; then
  pass "a next: an uncommitted-plan row routes to /potion:plan"
else
  fail "a next: uncommitted-plan row" "no row with the git ls-files command and /potion:plan"
fi

# (b) that row comes before the execute row, which would otherwise match first
ROW_N=${ROW%%:*}
EXEC_N=$(grep -n '| a plan without its SUMMARY |' "$NEXT" | head -1 | cut -d: -f1)
if [ -n "$ROW" ] && [ -n "$EXEC_N" ] && [ "$ROW_N" -lt "$EXEC_N" ]; then
  pass "b next: the uncommitted-plan row precedes the execute row"
else
  fail "b next: row order" "row line '${ROW_N:-none}', execute row line '${EXEC_N:-none}'"
fi

# (c) the row's own command lists exactly the uncommitted PLAN/RUNBOOK files
CMD=$(printf '%s\n' "$ROW" | sed -n 's/.*`\(git ls-files --others[^`]*\)`.*/\1/p' | sed 's/{NN-slug}/01-x/g')
R="$T/repo"
P="$R/.potion/phases/01-x"
mkdir -p "$P"
git init -q "$R"
echo d >"$P/DISCUSSION.md"
echo p >"$P/PLAN-01.md"
git -C "$R" add .potion
commit "$R" "discussion and plan 01"
echo p >"$P/PLAN-02.md"
echo r >"$P/RUNBOOK-03.md"
echo s >"$P/SUMMARY-01.draft.md"
GOT=$( (cd "$R" && sh -c "$CMD") 2>&1 | sort | tr '\n' ' ')
WANT=".potion/phases/01-x/PLAN-02.md .potion/phases/01-x/RUNBOOK-03.md "
if [ -n "$CMD" ] && [ "$GOT" = "$WANT" ]; then
  pass "c next: the row's command lists only the uncommitted PLAN/RUNBOOK files"
else
  fail "c next: the row's command" "cmd '$CMD' printed '$GOT'"
fi

# (d) once the planner's commit lands, the command prints nothing
git -C "$R" add .potion/phases/01-x/PLAN-02.md .potion/phases/01-x/RUNBOOK-03.md
commit "$R" "plans 02-03"
GOT=$( (cd "$R" && sh -c "$CMD") 2>&1)
if [ -n "$CMD" ] && [ -z "$GOT" ]; then
  pass "d next: committed plans are not listed"
else
  fail "d next: committed plans" "cmd '$CMD' printed '$GOT'"
fi

# (e) execute step 1 refuses an untracked plan and routes to /potion:plan
STEP1=$(awk '/^1\. \*\*Discover\.\*\*/{on=1} /^2\. \*\*Wave up\.\*\*/{on=0} on' "$EXEC")
case "$STEP1" in
  *'`git ls-files` does not track'*'/potion:plan'*) pass "e execute: step 1 routes an untracked plan to /potion:plan" ;;
  *) fail "e execute: step 1 guard" "step 1 lacks the git ls-files guard" ;;
esac

# (f) every skill stays within the 150-line bar
OVER=""
for f in "$ROOT"/skills/*/SKILL.md; do
  n=$(wc -l <"$f" | tr -d ' ')
  [ "$n" -gt 150 ] && OVER="$OVER $f:$n"
done
if [ -z "$OVER" ]; then pass "f skills: none over 150 lines"; else fail "f skills: line bar" "$OVER"; fi

if [ "$FAILS" -gt 0 ]; then
  echo "$FAILS FAILED"
  exit 1
fi
echo "all passed"
