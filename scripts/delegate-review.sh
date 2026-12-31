#!/usr/bin/env bash
# Send a task's diff to the read-only reviewer from the other vendor.
#
# Usage: delegate-review.sh --task T01 [--brief PATH] [--host claude|codex|antigravity] [--risk high|low|none]
#                           [--full] [--skip-checks] [--repo DIR] [--dry-run]
#
#   --task         Task id already delegated with delegate-dev.sh (its baseline must exist).
#   --brief        Brief the work is judged against (default: .orchestrator/tasks/<task>.md).
#   --host         Who is orchestrating; only used while ORCH_REVIEW_RUNNER=auto
#                  (Claude -> codex reviewer, Codex or Antigravity -> claude reviewer).
#                  Default: detect-host.sh.
#   --risk         high: full security checklist at the normal effort (default).
#                  low:  correctness/architecture/frontend/tests checklist at low effort.
#                  none: no model review; records an APPROVE once the checks pass.
#                  Default: the task's "risk" column in plan.md, else high.
#   --full         In round 2+, review the whole task diff again instead of the delta.
#   --skip-checks  Do not require a passing check.sh run first.
#   --repo         Any path inside the target git repo (default: current directory).
#   --dry-run      Print the reviewer command without running it.
#
# Reviewer provider, model and thinking level come from ORCH_REVIEW_RUNNER (auto | opencode |
# claude | codex | antigravity), ORCH_REVIEW_MODEL and the ORCH_REVIEW_EFFORT* settings; see
# `fullstack-orchestrator models`. auto = the other vendor of --host. Later rounds use
# ORCH_REVIEW_EFFORT_DELTA (default low). A risk: low task with fewer than
# ORCH_SKIP_REVIEW_LINES changed lines gets no model review, like risk: none.
#
# Round 1 reviews the whole task diff (baseline -> now). Later rounds review only
# what changed since the previous round, plus whether the previous findings are fixed.
# Writes .orchestrator/reviews/<task>-r<N>.{diff,tree,md} (+ .delta.diff in round 2+).
# UI tasks (the brief has a "UI routes:" line, or ui-gate.sh ran for the task) also need a passing
# ui-gate.sh run on the current tree; the reviewer gets its screenshots, the approved screenshots
# and the gate report, and answers the visual questions of references/ui-quality.md section 8.
# Exit codes: 0 review written (read the verdict), 3 the reviewer modified the
# working tree (review discarded), 4 checks or the UI gate failed (fix them first), 124 the reviewer
# kept hanging (no new output for ORCH_HANG_CHECK_SECS, restarted ORCH_HANG_RETRIES
# times), other non-zero means the reviewer CLI failed.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

task="" brief="" host="" risk="" repo="." full=0 skip_checks=0 dry_run=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --task) task=${2:?}; shift 2 ;;
    --brief) brief=${2:?}; shift 2 ;;
    --host) host=${2:?}; shift 2 ;;
    --risk) risk=${2:?}; shift 2 ;;
    --full) full=1; shift ;;
    --skip-checks) skip_checks=1; shift ;;
    --repo) repo=${2:?}; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

[[ -n $task ]] || die "--task is required"
check_task_id "$task"
repo="$(main_root "$repo")"
orch="$repo/.orchestrator"
work="$(task_workdir "$repo" "$task")"
brief="${brief:-$orch/tasks/$task.md}"
[[ -f $brief ]] || die "brief not found: $brief"
risk="${risk:-$(plan_risk "$orch" "$task")}"
risk="${risk:-high}"
[[ $risk == high || $risk == low || $risk == none ]] || die "--risk must be high, low or none (got '$risk')"
if [[ $risk != none && $ORCH_REVIEW_RUNNER == auto ]]; then
  host="${host:-$("$SCRIPT_DIR/detect-host.sh")}" || exit 1
  [[ $host == claude || $host == codex || $host == antigravity ]] || die "--host must be claude, codex or antigravity"
fi

