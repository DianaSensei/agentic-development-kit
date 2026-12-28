---
name: feature-development
description: End-to-end workflow for building a new feature - requirements analysis, solution proposal, implement/test/fix loop until quality bar is met, then reporting and knowledge capture. Fully technology-agnostic - invokes whichever technical skills the task needs. Works for any project or stack.
argument-hint: "[feature request description]"
hooks:
  PreToolUse:
    - matcher: "Edit|Write|MultiEdit|NotebookEdit"
      hooks:
        - type: command
          command: "\"${CLAUDE_PLUGIN_ROOT}/hooks/edit-gates.sh\""
          timeout: 15
          statusMessage: "Checking the owning skill was read and the CHECKPOINT confirmed..."
  Stop:
    - hooks:
        - type: command
          command: "\"${CLAUDE_PLUGIN_ROOT}/hooks/quality-gate.sh\""
          timeout: 30
          statusMessage: "Quality gate..."
---

# Feature Development Workflow

Runs as a single agent, sequentially. Holds no technology-specific knowledge - implementation detail
(language, framework, database, messaging) comes from whichever technical skill matches the task.

Input: `$ARGUMENTS`

**After the conversation is compacted**, read the current step's reference again: this file is carried
over, the references are not. If this file now ends before `## Boundaries`, invoke the skill again.

## Depth

`workflow-router` hands off at **light** or **full** depth (its tiers); invoked directly, pick by the same
rules. Light depth keeps the decision and the checks and drops the ceremony:

| | Light | Full |
|---|---|---|
| Step 1 analysis | inline: requirement, 3-6 acceptance criteria, open questions | `business-analyst` agent |
| Step 2 proposal | inline: the approach, the alternative and the rubric dimension it loses on, the files it touches - in the profile's `## Feature` shape when it has one | `solution-architect` agent, 1-3 proposals rated on the tradeoff rubric |
| Plan file, intent back-fill | plan only if the user wants one, or their profile's `## Documents` asks for one at this size; no back-fill | both |
| Tickets | none - you build it yourself | one per task of the chosen proposal, checked |
| CHECKPOINT | **required** | **required** |
| Step 3-4 | as written (skills read, tests, checks, fix loop, report) | as written |
| Step 5 | experience log only | all of it |

Escalate to full depth the moment light depth finds what the tier did not see: an open question that
reopens the scope, a second service, an expensive path. Say so in one line.

## Step 0 - Discover Context

Read `CLAUDE.md`, memory/MCP if connected, and the existing code relevant to the request. If
`workflow-router` just read these before handing off, reuse that rather than re-reading.

**Known dead ends**: search `docs/knowledge/experience-log.md`, if it exists, for entries whose `Area` or
cause matches this request - `grep`, not a whole-file read. An approach it lists as "did NOT work" is
ruled out unless you can say what differs this time; name the entries you used in the plan. Method:
`references/report-and-logs.md` → "Reading the Log".

**The person's profile**: the working profile `reflect` keeps (loaded from `~/.claude/CLAUDE.md`; on
disk at `$ADK_PROFILE_DIR/profile.md`, default `~/.claude/adk-profile/profile.md`), or the same sections
written into `~/.claude/CLAUDE.md` directly. Its `## Feature` section sets what the CHECKPOINT shows,
`## Design` the order the design is reasoned in, `## Code style` how Step 3 writes code. The project's
`CLAUDE.md`, `REVIEW.md` and checks win over it; it wins over this skill's default shapes. No profile,
or no such section → the defaults below.

**A ticket** the request names (a key like `PROJ-123`, or a link) is read and linked as
`workflow-router` → "A ticket in the request" says - reuse what the router read. Its milestones -
waiting for approval at the CHECKPOINT, started once approved, done at the final report - go to the
ticket as `task-tracker` says.

**Sources**: every decision this workflow puts to the person names what it rests on, in a form they can
check - the request, the ticket, a PRD or ADR, the code, official documentation for the version in use -
`references/sources.md`. Search the project's own documents for this area now (`docs/decisions/`, PRDs,
specs and design docs under `docs/`, what the ticket links), so the later steps can cite them.

