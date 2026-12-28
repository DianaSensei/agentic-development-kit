# Skills

A library of [Claude Code Skills](https://docs.claude.com/en/docs/claude-code/skills) - each
subdirectory is one skill: a `SKILL.md` (name, description, and core method) plus, for most skills, a
`references/` folder of detail loaded only when actually needed. Claude Code surfaces every skill's
name and description automatically and picks the matching one for a given task - nothing here needs to
be invoked by hand.

**Four plugins, one library.** This directory holds the ADLC core's skills (the
`adk-adlc` plugin). The technical skills ship as separate plugins from the same
marketplace, so a project installs only the stacks it uses: `adk-backend`
([`plugins/adk-backend/skills/`](../plugins/adk-backend/skills/)), `adk-desktop`
([`plugins/adk-desktop/skills/`](../plugins/adk-desktop/skills/)) and `adk-architecture`
([`plugins/adk-architecture/skills/`](../plugins/adk-architecture/skills/)). The tables below list
all of them together, linked to where each lives.

## How This Library Is Organized

Two different kinds of skill live side by side here, and it matters which kind you're looking at:

- **Workflow orchestrators** - own an entire task end-to-end (interview → propose → implement/test loop
  → report → knowledge capture). They hold no technology-specific knowledge themselves; they read the
  matching technical skill's full content at the point of applying it.
- **Technical/knowledge skills** - everything else. Each owns one technology or one discipline in
  depth, and is read in full by an orchestrator (or invoked directly) when that specific expertise is
  needed.

The three workflow orchestrators carry hooks in their frontmatter: while one of them is running, a
`PreToolUse` gate checks that the technical skill owning a file was read in the current request before
that file is edited, and a `Stop` gate checks that `code-review-skill` was run on the diff before the
change is reported done. Both warn by default and can be set to block. See [`hooks/README.md`](../hooks/README.md).

`workflow-router` is the entry point for any code-writing request - it hands a request that already
carries the user's plan to `directed-change`, and otherwise classifies it and hands off to the right
orchestrator, so in practice you rarely need to name a workflow skill yourself.

## Workflow Orchestrators

| Skill | Use For |
|-------|---------|
| [`workflow-router`](./workflow-router/SKILL.md) | First stop for any "write or change code" request - classifies it as a new feature, a bug fix, or a refactor, picks the depth the change deserves (quick, light or full), then hands off |
| [`directed-change`](./directed-change/SKILL.md) | The user brought the plan - steps, approach, files: carried out as given, in their order, with the machine checks still on and no analyst, architect, proposals or Checkpoint (their plan is the approval). Stops with `path:line` evidence when a step contradicts the code, needs a decision the plan does not make, or carries a risk it does not mention |
| [`quick-change`](./quick-change/SKILL.md) | The fast path: a small, local change with nothing to decide, done directly - owning skill read, convention checks, tests and self-review still enforced; no agents, plan or Checkpoint. A Stop hook sends it back if the diff outgrows it |
| [`feature-development`](./feature-development/SKILL.md) | New capability or an intentional behavior change, start to finish |
| [`bug-fix`](./bug-fix/SKILL.md) | Current behavior is actually wrong - reproduce, confirm root cause, fix, postmortem |
| [`project-setup`](./project-setup/SKILL.md) | Setting a repository up for this kit in one pass - `CLAUDE.md`, `REVIEW.md`, `CODEOWNERS`, a committed `.claude/settings.json` (secret deny rules, lockfile protection, the kit enabled for everyone), the quality-check config, the code host's MCP server and the CI reviewer for GitHub or GitLab. Adds to existing files, never overwrites |
| [`refactor`](./refactor/SKILL.md) | Structure/performance/maintainability improvement with external behavior required to stay 100% identical |

## Personal