round=1
while [[ -e "$orch/reviews/$task-r$round.md" ]]; do round=$((round + 1)); done
prev=$((round - 1))
diff_file="$orch/reviews/$task-r$round.diff"
delta_file="$orch/reviews/$task-r$round.delta.diff"
tree_file="$orch/reviews/$task-r$round.tree"
out="$orch/reviews/$task-r$round.md"
prompt_file="$orch/logs/$task-review-r$round.prompt.md"
log="$orch/logs/$task-review-r$round.log"

mode=full
(( round > 1 && !full )) && [[ -f "$orch/reviews/$task-r$prev.tree" && -f "$orch/reviews/$task-r$prev.md" ]] && mode=delta

build_cmd() {
  resolve_review "$host" "$risk" "$mode"
  case "$REV_RUNNER" in
    codex)
      cmd=(codex exec -m "$REV_MODEL" ${REV_EFFORT:+-c "model_reasoning_effort=\"$REV_EFFORT\""}
           -c 'approval_policy="never"'
           -s read-only --ephemeral --skip-git-repo-check
           -C "$work" -o "$out" -) ;;
    claude)
      allowed='Read,Grep,Glob,Bash(git diff:*),Bash(git log:*),Bash(git show:*),Bash(git status:*),Bash(git ls-files:*),Bash(git blame:*)'
      cmd=(claude -p --model "$REV_MODEL" ${REV_EFFORT:+--effort "$REV_EFFORT"}
           --permission-mode dontAsk --allowedTools "$allowed"
           --disallowedTools 'Edit,Write,NotebookEdit'
           --no-session-persistence --verbose --output-format stream-json --include-partial-messages)
      # The diffs live in the main tree's .orchestrator/, outside a task worktree.
      [[ $work != "$repo" ]] && cmd+=(--add-dir "$orch") ;;
    opencode)
      # The plan agent cannot edit; the working-tree guard below is the backstop.
      cmd=(opencode run -m "$(opencode_model "$REV_MODEL" "$REV_EFFORT")" --agent plan --title "orch review $task") ;;
    antigravity)
      # Default agent mode (not Auto) with request-review: headless agy may read and search the
      # workspace, run only the git read commands below, and is denied every edit. The
      # working-tree guard below is the backstop.
      local a=(); while IFS= read -r l; do a+=("$l"); done < <(agy_args "$REV_MODEL" "$REV_EFFORT")
      local settings='{"agentMode":"","toolPermission":"request-review","permissions":{"allow":["command(git diff)","command(git log)","command(git show)","command(git status)","command(git ls-files)","command(git blame)"]}}'
      cmd=(agy "${a[@]}" --settings "$settings" --output-format stream-json)
      # The diffs live in the main tree's .orchestrator/, outside a task worktree.
      [[ $work != "$repo" ]] && cmd+=(--add-dir "$orch") ;;
  esac
  reviewer="$REV_LABEL"
}
[[ $risk == none ]] || build_cmd

if (( dry_run )); then
  echo "repo:     $repo"
  [[ $work != "$repo" ]] && echo "workdir:  $work (task worktree)"
  echo "round:    $round ($mode)"
  echo "risk:     $risk"
  if [[ $risk == none ]]; then
    echo "reviewer: none (checks only)"
  else
    echo "reviewer: $reviewer"
    case "$REV_RUNNER" in
      opencode) echo "command:  (cd $work && ${cmd[*]} \"<prompt>\")" ;;
      antigravity) echo "command:  (cd $work && ${cmd[*]} --print=\"<prompt>\")" ;;
      *) echo "command:  (cd $work && ${cmd[*]} < <prompt>)" ;;
    esac
  fi
  echo "output:   $out"
  exit 0
fi

[[ -f "$orch/baselines/$task.tree" ]] || die "no baseline for $task; run delegate-dev.sh --task $task first"
ensure_workspace "$repo"

if (( round > ORCH_MAX_FIX_ROUNDS + 1 )); then
  echo "warning: this is review round $round, past ORCH_MAX_FIX_ROUNDS=$ORCH_MAX_FIX_ROUNDS fix rounds; you should be escalating to the user" >&2
fi

