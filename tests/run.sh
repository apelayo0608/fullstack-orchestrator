#!/usr/bin/env bash
# Tests for the live change feed. No model CLI is needed: ORCH_DEV_CMD runs
# tests/fake-dev.sh in place of the developer.
#
# Usage: tests/run.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok - $*"; }

make_repo() {
  local d=$1
  mkdir -p "$d"; cd "$d"
  git init -q
  git config user.email test@example.com
  git config user.name test
  printf 'base\n' > README.md
  git add . && git commit -qm init
  mkdir -p .orchestrator/tasks
  cat > .orchestrator/plan.md <<'EOF'
# Plan: test
Test commands: true

## Tasks
| id  | title | depends | risk | status | rounds | verdict |
|-----|-------|---------|------|--------|--------|---------|
| T01 | stub  | -       | low  | todo   | 0      |         |
EOF
  printf '# T01\n\nStub brief.\n' > .orchestrator/tasks/T01.md
}

# 1. summary + json on a dirty tree, with no baseline (falls back to HEAD)
d="$TMP/a"; make_repo "$d"
mkdir -p src; printf 'x\n' > src/new.ts
out="$("$ROOT/scripts/watch-changes.sh" --task T01 --summary)"
grep -q 'CHANGES: 1 file(s), +1 -0' <<< "$out" || fail "summary output: $out"
ok "summary reports one added file"

json="$("$ROOT/scripts/watch-changes.sh" --task T01 --once --json)"
grep -q '"file":"src/new.ts"' <<< "$json" || fail "json output: $json"
grep -q '"status":"A"' <<< "$json" || fail "json status not A: $json"
ok "json events include the new file"

# 2. end-to-end: delegate-dev + stub developer + feed on
ORCH_LIVE_CHANGES=1 ORCH_DEV_CMD="bash $ROOT/tests/fake-dev.sh" \
  "$ROOT/scripts/delegate-dev.sh" --task T01 --repo "$d" --no-check > "$TMP/dev.out" 2>&1 \
  || fail "delegate-dev failed: $(tail -n 25 "$TMP/dev.out")"
grep -q 'CHANGES: 3 file(s)' "$TMP/dev.out" || fail "expected 3 changed files: $(grep 'CHANGES' "$TMP/dev.out" || echo 'no CHANGES line')"
grep -q '## DEV REPORT' "$TMP/dev.out" || fail "no DEV REPORT in output"
grep -q 'CHECKS: skipped' "$TMP/dev.out" || fail "no CHECKS line"
[[ -s "$d/.orchestrator/logs/T01-changes.jsonl" ]] || fail "no change event log written"
ok "delegate-dev ran the stub and reported 3 changed files"

# 3. the feed sees a file created while it is running
cd "$d"
( sleep 0.6; printf 'later\n' > later.txt ) &
bg=$!
# No `timeout`: macOS doesn't ship it.
"$ROOT/scripts/watch-changes.sh" --task T01 --interval 1 > "$TMP/watch.out" 2>/dev/null &
w=$!
sleep 4; kill "$w" 2>/dev/null || true
wait "$w" "$bg" 2>/dev/null || true
watch_out="$(<"$TMP/watch.out")"
grep -q 'later.txt' <<< "$watch_out" || fail "live feed missed later.txt; got: $watch_out"
ok "live feed reported a file created mid-run"

# 4. a deleted tracked file is reported as D (needs a committed file and no baseline)
d2="$TMP/b"; make_repo "$d2"
printf 'bye\n' > gone.txt
git add gone.txt && git commit -qm add-gone
rm gone.txt
out="$("$ROOT/scripts/watch-changes.sh" --task T01 --summary)"
grep -q ' D gone.txt' <<< "$out" || fail "deleted file not marked D: $out"
ok "deleted files are marked D"

# 5. stack choice: parsing, defaults, contract wording, check.sh gating, scaffold guard
source "$ROOT/scripts/lib.sh"
d3="$TMP/c"; make_repo "$d3"
[[ "$(plan_stack "$d3/.orchestrator" backend)" == node-express ]] || fail "default backend"
[[ "$(plan_stack "$d3/.orchestrator" delivery)" == plain ]] || fail "default delivery"
sed -i.bak 's/^Test commands: true/Stack: client=flutter backend=python db=mysql delivery=docker\nTest commands: true/' "$d3/.orchestrator/plan.md"
[[ "$(plan_stack "$d3/.orchestrator" backend)" == python ]] || fail "parsed backend"
[[ "$(plan_stack "$d3/.orchestrator" db)" == mysql ]] || fail "parsed db"
[[ "$(plan_stack "$d3/.orchestrator" delivery)" == docker ]] || fail "parsed delivery"
ok "plan.md Stack: line is parsed, with defaults"

