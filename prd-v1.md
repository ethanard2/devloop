# DEVLOOP — PRD v1

**Product:** devloop — adversarial collaborative coding orchestrator  
**Author:** Ethan  
**Date:** 2026-04-10  
**Status:** Active

---

## 0. Context for Agents

You are implementing the DEVLOOP orchestration system — the tool that runs this very workflow. The repo you are working in contains `DEVLOOP.md` (process spec) and `devloop.config.json` (runtime config). Your job is to build the shell script and supporting scaffolding that automates the loop described in DEVLOOP.md.

Read `DEVLOOP.md` and `devloop.config.json` fully before writing any code.

Your workspace: `impl/{your-agent-id}/`  
Your commentary: `loop/commentary-{your-agent-id}.md`

---

## 1. Problem

Running multiple agentic coding systems against the same PRD — and then having them critique each other — produces better output than any single agent alone. But the workflow is manual and fiddly: scaffolding directories, firing agents with the right prompts, waiting, triggering critique rounds, committing. This friction means the loop doesn't get run.

---

## 2. Goal

A single command that takes a PRD and a config file and runs a full DEVLOOP iteration with minimal human intervention, pausing only when human judgment is genuinely required.

---

## 3. Users

One user: Ethan. Technical, comfortable in terminal, running this on a Mac with Claude Code, Codex CLI, and Gemini CLI installed. Will invoke from the devloop repo root.

---

## 4. MVP Scope

### In scope

- `devloop.sh` — the main orchestration script
- Step 0: validate config and preconditions, scaffold directories, write `.env` stub
- Step 1: fire each active agent in parallel with the correct prompt, wait for all to complete
- Step 2: fire each agent again for cross-critique, wait for all to complete
- Step 3: pause and prompt for optional human feedback, wait for confirmation to continue
- Step 4: git add, commit with round label, tag, push
- Step 5: ask whether to run another round; if yes, increment loop version in config and repeat from Step 1

### Out of scope (v1)

- Web UI or TUI
- Automatic synthesis/merging of implementations
- Any LLM calls made by the script itself (agents do all the LLM work)
- Slack/email notifications
- CI integration

---

## 5. Functional Requirements

**FR-01:** Script is invoked as `./devloop.sh <prd-file> <config-file>`. Both arguments are required; script exits with a helpful error if either is missing or not found.

**FR-02:** Step 0 — before doing anything else, the script reads the config and validates: all active agents have a known system (`claude-code`, `codex`, `gemini-cli`); `CONVEX_URL` is non-empty if a Convex preset is selected; required fields are present. It prints a checklist to stdout and exits if any required item fails. It creates `impl/{agent-id}/` and `loop/` directories if they don't exist.

**FR-03:** Step 0 — the script writes a `.env.devloop` file at repo root containing the env vars from the config `env` block, skipping empty values. It does not overwrite an existing `.env.devloop` without prompting.

**FR-04:** Step 1 — the script constructs the correct prompt for each active agent (substituting agent ID, PRD filename, loop version) and fires each agent CLI in parallel, capturing output to `loop/run-{agent-id}.log`. It waits for all agents to complete before proceeding.

**FR-05:** The prompt passed to each agent CLI must match the Step 1 prompt template in `DEVLOOP.md` exactly, with `{AGENT_ID}` and `{N}` substituted correctly.

**FR-06:** Step 2 — for each active agent, the script constructs the cross-critique prompt (listing all other agent workspaces) and fires the agent CLI, again in parallel, capturing to `loop/critique-run-{agent-id}.log`. Waits for all to complete.

**FR-07:** Step 3 — the script prints a summary of which commentary and critique files were produced, then prompts: `"Add feedback to loop/feedback-human.md, then press Enter to continue (or type 'skip' to proceed without feedback)."` It waits for user input before proceeding.

**FR-08:** Step 4 — the script runs `git add .`, commits with message `"loop v{N}: implementations + critiques + feedback"`, tags `v{N}-locked`, and pushes. It prints the tag on success.

**FR-09:** Step 5 — after Step 4, the script prompts: `"Run another loop? (y/n)"`. If yes, it increments `loop_version` in the config JSON in place and repeats from Step 1. If no, it exits cleanly with a summary of tags created.

**FR-10:** All agent CLI invocations use the correct command for each system:
- `claude-code` → `claude --dangerously-skip-permissions -p "{prompt}"`
- `codex` → `codex "{prompt}"`
- `gemini-cli` → `gemini "{prompt}"`

**FR-11:** The script uses color-coded stdout: green for success/completion, yellow for waiting/pausing, red for errors. Each step is clearly labeled (`[STEP 1]`, `[STEP 2]`, etc.).

**FR-12:** If any agent process exits with a non-zero code, the script warns but does not abort — it logs the failure and continues so other agents' work is not lost.

---

## 6. Data Model

The script reads `devloop.config.json`. Relevant fields:

```
agents[]        — array of { id, system, active }
stack.preset    — string, one of the known presets
env             — flat object of key/value env vars
loop_version    — integer, incremented each round (script writes this back)
```

The script writes:
- `impl/{agent-id}/` — created if absent
- `loop/` — created if absent
- `loop/run-{agent-id}.log` — agent stdout during Step 1
- `loop/critique-run-{agent-id}.log` — agent stdout during Step 2
- `.env.devloop` — env vars from config

---

## 7. Interface

Single CLI entrypoint:

```bash
./devloop.sh prd-v1.md devloop.config.json
```

Output is structured terminal output. Each step prints its label, what it's doing, and a clear completion or failure message. The only blocking prompts are Step 3 (human feedback) and Step 5 (continue?).

---

## 8. Non-Functional Requirements

- Pure bash (no Python, no Node). Must run on macOS with standard tooling (`jq` is allowed and expected).
- `jq` is used for all JSON parsing/writing.
- Script must be idempotent on directory creation — re-running should not destroy prior work.
- All agent processes run with `cwd` set to repo root so relative paths resolve correctly.

---

## 9. Definition of Done

- [ ] `./devloop.sh prd-v1.md devloop.config.json` runs end to end on a real repo
- [ ] All five steps execute in correct order with correct pauses
- [ ] Agent CLIs are fired with correct substituted prompts
- [ ] Git tag is created and pushed on Step 4
- [ ] Loop increments correctly on Step 5
- [ ] `loop/commentary-{agent-id}.md` files are present after Step 1
- [ ] `loop/critique-{agent-id}-on-{agent-id}.md` files are present after Step 2
- [ ] Commentary file written per DEVLOOP.md spec

---

## 10. Open Questions

- Should the script verify that `claude`, `codex`, and `gemini` CLIs are on PATH during Step 0, and abort if an active agent's CLI is not found?
- Should logs be appended across rounds or overwritten? (Recommendation: overwrite, git handles history)

---

## 11. Reference

- `DEVLOOP.md` — full process spec and prompt templates
- `devloop.config.json` — runtime config schema