# Checks gate: never spend a model review on work that fails the automated checks.
before="$(worktree_tree "$work")"
if (( !skip_checks )); then
  last="$(cat "$orch/checks/$task.last" 2>/dev/null || true)"
  if [[ $last != "PASS $before" ]]; then
    set +e
    "$SCRIPT_DIR/check.sh" --task "$task" --repo "$repo" --quiet >&2
    rc=$?
    set -e
    if (( rc == 4 )); then
      echo "error: automated checks fail for $task; send the report to the developer (fix brief) before reviewing" >&2
      exit 4
    fi
    (( rc == 0 )) || die "check.sh failed to run (exit $rc)"
    before="$(worktree_tree "$work")"   # tests may have touched files
  fi
fi

# UI gate: a UI task is reviewed only after ui-gate.sh passed on this exact tree.
ui_dir="$orch/ui/$task"
ui_task=0
{ [[ -f $ui_dir/last ]] || grep -qi '^UI routes:' "$brief"; } && ui_task=1
if (( ui_task && !skip_checks )); then
  ui_last="$(cat "$ui_dir/last" 2>/dev/null || true)"
  case "$ui_last" in
    "PASS $before") ;;
    "") echo "error: $task is a UI task and ui-gate.sh has not run; start the app and run ui-gate.sh --task $task" >&2; exit 4 ;;
    FAIL*) echo "error: the UI gate fails for $task ($ui_dir/gate.md); send the FAIL findings to the developer (fix brief) before reviewing" >&2; exit 4 ;;
    *) echo "error: the UI gate for $task ran on an older tree; run ui-gate.sh --task $task again" >&2; exit 4 ;;
  esac