| Skill | Use For |
|-------|---------|
| [`reflect`](./reflect/SKILL.md) | The user's own working profile - how they decide, design, write, review and want to be worked with - learned from their corrections, Checkpoint choices, rewrites of agent-written code and review comments, approved line by line, kept in their private repository and loaded into every session. Its `## Feature`, `## Investigation` and `## Refactor` sections shape how the workflows lay out their analysis, `## Report` the order of every report, `## Task tracking` how tickets are read and updated, `## Documents` which documents are written; it overrides the kit's general heuristics (never a project's rules) |

## Workspace

| Skill | Use For |
|-------|---------|
| [`worktrees`](./worktrees/SKILL.md) | The user's parallel work organized by task - one folder per task under a root they chose, holding a git worktree of every repository the task touches on one branch. Starts a task across repositories at once, shows every task's state across all projects, syncs each with its base, runs a command in each, removes finished tasks without losing work |

## Requirements & Design

| Skill | Use For |
|-------|---------|
| [`intent-capture`](./intent-capture/SKILL.md) | An idea, pain point, or alert not yet being built - records the problem, evidence, and desired outcome as `docs/intents/<slug>.md` (no solution, no code), reviews the intent backlog, and records accept/reject decisions. The workflows above take an intent as their input |
| [`architecture-designer`](../plugins/adk-architecture/skills/architecture-designer/SKILL.md) | System design, from a single service to distributed microservices decomposition, deployment topology (VM/cloud/hybrid), ADRs |
| [`solution-design-principles`](../plugins/adk-architecture/skills/solution-design-principles/SKILL.md) | SOLID, DRY/KISS/YAGNI, method decomposition (SLAP), Command-Query Separation/TOCTOU, Well-Architected pillars, 12-Factor, VM/cloud portability - judging whether a design/codebase follows sound engineering principles |
| [`api-contract-skill`](../plugins/adk-backend/skills/api-contract-skill/SKILL.md) | REST/GraphQL/RPC/async message contract design, before implementation |
| [`ui-ux-design-skill`](../plugins/adk-desktop/skills/ui-ux-design-skill/SKILL.md) | UI/UX design (usability, accessibility, responsive/cross-platform) before implementation |
| [`legacy-modernizer`](../plugins/adk-architecture/skills/legacy-modernizer/SKILL.md) | Legacy and inherited codebases: reverse-engineer a spec from an undocumented system, then plan the incremental migration (strangler fig, branch by abstraction) |
| [`technical-proposal-writer`](../plugins/adk-architecture/skills/technical-proposal-writer/SKILL.md) | Writing/reviewing a technical proposal, RFC, or "đề xuất kỹ thuật" that argues a decision to stakeholders - problem, alternatives, risks, plan, timeline |

## Language & Framework Implementation

| Skill | Use For |
|-------|---------|
| [`java-spring-skill`](../plugins/adk-backend/skills/java-spring-skill/SKILL.md) | Java + Spring Boot business logic, data access, security, cloud/resilience, package structure, code style |
| [`rust-engineer`](../plugins/adk-desktop/skills/rust-engineer/SKILL.md) | Idiomatic Rust - ownership, lifetimes, traits, async/tokio |
| [`tauri-react-skill`](../plugins/adk-desktop/skills/tauri-react-skill/SKILL.md) | Tauri (Rust backend) + React (frontend) desktop app implementation |

## Data & Messaging Infrastructure

| Skill | Use For |
|-------|---------|
| [`database-skill`](../plugins/adk-backend/skills/database-skill/SKILL.md) | RDBMS (Oracle/PostgreSQL/MySQL) and NoSQL (MongoDB/DynamoDB/Cassandra/ScyllaDB) design and optimization |
| [`messaging-skill`](../plugins/adk-backend/skills/messaging-skill/SKILL.md) | Broker messaging - Kafka (topics/partitions, consumer groups, delivery semantics) and RabbitMQ (exchanges, routing, dead-letter, durability), and choosing between them |
| [`redis-skill`](../plugins/adk-backend/skills/redis-skill/SKILL.md) | Redis caching, distributed locks, lightweight queues, leaderboards |
| [`elasticsearch-skill`](../plugins/adk-backend/skills/elasticsearch-skill/SKILL.md) | Elasticsearch index/mapping design, Query DSL, aggregations |

## Quality, Security & Documentation

| Skill | Use For |
|-------|---------|
| [`test-master`](./test-master/SKILL.md) | Test plans, mocking strategy, coverage analysis, performance/security test design, Testcontainers setup |
| [`code-review-skill`](./code-review-skill/SKILL.md) | The proactive self-check Claude runs before reporting any code change done - checked by the `Stop` gate in [`hooks/`](../hooks/README.md) rather than left to memory |
| [`independent-review`](./independent-review/SKILL.md) | Reviewing a PR/branch as a session that did NOT write it - against its intent and plan, then correctness via `code-review-skill`'s checklist, ending in a risk summary for the approver. Read-only, never approves. Runs in CI via [`ci/`](../ci/README.md) |
| [`security-skill`](../plugins/adk-architecture/skills/security-skill/SKILL.md) | Implementing secure code - auth, input validation, hashing, OWASP prevention |
| [`security-audit`](../plugins/adk-architecture/skills/security-audit/SKILL.md) | Auditing existing code/infrastructure for vulnerabilities into a report - `Edit`/`Write` are disallowed while it runs, and scans go through your own permission settings |
| [`monitoring-expert`](../plugins/adk-backend/skills/monitoring-expert/SKILL.md) | Production observability - logging, metrics, tracing, alerting, capacity forecasting |
| [`code-documenter`](../plugins/adk-architecture/skills/code-documenter/SKILL.md) | Docstrings/comments, API docs, doc sites, user guides - any language or framework |

## MCP & Integrations

| Skill | Use For |
|-------|---------|
| [`task-tracker`](./task-tracker/SKILL.md) | The ticket a change belongs to on GitHub Issues, GitLab Issues or Jira (and Confluence pages): connect, read, and at a workflow's milestones comment and move the status as far as the person's `## Task tracking` allows - never to Done, never creating a ticket |
| [`code-host`](./code-host/SKILL.md) | Connecting the project's GitHub or GitLab through the vendor's MCP server, and the code-host operations the SDLC uses (read a pull/merge request, post a finding on a line, keep one summary comment, open a request) with each provider's tool for each |
| [`mcp-developer`](../plugins/adk-architecture/skills/mcp-developer/SKILL.md) | Building a new MCP server/client - protocol lifecycle, transports, OAuth 2.1 authorization (SDK APIs come from live docs, not a snapshot here) |
| [`toolbox-connections`](../plugins/adk-backend/skills/toolbox-connections/SKILL.md) | Configure `adk-backend`'s bundled toolbox MCP - add/remove a database connection or a custom query/tool |

## Conventions Used Across These Skills

- **`description` is the trigger** - it's what Claude Code matches against, so it states both what the
  skill does and, where another skill could plausibly also match, why not that one instead.
- **`references/` is progressive disclosure** - a skill's `SKILL.md` stays lean, under 18,000
  characters (compaction carries over only its first 5,000 tokens; `test_skill_size.py` checks it); deep detail (code
  patterns, decision tables, troubleshooting trees) lives in `references/*.md`, loaded only when the
  matching step is actually reached, listed in each skill's Reference Guide table.
- **Frontmatter is what Claude Code reads** - `name`, `description`, and where a skill needs them
  `hooks`, `argument-hint`, `allowed-tools` (pre-approves tools, it does not restrict them),
  `disallowed-tools` (does restrict them). Nothing else goes there: a field no tool reads and no
  check enforces drifts unseen. How skills relate is stated where it is used - each skill's
  `## Boundaries` and the skills it tells the reader to read.
- **Soft references to skills outside this plugin** - a `SKILL.md` may name a skill this plugin does
  not ship (see `ui-ux-design-skill` → the design-taste family) only as an *if present* instruction
  that no-ops when the skill is absent. It must never be a `dependencies` entry and never a step the
  skill cannot complete without; the root [`README.md`](../README.md) explains why that hard coupling
  is deliberately avoided.
- **`## Boundaries`** - most skills state explicitly what they do *not* own, and which sibling skill
  owns it instead. This is what keeps two skills with adjacent expertise (e.g. `security-skill` vs.
  `security-audit`, `legacy-modernizer` vs. `refactor`) from being ambiguous about which one a
  given request should trigger.
- **Technology-specific vs. technology-agnostic** - a skill that isn't inherently about one language or
  framework (e.g. `architecture-designer`, `code-documenter`) stays free of language-specific code in
  its core file even if its references illustrate a pattern concretely; a skill that *is* inherently
  about specific technologies (e.g. `messaging-skill`) is expected to be technology-specific throughout.
- **Orchestrators never guess technical detail** - `feature-development`/`bug-fix`/`refactor` always
  `Read` a technical skill's full content before applying it; they never infer conventions from a name
  or description alone.
