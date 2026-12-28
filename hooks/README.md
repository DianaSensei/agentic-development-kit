# Quality-check hooks

The skill library states rules it cannot enforce: `code-review-skill` is described as the self-check
Claude *always* runs before reporting done, and `feature-development` Step 3.1 says the owning
`SKILL.md` *must* be read before code is written. Both are honour-system - a model that forgets or
decides it already knows breaks them silently.

These hooks close that gap. They are deterministic: they run whether or not the model remembers.

## What these hooks check, and what they leave alone

| | Example | Owned by |
|---|---|---|
| Mechanically observable | Was `java-spring-skill/SKILL.md` read in this request? Are there unreviewed code changes? Is there an API key in what was just written? | these hooks |
| Needs judgement | Is the transaction boundary right? Is there an N+1? Does the lock have a TTL? | `code-review-skill`, read and applied by Claude |

The hooks never re-implement the review checklist as regexes. Their job is to make sure the skill that
owns that judgement actually runs.

## The gates

| Hook | Event | Default | What it does |
|---|---|---|---|
| `session-context.sh` | `SessionStart` | on, in opted-in projects | Injects the routing, checkpoint and self-check rules once per session - only in a project that opted in: its `.claude/settings.json` (or `settings.local.json`) enables the plugin, or it has `.claude/quality-check.config.json`. `project-setup` does both. A user-scope install stays silent in every other repository. Non-blocking. |
| `bulk-read-gate.sh` | `PreToolUse` on `Read` | `warn` | A whole-file `Read` over `bulk_read_gate.line_threshold` (default 350) lines is, in `block`, intercepted and redirected to the `bulk-reader` Task subagent (own context, cheap model), which returns only the bullets that answer a specific question instead of the file loading in full at the calling model's rate. A *targeted* read (`offset`/`limit` set) is always let through - Claude already knows which section it needs, and a delegation round trip only adds latency there. No-ops if `bulk-reader` isn't resolvable (see `resolve_agent` in `common.sh`) - nothing to delegate to, nothing to enforce. A read from **inside any subagent** is let through too: hooks fire on a subagent's tool calls as well, a subagent's context is discarded when it reports back (so the saving this gate exists for is already made), and no agent in this plugin carries the `Task` tool to delegate with - `bulk-reader` least of all, since reading the file whole is its entire job. |
| `edit-gates.sh` | `PreToolUse` on edits | `warn` | Two checks in one process, because they share the event, the stdin and the transcript. **Skill gate** (`mode.skill_gate`, any edit): maps the file to its owning skill via `skill_map`, then checks the transcript for a read of that `SKILL.md` **since the last user message** - a read from an earlier request does not count, the file may have changed since. **Checkpoint gate** (`mode.checkpoint_gate`, **code** edits only): inside `feature-development`/`bug-fix`/`refactor`, checks the transcript since that workflow was last invoked for an `AskUserQuestion` with `header` exactly `"Checkpoint"`, so presenting a proposal and moving on no longer passes silently. A path with no Checkpoint invoked after the workflow (`checkpoint_gate.ungated`: `quick-change`, and `directed-change`, where the user's own plan is the approval) ends that scope. Never fires on a documentation write - the plan doc is written before the checkpoint by design. Either half can be `off` while the other blocks. |
| `write-lint.sh` | `PostToolUse` on edits | `warn` | Scans only the newly written text for hardcoded secrets and leftover placeholders. Advisory by protocol: `PostToolUse` cannot block. |
| `check-conventions.sh` | `PostToolUse` on edits | `warn` | Runs the project's own checks - its linters, formatters and rule scripts, listed as `checks` in **its** `.claude/quality-check.config.json` (never the bundled config: running commands is the project's decision) - on the file just written, and hands any failure straight back to Claude while the change is in view. `warn` passes it as context; `block` makes Claude address it before going on. A checker this machine lacks (exit 127) is skipped, not failed. Only `scope: file` checks run here; the workflows run `scope: project` ones with the tests. Format and detection: `project-setup`'s `references/conventions.md`. |
| `quick-change-scope.sh` | `Stop`, while `quick-change` runs | `warn` | The fast path's guard. `quick-change` skips the analyst, architect, plan and Checkpoint because a change is small, local and has one obvious form; this checks the finished diff against that - more than `quick_change.max_files` (3) files or `max_lines` (60) lines, or a path where a mistake is expensive (migrations, auth, payments, CI, API contracts, dependencies, `.claude/`) - and says to take the change back to `workflow-router` for the full workflow. In `warn` this one notice goes to **you** only: the hook stays registered after the change moves to another workflow, and would otherwise misdirect Claude. Once per state of the diff. |
| `lane-guard.sh` | `PreToolUse` on `Edit\|Write\|MultiEdit\|NotebookEdit`, only when the caller is `unit-implementer` | `block` | Keeps a parallel unit inside its lane while it works. The lane is the `lane: [...]` line of the unit's own dispatch prompt, read from its transcript (`<session>/subagents/agent-<id>.jsonl`); an edit outside it, or into the lead's working tree, is denied with the way out (`outside_files_needed`, or a `plan_mismatch`). A plugin-level hook because Claude Code does not run hooks from a plugin agent's frontmatter; the input's `agent_type` tells it who is calling. When the lane cannot be read it warns once and only the lead's-tree rule holds. Shell writes are `lane-check-bash.sh`'s. |
| `lane-check-bash.sh` | `PostToolUse` on `Bash`, only when the caller is `unit-implementer` | `block` | The lane for shell writes. A command cannot be stopped from writing (`sed -i`, a redirect, a generator), so after each one this asks git what the unit's worktree changed - edits, deletions, new files, and commits since the prompt's `base_commit` - and names every path outside the lane, with how to undo it. Ignored files never count. Once per distinct set of stray paths. Shares `mode.lane_guard`. |
| `dispatch-gate.sh` | `PreToolUse` on `Agent\|Task`, only for a `unit-implementer` dispatch | `block` | Denies handing a unit down until feature-development's `references/parallel-units.md` has been read in the session (snapshots, inline tickets, model by tier, no commits on the user's branch) and the prompt carries `lane:` (a JSON array), `base_commit:` and `ticket:` (or `candidate:`). A headless run that dispatched without reading it broke all four. Also, within `feature-development`, denies a direct dispatch of a code-writing Tier-2 specialist (`dispatch_gate.route_through_units`: `java-ecosystem-engineer`, `tauri-react-engineer`) - its task goes through a `unit-implementer` with `specialist`, so it gets a ticket, a lane, a worktree and a model by tier. |
| `quality-gate.sh` | `Stop` | `warn` | Flags - or, set to `block`, refuses to end - a turn that leaves uncommitted **code** changes no review has vouched for, or that were never tested: it wants `quality_gate.review_skill` read and a test run (a Bash command matching `quality_gate.test_command`) after the last code edit. "The tests pass" is the claim an agent most often makes without running them; this checks that they ran, and leaves reporting the result - failures included - to Claude. `require_test_run: false` for a project with no tests. |
| `review-gate.sh` | `Stop` | `warn` | Inside an `independent-review`, holds the turn until `quality_gate.review_skill`'s `SKILL.md` (the checklist the findings are graded against) was actually read - in a test run the reviewer skipped the read and still wrote "Checklists applied: code-review-skill". Fires once per review run and does nothing in any session that is not reviewing. `ADK_REVIEW_GATE` overrides `mode.review_gate` alone; the CI workflow ([`ci/`](../ci/README.md)) sets it to `block`. |