fi
ui_shots=() approved_shots=()
if (( ui_task )); then
  for f in "$ui_dir"/*.png; do [[ -f $f ]] && ui_shots+=("$f"); done
  if [[ -f $orch/ui/approved/TASK && $(<"$orch/ui/approved/TASK") != "$task" ]]; then
    for f in "$orch/ui/approved"/*.png; do [[ -f $f ]] && approved_shots+=("$f"); done
  fi
fi
# Codex sees images only when they are attached; the other reviewers open the paths themselves.
if [[ ${REV_RUNNER:-} == codex ]] && (( ${#ui_shots[@]} + ${#approved_shots[@]} > 0 )); then
  n=${#cmd[@]}; stdin_arg="${cmd[$((n - 1))]}"; unset "cmd[$((n - 1))]"
  for f in ${ui_shots[@]+"${ui_shots[@]}"} ${approved_shots[@]+"${approved_shots[@]}"}; do cmd+=("--image=$f"); done
  cmd+=("$stdin_arg")
fi

base="$(<"$orch/baselines/$task.tree")"
git -C "$repo" diff "$base" "$before" > "$diff_file"
[[ -s $diff_file ]] || die "no changes since the $task baseline; nothing to review"
echo "$before" > "$tree_file"

skip_reason="Risk none"
if [[ $risk == low ]] && (( ORCH_SKIP_REVIEW_LINES > 0 )); then
  changed="$(git -C "$repo" diff --numstat "$base" "$before" | awk '$1 != "-" {n += $1 + $2} END {print n + 0}')"
  if (( changed < ORCH_SKIP_REVIEW_LINES )); then
    risk=none; skip_reason="Risk low and only $changed changed lines (< ORCH_SKIP_REVIEW_LINES=$ORCH_SKIP_REVIEW_LINES)"
  fi
fi
if [[ $risk == none ]]; then
  {
    echo "## REVIEW VERDICT: APPROVE"
    echo
    echo "$skip_reason: no model review. Automated checks passed on tree $before."
  } > "$out"
  echo "review: $out ($skip_reason, checks only)"
  exit 0
fi
require_cmd "${cmd[0]}"

checklist="$(awk '/^## Reviewer checklist/ {f=1; next} f && /^## / {exit} f' "$SKILL_DIR/references/security.md")"
if [[ $risk == low ]]; then
  checklist="$(grep -E '\*\*(Correctness|Architecture|Frontend behaviour|Mobile view|UI quality|Tests and build):\*\*' <<<"$checklist")"
fi

if [[ $mode == delta ]]; then
  git -C "$repo" diff "$(<"$orch/reviews/$task-r$prev.tree")" "$before" > "$delta_file"
  [[ -s $delta_file ]] || die "nothing changed since review round $prev; run the fix round first"
  fix_brief="$(ls -t "$orch/tasks/$task"-fix*.md 2>/dev/null | head -n 1 || true)"
  scope="This is review round $round. The developer has worked on the findings of round $prev.
Review the CHANGES SINCE ROUND $prev, not the whole task again.

INPUTS
- Repository root: $work
- Changes since round $prev (primary input; read all of it): $delta_file
- Previous review: $orch/reviews/$task-r$prev.md
- Fix brief the developer worked from: ${fix_brief:-none}
  Findings the orchestrator rejected are listed there under \"Do not change\".
- Complete task diff, for context only: $diff_file
- Task brief: between the BEGIN/END markers below.

YOUR JOB
1. For every BLOCKER and MAJOR finding of round $prev, decide FIXED, NOT_FIXED, or
   REJECTED (the fix brief rejected it). Check the code, not the developer's word.
2. Look for new defects and regressions introduced by the changes since round $prev.
   Open unchanged code only for context; do not re-audit it."
  findings_header="### Prior findings
- #<n> (<severity> <category>): FIXED | NOT_FIXED | REJECTED - <one line of evidence>

### New findings"
  checklist_rule="CHECKLIST (only the items the changes since round $prev touch; skip the rest)"
else
  scope="INPUTS
- Repository root: $work
- Complete diff for this task (baseline -> now): $diff_file
  Read all of it, then open the touched files and their callers for context.
- Task brief: between the BEGIN/END markers below."
  findings_header="### Findings"
  checklist_rule="CHECKLIST (go through every item; mark N/A when the diff does not touch it)"
fi

stack_line="$(stack_summary "$orch")"
fonts="$(plan_fonts "$orch")" fonts_line=""
[[ $fonts != none ]] && fonts_line="
- In-app font settings: $fonts ; for UI or font-settings work check the diff against $SKILL_DIR/references/font-settings.md"
stack_docs_list="$(stack_docs "$orch" | sed 's/^/    /')"
if stack_is_default "$orch"; then
  checks_note="- Automated checks already passed: tests, typecheck, lint, and static rules for
  z.strictObject, actor ids from the request, interpolated SQL, unscoped WHERE id,
  routers without requireMfa, .only/.skip, type suppressions and raw HTML."
else
  checks_note="- Automated checks already passed: the project's tests, plus static rules for JS/TS
  files only (.only/.skip, type suppressions, raw HTML). Nothing automated covers
  ownership scoping, strict input validation or MFA on this stack: check those yourself."
fi

ui_note=""
if (( ui_task )); then
  ui_note="
UI REVIEW (this task changes screens)
- The browser gate passed (FAIL rules clean). Its report, including WARN findings: $ui_dir/gate.md
- Screenshots of this task (open and look at every one): ${ui_shots[*]:-none}
- Approved reference screenshots (the look every UI task must match): ${approved_shots[*]:-none (this task is the sample screen, or none approved yet)}
- Design brief: $orch/design.md ; rules: $SKILL_DIR/references/ui-quality.md and ui-directions.md
- Judge the screenshots, not only the code: one focal point that is the screen's main job; columns,
  baselines and gaps on one grid; density right for the look; the same type, radius, colour and spacing
  as the approved screen; loading, empty and error states present in the code; none of the banned
  patterns or generic forms. Weigh every WARN of the gate. Report visual problems as category ui with
  the screenshot and the element, and the fix direction; a screen that reads clearly cheaper than the
  approved one, or uses a banned pattern, is MAJOR."
fi

cat > "$prompt_file" <<EOF
You are the REVIEWER and BUG HUNTER on an orchestrated team. A developer model
implemented the task below. The orchestrator routes your findings back to the
developer, so be precise.

HARD RULES
- You are strictly read-only. Do not create, edit, move or delete any file. Do not
  run formatters, package installs, migrations, builds, or tests that write files,
  and do not run git commands that write (commit, add, checkout, stash, reset,
  apply, or any --output flag). A guard hashes the working tree before and after
  your run and throws your review away if anything changed.
- Allowed: reading and searching files, and read-only git (diff, log, show, status,
  ls-files, blame).
- Report real, actionable defects only. Every finding needs a concrete failure
  scenario. Skip style preferences unless they hide a bug.
- Stack chosen for this project: $stack_line${fonts_line}
  Judge the code by that stack's idioms. Profile notes (read the ones the diff touches):
$stack_docs_list
$checks_note
  Lines marked "orch-allow" were exempted on purpose; judge whether each exemption is
  safe. Spend your time on logic, ownership, crypto and flow bugs that those cannot see.
$ui_note

$scope

===== BEGIN TASK BRIEF ($task) =====
$(cat "$brief")
===== END TASK BRIEF =====

$checklist_rule
$checklist

OUTPUT: reply with exactly this markdown, nothing before or after it.

## REVIEW VERDICT: APPROVE | CHANGES_REQUIRED
(CHANGES_REQUIRED if there is at least one BLOCKER or MAJOR finding still open.)

$findings_header
1. [BLOCKER|MAJOR|MINOR] <category: idor | crypto | mfa | auth | injection | correctness | tests | architecture | frontend | ui | performance> - <file>:<line>
   - Problem: <one or two sentences>
   - Failure scenario: <concrete input or state -> wrong result>
   - Fix direction: <what to change; no full patches>
(Write "None." when there are no findings.)

### Checklist results
- <item>: PASS | FAIL (finding #) | N/A - <one line of evidence>
EOF

echo "Review round $round ($mode, risk $risk) of $task by $reviewer..." >&2
trap 'rm -f "$orch/sessions/$task.active"' EXIT
mark_active "$orch" "$task" review
# review_once: one reviewer process; returns the CLI's exit status.
review_once() {
  case "$REV_RUNNER" in
    codex)
      child_env "${cmd[@]}" < "$prompt_file" 2>&1 | strip_ansi > "$log"
      return "${PIPESTATUS[0]}" ;;
    claude)
      (cd "$work" && child_env "${cmd[@]}" < "$prompt_file" > "$out.jsonl" 2> "$log") ;;
    opencode)
      (cd "$work" && child_env "${cmd[@]}" "$(cat "$prompt_file")" 2> "$log" | strip_ansi > "$out")
      return "${PIPESTATUS[0]}" ;;
    antigravity)
      (cd "$work" && child_env "${cmd[@]}" --print="$(cat "$prompt_file")" > "$out.jsonl" 2> "$log") ;;
  esac
}
tries=0
while :; do
  set +e
  run_watched "$work" "$log" "$out" "$out.jsonl" -- review_once
  status=$?
  set -e
  (( status == 124 && tries < ORCH_HANG_RETRIES )) || break
  tries=$((tries + 1))
  echo "warning: reviewer made no progress in ${ORCH_HANG_CHECK_SECS}s; killed it, restarting ($tries/$ORCH_HANG_RETRIES)..." >&2
done
if [[ $REV_RUNNER == claude && -f $out.jsonl ]]; then claude_result "$out.jsonl" > "$out"; rm -f "$out.jsonl"; fi
if [[ $REV_RUNNER == antigravity && -f $out.jsonl ]]; then agy_field "$out.jsonl" response > "$out"; rm -f "$out.jsonl"; fi
(( status == 124 )) && echo "error: reviewer hung (no progress in ${ORCH_HANG_CHECK_SECS}s) after $ORCH_HANG_RETRIES restart(s)" >&2

after="$(worktree_tree "$work")"
if [[ $before != "$after" ]]; then
  [[ -f $out ]] && mv "$out" "$out.rejected"
  rm -f "$tree_file"
  {
    echo "!!! READ-ONLY VIOLATION: the reviewer changed the working tree. Review discarded."
    echo "Changed paths (pre-review -> now):"
    git -C "$repo" diff --stat "$before" "$after"
    echo "Nothing was reverted. Show these paths to the user and ask how to proceed."
  } >&2
  exit 3
fi

if (( status != 0 )) || [[ ! -s $out ]]; then
  [[ -f $out && ! -s $out ]] && rm -f "$out"
  rm -f "$tree_file"
  echo "error: reviewer exited with status $status; see $log" >&2
  exit $(( status == 0 ? 1 : status ))
fi

echo "review: $out"
echo "diff:   $diff_file"
[[ $mode == delta ]] && echo "delta:  $delta_file"
echo
cat "$out"
