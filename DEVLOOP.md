# DEVLOOP — Adversarial Collaborative Coding Protocol

**Protocol version:** 1.1  
**Agents supported:** Any — defined in `devloop.config.json`

---

## What This Is

A repeatable development pattern where multiple agentic coding systems implement the same PRD independently, critique each other's work, receive optional human feedback, lock everything in git, and iterate. The goal is higher-quality PRD→MVP output by surfacing blind spots no single agent would catch alone.

Each agent operates in **non-interactive mode**: no clarification requests during implementation. Questions and assumptions are packaged into a commentary file delivered at the end.

---

## Repo Structure

```
/
├── DEVLOOP.md                        ← This file (process + prompt templates)
├── devloop.config.json               ← Fill this out before Step 0
├── prd-v{N}.md                       ← Active PRD (increment N on material changes)
│
├── impl/
│   ├── {agent-id}/                   ← One workspace per agent (e.g. claude-1/, codex-1/)
│   └── ...
│
└── loop/
    ├── commentary-{agent-id}.md      ← Overwritten each round; git is the history
    ├── critique-{agent-id}-on-{agent-id}.md
    └── feedback-human.md             ← Optional; written by human before Step 5
```

**File naming convention:**

| File | Example |
|---|---|
| Implementation workspace | `impl/claude-1/` |
| Commentary | `loop/commentary-claude-1.md` |
| Critique | `loop/critique-claude-1-on-codex-1.md` |
| Human feedback | `loop/feedback-human.md` |

Files are **overwritten each round** — git tags at Step 4 preserve the full history. If you need the v1 commentary after running v2, check out the `v1-locked` tag.

To run **multiple instances of the same agent system**, add entries to `devloop.config.json` with distinct IDs: `claude-1`, `claude-2`. Each gets its own workspace and produces its own commentary and critiques.

---

## Step 0: Preconditions Gate

**Do not proceed to Step 1 until all boxes are checked.**

- [ ] `devloop.config.json` is fully filled out (no empty required fields)
- [ ] GitHub repo created and remote is set (`git remote -v`)
- [ ] PRD locked as `prd-v{N}.md` in repo root
- [ ] Workspaces created: `mkdir -p impl/{agent-id}` for each active agent in config
- [ ] `loop/` directory created
- [ ] All `environment` values in config are confirmed available
- [ ] Any external services (Convex project, auth provider, third-party APIs) are provisioned
- [ ] `.env` file is populated with values from config (do not commit `.env`)

**Confirm checklist in chat before continuing.**

---

## Step 1: Parallel Implementation

Fire all active agents simultaneously. Each agent works only inside its own `impl/{agent-id}/` workspace.

### Prompt Template — Step 1

```
You are {AGENT_ID}, implementing an MVP.

Before writing any code, read:
- prd-v{N}.md — the product spec
- devloop.config.json — your workspace, stack, env vars, and constraints

Rules:
- Work only inside impl/{AGENT_ID}/
- Implement the full MVP as specified. Do not request clarification.
- Use your best judgment for any underspecified decisions.
- Use the stack defined in devloop.config.json. Do not substitute.
- When complete, write: loop/commentary-{AGENT_ID}.md

Your commentary file must include:
1. Assumptions made (anything the PRD left ambiguous)
2. Decisions deferred (things you intentionally left out or simplified)
3. Open questions (things you'd want answered before the next round)
4. Anything the human should know before running the code
5. Convergence self-assessment (see template below)

---
## Convergence self-assessment
- Confidence this implementation is correct: [1–10]
- Remaining known unknowns: [list or "none"]
- Recommended: [another loop | ship it]
---

Begin. Do not stop to confirm. Deliver working code + commentary file.
```

---

## Step 2: Cross-Critique

Each agent reads every other agent's workspace and writes one critique file per subject.

### Prompt Template — Step 2