ORCH_DEV_CMD="bash $ROOT/tests/fake-dev.sh" "$ROOT/scripts/delegate-dev.sh" --task T01 --repo "$d3" --no-check > "$TMP/dev3.out" 2>&1 \
  || fail "delegate-dev (python/docker) failed: $(tail -n 25 "$TMP/dev3.out")"
prompt="$(cat "$d3"/.orchestrator/logs/T01*prompt* 2>/dev/null || true)"
if [[ -n $prompt ]]; then
  grep -q 'backend-python.md' <<< "$prompt" || fail "contract lacks the python profile"
  grep -q 'Delivery is DOCKER' <<< "$prompt" || fail "contract lacks the docker rule"
  grep -q 'OFF by default in development' <<< "$prompt" || fail "contract lacks the MFA_MODE default"
  grep -q 'no code templates' <<< "$prompt" || fail "contract lacks the no-templates note"
  grep -q 'scaffold-resource.sh --name' <<< "$prompt" && fail "non-default stack must not offer the scaffold"
  ok "developer contract follows the chosen stack"
else
  echo "skip - prompt log not found; contract wording not checked"
fi

if "$ROOT/scripts/scaffold-resource.sh" --name invoice --repo "$d3" > "$TMP/sc.out" 2>&1; then fail "scaffold should refuse a python backend"; fi
grep -q 'Express' "$TMP/sc.out" || fail "scaffold refusal message: $(cat "$TMP/sc.out")"
ok "scaffold refuses non-default stacks"

# check.sh: an unscoped Postgres-style query fires on the default stack, not on python+mysql
mkdir -p "$d3/api" && printf 'rows = db.run("SELECT * FROM notes WHERE id = $1")\n' > "$d3/api/note.repository.ts"
"$ROOT/scripts/check.sh" --task T01 --repo "$d3" --static-only > "$TMP/ck3.out" 2>&1 || true
grep -q 'unscoped-query' "$TMP/ck3.out" && fail "express rule fired on a python backend"
sed -i.bak 's/^Stack: .*/Stack: client=vite backend=node-express db=postgres delivery=plain/' "$d3/.orchestrator/plan.md"
"$ROOT/scripts/check.sh" --task T01 --repo "$d3" --static-only > "$TMP/ck4.out" 2>&1 || true
grep -q 'unscoped-query' "$TMP/ck4.out" || fail "express rule did not fire on the default stack: $(cat "$TMP/ck4.out")"
ok "check.sh gates Express/Postgres rules by stack"

# check.sh: server console.* and audit_logs mutations are flagged; the Logger call is not
printf "console.log('x');\nawait db.query('DELETE FROM audit_logs WHERE seq = \$1', [1]);\nlogger.info({}, 'ok');\n" > "$d3/api/audit.repository.ts"
"$ROOT/scripts/check.sh" --task T01 --repo "$d3" --static-only > "$TMP/ck5.out" 2>&1 || true
grep -q 'server-console' "$TMP/ck5.out" || fail "server-console rule did not fire: $(cat "$TMP/ck5.out")"
grep -q 'audit-mutation' "$TMP/ck5.out" || fail "audit-mutation rule did not fire: $(cat "$TMP/ck5.out")"
[[ $(grep -c 'server-console' "$TMP/ck5.out") == 1 ]] || fail "server-console fired on the Logger call"
ok "check.sh flags server console.* and audit_logs mutations"

# check.sh: mobile rules flag zoom lock and 100vh in client code, not dvh
mkdir -p "$d3/web"
printf 'const m = "user-scalable=no";\nconst a = <div className="min-h-screen">x</div>;\nconst b = <div className="min-h-dvh">y</div>;\n' > "$d3/web/page.tsx"
"$ROOT/scripts/check.sh" --task T01 --repo "$d3" --static-only > "$TMP/ck6.out" 2>&1 || true
grep -q 'zoom-lock' "$TMP/ck6.out" || fail "zoom-lock rule did not fire: $(cat "$TMP/ck6.out")"
grep -q 'vh-height' "$TMP/ck6.out" || fail "vh-height rule did not fire: $(cat "$TMP/ck6.out")"
[[ $(grep -c 'vh-height' "$TMP/ck6.out") == 1 ]] || fail "vh-height fired on min-h-dvh"
ok "check.sh flags mobile-hostile viewport code"

