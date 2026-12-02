<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark.svg">
  <img alt="Potion — a lean, closed-loop project framework for Claude Code. Plans are prompts, disk is memory, evidence or it didn't happen." src="assets/hero-light.svg" width="880">
</picture>

<br/><br/>

**A lean, closed-loop project framework for Claude Code.**<br/>
The best of GSD, Superpowers and gstack — without the ceremony.

<br/>

[![Release](https://img.shields.io/github/v/release/Ian-Louw/potion?style=flat-square&color=7C3AED&label=release)](https://github.com/Ian-Louw/potion/releases)
[![License](https://img.shields.io/github/license/Ian-Louw/potion?style=flat-square&color=7C3AED)](LICENSE)
![Skills](https://img.shields.io/badge/skills-17-7C3AED?style=flat-square)
![Agents](https://img.shields.io/badge/agents-2-7C3AED?style=flat-square)
![Hooks](https://img.shields.io/badge/hook_events-6-7C3AED?style=flat-square)
![Brewed with itself](https://img.shields.io/badge/brewed_with-itself-34D399?style=flat-square)

[**Quickstart**](#-quickstart) · [**How it works**](#-closed-loops-by-design) · [**Commands**](#-commands) · [**Philosophy**](PHILOSOPHY.md) · [**Changelog**](CHANGELOG.md)

</div>

<br/>

<table>
<tr>
<td width="33%" valign="top">

### 📜 Plans are prompts
A `PLAN.md` is run verbatim by a fresh agent. If a plan needs interpreting, it's a bad plan.

</td>
<td width="33%" valign="top">

### 🧪 Disk is memory
Progress is derived from which artifacts exist — never from a status field. State can't drift when it's computed.

</td>
<td width="33%" valign="top">

### 🕵️ Evidence or it didn't happen
A blind verifier checks the work. "Should work now" is not a state of the world.

</td>
</tr>
</table>

> [!NOTE]
> **Built with itself.** Potion is developed in a Potion-managed working repo — the loop brewed
> [every release](https://github.com/Ian-Louw/potion/releases). Then it red-teamed its own verifier with
> five seeded defects behind a sealed answer key. **It caught all five** — and flagged the fabricated
> "verified live" claims unprompted.

<br/>

## ⚡ Why Potion

Three frameworks each got one thing profoundly right — and buried it under ~1 MB of ceremony.
Potion keeps the mechanisms and cuts the mass.

| | ✅ Kept | ❌ Cut |
|---|---|---|
| [**GSD**](https://github.com/gsd-build/get-shit-done) | durable disk state · goal-backward planning · mechanical verification | 27 commands · milestone bureaucracy · 625 KB of prompts |
| [**Superpowers**](https://github.com/obra/superpowers) | skill-writing craft · Iron Laws · rationalization counters | ceremony on trivial tasks |
| **gstack** | evidence-based verification · circuit breakers · compounding learnings | 48 skills · duplicated preambles |

Every skill is under ~150 lines. Shared rules live in **one** core document ([`core/CORE.md`](core/CORE.md)).
Enforcement lives in state files and verification ladders — not in ALL-CAPS pleading.

<details>
<summary><b>The five laws that matter most</b> — five of eleven; the full canon is in <a href="PHILOSOPHY.md">PHILOSOPHY.md</a></summary>

<br/>

1. **The filesystem is the memory** (Law 1). Progress is derived from which artifacts exist, never from a status field.
2. **Plans are prompts** (Law 2). A PLAN.md is executed verbatim by a fresh agent.
3. **Goal-backward beats forward** (Law 3). Don't ask "what should we build?" Ask "what must be TRUE when we're done?" — then derive what must exist and what must be wired.
4. **Evidence before claims** (Law 4). Confidence is not evidence. Run it, read the output, then speak.
5. **Less is more** (Law 10). One skill per failure mode. If a skill doesn't prevent a real, observed failure, it doesn't ship.

</details>

<br/>

## 🚀 Quickstart

**Install** — the only runtime dependency is `node` on PATH (for the hooks):

```bash
/plugin marketplace add Ian-Louw/potion
/plugin install potion@potion
```

**Try it on a toy** — a CLI guess-the-number game in Node: plain `stdin`, no framework, so every step has
a real command to run. Potion requires git — commits are its ground truth.

```bash
mkdir guess && cd guess && git init
```

| Step | You run | What lands on disk |
|:---:|---|---|
| **1** | `/potion:init` — answer a few questions about goals and scope | `.potion/PROJECT.md` (goals, key decisions, out-of-scope) and `.potion/STATE.md` (where you are, always current) |
| **2** | `/potion:discuss` — lock the decisions before any planning, e.g. *"stdin interface, no deps"* | `phases/01-core-game/DISCUSSION.md` — binding from here on, not a suggestion an agent can drift past |
| **3** | `/potion:plan` — a goal-backward plan | `PLAN-01.md`, whose `must_haves` list what must be **TRUE**, what must **EXIST**, and what must be **WIRED** |
| **4** | `/potion:execute` — a fresh worker runs the plan verbatim, one atomic commit per task | `SUMMARY-01.md` — its existence *is* the completion record |
| **5** | `/potion:verify` — deterministic checks, a blind static audit, runtime evidence, verdict | `VERIFICATION.md` (`verdict: pass`) and `evidence/01-game-transcript.txt` from actually playing a round |

`verdict: pass` — that's not the agent's opinion, that's the ladder.

### 🫧 Or let it brew

**`/potion:brew`** automates the crank — plan → execute → verify → gap-cycle in one command, from a
discussed phase to a verification verdict. Decisions stay yours: brew refuses to run without a locked
`DISCUSSION.md`, every human gate still stops it, and it never ships. At the end it prints a **Usage**
report (plans, agents, waves, verify cycles, time).

<details>
<summary><b>Brew details</b> — fresh subagents, headless runs, wave sizing, the optional advisor</summary>

<br/>

- **No babysitting.** Planning and verification run in fresh subagents, so there is no `/clear` between
  steps, and each stage's agents hand back to the session on their own, so there is no typing "go".
  Nothing in potion keeps a session running: if a run ever idles, `/potion:next` (or "go") picks up the
  next step.
- **Headless.** Use `claude -p "/potion:brew headless"` and set `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0`.
  A print-mode run ends when the session's turn ends, so `headless` makes brew keep every agent in the
  foreground until a verdict or a human gate; the variable stops print mode cutting off a subagent ten
  minutes after the last turn.
- **Waves size themselves to the machine.** Before each wave `scripts/mem-cap.js` reads free memory and
  allows one to six workers at once (1.5 GB kept in reserve, one worker per 1.25 GB above it).
- **Advisor (optional).** If you enable Claude Code's advisor — `/advisor opus`, or `"advisorModel"` in
  settings — brew asks it for a second opinion at three points: after planning, before a cycle-3
  escalation, and before recording a verdict. Potion never turns it on or configures it, and works the
  same without it.
- **Usage report** comes from `scripts/metrics.js report`.

</details>

<br/>

## 🧭 Commands

| The loop | |
|---|---|
| `/potion:init` | Start Potion on a project — `PROJECT.md` and `STATE.md` |
| `/potion:discuss` | Lock a phase's decisions before planning |
| `/potion:plan` | Write a goal-backward plan (or close gaps from a verification) |
| `/potion:execute` | Run the plans with fresh workers — or a quick fix in quick mode |
| `/potion:verify` | Blind audit + runtime evidence → verdict |
| `/potion:ship` | Take the work off the branch — PR and merge |
| **`/potion:brew`** | **The whole crank end-to-end, stopping only at human gates** |
| `/potion:next` | Run whatever step is next, or name the gate that blocks it |

| Utilities | |
|---|---|
| `/potion:pause` · `/potion:resume` | Stop mid-phase and pick up exactly where you left off |
| `/potion:learn` | Log a pitfall, convention or preference to the journal |
| `/potion:investigate` | Reproduce a root cause before any fix is attempted |
| `/potion:pair` | Hands-on lane with you — no plans, no workers; exit leaves a SUMMARY plus mini-verify |
| `/potion:update` | Migrate a repo's `.potion/` grammar to the current templates |
| `/potion:consolidate` | Bring drifted living docs back to current truth |
| `/potion:doctor` | Read-only health check of the install and the repo |
| `/potion:evidence` | Repeatable field-evidence pass across your projects |

<br/>

## 🔁 Closed loops by design

Potion's phase cycle is a **closed loop** in the loop-engineering sense: a bounded goal, an independent
checker, durable state, and a human checkpoint — with budgets and kill switches, not vibes.

| Loop layer | Potion mechanism |
|---|---|
| **Contract** | `must_haves` (truths / artifacts / key links) + locked decisions |
| **State** | `.potion/` — progress derived from artifacts on disk; strays route to fog, the decision queue, or the out-of-scope ledger — nothing evaporates; session continuity is rewritten whenever Position moves |
| **Checker** | blind verifier: deterministic checks first, then exists → substantive → wired; runtime proof lands in `evidence/` and VERIFICATION.md cites it by path; evidence only counts against a fresh build serving HEAD |
| **Budgets** | 3-strike fix breaker, 3-cycle gap-flywheel cap (counter on disk), quick-task ratchet |
| **Human checkpoint** | Rule 4 deviations, `human_needed` flags, ship gate |
| **Ratchet** | pitfalls promote to permanent `check` entries the verifier runs on every pass — each a POSIX-sh command with an exact `expect`, mechanically MATCH / MISMATCH / BROKEN; learnings travel forward too, delivered as keys in every worker's spawn digest |

And this is how the actors sit — the "plans are prompts" story, drawn:

```mermaid
%%{init: {"theme": "base", "themeVariables": {"fontSize": "14px", "primaryColor": "#F5F3FF", "primaryTextColor": "#4C1D95", "primaryBorderColor": "#C4B5FD", "lineColor": "#8B5CF6", "textColor": "#4C1D95", "edgeLabelBackground": "#EDE9FE"}, "flowchart": {"curve": "basis", "padding": 18, "nodeSpacing": 60, "rankSpacing": 65}}}%%
graph TB
  P("📜 <b>PLAN-01.md</b><br/>a prompt, not a doc")
  O("🎯 <b>Orchestrator</b><br/>routes, never implements")
  W("🔨 <b>Fresh worker</b><br/>runs the plan verbatim")
  V("🕵️ <b>Blind verifier</b><br/>told nothing of the claims")
  D[("🧪 <b>.potion/ on disk</b><br/>the only memory")]
  P -.->|read verbatim| W
  O -->|spawns| W
  O -->|spawns blind| V
  W -->|commits + SUMMARY| D
  V -->|exists → substantive → wired| D
  O -.->|reads progress from artifacts,<br/>never a status field| D
  classDef doc fill:#F5F3FF,stroke:#C4B5FD,stroke-width:1.5px,color:#4C1D95
  classDef actor fill:#7C3AED,stroke:#6D28D9,stroke-width:1.5px,color:#FFFFFF
  classDef check fill:#059669,stroke:#047857,stroke-width:1.5px,color:#FFFFFF
  classDef disk fill:#1E1033,stroke:#8B5CF6,stroke-width:2px,color:#EDE9FE
  class P doc
  class O,W actor
  class V check
  class D disk
```

> [!IMPORTANT]
> **The Operator Test governs everything:** *if the agent cannot prove it is done, you are not engineering
> a loop — you are automating drift.*

<br/>

## 🧠 Knowledge that compounds

Every pass verdict harvests what the phase taught into an append-only journal — and the knowledge keeps
working after it's written.

| | |
|---|---|
| 📓 **Journal** | `.potion/learnings.jsonl` — append-only, newest-wins by key, never hand-edited. Ground truth. |
| 🌐 **Cross-repo promotion** | Entries that clear the bar (confidence ≥ 8, generalizable, born inside the verified loop) promote to `~/.claude/potion/knowledge.jsonl`. What one repo learns, every repo knows. External text never crosses the boundary. |
| 📚 **Distillation pages** | Journals distill into readable pages (`.potion/knowledge/`), each claim citing its journal entry. Pages are a regenerable cache: when page and journal disagree, the journal wins. |
| 🧹 **Lint** | Four hunts — contradictions, stale claims, orphans, coverage gaps. Cache fixes are automatic; truth changes are human-gated. Always. |

Planners grep both journals into plans; workers get matching entry keys in their spawn digest. Pitfalls
with teeth promote to permanent `check` entries the verifier runs on every pass.

<br/>

## 📦 What's in the box

<details>
<summary><b>Repo layout</b> — what ships in the plugin</summary>

```
potion/
├── core/CORE.md            # shared contract: voice, questions, evidence, statuses
├── skills/                 # init, discuss, plan, execute, verify, ship, brew,
│                           #   pause, resume, learn, investigate, pair, update,
│                           #   consolidate, doctor, evidence, next
├── agents/                 # potion-worker (executor), potion-verifier (auditor)
├── hooks/                  # session-start (position + drift notices), secret/size
│                           #   scrubber, escalation approver, stop-drift nudge,
│                           #   worker-finish guard, pre-compact digest
├── templates/              # PROJECT.md, STATE.md, PLAN.md, RUNBOOK.md, SUMMARY.md,
│                           #   VERIFICATION.md, spec.md, verify-env.md, escalations.md,
│                           #   continue-here.md, docs.json, ci.yml
├── scripts/                # merge-specs, ci-verify, install-repo-hooks, doctor,
│                           #   metrics, field-evidence, mem-cap, wave-check,
│                           #   gap-recurrence, gen-evidence-index, *-test.sh
└── PHILOSOPHY.md
```

</details>

<details>
<summary><b>The <code>.potion/</code> state tree</b> — every file in your repo, one line each</summary>

```
.potion/
├── PROJECT.md              # goals, locked decisions, out-of-scope (with why)
├── STATE.md                # <60-line digest: position, fog, decision queue, resume point
├── learnings.jsonl         # append-only insights, newest-wins
├── knowledge/              # distilled pages — regenerable cache over the journal
├── metrics.jsonl           # one line per stage — the source of brew's Usage report
├── escalations.md          # standing grants you approve for gated commands (deploys)
├── docs.json               # optional: living docs kept current by /potion:consolidate
├── verify-env.md           # runtime session recipe, or `none-needed: <why>` — never absent
├── verify-env.local        # secret values for the recipe (gitignored)
├── specs/                  # current truth: GIVEN/WHEN/THEN per capability, merged on ship
├── continue-here.md        # transient pause file (deleted on resume)
└── phases/NN-slug/
    ├── DISCUSSION.md       # Decisions / Claude's Discretion / Deferred (+ gates)
    ├── PLAN-NN.md          # the prompt an executor runs verbatim
    ├── RUNBOOK-NN.md       # human-gate steps — a numbered peer of PLAN
    ├── SUMMARY-NN.md       # existence of this file = plan complete
    ├── VERIFICATION.md     # ladder results, structured gaps, tested SHA
    └── evidence/           # runtime proof artifacts + generated INDEX.md, cited by path
```

</details>

<details>
<summary><b>Install notes</b> — local trial, updating, what not to do</summary>

<br/>

- **Zero-setup trial:** clone the repo and run `claude --plugin-dir path/to/potion`.
- **Install the whole plugin.** Do NOT copy `skills/` alone into a skills directory: the shared contract
  in `core/`, the `templates/`, `hooks/`, and `agents/` are load-bearing and only load through the
  plugin system.
- **Updating:** `claude plugin marketplace update potion`, then `claude plugin update potion@potion`,
  then restart your sessions — a running session keeps the version it started with.

</details>

<br/>

---

<div align="center">

**Standing on the shoulders of GSD, Superpowers, and gstack.**<br/>
Potion is a distillation, not a replacement — if you want more machinery, those projects have it.

<sub>MIT licensed · Brewed with Claude Code 🧪</sub>

</div>