```
You are {YOUR_AGENT_ID}. Your implementation is in impl/{YOUR_AGENT_ID}/.

Now read the implementations in:
{list all other impl/{agent-id}/ directories}

For each other agent, write: loop/critique-{YOUR_AGENT_ID}-on-{OTHER_AGENT_ID}.md

Each critique must follow this structure exactly:

---
## What's better in their implementation (steel-man first)
[Be specific. What did they do better than you? What would you carry forward?]

## What's worse or missing
[Specific deficiencies, gaps, bugs, or architectural problems.]

## What you'd adopt in your next round
[Concrete list of things you'd incorporate or fix.]
---

Be direct and technical. This is internal engineering feedback, not a polite code review.
```

---

## Step 3: Human Feedback (Optional)

Read all commentary and critique files. Write your signal injection.

Save as: `loop/feedback-human.md` (overwrite if it exists from a prior round)

### Suggested structure

```markdown
# Human Feedback — Round {N}

## Priority shifts
[Anything the PRD underspecified that you now want to clarify]

## Taste / direction
[Things no agent got quite right — style, UX, architecture preferences]

## Things to keep
[What you liked from any implementation — be specific]

## Things to discard
[Explicit cuts — features, patterns, approaches you don't want next round]

## Open questions answered
[Resolve anything agents flagged in their commentary]
```

This is the **highest-priority input** agents will receive in the next round. Be opinionated.

---

## Step 4: Git Lock

```bash
# Stage everything
git add .

# Commit with round number
git commit -m "loop v{N}: implementations + critiques + feedback"

# Tag this round as locked
git tag v{N}-locked

# Push
git push origin main --tags
```

This creates a permanent, auditable record of the reasoning, not just the code. All `loop/` files from prior rounds are recoverable via tag checkout.

---

## Step 5: Next Round

Increment `loop_version` in `devloop.config.json`. Then fire agents with this prompt:

### Prompt Template — Step 5 (Round 2+)

```
You are {AGENT_ID}, beginning round {N} of implementation.

Before writing a single line of code, read everything:
- prd-v{N}.md — the product spec
- devloop.config.json — stack, env, constraints
- impl/{AGENT_ID}/ — your own prior implementation
- impl/{OTHER_AGENT}/ — other agents' implementations (read all of them)
- loop/commentary-{AGENT_ID}.md — your own prior commentary
- loop/critique-{AGENT_ID}-on-*.md — your critiques of others
- loop/critique-*-on-{AGENT_ID}.md — others' critiques of your work
- loop/feedback-human.md — human feedback (treat as highest priority signal)

Then:
- Synthesize everything into the best possible implementation
- Do not preserve your prior code out of inertia — rewrite freely
- Adopt what was genuinely better in other implementations
- Address every critique you received
- Incorporate human feedback before your own opinions

Write your new implementation to impl/{AGENT_ID}/ (overwrite prior version).
Write updated commentary to loop/commentary-{AGENT_ID}.md (overwrite).

Same rules: no clarification requests. Deliver code + commentary.
```

Then repeat Steps 2–4.

---

## Stack Presets Reference

The `stack.preset` field in `devloop.config.json` maps to these defaults:

| Preset | Frontend | Backend | Auth | Notes |
|---|---|---|---|---|
| `tanstack-convex-betterauth` | TanStack Start | Convex | BetterAuth | Default B2C |
| `tanstack-convex-workos` | TanStack Start | Convex | WorkOS | B2B / enterprise |
| `tanstack-convex-noauth` | TanStack Start | Convex | None | MVP / internal tools |
| `custom` | See config fields | — | — | Override individually |

Agents must use the specified preset. If `custom`, agents use the individual `frontend`, `backend`, `auth` fields and must not substitute without noting it in commentary.

---

## Convergence Criteria

Stop looping when:
- All agents report `Remaining known unknowns: none`
- Critiques between rounds become thin (no new structural concerns)
- Human feedback file has no priority shifts or explicit cuts

When in doubt, one more round. The cost of an extra loop is low; shipping with avoidable architectural debt is not.

---

*DEVLOOP v1.1 — bump protocol version when the process changes materially*
