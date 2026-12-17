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

# check.sh: API router without the per-user limiter, and trust proxy = true, are flagged
printf "app.use('/api/invoices', requireAuth(sessions), requireMfa, invoicesRouter(i));\napp.use('/api/notes', requireAuth(sessions), requireMfa, limits.user, notesRouter(n));\napp.set('trust proxy', true);\napp.set('trust proxy', 1);\n" > "$d3/api/app.ts"
"$ROOT/scripts/check.sh" --task T01 --repo "$d3" --static-only > "$TMP/ck7.out" 2>&1 || true
[[ $(grep -c 'route-without-limit' "$TMP/ck7.out") == 1 ]] || fail "route-without-limit should fire once: $(cat "$TMP/ck7.out")"
[[ $(grep -c 'trust-proxy-true' "$TMP/ck7.out") == 1 ]] || fail "trust-proxy-true should fire once: $(cat "$TMP/ck7.out")"
ok "check.sh flags missing per-user limits and permissive trust proxy"

echo
echo "all tests passed"
