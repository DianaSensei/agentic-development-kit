# Building With Agents

How Step 3.1 uses Tier-2 agents, competing builds and parallel units. Read it before the first dispatch;
a task you build yourself needs none of it.

**Tier-2 specialists**: where `task_breakdown` assigned a task to a Tier-2 agent that exists, how it
works depends on whether the agent writes code:
- **Designers** (`api-spec-designer`, `data-storage-architect`) write nothing: dispatch them directly
  for the contract or the storage design, and materialise what they return (below).
- **Implementers** (`java-ecosystem-engineer`, `tauri-react-engineer`) are never dispatched directly to
  write code in this workflow. Their task goes through a `unit-implementer` with `specialist` and
  `specialist_path` - it reads the specialist's file and works its way, and gets what every unit gets:
  its ticket, its lane, its own worktree, the model its ticket's tier earns, and the dispatch gate - or
  you build it yourself, reading the specialist's file as guidance. Dispatched directly, a specialist
  writes into your working tree with no ticket, no lane and a fixed model; the dispatch gate denies it
  once this workflow is running.

**Compare builds**: when the user chose "Build the top two and compare" at the CHECKPOINT, build each
candidate in its own worktree, measure them the same way, and let the user pick - before anything else
in 3.1: `compare-builds.md`, read in full first.

**Parallel units**: when the approved plan has a `## Parallel units` section, build them in **waves**:
every unit whose dependencies are done, at the same time - one `unit-implementer` per unit, dispatched
in a single message, each in its own git worktree (a wave of one unit you build yourself), each with its
`ticket` and, when the ticket is **tight**, the Agent tool's `model` set to `models.build` (default
`sonnet`; a loose ticket gets no `model`). After each
wave: apply its units, make the shared edits they report, run the full tests, and snapshot the tree for
the next wave to start from. A unit that stops on a question is answered - from the plan, or by asking
the user - and resumed with `SendMessage`, not redone. Waves, snapshots, dispatch prompt, answering and
resuming, applying and cleaning up: `parallel-units.md`, read in full before dispatching. A
unit that does not apply cleanly is built sequentially here instead.

Two things the dispatch does not do for you:

- **State `skill_paths:` in the Task prompt, using that literal label**: each technical skill the task
  touches, with the absolute path of the `SKILL.md` you read (the Skill tool reports each skill's base
  directory). Tier-2 agents are told to read the technical skill that owns the code before writing it -
  the same rule as in 3.1 - and to look for `skill_paths` from the caller before falling back to
  searching. The kit's skills live in several plugins (this core, `adk-backend`, `adk-desktop`,
  `adk-architecture`), which an agent cannot locate from the user's project on its own, and a
  differently worded prompt gives their search ladder nothing to find.
- **Materialise `api-spec-designer`'s output.** It is read-only by design and returns
  `openapi_spec_fragment` / `asyncapi_spec_fragment` as strings. `api-contract-skill` requires the
  contract to exist as a real file before any code is written, so write them to
  `docs/api/<feature-slug>.openapi.yaml` / `.asyncapi.yaml` yourself, exactly as Step 2 writes
  `docs/plans/<feature-slug>.md`, before implementation starts.