`quality-gate.sh` fingerprints the changed code rather than setting a boolean, so editing code after a
review invalidates it - the next review covers the new state. Documentation-only turns never trip it.

### About the defaults

Every gate but the two for parallel units (`lane_guard`, `dispatch_gate`) ships as `warn`, so
installing this kit changes what you and Claude are *told*, not what is *allowed*: an edit or a read a
gate warns about still goes ahead, with the warning next to its result. That is the safe starting
point: watch each gate on your own project before letting it interrupt anything.

`quality_gate` is the one built to block, and switching it is a one-word config edit. The difference
is not cosmetic:

- `warn` - you see the notice and so does Claude, which gets **one** more turn to act on it, then may
  stop whether or not it did. Bounded twice: the gate exits when `stop_hook_active` says the turn is
  already continuing because of a Stop hook, and it speaks once per state of the change.
- `block` - the turn is held and the reason goes to Claude, which names the skill to read, the diff to
  read it against, and that reading it is what releases the gate. This is the mode in which
  "review before reporting done" is actually enforced.

`skill_gate` and `checkpoint_gate` are the two to be most careful about promoting to `block`: both infer
from transcript structure, which is the likeliest source of a false positive here. `checkpoint_gate`
in particular depends on the workflow skill actually using the literal header `"Checkpoint"` - if you
edit the CHECKPOINT wording in `feature-development`/`bug-fix`/`refactor`, keep that exact string (or
update `checkpoint_gate.header` in config to match).

