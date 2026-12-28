# Full-Depth Proposal

How Steps 1 and 2 run at full depth: what the two agents are given and return, how their output is
checked, what the plan must hold, and what happens once the person has chosen. Light depth uses none of
this.

## Step 1

Launch the `business-analyst` subagent (Task tool) with the raw request plus whatever Step 0 found, on
`models.plan` (`tickets.md` → "Who builds what"). It
runs on `Read, Grep, Glob, Bash` only - **no `Edit`/`Write`, so this step is architecturally unable to
touch code**, not merely told not to. It returns `requirement_clarified`, `feasibility_verdict`,
`draft_acceptance_criteria`, `draft_edge_cases`, `draft_definition_of_done`,
`impact_assessment_preliminary`, `assumptions`, `open_questions` (contract:
`agents/business-analyst.md`).

A subagent can't ask the user anything - `AskUserQuestion` is unavailable to it by design - so that stays
here in the main thread:

- Non-empty `open_questions`, or a `feasibility_verdict` that isn't `feasible`: resolve each with the
  user before proceeding, never guess at intent. Use `AskUserQuestion` wherever the likely answers are
  finite and enumerable (framing per category in `interview-questions.md` - PM lens: user
  value, scope, priority; Dev lens: feasibility, security, performance, edge cases); open-ended chat only
  when the answer space genuinely can't be enumerated.
- Fold the answers back into `business-analyst`'s output before Step 2. Re-invoke it only if the answers
  substantially reopen a `not_feasible_as_stated` verdict.

No intent in Step 0, at full depth → back-fill one now, so every plan and changelog has an intent to point back to:
write `docs/intents/<feature-slug>.md` from `intent-capture`'s `references/intent-template.md` (in this
plugin's `skills/`), filled from the confirmed Step 1 output. Status `accepted`, originator the user,
Decision log line "back-filled from the request; accepted by asking to build it". Problem and outcome
only - acceptance criteria stay in the plan.

## Step 2, before the CHECKPOINT

0. **Priorities first.** Before anyone proposes anything, set the order of the tradeoff dimensions for
   this change and where each position comes from: a requirement or constraint from Step 1, then
   `tradeoffs.priorities` in `.claude/quality-check.config.json` or `CLAUDE.md`, then the person's "How
   I decide" profile lines, then the default (`tradeoff-rubric.md` → "Priorities"). Stated
   before the proposals, the order cannot be bent to fit the favourite.
1. Launch `solution-architect` (Task tool), on `models.plan`, with Step 1's finalized output. Also
   read-only (`Read, Grep, Glob`, plus `WebFetch`/`WebSearch` so a claim about a library or a partner
   API cites its documentation for the version in use rather than memory - no `Bash`, no
   `Edit`/`Write`). Returns one or more `proposals`, each with sequence/flow diagrams, trade-off
   analysis, architecture decisions, finalized AC/edge cases/DoD, and a `task_breakdown` assigning work
   to Tier-2 agents where one exists (contract: `agents/solution-architect.md`). Pass it `priorities`
   (step 0) and `rubric_path` - the path of
   `tradeoff-rubric.md`, next to this file - and, when the profile has them,
   `person_notes`: its `## Design` and `## Code style` lines, verbatim.

   **Check what comes back** against the rubric before anyone sees it: save the output to a file outside
   the repository and run `python3 <this skill's dir>/scripts/check_proposals.py <file>`. Problems
   (a skipped dimension, a rating without evidence, a recommendation that hides its costs, one proposal
   with no alternative) go back to the architect once, with `SendMessage`; whatever is still missing is
   shown at the CHECKPOINT as `unknown`, never filled in by you from memory.

   **Pass it the available Tier-2 agents** - name and description of each - in the prompt. A subagent's
   working directory is the user's project, so it cannot find this plugin's `agents/` directory on its
   own; you can, because you already resolved where this skill was read from. Without this the
   agent finds nothing and returns a `task_breakdown` with no assignments, which looks exactly like a
   feature that needed none.
2. Bring each proposal up to this workflow's documentation bar - `solution-architect`'s contract doesn't
   require these, so add them where they actually apply:
   - Acceptance criteria restated as EARS functional requirements (`ears-syntax.md`), checked
     against INVEST (`acceptance-criteria.md`).
   - An Architecture/Component diagram if system boundaries change or a service is added/removed; an ERD
     if the data model changes. `diagram-guide.md` has the mandatory/conditional/skip rules -
     don't add a diagram type the change doesn't call for.
   - An Error Handling table (condition → response/status → message) for new logic.
   - Non-functional requirements where a concrete constraint exists. Never invent a number - write "needs
     confirmation" instead.
3. Write every refined proposal to `docs/plans/<feature-slug>.md` per
   `specification-template.md`, opening with a line `Intent: docs/intents/<feature-slug>.md`.
   This is the durable record; it does not replace presenting the proposal to the user in conversation.
4. `solution-architect` may mark one `recommended` - fine to relay, but never choose on the user's behalf.
5. **Parallel units**: where `task_breakdown` has two or more substantial tasks that can run at the same
   time - no `depends_on` between them, disjoint `files` - list the plan's units under
   `## Parallel units` (id, task, files, depends on) and name the waves they form when you present it.
   The CHECKPOINT then approves building them in waves (3.1); a plan without the section is built
   sequentially. Rules: `parallel-units.md`.

## Step 2, after the CHECKPOINT

Immediately after the user decides: update `docs/plans/<feature-slug>.md` - chosen proposal to the top,
marked (`## ✅ Chosen: <name>`); rejected ones below, each wrapped in
`<details><summary>Rejected: <name></summary> ... </details>` so they render collapsed. In
`docs/intents/<feature-slug>.md` set `status: in-progress`, `plan: docs/plans/<feature-slug>.md`,
`updated`, and add a Decision log line naming the chosen proposal. When the user said why they chose it,
keep their reason in their words on that line - and, if they have a personal profile
(`~/.claude/adk-profile/`), note the choice there as a `checkpoint` signal (`reflect`'s Note mode),
naming the dimensions it traded: `chose "<A>" over "<B>" - reversibility over performance_and_scale -
"<their words>"`. A choice against the recommendation, or a reordered priority, is always worth that
signal. Do not ask for a reason just to record one.

**Tickets (full depth)**: the approved path becomes work an implementer follows without redesigning it.
Resume `solution-architect` (`SendMessage`; a fresh call with the chosen proposal inline if it is gone)
with `mode: tickets`, the chosen proposal's id, the person's decision notes, and `tickets_path` - the path
of `tickets.md`, next to this file. It returns one ticket per task: the exact
`interface`, a `follow_pattern` at a `path:line`, the `tests` as Given/When/Then, `must_not`,
`done_when`, `stop_if`. Save them outside the repository and run `python3 <this skill's
dir>/scripts/check_tickets.py <file>`: a missing interface, pattern or test goes back once (a wording
fix you may make yourself), then each ticket is graded **tight** or **loose**. Add them to the plan as `## Tickets`: the checked JSON verbatim in a ```` ```json ```` block,
then the tiers. A ticket that changes what was approved -
a new file, a changed acceptance criterion - goes back to the person, not into the plan. Method, tiers
and why: `tickets.md`.