**Starting from an intent**: if the request names `docs/intents/<slug>.md` (written by
`intent-capture`), read it in full. Its Problem, Desired outcome, Success signal, Non-goals,
Constraints, and Open questions are the raw request for Step 1, and its slug is `<feature-slug>` for
every file this workflow writes. Check `status` first:
- `accepted` → proceed.
- `draft` / `proposed` → nobody has decided to build it yet. Ask the user to accept it (record that per
  `intent-capture`'s Decide mode) or stop; building it silently skips the decision the file exists to
  record.
- `rejected` / `done` / `superseded` → stop and tell the user what the file says.

`references/` hold requirement-gathering *method*, not technology - load each when its step names it, and
`sources.md` now, because every step after this one cites by it.

**Optional pre-discovery**: a feature across 3+ layers, an unfamiliar codebase, or missing technical facts
→ parallel Task subagents on the relevant technical skills *before* Step 1
(`references/interview-questions.md` → "Multi-Agent Pre-Discovery"). Skip it for a well-scoped feature.

## Step 1 - Requirements Analysis (`business-analyst`, confirmed with the user here)

**Light depth**: skip the agent. State the requirement, 3-6 acceptance criteria and any open question in
the conversation, resolve the questions with the user, and go to Step 2. The rest of this step is full
depth.

Launch the `business-analyst` subagent (Task tool) with the raw request plus whatever Step 0 found, on
`models.plan` (`references/tickets.md` → "Who builds what"). It carries **no `Edit`/`Write`**. What it
returns, and how: `references/full-depth-proposal.md` → "Step 1".

A subagent can't ask the user anything, so that stays here in the main thread: resolve every
`open_questions` entry, and any `feasibility_verdict` that isn't `feasible`, with the user before
proceeding - never guess at intent. `AskUserQuestion` wherever the likely answers are enumerable
(`references/interview-questions.md`), open chat only when they are not. Fold the answers back in before
Step 2.

No intent in Step 0, at full depth → back-fill `docs/intents/<feature-slug>.md` now (same reference), so
every plan and changelog has an intent to point back to. Problem and outcome only.

## Step 2 - Solution Proposal (`solution-architect`, refined and checkpointed here)

**Light depth**: skip the agent and the plan file (unless the user wants it). Present one proposal
inline - the approach, the strongest alternative and the rubric dimension it loses on
(`references/tradeoff-rubric.md`, with the evidence: "loses on `reversibility`: it rewrites the
`orders` table, `db/schema.sql:40`"), the acceptance criteria, the files it touches - then the
CHECKPOINT below, which light depth never skips. Every decision in it names its source
(`references/sources.md`); one with none is a question for the person. When the profile has a
`## Feature` section, the proposal follows its shape instead - its items, in its order - with the
alternative and the files folded in where they fit.

**Full depth**: read `references/full-depth-proposal.md` in full first - what each agent is given, how its
output is checked and what the plan must hold. In order:

0. **Priorities first**: the order of the tradeoff dimensions and where each position comes from, set
   before anyone proposes anything (`references/tradeoff-rubric.md` → "Priorities").
1. **Launch `solution-architect`** (Task tool) on `models.plan`, passing the priorities, the rubric's path
   and the available Tier-2 agents. Check its output with `scripts/check_proposals.py` before anyone sees
   it; what is still missing after one round is shown as `unknown`, never filled in from memory.
2. **Write every proposal**, brought up to the documentation bar, to `docs/plans/<feature-slug>.md`
   (`references/specification-template.md`), opening with `Intent: docs/intents/<feature-slug>.md`, and
   list tasks that can be built at the same time under `## Parallel units`.
3. The architect may mark one `recommended` - relay it, but never choose on the user's behalf.

**CHECKPOINT (required)**: present the full proposal, opening with a summary in plain words - the
recommendation, what it changes, the dimension it wins on, what it costs, and what the person must
decide, each with its source. Then the details: the profile's `## Feature` items when it has that
section; at full depth, the table from `check_proposals.py --table` and the priorities with their
sources (fixed in step 0, before any proposal - showing them after the summary changes the reading
order, not when they were set). The same table goes in the plan as `## Tradeoffs`. The profile's
`## Report`, when it has one, sets this order instead. Then confirm via `AskUserQuestion` with `header`
set exactly to `"Checkpoint"` (options: one per proposal, plus "Revise" - free text always available via
"Other"; at full depth, when two proposals are close and building would settle it, also "Build the top
two and compare" - `references/compare-builds.md` says when, and its cost). Do not proceed to Step 3
without explicit confirmation. Presenting is not confirming - Step 3 is
gated on this literal call, so moving on after merely presenting will be caught.

**Once the user decides**, at full depth, follow `references/full-depth-proposal.md` → "Step 2,
after the CHECKPOINT": the plan marks the chosen proposal, the intent goes `in-progress`, and `solution-architect`
writes one **ticket** per task, checked with `scripts/check_tickets.py` and added to the plan as
`## Tickets` (`references/tickets.md`). A ticket that changes what was approved - a new file, a changed
acceptance criterion - goes back to the person, not into the plan. When the user said why they chose,
keep their reason in their words and, if they have a personal profile, note it there as a `checkpoint`
signal (`reflect`'s Note mode); never ask for a reason just to record one.

## Step 3 - Implement + Test (loop until the quality bar is met)

With three or more tickets or tasks, keep the session's task list (`TodoWrite`, or
`TaskCreate`/`TaskUpdate`) one item per task, updated as each starts and ends, so the person can follow;
a task that blocks is reported at once, in the profile's `## Report` order when it has one, not saved
for the end.

### 3.1 Implement

At full depth each task has a ticket: build it as ticketed, yourself or through a unit, and treat a
ticket that proves wrong - a cited line that is not there, a pattern that does not match, a test that
cannot pass inside its files - as a `plan_mismatch` to resolve, never a thing to work around
(`references/tickets.md` → "When the path is wrong").

Before writing any code covered by a technical skill (Java/Spring part → `java-spring-skill`, DB part →
`database-skill`), you MUST `Read` that skill's full `SKILL.md` first. A name never substitutes for its
actual content. Multiple skills in one task → read all of them fully before writing any code for it, not
read-one-code-some-read-the-next. Once read, follow it exactly rather than improvising from general
background knowledge.

**A behavior of a library or language** that the code will rely on and the plan did not settle is
checked against its official documentation for the version in use before the code is written, and named
in the report with the link and one quoted line (`references/sources.md`) - never written from memory.

**A read only counts within the SAME request.** For a NEW user request, re-read the skill from scratch
even if you remember reading it a turn ago - the user may have edited it since.

**Working with agents** - a task assigned to a Tier-2 agent, "Build the top two and compare", or a plan
with a `## Parallel units` section: read `references/building-with-agents.md` in full before the first
dispatch. What always holds:
- **Designers** (`api-spec-designer`, `data-storage-architect`) are dispatched directly and write nothing;
  you write their API contract to `docs/api/` before any code.
- **Implementers** (`java-ecosystem-engineer`, `tauri-react-engineer`) never write code by direct
  dispatch here: their task goes through a `unit-implementer`, or you build it yourself.
- **Parallel units** are built in waves, each unit in its own git worktree, only after reading
  `references/parallel-units.md` in full. The dispatch gate holds a dispatch without it.
- **Every dispatch states `skill_paths:`** - that literal label, with the absolute path of each
  `SKILL.md` the task needs.

Anything without a matching Tier-2 agent is implemented directly under the read-the-`SKILL.md` rule
above.

### 3.2 Test

Write and run tests per the relevant technical skill. Check results against every Step 2 acceptance
criterion, every listed edge case, the Definition of Done, and the **quality bar**
(`references/definition-of-done.md`): tests pass, no open severe defects, coverage adequate for every
important AC - a token test that skips an AC doesn't count.

At full depth, check **conformance** before calling the tests enough: `check_conformance.py` from the
project root against the plan's tickets, then your own read of each ticket against its diff - interface,
pattern, tests, `must_not` (`references/tickets.md` → "Conformance"). A difference is a defect for the
fix loop, or a `plan_mismatch` resolved after the fact and reported.

Also run every `scope: project` entry of `checks` in `.claude/quality-check.config.json` (type
checker, build-level linters): a failure there is a defect like a failing test, and it goes through the
fix loop the same way. The file-scope checks already ran on each write (`check-conventions` hook);
never disable or loosen a check to get past it - a check you believe is wrong is the user's call.

### 3.3 Fix loop (when the bar isn't met)

For EACH distinct issue:

1. Diagnose, fix, re-run its tests - **attempt #1**.
2. Still failing → retry, incrementing that issue's counter (#2, #3...).
3. **Maximum 5 attempts per issue.** After the 5th, STOP - don't try again. Raise it to the user: the
   issue, what was tried each attempt, why it's still unresolved, and what decision is needed (different
   approach, accept a limitation, more information).
4. A new, distinct issue gets its own counter and its own 5 attempts. Never pool counts across issues.
5. Once resolved, re-run ALL relevant tests to confirm nothing else broke, then return to 3.2.

Repeat 3.1 → 3.2 → 3.3 until quality bar, AC, and DoD are all met, OR an issue must be raised to the user
- stop the workflow there, never call it done unilaterally.

## Step 4 - Final Report (required)

Template: `references/report-and-logs.md` → "Final Report Template", in the profile's `## Report` order
when it has one. At minimum: AC/DoD items met vs. not met; risks/issues encountered throughout,
including ones already fixed and any raised to the user; files changed; fix attempts used per issue, so
the user can see the actual difficulty. At full depth, also each ticket's tier and the model that built
it, every `plan_mismatch` with how it was resolved, and the conformance table.

No checkpoint here - go straight to Step 5 (logging is low-risk and easy to amend if the user's feedback
changes something).

## Step 5 - Knowledge Capture (immediately after Step 4)

Light depth: item 3 (experience log) only; the commit and the conversation are the record.

Templates for both files: `references/report-and-logs.md`.

1. Memory/MCP if connected: key decisions and the final outcome.
2. `docs/changelog/<feature-slug>.md` - derived from `docs/plans/<feature-slug>.md` (chosen proposal + its
   diagrams, updated if the design shifted during implementation), plus the rationale for choosing it,
   final AC/DoD status, remaining risk, and files changed. It records what was ACTUALLY built; the plan
   records what was proposed.
3. **Experience log (required, cumulative, never overwritten)**: append one entry per Step 3.3 issue -
   fixed or not - and one per correction the user made to your work in this run, to
   `docs/knowledge/experience-log.md`, using the reference's template (each entry names its `Class`).
   Step 0 of the next workflow searches it, so a known dead end is not retried.
   Each entry carries `Scope: project | personal`; a `personal` one is also noted in the user's profile
   as a signal, if they have one (`reflect`'s Note mode), and never promoted into the project.
   **Then promote repeats**: a `project` class now in the log twice or more, covered by no check and no
   `CLAUDE.md` line, gets one proposal - a check when a machine can see the mistake, otherwise one
   `CLAUDE.md` line - never written without a yes. How to ask, write and log it: the reference →
   "Promoting a Repeat to CLAUDE.md".
4. `docs/intents/<feature-slug>.md`: `status: done`, `changelog: docs/changelog/<feature-slug>.md`,
   `updated`, and a Decision log line. A workflow stopped at an issue raised to the user never gets
   here, so its intent stays `in-progress` - which is accurate.

## Boundaries

- Owns the *workflow* only: every technical detail comes from the matching skill, read in full at the
  point it's applied (3.1); test design beyond *what* and *when* is that skill's, or `test-master`'s.
- Steps 1-2 run as subagents so requirements and design happen with no `Edit`/`Write` available. Step 3
  runs in the main thread, gated by `skill-gate`/`checkpoint-gate`/`quality-gate`.
- **New capability or intentionally changed behavior only.** Behavior that is wrong today is `bug-fix`'s,
  even when phrased as "improve X"; a change that must not alter behavior is `refactor`'s.
- If the user wants only a requirements document with no implementation, say so after the CHECKPOINT
  instead of silently continuing into Step 3.
- No dedicated security or architecture review beyond reaching the DoD - deeper passes go to
  `security-skill`, `architecture-designer`, or `solution-design-principles` (SOLID,
  coupling/cohesion, Well-Architected, 12-Factor) before the thing is built.