In `warn`, each gate speaks once per distinct state rather than repeating every turn: the skill gate
once per **request** per skill, the checkpoint gate once per **workflow run**, `quality-gate` once per
fingerprint of the change. Keying either of the first two to the session instead would cancel the very
rule it enforces - after one warning, the rest of the session would go unchecked.

### Why `checkpoint-gate` scopes differently than `skill-gate`

`skill-gate` resets on every user message on purpose - a skill's content can change between requests, so
only a read *in this request* counts. A CHECKPOINT is different: Step 1's interview can span several
user replies before the proposal is even ready, so scoping to "since the last user message" would make
the gate fire on Step 3's very first edit even when the checkpoint was properly asked two turns earlier.
`checkpoint-gate` instead scopes to "since this workflow skill was last invoked" - long enough to cover
a whole workflow run, but short enough that an approval from an *earlier, separate* feature request
doesn't silently satisfy a brand new one once the skill is invoked again.

It also only gates **code** writes (the same `code_extensions` pattern `quality-gate` uses), never
documentation. This was a real bug caught by actually running the wired-up workflow end to end, not
something reasoned out in advance: Step 2 itself must write `docs/plans/<slug>.md` *before* the
checkpoint runs - present the proposal, then ask - and the first version of this gate fired on that
exact write, because it didn't yet distinguish a plan document from an implementation file.

That same test run also showed the gate earning its keep: `solution-architect` returned two proposals
requiring a real architectural decision (cache strategy for a promotion-evaluation hot path), the main
thread wrote up the checkpoint clearly as a 3-option question in its final chat message - but never
actually called `AskUserQuestion` with `header: "Checkpoint"`, presenting it as prose instead. In
`block` mode, this gate would have caught exactly that gap and held Step 3 until the literal call was
made; in the default `warn` mode it recorded the gap without stopping anything. That's the gap this
hook exists to catch - presenting a checkpoint clearly is not the same as the transcript proving it was
actually asked.

## Where each gate is configured

Split deliberately:

