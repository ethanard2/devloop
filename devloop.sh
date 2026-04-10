#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────
# DEVLOOP — Adversarial Collaborative Coding Orchestrator
# Usage: ./devloop.sh <prd-file> <config-file>
# ─────────────────────────────────────────────

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BOLD='\033[1m'
RESET='\033[0m'

ok()   { echo -e "${GREEN}✓ $*${RESET}"; }
warn() { echo -e "${YELLOW}⚠ $*${RESET}"; }
err()  { echo -e "${RED}✗ $*${RESET}"; }
hdr()  { echo -e "\n${BOLD}$*${RESET}"; }

# ─── Args ─────────────────────────────────────
CONFIG_FILE="devloop.config.json"
[[ -f "$CONFIG_FILE" ]] || { err "devloop.config.json not found in current directory"; exit 1; }

# PRD: explicit arg > prd-v*.md in cwd > sole .md in prd/
if [[ $# -ge 1 ]]; then
  PRD_FILE="$1"
else
  # Try prd-v*.md in cwd (highest version)
  PRD_FILE=$(ls -1 prd-v*.md 2>/dev/null | sort -V | tail -1)
  # Fallback: sole .md in prd/
  if [[ -z "$PRD_FILE" ]] && [[ -d prd ]]; then
    mapfile -t prd_files < <(ls -1 prd/*.md 2>/dev/null)
    if [[ ${#prd_files[@]} -eq 1 ]]; then
      PRD_FILE="${prd_files[0]}"
    elif [[ ${#prd_files[@]} -gt 1 ]]; then
      PRD_FILE=$(ls -1 prd/prd-v*.md 2>/dev/null | sort -V | tail -1)
    fi
  fi
fi

[[ -n "$PRD_FILE" ]]    || { err "No PRD found. Place prd-v1.md in cwd or prd/, or pass as argument."; exit 1; }
[[ -f "$PRD_FILE" ]]    || { err "PRD file not found: $PRD_FILE"; exit 1; }
ok "PRD: $PRD_FILE"
ok "Config: $CONFIG_FILE"
command -v jq &>/dev/null || { err "jq is required: brew install jq"; exit 1; }

# ─── Load config ──────────────────────────────
PROJECT_NAME=$(jq -r '.project.name' "$CONFIG_FILE")
LOOP_VERSION=$(jq -r '.loop_version // 1' "$CONFIG_FILE")
PRESET=$(jq -r '.stack.preset' "$CONFIG_FILE")

# Active agents as arrays
mapfile -t AGENT_IDS    < <(jq -r '.agents[] | select(.active==true) | .id'     "$CONFIG_FILE")
mapfile -t AGENT_SYSTEMS < <(jq -r '.agents[] | select(.active==true) | .system' "$CONFIG_FILE")

agent_system() {
  local id="$1"
  jq -r --arg id "$id" '.agents[] | select(.id==$id) | .system' "$CONFIG_FILE"
}

agent_cmd() {
  local system="$1" prompt="$2"
  case "$system" in
    claude-code) echo "claude --dangerously-skip-permissions -p $(printf '%q' "$prompt")" ;;
    codex)       echo "codex $(printf '%q' "$prompt")" ;;
    gemini-cli)  echo "gemini $(printf '%q' "$prompt")" ;;
    *)           echo ""; warn "Unknown agent system: $system" ;;
  esac
}

# ─── STEP 0: Preconditions ────────────────────
hdr "[STEP 0] Preconditions & Scaffolding"

# Check CLIs
MISSING_CLI=0
for i in "${!AGENT_IDS[@]}"; do
  sys="${AGENT_SYSTEMS[$i]}"
  case "$sys" in
    claude-code) bin="claude" ;;
    codex)       bin="codex"  ;;
    gemini-cli)  bin="gemini" ;;
    *)           bin=""       ;;
  esac
  if [[ -n "$bin" ]] && ! command -v "$bin" &>/dev/null; then
    err "CLI not found for ${AGENT_IDS[$i]}: '$bin' is not on PATH"
    MISSING_CLI=1
  else
    ok "CLI found for ${AGENT_IDS[$i]}: $bin"
  fi
done
[[ $MISSING_CLI -eq 1 ]] && { err "Install missing CLIs before running."; exit 1; }

# Validate Convex URL if preset requires it
if [[ "$PRESET" == *"convex"* ]]; then
  CONVEX_URL=$(jq -r '.env.CONVEX_URL // ""' "$CONFIG_FILE")
  if [[ -z "$CONVEX_URL" ]]; then
    err "stack.preset is '$PRESET' but env.CONVEX_URL is empty in config."
    exit 1
  fi
  ok "CONVEX_URL is set"
fi

# Scaffold directories
mkdir -p loop
for id in "${AGENT_IDS[@]}"; do
  mkdir -p "impl/$id"
  ok "Workspace ready: impl/$id/"
done

# Write .env.devloop
ENV_FILE=".env.devloop"
if [[ -f "$ENV_FILE" ]]; then
  read -rp $'\n'"$ENV_FILE already exists. Overwrite? (y/n): " ow
  [[ "$ow" != "y" ]] && warn "Skipping .env.devloop write."
else
  ow="y"
fi
if [[ "$ow" == "y" ]]; then
  jq -r '.env | to_entries[] | select(.value != "" and .value != null) | "\(.key)=\(.value)"' \
    "$CONFIG_FILE" > "$ENV_FILE"
  ok "Written: $ENV_FILE"
fi

ok "Step 0 complete — scaffolding done"

# ─── STEP 1: Parallel Implementation ──────────
hdr "[STEP 1] Parallel Implementation (loop v${LOOP_VERSION})"

N=$LOOP_VERSION
PIDS=()

for i in "${!AGENT_IDS[@]}"; do
  AGENT_ID="${AGENT_IDS[$i]}"
  AGENT_SYS="${AGENT_SYSTEMS[$i]}"

  PROMPT="You are ${AGENT_ID}, implementing an MVP.

Before writing any code, read:
- ${PRD_FILE} — the product spec
- ${CONFIG_FILE} — your workspace, stack, env vars, and constraints

Rules:
- Work only inside impl/${AGENT_ID}/
- Implement the full MVP as specified. Do not request clarification.
- Use your best judgment for any underspecified decisions.
- Use the stack defined in ${CONFIG_FILE}. Do not substitute.
- When complete, write: loop/commentary-${AGENT_ID}.md

Your commentary file must include:
1. Assumptions made (anything the PRD left ambiguous)
2. Decisions deferred (things intentionally left out or simplified)
3. Open questions (things you want answered before the next round)
4. Anything the human should know before running the code
5. Convergence self-assessment:
   - Confidence this implementation is correct: [1-10]
   - Remaining known unknowns: [list or none]
   - Recommended: [another loop | ship it]

Begin. Do not stop to confirm. Deliver working code + commentary file."

  CMD=$(agent_cmd "$AGENT_SYS" "$PROMPT")
  LOG="loop/run-${AGENT_ID}.log"

  echo -e "${YELLOW}→ Firing ${AGENT_ID}...${RESET}"
  eval "$CMD" > "$LOG" 2>&1 &
  PIDS+=($!)
done

# Wait for all
FAIL=0
for i in "${!PIDS[@]}"; do
  PID="${PIDS[$i]}"
  AGENT_ID="${AGENT_IDS[$i]}"
  if wait "$PID"; then
    ok "${AGENT_ID} complete → loop/commentary-${AGENT_ID}.md"
  else
    warn "${AGENT_ID} exited with error — check loop/run-${AGENT_ID}.log"
    FAIL=1
  fi
done
[[ $FAIL -eq 1 ]] && warn "Some agents failed in Step 1. Continuing anyway."

# ─── STEP 2: Cross-Critique ───────────────────
hdr "[STEP 2] Cross-Critique"

PIDS=()

for i in "${!AGENT_IDS[@]}"; do
  AGENT_ID="${AGENT_IDS[$i]}"
  AGENT_SYS="${AGENT_SYSTEMS[$i]}"

  # Build list of other workspaces
  OTHER_WORKSPACES=""
  for j in "${!AGENT_IDS[@]}"; do
    [[ "${AGENT_IDS[$j]}" == "$AGENT_ID" ]] && continue
    OTHER_WORKSPACES+="- impl/${AGENT_IDS[$j]}/\n"
  done

  PROMPT="You are ${AGENT_ID}. Your implementation is in impl/${AGENT_ID}/.

Now read the implementations in:
$(echo -e "$OTHER_WORKSPACES")
For each other agent, write: loop/critique-${AGENT_ID}-on-{OTHER_AGENT_ID}.md
(one file per agent you are critiquing, with the correct agent ID in the filename)

Each critique must follow this structure exactly:

## What's better in their implementation (steel-man first)
[Be specific. What did they do better? What would you carry forward?]

## What's worse or missing
[Specific deficiencies, gaps, bugs, or architectural problems.]

## What you'd adopt in your next round
[Concrete list of things you'd incorporate or fix.]

Be direct and technical. This is internal engineering feedback, not a polite code review."

  CMD=$(agent_cmd "$AGENT_SYS" "$PROMPT")
  LOG="loop/critique-run-${AGENT_ID}.log"

  echo -e "${YELLOW}→ Firing critique: ${AGENT_ID}...${RESET}"
  eval "$CMD" > "$LOG" 2>&1 &
  PIDS+=($!)
done

FAIL=0
for i in "${!PIDS[@]}"; do
  PID="${PIDS[$i]}"
  AGENT_ID="${AGENT_IDS[$i]}"
  if wait "$PID"; then
    ok "${AGENT_ID} critique complete"
  else
    warn "${AGENT_ID} critique exited with error — check loop/critique-run-${AGENT_ID}.log"
    FAIL=1
  fi
done
[[ $FAIL -eq 1 ]] && warn "Some agents failed in Step 2. Continuing anyway."

# ─── STEP 3: Human Feedback ───────────────────
hdr "[STEP 3] Human Feedback"

echo ""
echo "Files produced this round:"
for id in "${AGENT_IDS[@]}"; do
  [[ -f "loop/commentary-${id}.md" ]] && ok "  loop/commentary-${id}.md" || warn "  loop/commentary-${id}.md (missing)"
  for j in "${!AGENT_IDS[@]}"; do
    [[ "${AGENT_IDS[$j]}" == "$id" ]] && continue
    f="loop/critique-${id}-on-${AGENT_IDS[$j]}.md"
    [[ -f "$f" ]] && ok "  $f" || warn "  $f (missing)"
  done
done

echo ""
echo -e "${YELLOW}Add your feedback to loop/feedback-human.md, then press Enter to continue."
echo -e "Or type 'skip' to proceed without feedback.${RESET}"
read -rp "> " FEEDBACK_INPUT

if [[ "$FEEDBACK_INPUT" == "skip" ]]; then
  warn "Skipping human feedback."
else
  ok "Human feedback acknowledged."
fi

# ─── STEP 4: Git Lock ─────────────────────────
hdr "[STEP 4] Git Lock"

git add .
git commit -m "loop v${N}: implementations + critiques + feedback"
TAG="v${N}-locked"
git tag "$TAG"
git push origin main --tags
ok "Tagged and pushed: $TAG"

# ─── STEP 5: Next Round? ──────────────────────
hdr "[STEP 5] Continue?"

echo ""
read -rp "Run another loop? (y/n): " CONTINUE

if [[ "$CONTINUE" == "y" ]]; then
  NEW_VERSION=$((N + 1))
  # Increment loop_version in config
  TMP=$(mktemp)
  jq --argjson v "$NEW_VERSION" '.loop_version = $v' "$CONFIG_FILE" > "$TMP"
  mv "$TMP" "$CONFIG_FILE"
  ok "loop_version incremented to $NEW_VERSION in $CONFIG_FILE"
  echo ""
  exec "$0" "$PRD_FILE"
else
  echo ""
  ok "Done. Tags created: $(git tag | grep '\-locked' | tr '\n' ' ')"
fi
