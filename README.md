<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark.svg">
  <img alt="potion — Claude Code that proves the work is done" src="assets/hero-light.svg" width="880">
</picture>

<br/><br/>

**AI coding agents say "done" before the work is done, and forget everything between sessions.**<br/>
Potion is a Claude Code plugin that fixes both: decisions locked up front, plans an agent runs
verbatim, state kept on disk, and a blind verifier that wants proof.

<br/>

[![Release](https://img.shields.io/github/v/release/Ian-Louw/potion?style=flat-square&color=7C3AED&label=release)](https://github.com/Ian-Louw/potion/releases)
[![License](https://img.shields.io/github/license/Ian-Louw/potion?style=flat-square&color=7C3AED)](LICENSE)
![Skills](https://img.shields.io/badge/skills-17-7C3AED?style=flat-square)
![Agents](https://img.shields.io/badge/agents-2-7C3AED?style=flat-square)
![Hooks](https://img.shields.io/badge/hook_events-6-7C3AED?style=flat-square)
![Brewed with itself](https://img.shields.io/badge/brewed_with-itself-34D399?style=flat-square)

[**Install**](#install) · [**Try it**](#try-it-in-five-commands) · [**Commands**](#commands) · [**How it works**](#how-it-works) · [**Philosophy**](PHILOSOPHY.md) · [**Changelog**](CHANGELOG.md)

</div>

<br/>

## What you get

- **Decisions that stick.** You settle the calls once in a `DISCUSSION.md`; every later step treats them as binding, so agents can't drift past them.
- **Plans an agent can run as written.** Each `PLAN.md` states what must be *true*, *exist* and be *wired* when it's done, and a fresh worker executes it verbatim, one commit per task.
- **Proof, not "should work now".** A verifier that never sees the worker's claims audits the code, runs it, and saves the output as evidence. The verdict comes from that, not from the agent's confidence.
- **Pick up exactly where you left off.** Progress is read from the files on disk, not a status field, so a new session, a `/clear` or a different machine resumes cleanly.
- **One command for the whole loop.** `/potion:brew` plans, executes, verifies and closes gaps on its own, and stops at every decision that's yours to make.
- **Lessons that carry over.** Pitfalls become permanent checks the verifier runs every time, and the strongest lessons travel to your other repos.

> [!NOTE]
> **Built with itself.** Potion is developed in a Potion-managed working repo; the loop brewed
> [every release](https://github.com/Ian-Louw/potion/releases). Then its own verifier was red-teamed with five
> seeded defects behind a sealed answer key. **It caught all five**, and flagged the fabricated
> "verified live" claims without being asked.

<br/>

## Install

Inside Claude Code. The only runtime dependency is `node` on PATH (the hooks use it), and your project
needs git, because commits are Potion's ground truth.

```bash
/plugin marketplace add Ian-Louw/potion
/plugin install potion@potion
```

<details>
<summary><b>Install notes</b>: local trial, updating, what not to do</summary>

<br/>

- **Trial without installing:** clone the repo and run `claude --plugin-dir path/to/potion`.
- **Install the whole plugin.** Don't copy `skills/` on its own into a skills directory. The shared
  contract in `core/`, plus `templates/`, `hooks/` and `agents/`, only load through the plugin system.
- **Updating:** `claude plugin marketplace update potion`, then `claude plugin update potion@potion`,
  then restart your sessions. A running session keeps the version it started with.

</details>

<br/>

## Try it in five commands

Build a guess-the-number game for the terminal in plain Node: no framework, so every step has something
real to run.

```bash
mkdir guess && cd guess && git init
```

| Step | You run | What lands on disk |
|:---:|---|---|
| **1** | `/potion:init` and answer a few questions about goals and scope | `.potion/PROJECT.md` (goals, decisions, what's out of scope) and `.potion/STATE.md` (where you are, always current) |
| **2** | `/potion:discuss` to lock the decisions, e.g. *"stdin interface, no deps"* | `phases/01-core-game/DISCUSSION.md`, binding from here on |
| **3** | `/potion:plan` | `PLAN-01.md`, listing what must be **true**, **exist** and be **wired** when it's done |
| **4** | `/potion:execute`: a fresh worker runs the plan, one commit per task | `SUMMARY-01.md`; the file existing *is* the record that the plan finished |
| **5** | `/potion:verify`: scripted checks, a blind audit, then a real run | `VERIFICATION.md` with `verdict: pass`, and `evidence/01-game-transcript.txt` from actually playing a round |

That `pass` isn't the agent's opinion. It's what the checks found.

### Or let it brew

Once a phase is discussed, **`/potion:brew`** runs steps 3 to 5 for you, cycling back to fix any gaps the
verifier finds, and ends with a usage report (plans, agents, waves, verify cycles, time). It won't start
without a locked `DISCUSSION.md`, it stops at every human gate, and it never ships on its own.

<details>
<summary><b>Brew details</b>: fresh subagents, headless runs, wave sizing, the optional advisor</summary>

<br/>

- **No babysitting.** Planning and verification run in fresh subagents, so there's no `/clear` between
  steps and no typing "go". If a run ever idles, `/potion:next` (or just "go") picks up the next step.
- **Headless.** Run `claude -p "/potion:brew headless"` with `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0`.
  Print mode ends when the turn ends, so `headless` keeps every agent in the foreground until a verdict or
  a human gate; the variable stops print mode cutting off a subagent ten minutes after the last turn.
- **Waves fit your machine.** Before each wave, `scripts/mem-cap.js` checks free memory and allows one to
  six workers at once (1.5 GB held back, one worker per 1.25 GB above that).
- **Advisor, if you use one.** With Claude Code's advisor on (`/advisor opus`, or `"advisorModel"` in
  settings), brew asks it for a second opinion after planning, before a cycle-3 escalation, and before
  recording a verdict. Potion never turns it on, and works the same without it.
- **The usage report** comes from `scripts/metrics.js report`.

</details>

<br/>

## Commands

| The loop | |
|---|---|
| `/potion:init` | Set up Potion in a repo: `PROJECT.md` and `STATE.md` |
| `/potion:discuss` | Lock a phase's decisions before any planning |
| `/potion:plan` | Write a plan from the goal backwards, or one that closes a verifier's gaps |
| `/potion:execute` | Run the plans with fresh workers, or make a small fix in quick mode |
| `/potion:verify` | Blind audit plus runtime evidence, ending in a verdict |
| `/potion:ship` | Open the PR and merge |
| **`/potion:brew`** | **The whole loop end to end, stopping only at human gates** |
| `/potion:next` | Run whatever comes next, or name the gate that's blocking it |

| Utilities | |
|---|---|
| `/potion:pause` · `/potion:resume` | Stop mid-phase and pick up exactly where you left off |
| `/potion:learn` | Record a pitfall, convention or preference in the journal |
| `/potion:investigate` | Reproduce the root cause before anyone attempts a fix |
| `/potion:pair` | Work hands-on with Claude, no plans or workers; finishing leaves a summary and a quick verify |
| `/potion:update` | Bring a repo's `.potion/` files up to the current templates |
| `/potion:consolidate` | Bring drifted docs back in line with the code |
| `/potion:doctor` | Read-only health check of the install and the repo |
| `/potion:evidence` | Measure how Potion is performing across your projects |

<br/>

## How it works

Each phase is a **closed loop**: a bounded goal, a checker that works independently of the builder,
state that survives the session, and a human checkpoint, with hard limits on retries.

| Part of the loop | How Potion does it |
|---|---|
| **Goal** | The plan's `must_haves` (truths, artifacts, links) plus the locked decisions |
| **State** | `.potion/` on disk. Progress comes from which files exist. Anything off-plan goes to a named place (open questions, the decision queue, the out-of-scope list) instead of being lost. |
| **Checker** | A blind verifier: scripted checks first, then *exists → substantive → wired*. Runtime proof lands in `evidence/` and is cited by path, and it only counts against a fresh build of the current commit. |
| **Limits** | Three failed fixes trips a breaker; three verify cycles is the cap (counted on disk); quick fixes can't grow into unplanned features |
| **Human checkpoint** | Big deviations, `human_needed` flags and shipping all stop for you |
| **Ratchet** | Known pitfalls become permanent shell checks with an exact expected output, run on every verify. Workers get the relevant lessons in their brief. |

Who does what:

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
> **The test behind every design choice:** if the agent can't prove it's done, you aren't running a loop.
> You're automating drift.

<br/>

## Lessons that compound

When a phase passes verification, what it taught goes into an append-only journal, and that knowledge
keeps working afterwards.

| | |
|---|---|
| **Journal** | `.potion/learnings.jsonl`: append-only, newest entry per key wins, never hand-edited. The source of truth. |
| **Across repos** | Entries that clear the bar (confidence 8 or more, general enough, learned inside a verified loop) are copied to `~/.claude/potion/knowledge.jsonl`, so every repo benefits. Text from outside sources never crosses over. |
| **Readable pages** | Journals are distilled into pages in `.potion/knowledge/`, each claim citing its journal entry. The pages can always be regenerated; if a page and the journal disagree, the journal wins. |
| **Lint** | Checks for contradictions, stale claims, orphans and gaps. Page fixes happen automatically; changes to what's true always wait for you. |

Planners pull from both journals, and workers get the matching entries in their brief.

<br/>

## Where it comes from

Three frameworks each got one thing deeply right, and buried it under around 1 MB of ceremony. Potion keeps
the mechanisms and cuts the mass.

| | Kept | Cut |
|---|---|---|
| [**GSD**](https://github.com/gsd-build/get-shit-done) | durable state on disk · planning from the goal backwards · mechanical verification | 27 commands · milestone bureaucracy · 625 KB of prompts |
| [**Superpowers**](https://github.com/obra/superpowers) | skill-writing craft · Iron Laws · counters to rationalization | ceremony on trivial tasks |
| **gstack** | evidence-based verification · circuit breakers · compounding lessons | 48 skills · duplicated preambles |

Every skill is under about 150 lines, and the shared rules live in **one** document,
[`core/CORE.md`](core/CORE.md). Rules are enforced by state files and verification steps, not by
ALL-CAPS pleading.

<details>
<summary><b>Five of the eleven laws</b> (the full set is in <a href="PHILOSOPHY.md">PHILOSOPHY.md</a>)</summary>

<br/>

1. **The filesystem is the memory** (Law 1). Progress comes from which artifacts exist, never from a status field.
2. **Plans are prompts** (Law 2). A PLAN.md is executed verbatim by a fresh agent. If it needs interpreting, it's a bad plan.
3. **Work back from the goal** (Law 3). Don't ask "what should we build?" Ask "what must be TRUE when we're done?", then derive what must exist and what must be wired.
4. **Evidence before claims** (Law 4). Confidence is not evidence. Run it, read the output, then speak.
5. **Less is more** (Law 10). One skill per failure mode. If a skill doesn't prevent a real, observed failure, it doesn't ship.

</details>

<br/>

## What's in the box

<details>
<summary><b>Repo layout</b>: what ships in the plugin</summary>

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
<summary><b>The <code>.potion/</code> folder</b>: every file Potion keeps in your repo</summary>

```
.potion/
├── PROJECT.md              # goals, locked decisions, out-of-scope (with why)
├── STATE.md                # <60-line digest: position, open questions, decision queue, resume point
├── learnings.jsonl         # append-only lessons, newest-wins
├── knowledge/              # distilled pages, regenerable from the journal
├── metrics.jsonl           # one line per stage; the source of brew's usage report
├── escalations.md          # standing approvals you grant for gated commands (deploys)
├── docs.json               # optional: docs kept current by /potion:consolidate
├── verify-env.md           # how to run the app for verification, or `none-needed: <why>`
├── verify-env.local        # secret values for that recipe (gitignored)
├── specs/                  # current truth: GIVEN/WHEN/THEN per capability, merged on ship
├── continue-here.md        # temporary pause file (deleted on resume)
└── phases/NN-slug/
    ├── DISCUSSION.md       # decisions, what's left to Claude, what's deferred
    ├── PLAN-NN.md          # the prompt a worker runs verbatim
    ├── RUNBOOK-NN.md       # steps only a human can do, numbered alongside the plans
    ├── SUMMARY-NN.md       # this file existing = plan complete
    ├── VERIFICATION.md     # check results, structured gaps, the commit tested
    └── evidence/           # runtime proof plus a generated INDEX.md, cited by path
```

</details>

<br/>

---

<div align="center">

**Built on the shoulders of GSD, Superpowers and gstack.**<br/>
Potion is a distillation, not a replacement. If you want more machinery, those projects have it.

<sub>MIT licensed · Brewed with Claude Code</sub>

</div>