- **`hooks/hooks.json`** (this plugin's own hook manifest) - `session-context`, `write-lint`,
  `bulk-read-gate`, and `review-gate`. `review-gate` is here rather than in `independent-review`'s
  frontmatter because frontmatter hooks register only when a skill is invoked through the Skill tool, and
  the CI reviewer may only `Read` its `SKILL.md`; it checks the transcript for a review itself and
  no-ops everywhere else. Global, registered automatically wherever the plugin is enabled, no per-project
  setup. `session-context` and `write-lint` never block; `bulk-read-gate` can, in `block` mode - but
  each Read is an independent, retryable action rather than something that can trap a session, so it
  is safe to register globally the same way. `review-gate` can block too, at most once per review run, so it cannot
  trap one either.
- **Frontmatter of `feature-development`, `bug-fix`, `refactor`** - `edit-gates` (both halves) and
  `quality-gate`. Frontmatter hooks are registered when the skill is invoked, so the blocking gates apply
  exactly while a code-changing workflow is running, and the rule lives next to the prose it enforces.

Every command in both places is written as `"${CLAUDE_PLUGIN_ROOT}/hooks/<script>.sh"`, quotes
included - the plugin install directory, resolved by Claude Code at hook-invocation time - never
`${CLAUDE_PROJECT_DIR}`. Without the quotes, an install path containing a space (common on macOS and
Windows) splits the command and every hook exits 127 - silently, since the gates fail open.
`claude plugin validate --strict` flags it, and CI runs that on every pull request.
The scripts themselves still act on `${CLAUDE_PROJECT_DIR}` (the project the plugin is enabled in) for
everything project-specific: git state, `.claude/state/`, and a project's own config override.

## Configuration

`quality-check.config.json`, all keys optional. The plugin ships a default at `hooks/quality-check.config.json`;
a project overrides it without forking the plugin by dropping its own copy at
`.claude/quality-check.config.json` in the project root - if that file exists, it wins over the
bundled default entirely (not merged field-by-field).

- `mode.<gate>` - `off` | `warn` | `block`.
- `session_context.general_guidelines` - `true`/`false`, default `false`. A fixed block of one team's
  engineering/style conventions (em dash, commit co-author, CHANGELOG.md, Markdown
  one-sentence-per-line, quality over dev cost, E2E-first bug fixes, pixel-perfect UI, fix adjacent
  lint/test issues you notice) that `session-context.sh` can add to its reminders. Some of it
  conflicts with other teams' conventions, so a project turns it on deliberately in its own config.
- `checks` - the project's convention checks, `{name, run, match, scope, timeout}`; read only from the
  project's own config. See `check-conventions.sh` above.
- `skill_map` - ordered `{match, skill}` rows; first ERE match against the repo-relative path wins.
  The skill is looked up across the kit's plugins (`kit_roots` in `common.sh`): this core, then the
  stack plugins (`adk-backend`, `adk-desktop`, `adk-architecture`) that are installed for the user
  or for this project, per Claude Code's install registry. A row whose skill is in a stack plugin
  this project does not have is skipped, never enforced.
  **Edit this per project**: remove stacks you do not use, add your own.
- `checkpoint_gate.header`, `.workflows`, `.ungated` - the exact `AskUserQuestion` header to look for,
  which workflow skills' Step 3/4 it gates, and the paths with no Checkpoint that end a gated
  workflow's scope when invoked after it.
- `code_extensions` - what the Stop gate counts as code.
- `quality_gate.review_skill`, `.max_blocks`, `.require_changelog`, `.require_experience_log`.
  The artifact checks are off by default: a small refactor legitimately produces neither file.
- `write_lint.secret_patterns`, `.placeholder_patterns` - POSIX ERE, matched case-insensitively.
- `ADK_BULK_READ_GATE` (environment, e.g. `"env": {"ADK_BULK_READ_GATE": "off"}` in
  `~/.claude/settings.json`) - overrides `mode.bulk_read_gate` for one person in every project, for
  someone who wants whole files read and quoted rather than summarised.
- `bulk_read_gate.line_threshold` - lines above which a whole-file `Read` is redirected to
  `bulk-reader`. `.exclude` - EREs (repo-relative path) for files that must always be read whole
  regardless of length, e.g. a lockfile you're diffing rather than summarizing. `SKILL.md` ships in
  that list on purpose: `skill_gate` is satisfied only by a genuine `Read` of the file (see
  `skill_ref_pattern`), which a `bulk-reader` summary is not, so with both gates on `block` an
  over-threshold skill would be unreadable and its files unedittable at the same time.

Overrides, in order of bluntness: `QUALITY_CHECK_MODE=off` in the environment forces every gate off;
a project's own `.claude/quality-check.config.json` overrides the mode/skill_map/patterns for that
project only; `.claude/settings.local.json` (gitignored) can disable or reconfigure the plugin's hooks
on one machine; disabling the plugin (`/plugin`) or `"disableAllHooks": true` turns off everything.

## Operating rules these scripts follow

- **Fail open, always.** No `jq`, an unreadable transcript, no git repo, malformed config - exit 0
  silently. A quality gate must never be the reason someone cannot get work done. This is verified for
  each script.
- **Bounded blocking.** `quality_gate.max_blocks` (default 2) caps how many times one session may be
  held; `stop_hook_active` is honoured. A gate that can trap a session is worse than one that misses.
- **No network, no writes outside the target project's `.claude/state/`.** These scripts run with the
  user's permissions in every project the plugin is enabled in, so they stay short and readable on
  purpose, and never touch the plugin's own install directory.

State lives in the target project's `.claude/state/` (gitignored there): `reviewed` holds the
fingerprint of the last reviewed change; `<session>.blocks` counts holds; `warned` and
`<session>.skillgate.<skill>` suppress repeat warnings.

## How a project adopts this without forking it

Nothing to copy. Enable the plugin (see the root [`README.md`](../README.md#install)) and its skills,
agents, and hooks are active in that project immediately. To tune the hooks for that project's actual
stack, drop a `.claude/quality-check.config.json` in the project root with just the overrides needed -
see Configuration above; the plugin's bundled `hooks/quality-check.config.json` stays untouched as the
fallback for every project that doesn't override it.

Requires `bash`, `git`, and `jq` on the machine running Claude Code. Without `jq` every hook silently
does nothing.

## Checking them

`/hooks` lists what is registered and which file it came from. `CLAUDE_CODE_DEBUG=1` logs execution.
To exercise one by hand, feed it the event JSON on stdin:

```bash
echo '{"hook_event_name":"Stop","session_id":"t","stop_hook_active":false}' \
  | CLAUDE_PROJECT_DIR=$PWD CLAUDE_PLUGIN_ROOT=/path/to/agentic-development-kit \
    /path/to/agentic-development-kit/hooks/quality-gate.sh; echo "exit=$?"
```

Run from inside a checkout of this plugin itself, `CLAUDE_PLUGIN_ROOT` can be omitted - the scripts
fall back to resolving it from their own location on disk.