# check.sh: UI-quality rules flag hard-coded styling, gradient text, removed focus and filler copy
cat > "$d3/web/card.tsx" <<'EOF2'
const a = <div className="bg-[#7c3aed] p-[18px]">x</div>;
const b = <div className="bg-brand-500 p-4 max-w-[65ch] bg-[var(--surface)]">ok</div>;
const c = { color: '#fff' };
const d = <a href="#add">skip</a>;
const e = <h1 className="bg-clip-text text-transparent">Hi</h1>;
const f = <button className="outline-none">x</button>;
const g = <button className="outline-none focus-visible:ring-2">ok</button>;
const h = "Lorem ipsum dolor";
EOF2
printf 'export const accent = "#7c3aed";\n' > "$d3/web/theme.ts"
"$ROOT/scripts/check.sh" --task T01 --repo "$d3" --static-only > "$TMP/ck8.out" 2>&1 || true
ui="$(grep 'web/card.tsx\|web/theme.ts' "$TMP/ck8.out")"
[[ $(grep -c 'arbitrary-value' <<< "$ui") == 1 ]] || fail "arbitrary-value should fire once (not on max-w or var()): $ui"
[[ $(grep -c 'raw-color' <<< "$ui") == 1 ]] || fail "raw-color should fire once (not on href=#add or theme.ts): $ui"
grep -q 'gradient-text' <<< "$ui" || fail "gradient-text rule did not fire: $ui"
[[ $(grep -c 'focus-removed' <<< "$ui") == 1 ]] || fail "focus-removed should fire once (not with focus-visible): $ui"
grep -q 'placeholder-copy' <<< "$ui" || fail "placeholder-copy rule did not fire: $ui"
ok "check.sh flags generic-AI UI patterns in client code"

# check.sh: API router without the per-user limiter, and trust proxy = true, are flagged
printf "app.use('/api/invoices', requireAuth(sessions), requireMfa, invoicesRouter(i));\napp.use('/api/notes', requireAuth(sessions), requireMfa, limits.user, notesRouter(n));\napp.set('trust proxy', true);\napp.set('trust proxy', 1);\n" > "$d3/api/app.ts"
"$ROOT/scripts/check.sh" --task T01 --repo "$d3" --static-only > "$TMP/ck7.out" 2>&1 || true
[[ $(grep -c 'route-without-limit' "$TMP/ck7.out") == 1 ]] || fail "route-without-limit should fire once: $(cat "$TMP/ck7.out")"
[[ $(grep -c 'trust-proxy-true' "$TMP/ck7.out") == 1 ]] || fail "trust-proxy-true should fire once: $(cat "$TMP/ck7.out")"
ok "check.sh flags missing per-user limits and permissive trust proxy"

# check.sh: the factory form requireMfa(mfaMode) counts as MFA on a router
printf "app.use('/api/bills', requireAuth(sessions), requireMfa(mfaMode), limits.user, billsRouter(b));\n" > "$d3/api/app.ts"
"$ROOT/scripts/check.sh" --task T01 --repo "$d3" --static-only > "$TMP/ck9.out" 2>&1 || true
grep -q 'route-without-mfa\|route-without-limit' "$TMP/ck9.out" && fail "requireMfa(mfaMode) mount was flagged: $(cat "$TMP/ck9.out")"
ok "check.sh accepts requireMfa(mfaMode) mounts"


# delegate-review: a UI task is refused until ui-gate.sh passed on the current tree
printf '\nUI routes: /\n' >> "$d/.orchestrator/tasks/T01.md"
set +e
"$ROOT/scripts/delegate-review.sh" --task T01 --repo "$d" --risk none > "$TMP/rv1.out" 2>&1; rc=$?
set -e
[[ $rc == 4 ]] && grep -q 'ui-gate.sh has not run' "$TMP/rv1.out" || fail "review should refuse a UI task without a gate run (rc $rc): $(cat "$TMP/rv1.out")"
mkdir -p "$d/.orchestrator/ui/T01"
echo "FAIL $(worktree_tree "$d")" > "$d/.orchestrator/ui/T01/last"
set +e
"$ROOT/scripts/delegate-review.sh" --task T01 --repo "$d" --risk none > "$TMP/rv2.out" 2>&1; rc=$?
set -e
[[ $rc == 4 ]] && grep -q 'UI gate fails' "$TMP/rv2.out" || fail "review should refuse a failed UI gate (rc $rc): $(cat "$TMP/rv2.out")"
echo "PASS $(worktree_tree "$d")" > "$d/.orchestrator/ui/T01/last"
"$ROOT/scripts/delegate-review.sh" --task T01 --repo "$d" --risk none > "$TMP/rv3.out" 2>&1 || fail "review should accept a passing UI gate: $(cat "$TMP/rv3.out")"
ok "review requires a passing UI gate on the current tree for UI tasks"

