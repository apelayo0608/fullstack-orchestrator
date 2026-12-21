#!/usr/bin/env bash
# UI gate: look at a task's screens in a real browser before review. Opens the running app at
# 390x844 and 1440x900 (plus a 320 px overflow probe), saves screenshots, and fails on breakage
# (overflow, contrast, tap size, input zoom, focus, console errors, broken images), on banned
# generic-AI patterns (gradient text, decorative gradients, icon-badge grids, emoji in UI) and on
# filler or placeholder copy. Taste signals (type, radius and colour variety, cards in cards,
# shadows everywhere, eyebrows, centred text, vague or Title Case buttons) are WARNs the reviewer
# weighs. Rules and fixes: references/ui-quality.md section 8.
#
# Usage: ui-gate.sh --task T07 [--url URL] [--routes /,/invoices] [--login FILE] [--storage-state FILE]
#                   [--theme light|dark|both] [--repo DIR] [--approve]
#
#   --task           Task id (its screenshots and report go to .orchestrator/ui/<task>/).
#   --url            Base URL of the running app. Default: the "UI URL:" line of plan.md.
#   --routes         Comma-separated paths. Default: the "UI routes:" line of the task brief, else /.
#   --login          ES module in the project whose default export(page, { baseUrl }) signs in a
#                    seeded dev user. Default: the "UI login:" line of plan.md.
#   --storage-state  Playwright storage-state file to start signed in instead.
#   --theme          Themes to check. Default: the "UI theme:" line of plan.md, else light.
#   --repo           Any path inside the target git repo (default: current directory).
#   --approve        After the user approved the sample screen: copy this task's screenshots to
#                    .orchestrator/ui/approved/, the reference every later UI task is compared with.
#
# Needs Playwright (see ui-gate.mjs --help). Start the app first; the gate does not start it.
# Writes .orchestrator/ui/<task>/{*.png,gate.json,gate.md} and records "PASS|FAIL <tree>" in last.
# Exit codes: 0 pass, 4 at least one FAIL finding, 2 setup error (no Playwright or app not reachable).
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

task="" url="" routes="" login="" storage="" theme="" repo="." approve=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --task) task=${2:?}; shift 2 ;;
    --url) url=${2:?}; shift 2 ;;
    --routes) routes=${2:?}; shift 2 ;;
    --login) login=${2:?}; shift 2 ;;
    --storage-state) storage=${2:?}; shift 2 ;;
    --theme) theme=${2:?}; shift 2 ;;
    --repo) repo=${2:?}; shift 2 ;;
    --approve) approve=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

[[ -n $task ]] || die "--task is required"
check_task_id "$task"
main="$(main_root "$repo")"
orch="$main/.orchestrator"
work="$(task_workdir "$main" "$task")"
ensure_workspace "$main"
out="$orch/ui/$task"

if (( approve )); then
  ls "$out"/*.png >/dev/null 2>&1 || die "no screenshots for $task; run ui-gate.sh --task $task first"
  mkdir -p "$orch/ui/approved"
  rm -f "$orch/ui/approved/"*.png
  cp "$out"/*.png "$orch/ui/approved/"
  echo "$task" > "$orch/ui/approved/TASK"
  echo "approved: $(ls "$orch/ui/approved/"*.png | wc -l | tr -d ' ') screenshot(s) from $task in $orch/ui/approved/"
  echo "Set 'Design: .orchestrator/design.md (approved: yes, $task)' in plan.md and 'Approved screen:' in design.md."
  exit 0
fi

plan_line() { [[ -f $orch/plan.md ]] && grep -m1 -i "^$1:" "$orch/plan.md" | sed -E "s/^[^:]*:[[:space:]]*//; s/\`//g; s/[[:space:]]+$//" || true; }
url="${url:-$(plan_line 'UI URL')}"
[[ -n $url && $url != *'<'* ]] || die "no app URL: pass --url or add 'UI URL: http://localhost:5173' to plan.md (and start the app)"
login="${login:-$(plan_line 'UI login')}"; [[ $login == *'<'* || $login == none ]] && login=""
theme="${theme:-$(plan_line 'UI theme')}"; theme="${theme:-light}"
if [[ -z $routes && -f $orch/tasks/$task.md ]]; then
  routes="$(grep -m1 -i '^UI routes:' "$orch/tasks/$task.md" | sed -E 's/^[^:]*:[[:space:]]*//; s/`//g; s/[[:space:]]//g' || true)"
fi
routes="${routes:-/}"

require_cmd node
tree="$(worktree_tree "$work")"
rm -f "$out"/*.png
set +e
node "$SCRIPT_DIR/ui-gate.mjs" --url "$url" --out "$out" --routes "$routes" --repo "$work" \
  --design "$orch/design.md" --theme "$theme" ${login:+--login "$login"} ${storage:+--storage-state "$storage"}
rc=$?
set -e
case $rc in
  0) echo "PASS $tree" > "$out/last" ;;
  4) echo "FAIL $tree" > "$out/last" ;;
  *) exit "$rc" ;;
esac
exit "$rc"