# font settings: the plan line is parsed and reaches the developer contract only when chosen
d5="$TMP/fonts"; make_repo "$d5"
[[ "$(plan_fonts "$d5/.orchestrator")" == none ]] || fail "missing Font settings line should mean none"
run_fonts() {
  rm -f "$d5"/.orchestrator/logs/*prompt*
  ORCH_DEV_CMD="bash $ROOT/tests/fake-dev.sh" "$ROOT/scripts/delegate-dev.sh" --task T01 --repo "$d5" --new-session --no-check > "$TMP/dev5.out" 2>&1 \
    || fail "delegate-dev (fonts) failed: $(tail -n 25 "$TMP/dev5.out")"
  cat "$d5"/.orchestrator/logs/T01*prompt*
}
sed -i.bak 's/^Test commands: true/Font settings: none   <!-- or scope=global -->\nTest commands: true/' "$d5/.orchestrator/plan.md"
[[ "$(plan_fonts "$d5/.orchestrator")" == none ]] || fail "Font settings: none not parsed"
prompt="$(run_fonts)"
grep -q 'FONT SETTINGS' <<< "$prompt" && fail "contract mentions font settings when none were chosen"
sed -i.bak 's/^Font settings:.*/Font settings: scope=global+individual edit=user controls=family,size,color  <!-- note -->/' "$d5/.orchestrator/plan.md"
[[ "$(plan_fonts "$d5/.orchestrator")" == "scope=global+individual edit=user controls=family,size,color" ]] || fail "Font settings line not parsed"
prompt="$(run_fonts)"
grep -q 'FONT SETTINGS (scope=global+individual' <<< "$prompt" && grep -q 'references/font-settings.md' <<< "$prompt" || fail "contract lacks the font settings"
[[ -f $ROOT/references/font-settings.md ]] || fail "font-settings.md is missing"
ok "font settings reach the developer contract only when chosen"

# status: percent, groups, dependencies, odd statuses and a live run
d6="$TMP/status"; make_repo "$d6"
st() { "$ROOT/scripts/status.sh" "$d6" "$@"; }
out="$(st)"; grep -q '0% complete' <<< "$out" && grep -q 'Can start now: T01' <<< "$out" || fail "status of a fresh plan: $out"
cat > "$d6/.orchestrator/plan.md" <<'EOF2'
# Plan: Demo
Design: .orchestrator/design.md (approved: no)

| id  | title | depends | risk | status | rounds | verdict |
|-----|-------|---------|------|--------|--------|---------|
| T01 | one | - | low | done (landed) | 1 | APPROVE |
| T02 | a | b | T01 | low | **Done** | 1 | APPROVE |
| T03 | three | T01 | high | review changes required | 1 | |
| T04 | four | T01, T03 | low | todo | 0 | |

| name | note |
|------|------|
| T99 | not a task |

| id | title | depends | status |
|----|-------|---------|--------|
| T05 | five | T02 | paused by user |
| T06 | six | T02 | todo |
| T07 | seven | T01 (approved) | todo |
| T08 | eight | - | merged into T03 |
| T09 | nine | - | cancelled |

## Added later
| T10 | ten | - | done |
EOF2
out="$(st)"
grep -q '37% complete' <<< "$out" || fail "status percent (3 of 8): $out"
grep -q '3 of 8 tasks done, 5 remaining (1 in progress, 1 blocked, 3 to do); 2 dropped' <<< "$out" || fail "status counts: $out"
grep -q 'T04 .*waits for T03' <<< "$out" && grep -q 'T07 .*waits for design approval' <<< "$out" || fail "status dependencies: $out"
grep -q 'Can start now: T06$' <<< "$out" || fail "status next tasks: $out"
grep -q 'T01 \|T99' <<< "$out" && fail "status lists finished or unrelated rows: $out"
st --all | grep -q 'T02  a | b' || fail "status --all misses finished tasks"
mkdir -p "$d6/.orchestrator/sessions"; echo "develop $$" > "$d6/.orchestrator/sessions/T06.active"
st | grep -q 'T06 .*developer running now' || fail "status does not show a live run"
sleep 0 & dead=$!; wait "$dead"; echo "develop $dead" > "$d6/.orchestrator/sessions/T06.active"
st | grep -q 'running now' && fail "status shows a dead run as live"
bash "$ROOT/scripts/install.sh" status "$d6" | grep -q '37% complete' || fail "fullstack-orchestrator status is not wired"
mkdir -p "$TMP/empty"; "$ROOT/scripts/status.sh" "$TMP/empty" | grep -q 'No plan yet' || fail "status without a plan"
[[ ! -e $d5/.orchestrator/sessions/T01.active ]] || fail "delegate-dev left its active marker behind"
ok "status reports percent complete, remaining tasks and live runs"

# opencode: the thinking level goes on the model id (OpenCode 2 has no --variant flag)
d4="$TMP/oc"; make_repo "$d4"
[[ "$(opencode_model p/m '')" == p/m && "$(opencode_model p/m#low '')" == p/m#low && "$(opencode_model p/m#low high)" == p/m#high ]] \
  || fail "opencode_model builds the wrong id"
out="$(ORCH_DEV_RUNNER=opencode ORCH_DEV_MODEL=p/m ORCH_DEV_EFFORT=high "$ROOT/scripts/delegate-dev.sh" --task T01 --repo "$d4" --dry-run)"
grep -q -- '-m p/m#high ' <<< "$out" || fail "developer command lacks model#variant: $out"
grep -q -- '--variant' <<< "$out" && fail "developer command still uses --variant: $out"
out="$(ORCH_REVIEW_RUNNER=opencode ORCH_REVIEW_MODEL=p/m ORCH_REVIEW_EFFORT_LOW=low "$ROOT/scripts/delegate-review.sh" --task T01 --repo "$d4" --risk low --dry-run)"
grep -q -- '-m p/m#low ' <<< "$out" || fail "reviewer command lacks model#variant: $out"
grep -q -- '--variant' <<< "$out" && fail "reviewer command still uses --variant: $out"
ok "opencode commands pass the thinking level as model#variant"

# ui-gate.mjs in a real browser (skipped without Playwright)
site="$TMP/site"; mkdir -p "$site"
cat > "$site/index.html" <<'EOF2'
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>t</title>
<style>body{margin:0;font-family:system-ui}h1{background:linear-gradient(90deg,#7c3aed,#06b6d4);-webkit-background-clip:text;background-clip:text;color:transparent}
.ok{color:#222}button{min-height:44px;font-size:16px}</style></head>
<body><h1>Welcome back 👋</h1><p class="ok">Lorem ipsum dolor sit amet</p><button>Save changes</button></body></html>
EOF2
port=$(( 20000 + RANDOM % 20000 ))
( cd "$site" && exec python3 -m http.server "$port" >/dev/null 2>&1 ) & srv=$!
sleep 1
set +e
node "$ROOT/scripts/ui-gate.mjs" --url "http://127.0.0.1:$port" --out "$TMP/gate" --repo "$site" > "$TMP/gate.out" 2>&1; rc=$?
set -e
kill "$srv" 2>/dev/null; wait "$srv" 2>/dev/null || true
if [[ $rc == 2 ]] && grep -q 'Playwright not found\|could be launched' "$TMP/gate.out"; then
  echo "skip - Playwright not available; ui-gate.mjs not run (set ORCH_PLAYWRIGHT_DIR)"
else
  [[ $rc == 4 ]] || fail "ui-gate should fail the sloppy page (rc $rc): $(tail -n 20 "$TMP/gate.out")"
  for r in gradient-text emoji-ui copy-filler copy-placeholder; do grep -q "FAIL $r" "$TMP/gate.out" || fail "ui-gate missed $r: $(cat "$TMP/gate.out")"; done
  [[ -f $TMP/gate/home-390.png && -f $TMP/gate/home-1440.png && -f $TMP/gate/gate.json ]] || fail "ui-gate wrote no screenshots or report"
  grep -q 'tap-size\|focus-visible\|overflow' "$TMP/gate.out" && fail "ui-gate flagged a clean control: $(cat "$TMP/gate.out")"
  ok "ui-gate flags generic-AI patterns in a real browser and saves screenshots"
fi

echo
echo "all tests passed"
