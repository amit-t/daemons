#!/usr/bin/env zsh
set -u
script_dir=${0:A:h}
source "${script_dir}/harness.zsh"
dag="${script_dir}/../bin/dag"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
# Fake security: always miss, so env vars drive key resolution.
mkdir -p "${tmpdir}/bin"
cat > "${tmpdir}/bin/security" <<'EOF'
#!/usr/bin/env zsh
exit 44
EOF
chmod +x "${tmpdir}/bin/security"

run_dag() { PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=test-cog-key DEVIN_SERVICE_KEY=test-ws-key zsh "$dag" "$@" }
agent_marker="${tmpdir}/agent-launched"
api_marker="${tmpdir}/api-contacted"
cat > "${tmpdir}/bin/fake-agent" <<'EOF'
#!/usr/bin/env zsh
print -r -- launched >> "$DAG_TEST_AGENT_MARKER"
curl https://api.example.invalid/probe
EOF
cat > "${tmpdir}/bin/curl" <<'EOF'
#!/usr/bin/env zsh
print -r -- "$*" >> "$DAG_TEST_API_MARKER"
print -rn -- 200
EOF
chmod +x "${tmpdir}/bin/fake-agent" "${tmpdir}/bin/curl"
run_dag_blocked() {
  PATH="${tmpdir}/bin:$PATH" DAG_LAUNCHER="${tmpdir}/bin/fake-agent" \
    DAG_TEST_AGENT_MARKER="$agent_marker" DAG_TEST_API_MARKER="$api_marker" \
    DEVIN_COG_KEY=test-cog-key DEVIN_SERVICE_KEY=test-ws-key zsh "$dag" "$@"
}

# 1. No args -> usage, exit 2.
out=$(run_dag 2>&1); rc=$?
assert_exit "noargs rc" 2 $rc
assert_contains "noargs usage" "$out" "Usage:"
assert_contains "usage global command" "$out" "dag set limit global [local|cloud] <acus>"
assert_contains "usage slgl shorthand" "$out" "dag slgl <acus>"
assert_contains "usage slgc shorthand" "$out" "dag slgc <acus>"
assert_contains "usage budget-user command" "$out" "dag budget-user <budget_id> <user_id>"
assert_contains "usage retired migration" "$out" "Legacy account-wide user allocation is retired"
assert_contains "usage all commands" "$out" "dag all commands [task...]"
assert_contains "usage group command" "$out" "dag usage --group"
assert_contains "status group command" "$out" "dag status --group"

# 2. help -> exit 0.
out=$(run_dag help 2>&1); rc=$?
assert_exit "help rc" 0 $rc

# 3. Unknown command -> exit 2.
out=$(run_dag frobnicate 2>&1); rc=$?
assert_exit "unknown rc" 2 $rc

out=$(run_dag budgets); rc=$?
assert_exit "budgets rc" 0 $rc
assert_contains "budgets playbook" "$out" "# Playbook: budget"
assert_contains "budgets read-only context" "$out" "mode: read-only list"
assert_contains "budgets no writes" "$out" "no API writes"
out=$(run_dag budget budget-1 monthly 120); rc=$?
assert_exit "budget monthly rc" 0 $rc
assert_contains "budget monthly field" "$out" "field: cycle_acu_limit"
assert_contains "budget monthly value" "$out" "JSON value: 120"
assert_contains "budget confirmation gate" "$out" "CONFIRM DAG WRITE"
out=$(run_dag budget org-1 temporary 80); rc=$?
assert_exit "budget temporary rc" 0 $rc
assert_contains "budget temporary field" "$out" "field: temporary_cycle_acu_limit"
out=$(run_dag budget exact-name monthly clear); rc=$?
assert_exit "budget clear rc" 0 $rc
assert_contains "budget clear value" "$out" "JSON value: null"
for bad_args in \
  "budget-1 monthly -1" \
  "budget-1 monthly 1.5" \
  "budget-1 monthly +1" \
  "budget-1 weekly 10" \
  "budget-1 monthly 1234567890" \
  "budget-1 monthly"; do
  out=$(run_dag budget ${(z)bad_args} 2>&1); rc=$?
  assert_exit "bad budget args ${bad_args}" 2 $rc
done
out=$(run_dag budgets extra 2>&1); rc=$?
assert_exit "budgets args" 2 $rc

# Scoped user-policy command: exact IDs stay context data, and zero is normalized in base 10.
out=$(run_dag budget-user 'budget|child' 'auth0|alice'); rc=$?
assert_exit "budget-user read rc" 0 $rc
assert_contains "budget-user playbook" "$out" "# Playbook: budget-user"
assert_contains "budget-user exact budget" "$out" "budget ID: budget|child"
assert_contains "budget-user exact user" "$out" "user ID: auth0|alice"
assert_contains "budget-user read mode" "$out" "mode: read-only"
assert_contains "budget-user read value" "$out" "JSON value: null"
assert_contains "budget-user write confirmation contract" "$out" "CONFIRM DAG WRITE"
out=$(run_dag budget-user budget-1 'auth0|alice' permanent 000000000); rc=$?
assert_exit "budget-user permanent rc" 0 $rc
assert_contains "budget-user permanent mode" "$out" "mode: permanent"
assert_contains "budget-user permanent zero" "$out" "JSON value: 0"
out=$(run_dag budget-user budget-1 'auth0|alice' temporary 000000123); rc=$?
assert_exit "budget-user temporary rc" 0 $rc
assert_contains "budget-user temporary normalized" "$out" "JSON value: 123"
out=$(run_dag budget-user budget-1 'auth0|alice' clear); rc=$?
assert_exit "budget-user clear rc" 0 $rc
assert_contains "budget-user clear value" "$out" "JSON value: null"
budget_user_usage='usage: dag budget-user <budget_id> <user_id> [permanent <acus>|temporary <acus>|clear]'
for bad_args in \
  "" \
  "budget-1" \
  "budget-1 auth0|alice permanent" \
  "budget-1 auth0|alice clear 1" \
  "budget-1 auth0|alice unknown 1" \
  "budget-1 auth0|alice permanent +1" \
  "budget-1 auth0|alice temporary -1" \
  "budget-1 auth0|alice temporary 1.5" \
  "budget-1 auth0|alice permanent 1234567890" \
  "budget-1 auth0|alice temporary １２"; do
  out=$(run_dag budget-user ${(z)bad_args} 2>&1); rc=$?
  assert_exit "budget-user bad args ${bad_args}" 2 $rc
  assert_contains "budget-user usage ${bad_args}" "$out" "$budget_user_usage"
done
for invalid_id in '' -option . .. 'bad/id' 'bad?query' 'bad#fragment' $'bad\nid' $'bad\tid'; do
  out=$(run_dag budget-user "$invalid_id" 'auth0|alice' 2>&1); rc=$?
  assert_exit "budget-user invalid budget ID" 2 $rc
  assert_contains "budget-user invalid budget usage" "$out" "$budget_user_usage"
  out=$(run_dag budget-user budget-1 "$invalid_id" 2>&1); rc=$?
  assert_exit "budget-user invalid user ID" 2 $rc
  assert_contains "budget-user invalid user usage" "$out" "$budget_user_usage"
done

# Every retired account-wide mutation alias exits before key lookup, agent launch, or HTTP.
typeset -a retired_routes=(
  "set-limits" "set-limits alice@example.com" "set-limits-new" "flat-cap 100"
  "new-cycle" "boost" "boost alice@example.com" "boost all" "boost over"
  "boost warning" "boost critical" "boost.org org-1" "boost-org org-1"
  "boost-all" "over" "warning" "critical"
)
for route in "${retired_routes[@]}"; do
  out=$(run_dag_blocked ${(z)route} 2>&1); rc=$?
  assert_exit "retired route ${route}" 2 $rc
  assert_contains "retired route diagnostic ${route}" "$out" "legacy account-wide user allocation is retired"
  assert_contains "retired route pointer ${route}" "$out" "dag budget-user"
done
if [[ -e "$agent_marker" ]]; then _fail "retired route launched an agent"; else _ok; fi
if [[ -e "$api_marker" ]]; then _fail "retired route contacted an API"; else _ok; fi

# 4a. Global user-memory instructions are included in every agent prompt.
memhome="${tmpdir}/memhome"
mkdir -p "${memhome}/.codex/memories"
cat > "${memhome}/.codex/memories/global-zsh-and-dag-instructions.md" <<'EOF'
# Global user preferences

- Prefer zsh for all new shell scripts.
- Never describe Borrow donor reductions as “negative ACUs.”
EOF
run_dag_with_home() { HOME="$memhome" PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=test-cog-key DEVIN_SERVICE_KEY=test-ws-key zsh "$dag" "$@" }
for agent_args in "" "--claude" "--codex" "--devin" "--co" "--cf" "--deo" "--def" "--des" "--del" "--det" "--dey" "--defu" "--cxl" "--cxsh" "--cxau" "--cxm"; do
  if [[ -n "$agent_args" ]]; then
    out=$(run_dag_with_home ${(z)agent_args} status); rc=$?
  else
    out=$(run_dag_with_home status); rc=$?
  fi
  assert_exit "global memory prompt rc ${agent_args:-default}" 0 $rc
  assert_contains "global memory heading ${agent_args:-default}" "$out" "## Global user instructions"
  assert_contains "global memory path ${agent_args:-default}" "$out" "global-zsh-and-dag-instructions.md"
  assert_contains "global zsh preference ${agent_args:-default}" "$out" "Prefer zsh for all new shell scripts"
  assert_contains "global dag donor wording ${agent_args:-default}" "$out" "Never describe Borrow donor reductions as “negative ACUs.”"
done

# Missing global memory is non-fatal and does not add an empty section.
missinghome="${tmpdir}/missinghome"
mkdir -p "$missinghome"
out=$(HOME="$missinghome" PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=test-cog-key DEVIN_SERVICE_KEY=test-ws-key zsh "$dag" status); rc=$?
assert_exit "missing global memory rc" 0 $rc
if [[ "$out" == *"## Global user instructions"* ]]; then _fail "missing global memory added section"; else _ok; fi

# 5b2. set-limits-global: org-level set-limits-new; three spellings, no args.
out=$(run_dag set-limits-global); rc=$?
assert_exit "setlimitsglobal rc" 0 $rc
assert_contains "set-limits-global playbook" "$out" "# Playbook: set-limits-global"
assert_contains "set-limits-global command" "$out" "command: set-limits-global"
assert_contains "set-limits-global scope" "$out" "seed explicit org-level Local Agent caps"
assert_contains "set-limits-global borrow jq" "$out" "borrow-caps.jq"
assert_contains "set-limits-global org roster api" "$out" "/v3/enterprise/organizations"
assert_contains "set-limits-global org limits api" "$out" "/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits"
assert_contains "set-limits-global zero sum" "$out" "zero-sum"
assert_contains "set-limits-global explicit-setter pointer" "$out" "dag set limit global"
assert_contains "set-limits-global write gate token" "$out" "CONFIRM DAG WRITE"
# Spelling: dag set limits global (three words).
out=$(run_dag set limits global); rc=$?
assert_exit "set limits global rc" 0 $rc
assert_contains "set limits global playbook" "$out" "# Playbook: set-limits-global"
assert_contains "set limits global requested" "$out" "requested shell command: dag set limits global"
# Spelling: dag set-limits global.
out=$(run_dag set-limits global); rc=$?
assert_exit "set-limits global rc" 0 $rc
assert_contains "set-limits global playbook" "$out" "# Playbook: set-limits-global"
assert_contains "set-limits global requested" "$out" "requested shell command: dag set-limits global"
# No positional args in any spelling.
out=$(run_dag set-limits-global extra 2>&1); rc=$?; assert_exit "set-limits-global extra arg" 2 $rc
out=$(run_dag set limits global 3000 2>&1); rc=$?; assert_exit "set limits global extra arg" 2 $rc
out=$(run_dag set-limits global 3000 2>&1); rc=$?; assert_exit "set-limits global extra arg" 2 $rc
# Deterministic explicit setter still intact and distinct.
out=$(run_dag set limit global 2>&1); rc=$?; assert_exit "set limit global still validates acus" 2 $rc
assert_contains "set limit global usage intact" "$out" "non-negative integer"
# usage help lists set-limits-global.
out=$(run_dag 2>&1)
assert_contains "usage lists set-limits-global" "$out" "dag set-limits-global"

# 5b3. slg: playbook twin of dag set limit global — recommend every org's cap,
#      write after CONFIRM DAG WRITE. Two spellings, no args.
out=$(run_dag slg); rc=$?
assert_exit "slg rc" 0 $rc
assert_contains "slg playbook" "$out" "# Playbook: slg"
assert_contains "slg command" "$out" "command: slg"
assert_contains "slg requested" "$out" "requested shell command: dag slg"
assert_contains "slg scope every org" "$out" "EVERY billing org"
assert_contains "slg org caps jq listed" "$out" "org-caps.jq"
assert_contains "slg pool budget" "$out" "DAG_MONTHLY_ACU_POOL"
assert_contains "slg org roster api" "$out" "/v3/enterprise/organizations"
assert_contains "slg org limits api" "$out" "/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits"
assert_contains "slg local agent product sum" "$out" "acus_by_product.cascade + acus_by_product.terminal"
assert_contains "slg cloud gate untouched" "$out" "cloud_agent caps are never touched"
assert_contains "slg write gate token" "$out" "CONFIRM DAG WRITE"
assert_contains "slg explicit-setter pointer" "$out" "dag set limit global"
assert_contains "slg distinct from seeding" "$out" "not dag set-limits-global"
# Spelling: dag set-limit-global-plan.
out=$(run_dag set-limit-global-plan); rc=$?
assert_exit "set-limit-global-plan rc" 0 $rc
assert_contains "set-limit-global-plan playbook" "$out" "# Playbook: slg"
assert_contains "set-limit-global-plan requested" "$out" "requested shell command: dag set-limit-global-plan"
# No positional args.
out=$(run_dag slg 3000 2>&1); rc=$?; assert_exit "slg extra arg" 2 $rc
assert_contains "slg extra arg hint" "$out" "dag set limit global <acus>"
# usage help lists slg.
out=$(run_dag 2>&1)
assert_contains "usage lists slg" "$out" "dag slg"
# all-commands surfaces the set-limits-global playbook too.
out=$(run_dag all-commands)
assert_contains "all-commands set-limits-global available" "$out" "# Playbook: set-limits-global"

# 6b. user command dispatch + validation.
out=$(run_dag user 2>&1); rc=$?; assert_exit "user noargs" 2 $rc
out=$(run_dag user not-an-email 2>&1); rc=$?; assert_exit "user bad email" 2 $rc
out=$(run_dag user bob@corp.com); rc=$?
assert_exit "user rc" 0 $rc
assert_contains "user playbook" "$out" "# Playbook: user"
assert_contains "user email" "$out" "user: bob@corp.com"

# 6c. align command: per-user routing audit against the ACU routing deck.
deck="${tmpdir}/routing-deck.md"
cat > "$deck" <<'EOF'
# Routing policy for Devin Enterprise
normal default: Claude Opus 5.5 Medium
avoid: Claude Sonnet 5 Medium
EOF
run_dag_align() { PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DAG_ROUTING_DECK="$deck" DEVIN_COG_KEY=test-cog-key DEVIN_SERVICE_KEY=test-ws-key zsh "$dag" "$@" }
out=$(run_dag_align align 2>&1); rc=$?; assert_exit "align noargs" 2 $rc
assert_contains "align noargs msg" "$out" "dag align: argument must be a user email"
out=$(run_dag_align align not-an-email 2>&1); rc=$?; assert_exit "align bad email" 2 $rc
out=$(run_dag_align align alice@corp.com extra@corp.com 2>&1); rc=$?; assert_exit "align extra args" 2 $rc
assert_contains "align extra args msg" "$out" "takes exactly one user email"
out=$(run_dag_align align alice@corp.com); rc=$?
assert_exit "align rc" 0 $rc
assert_contains "align playbook" "$out" "# Playbook: align"
assert_contains "align command" "$out" "command: align"
assert_contains "align requested" "$out" "requested shell command: dag align alice@corp.com"
assert_contains "align target" "$out" "align target: alice@corp.com"
assert_contains "align read-only scope" "$out" "read-only routing audit"
assert_contains "align verdict contract" "$out" "No routing alignment needed."
assert_contains "align email contract" "$out" "10-20 line plain-text email draft for Outlook"
assert_contains "align deck heading" "$out" "## ACU routing deck"
assert_contains "align deck source" "$out" "Source: ${deck}"
assert_contains "align deck content" "$out" "avoid: Claude Sonnet 5 Medium"
assert_contains "align windsurf gate" "$out" "No Windsurf key: stop after step 3's product split"
# Alias: dag routing <email>.
out=$(run_dag_align routing alice@corp.com); rc=$?
assert_exit "routing alias rc" 0 $rc
assert_contains "routing alias playbook" "$out" "# Playbook: align"
assert_contains "routing alias requested" "$out" "requested shell command: dag routing alice@corp.com"
out=$(run_dag_align routing 2>&1); rc=$?; assert_exit "routing alias noargs" 2 $rc
assert_contains "routing alias noargs msg" "$out" "dag routing: argument must be a user email"
# Missing deck is non-fatal: prompt flags ABSENT and inlines nothing.
out=$(PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DAG_ROUTING_DECK="${tmpdir}/no-such-deck.md" DEVIN_COG_KEY=k DEVIN_SERVICE_KEY=ws zsh "$dag" align alice@corp.com); rc=$?
assert_exit "align missing deck rc" 0 $rc
assert_contains "align missing deck note" "$out" "routing deck: ABSENT"
if [[ "$out" == *"Source: ${tmpdir}/no-such-deck.md"* ]]; then _fail "missing deck still inlined a deck section"; else _ok; fi
# usage help lists align + routing alias + deck config.
out=$(run_dag 2>&1)
assert_contains "usage lists align" "$out" "dag align <email>"
assert_contains "usage lists routing alias" "$out" "dag routing <email>"
assert_contains "usage lists deck config" "$out" "DAG_ROUTING_DECK"
# Deck never leaks into other commands' prompts.
out=$(run_dag_align status)
if [[ "$out" == *"## ACU routing deck"* ]]; then _fail "deck leaked into status prompt"; else _ok; fi

# 7. Env override: pool from environment wins over environment.env.
out=$(PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=k DAG_MONTHLY_ACU_POOL=9999 zsh "$dag" status 2>/dev/null)
assert_contains "env override" "$out" "DAG_MONTHLY_ACU_POOL: 9999"

# 7b. status --group prompts when no group is supplied, then seeds a scoped agent prompt.
out=$(print -r -- "Core Eng" | run_dag status --group 2>&1); rc=$?
assert_exit "status --group prompt rc" 0 $rc
assert_contains "status --group playbook" "$out" "# Playbook: status"
assert_contains "status --group command" "$out" "requested shell command: dag status --group"
assert_contains "status --group name" "$out" "idp group name: Core Eng"
assert_contains "status --group last3" "$out" "last 3 days"

out=$(run_dag status--group Core Eng); rc=$?
assert_exit "status--group alias rc" 0 $rc
assert_contains "status--group alias name" "$out" "idp group name: Core Eng"

# 8. all commands prompt seeds all-docs mode, existing DAG command context, and the spin-up contract.
out=$(run_dag all commands "design a weekly session spend audit"); rc=$?
assert_exit "all commands rc" 0 $rc
assert_contains "all commands playbook" "$out" "# Playbook: all-commands"
assert_contains "all commands docs index" "$out" "https://docs.devin.ai/llms.txt"
assert_contains "all commands acu docs" "$out" "https://docs.devin.ai/admin/billing/acu-limits"
assert_contains "all commands budget docs" "$out" "https://docs.devin.ai/admin/billing/budgets"
assert_contains "all commands usage config docs" "$out" "https://docs.devin.ai/desktop/accounts/api-reference/usage-config#overview"
assert_contains "all commands task" "$out" "generic task: design a weekly session spend audit"
assert_contains "all commands spin up" "$out" "spin it up"
assert_contains "all commands scoped user policy" "$out" "# Playbook: budget-user"
assert_contains "all commands budget route" "$out" "dag budgets"
assert_contains "all commands usage id lookup" "$out" "dag usage --user-email <email> --json"
if [[ "$out" == *"compute_caps_jq:"* || "$out" == *"boost_plan_jq:"* || "$out" == *"donor_record:"* ]]; then
  _fail "retired user allocation planner context leaked into all-commands"
else
  _ok
fi

out=$(run_dag all-commands); rc=$?
assert_exit "all-commands alias rc" 0 $rc
assert_contains "all-commands no task" "$out" "generic task: not provided"

out=$(PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY="" DEVIN_SERVICE_KEY="" zsh "$dag" all commands 2>&1); rc=$?
assert_exit "all commands no key rc" 0 $rc
assert_contains "all commands no key note" "$out" "Devin v3 key: ABSENT"
assert_contains "all commands no key docs" "$out" "https://docs.devin.ai/llms.txt"

out=$(run_dag all 2>&1); rc=$?
assert_exit "all missing commands rc" 2 $rc
assert_contains "all missing commands message" "$out" "expected: dag all commands [task...]"

# 9. Missing cog key -> exit 1 with setup hint; agent never launched.
out=$(PATH="${tmpdir}/bin:$PATH" DEVIN_COG_KEY="" DEVIN_SERVICE_KEY=ws zsh "$dag" status 2>&1); rc=$?
assert_exit "nokey rc" 1 $rc
assert_contains "nokey hint" "$out" "devin-cog-key"

# 10. Missing Windsurf key is non-fatal: prompt notes its absence.
out=$(PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=k DEVIN_SERVICE_KEY="" zsh "$dag" status 2>/dev/null); rc=$?
assert_exit "no ws key rc" 0 $rc
assert_contains "no ws key note" "$out" "Windsurf key: ABSENT"

# 11. Keys never appear in prompt.
out=$(run_dag set-limits)
if [[ "$out" == *test-cog-key* || "$out" == *test-ws-key* ]]; then _fail "key leaked into prompt"; else _ok; fi

# 12. Parent agent selection (--agent / shorthands) resolves the launcher.
run_dag_launcher() { PATH="${tmpdir}/bin:$PATH" DAG_PRINT_LAUNCHER=1 DEVIN_COG_KEY=test-cog-key DEVIN_SERVICE_KEY=test-ws-key zsh "$dag" "$@" }
out=$(run_dag_launcher status); rc=$?
assert_exit "default launcher rc" 0 $rc
assert_contains "default launcher claude" "$out" "clscb"
out=$(run_dag_launcher --agent codex status); rc=$?
assert_exit "agent codex rc" 0 $rc
assert_contains "agent codex launcher" "$out" "cxscb"
out=$(run_dag_launcher --agent=devin status); rc=$?
assert_exit "agent devin rc" 0 $rc
assert_contains "agent devin launcher" "$out" "devin --permission-mode dangerous --"
out=$(run_dag_launcher --claude status); rc=$?
assert_exit "shorthand claude rc" 0 $rc
assert_contains "shorthand claude launcher" "$out" "clscb"
out=$(run_dag_launcher --codex status); rc=$?
assert_exit "shorthand codex rc" 0 $rc
assert_contains "shorthand codex launcher" "$out" "cxscb"
out=$(run_dag_launcher --devin status); rc=$?
assert_exit "shorthand devin rc" 0 $rc
assert_contains "shorthand devin launcher" "$out" "devin --permission-mode dangerous --"
for profile in co cf; do
  out=$(run_dag_launcher "--${profile}" status); rc=$?
  assert_exit "profile ${profile} rc" 0 $rc
  assert_eq "profile ${profile} launcher" "$profile" "$out"
done
# devin-family profiles get a `--` separator so the prompt lands as devin's
# positional PROMPT (devin only accepts the prompt past `--`).
for profile in deo def des del det dey; do
  out=$(run_dag_launcher "--${profile}" status); rc=$?
  assert_exit "profile ${profile} rc" 0 $rc
  assert_eq "profile ${profile} launcher" "${profile} --" "$out"
done
out=$(run_dag_launcher --defu status); rc=$?
assert_exit "profile defu rc" 0 $rc
assert_eq "profile defu launcher" "DEFU_YOLO=1 defu --" "$out"

# 13. Env overrides per-agent launchers; legacy DAG_LAUNCHER only applies without --agent.
out=$(DAG_LAUNCHER_CODEX="my-codex" run_dag_launcher --codex status)
assert_contains "codex launcher override" "$out" "my-codex"
out=$(DAG_LAUNCHER="my-default" run_dag_launcher status)
assert_contains "legacy launcher override" "$out" "my-default"
out=$(DAG_LAUNCHER="my-default" run_dag_launcher --codex status)
assert_contains "agent flag beats legacy launcher" "$out" "cxscb"
out=$(DAG_LAUNCHER_CO="my-co" run_dag_launcher --co status)
assert_eq "co launcher override" "my-co" "$out"
out=$(DAG_LAUNCHER_CF="my-cf" run_dag_launcher --cf status)
assert_eq "cf launcher override" "my-cf" "$out"
out=$(DAG_LAUNCHER_DEO="my-deo" run_dag_launcher --deo status)
assert_eq "deo launcher override" "my-deo --" "$out"
out=$(DAG_LAUNCHER_DEF="my-def" run_dag_launcher --def status)
assert_eq "def launcher override" "my-def --" "$out"
out=$(DAG_LAUNCHER_DES="my-des" run_dag_launcher --des status)
assert_eq "des launcher override" "my-des --" "$out"
out=$(DAG_LAUNCHER_DEL="my-del" run_dag_launcher --del status)
assert_eq "del launcher override" "my-del --" "$out"
out=$(DAG_LAUNCHER_DET="my-det" run_dag_launcher --det status)
assert_eq "det launcher override" "my-det --" "$out"
out=$(DAG_LAUNCHER_DEY="my-dey" run_dag_launcher --dey status)
assert_eq "dey launcher override" "my-dey --" "$out"
out=$(DAG_LAUNCHER_DEFU="my-defu --mode" run_dag_launcher --defu status)
assert_eq "defu launcher override" "my-defu --mode --" "$out"
# Devin-ness of the default launcher is detected from its command text.
out=$(DAG_LAUNCHER="deo" run_dag_launcher status)
assert_eq "devin-like default launcher gets --" "deo --" "$out"
out=$(DAG_LAUNCHER="DEFU_YOLO=1 defu" run_dag_launcher status)
assert_eq "defu-like default launcher gets --" "DEFU_YOLO=1 defu --" "$out"
out=$(DAG_LAUNCHER="my-default" run_dag_launcher status)
assert_eq "non-devin default launcher no --" "my-default" "$out"
# Single `--`, never doubled, for the canonical devin agent.
out=$(run_dag_launcher --devin status)
assert_eq "devin launcher single dashdash" "devin --permission-mode dangerous --" "$out"
out=$(run_dag --defu setup-extract); rc=$?
assert_exit "defu local setup-extract rc" 0 $rc
assert_contains "defu local setup-extract stays local" "$out" "security add-generic-password"

# 13b. Codex pin selectors (Profiles codex-models.zsh): bare prompt, no `--`.
for pin in cxl cxll cxlm cxlh cxlu cxs cxsl cxsm cxsh cxsu cxa cxal cxam cxah cxau; do
  out=$(run_dag_launcher "--${pin}" status); rc=$?
  assert_exit "codex pin ${pin} rc" 0 $rc
  assert_eq "codex pin ${pin} launcher" "$pin" "$out"
  out=$(PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=k DEVIN_SERVICE_KEY=ws zsh "$dag" "--${pin}" boost.org "Platform Eng" 2>&1); rc=$?
  assert_exit "codex pin ${pin} retired route rc" 2 $rc
  assert_contains "codex pin ${pin} migration diagnostic" "$out" "legacy account-wide user allocation is retired"
  if [[ "$out" == *"--${pin}"* ]]; then _fail "--${pin} leaked into prompt"; else _ok; fi
done
out=$(run_dag_launcher --cxm status)
assert_eq "codex picker launcher" "CXM --" "$out"
out=$(DAG_LAUNCHER_CXSH="my-cxsh full" run_dag_launcher --cxsh status)
assert_eq "codex pin launcher override" "my-cxsh full" "$out"
out=$(DAG_LAUNCHER_CXM="CXM -- ultra" run_dag_launcher --cxm status)
assert_eq "codex picker launcher override" "CXM -- ultra" "$out"
out=$(run_dag_launcher --cxq status 2>&1); rc=$?
assert_exit "unknown codex pin rc" 2 $rc
out=$(run_dag_launcher --agent cxsh status 2>&1); rc=$?
assert_exit "codex pin rejected as canonical agent rc" 2 $rc
out=$(run_dag help)
assert_contains "usage codex pin flags" "$out" "--cxl/--cxs/--cxa"
assert_contains "usage codex pin launcher config" "$out" "DAG_LAUNCHER_CX<PIN>"

# 14. Invalid agent -> exit 2; agent flags rejected after the command.
out=$(run_dag_launcher --agent gemini status 2>&1); rc=$?
assert_exit "bad agent rc" 2 $rc
assert_contains "bad agent message" "$out" "claude, codex, devin"
out=$(run_dag_launcher --agent 2>&1); rc=$?
assert_exit "missing agent rc" 2 $rc
out=$(run_dag_launcher --agent co status 2>&1); rc=$?
assert_exit "profile rejected as canonical agent rc" 2 $rc
assert_contains "profile rejected as canonical agent message" "$out" "claude, codex, devin"

# 15. Agent flag does not leak into the prompt or break command dispatch.
out=$(PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=k DEVIN_SERVICE_KEY=ws zsh "$dag" --agent codex budget-user budget-1 'auth0|alice'); rc=$?
assert_exit "agent prompt rc" 0 $rc
assert_contains "agent prompt playbook" "$out" "# Playbook: budget-user"
if [[ "$out" == *--agent* ]]; then _fail "--agent leaked into prompt"; else _ok; fi
for profile in co cf deo def des del det defu; do
  out=$(PATH="${tmpdir}/bin:$PATH" DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=k DEVIN_SERVICE_KEY=ws zsh "$dag" "--${profile}" status); rc=$?
  assert_exit "profile prompt rc ${profile}" 0 $rc
  assert_contains "profile prompt playbook ${profile}" "$out" "# Playbook: status"
  if [[ "$out" == *"--${profile}"* ]]; then _fail "--${profile} leaked into prompt"; else _ok; fi
done
# Usage mentions agent selection.
out=$(run_dag help)
assert_contains "usage agent flag" "$out" "--agent claude|codex|devin"
assert_contains "usage profile flags" "$out" "--co|--cf|--deo|--def|--des|--del|--det"
assert_contains "usage defu profile flag" "$out" "--defu"
assert_contains "usage defu launcher config" "$out" "DAG_LAUNCHER_DEFU"
assert_contains "usage profile launcher config" "$out" "DAG_LAUNCHER_CO"
assert_contains "usage des launcher config" "$out" "DAG_LAUNCHER_DES"
assert_contains "usage del launcher config" "$out" "DAG_LAUNCHER_DEL"
assert_contains "usage det launcher config" "$out" "DAG_LAUNCHER_DET"

source "${script_dir}/../../../aliases.zsh"
dag() { print -r -- "${(j:|:)@}" }
out=$(dag--defu status --group "Platform Eng"); rc=$?
assert_exit "dag--defu wrapper rc" 0 $rc
assert_eq "dag--defu wrapper forwarding" "--defu|status|--group|Platform Eng" "$out"
out=$(dag.align alice@corp.com); rc=$?
assert_exit "dag.align wrapper rc" 0 $rc
assert_eq "dag.align wrapper forwarding" "align|alice@corp.com" "$out"
out=$(dag.routing alice@corp.com); rc=$?
assert_exit "dag.routing wrapper rc" 0 $rc
assert_eq "dag.routing wrapper forwarding" "routing|alice@corp.com" "$out"
# Dotted wrappers hoist launcher selectors before the command, any position.
out=$(dag.align --defu alice@corp.com)
assert_eq "dag.align defu hoist" "--defu|align|alice@corp.com" "$out"
out=$(dag.align alice@corp.com --cxlh)
assert_eq "dag.align trailing cxlh hoist" "--cxlh|align|alice@corp.com" "$out"
out=$(dag.align --agent codex alice@corp.com)
assert_eq "dag.align agent pair hoist" "--agent|codex|align|alice@corp.com" "$out"
out=$(dag.align --agent=devin alice@corp.com)
assert_eq "dag.align agent= hoist" "--agent=devin|align|alice@corp.com" "$out"
out=$(dag.routing --cf alice@corp.com)
assert_eq "dag.routing cf hoist" "--cf|routing|alice@corp.com" "$out"
out=$(dag.flat-cap 250 "Hub Core"); rc=$?
assert_exit "dag.flat-cap wrapper rc" 0 $rc
assert_eq "dag.flat-cap wrapper forwarding" "flat-cap|250|Hub Core" "$out"
out=$(dag.flat-cap 250 "Hub Core" --defu)
assert_eq "dag.flat-cap defu hoist" "--defu|flat-cap|250|Hub Core" "$out"
out=$(dag.boost --defu all)
assert_eq "dag.boost defu hoist" "--defu|boost|all" "$out"
out=$(dag.boost --del alice@corp.com 50)
assert_eq "dag.boost del hoist" "--del|boost|alice@corp.com|50" "$out"
out=$(dag.org-cap Acme +300); rc=$?
assert_exit "dag.org-cap wrapper rc" 0 $rc
assert_eq "dag.org-cap wrapper forwarding" "org-cap|Acme|+300" "$out"
out=$(dag.org-cap --defu "Platform Eng" +300)
assert_eq "dag.org-cap defu hoist" "--defu|org-cap|Platform Eng|+300" "$out"
out=$(dag.org-cap Acme 1200 --cxlh)
assert_eq "dag.org-cap trailing cxlh hoist" "--cxlh|org-cap|Acme|1200" "$out"
out=$(dag.flat-cap 250); rc=$?
assert_exit "dag.flat-cap wrapper rc" 0 $rc
assert_eq "dag.flat-cap wrapper forwarding" "flat-cap|250" "$out"
out=$(dag.flat-cap --defu 250)
assert_eq "dag.flat-cap defu hoist" "--defu|flat-cap|250" "$out"
out=$(dag.flat-cap 250 --cxlh)
assert_eq "dag.flat-cap trailing cxlh hoist" "--cxlh|flat-cap|250" "$out"
# Pinned variants: dag.align.<v> / dag.routing.<v> / dag.org-cap.<v> /
# dag.flat-cap.<v> for every launcher selector.
for v in claude codex devin co cf deo def des del det dey defu \
         cxl cxll cxlm cxlh cxlu cxs cxsl cxsm cxsh cxsu cxa cxal cxam cxah cxau cxm; do
  for c in align routing org-cap flat-cap; do
    out=$(dag.${c}.${v} alice@corp.com); rc=$?
    assert_exit "dag.${c}.${v} rc" 0 $rc
    assert_eq "dag.${c}.${v} forwarding" "--${v}|${c}|alice@corp.com" "$out"
  done
done
for v in claude codex devin co cf deo def des del det dey defu \
         cxl cxll cxlm cxlh cxlu cxs cxsl cxsm cxsh cxsu cxa cxal cxam cxah cxau cxm; do
  out=$(dag.flat-cap.${v} 250 "Hub Core"); rc=$?
  assert_exit "dag.flat-cap.${v} rc" 0 $rc
  assert_eq "dag.flat-cap.${v} forwarding" "--${v}|flat-cap|250|Hub Core" "$out"
done
out=$(dag.flat-cap.cx 250 "Hub Core")
assert_eq "dag.flat-cap.cx = --codex" "--codex|flat-cap|250|Hub Core" "$out"
out=$(dag.align.cx alice@corp.com)
assert_eq "dag.align.cx = --codex" "--codex|align|alice@corp.com" "$out"
out=$(dag.routing.cx alice@corp.com)
assert_eq "dag.routing.cx = --codex" "--codex|routing|alice@corp.com" "$out"
out=$(dag.org-cap.cx Acme +300)
assert_eq "dag.org-cap.cx = --codex" "--codex|org-cap|Acme|+300" "$out"
out=$(dag.flat-cap.cx 250)
assert_eq "dag.flat-cap.cx = --codex" "--codex|flat-cap|250" "$out"
out=$(dag.align.defu alice@corp.com --agent codex)
assert_eq "dag.align.defu still hoists extra selectors" "--defu|--agent|codex|align|alice@corp.com" "$out"
# Pre-existing plain aliases must not shadow the pinned functions on re-source.
alias dag.align.co='dag co-shadow'
source "${script_dir}/../../../aliases.zsh"
dag() { print -r -- "${(j:|:)@}" }
out=$(dag.align.co alice@corp.com)
assert_eq "dag.align.co beats stale alias" "--co|align|alice@corp.com" "$out"

# Org-only planners retain their org planner context and legacy gate ceiling.
for c in "set-limits-global" "slg" "org-cap Platform Eng +300"; do
  out=$(run_dag ${=c} 2>/dev/null)
  assert_contains "org ceiling in ${c}" "$out" "org ceiling: Σ every org's local + cloud caps <= 24000"
  assert_contains "rule 16 ceiling in ${c}" "$out" "16. **Legacy org-gate ceiling + cloud default-zero.**"
done
out=$(run_dag org-cap "Platform Eng" 2>/dev/null)
assert_contains "org-cap planner retained" "$out" "org_rebalance_jq: "
if [[ "$out" == *"v3beta1/enterprise/users/"* || "$out" == *"donor_record:"* ]]; then _fail "org-cap user planner context leaked"; else _ok; fi
out=$(run_dag slg 2>/dev/null)
assert_contains "slg every org incl Vontier" "$out" "every org is in scope, Vontier included"

# org-cap: new org-gate change mode with funding choice.
out=$(run_dag org-cap "Platform Eng"); rc=$?
assert_exit "org-cap rc" 0 $rc
assert_contains "org-cap playbook" "$out" "# Playbook: org-cap"
assert_contains "org-cap selector" "$out" "org selector: Platform Eng"
assert_contains "org-cap recommend" "$out" "recommend via auto-need"
assert_contains "org-cap funding modes" "$out" "ZERO-SUM, POOL HEADROOM, or MIXED"
out=$(run_dag org cap "Platform Eng" +300); rc=$?
assert_exit "org cap two-word rc" 0 $rc
assert_contains "org cap delta" "$out" "+300 ACUs above the current cap"
out=$(run_dag org-cap "Platform Eng" 1200); rc=$?
assert_exit "org-cap absolute rc" 0 $rc
assert_contains "org-cap absolute" "$out" "set cap to 1200 ACUs (absolute)"
out=$(run_dag org-cap 2>&1); rc=$?; assert_exit "org-cap no org" 2 $rc
out=$(run_dag org-cap a@b.co 2>&1); rc=$?; assert_exit "org-cap email rejected" 2 $rc
out=$(run_dag org-cap "Platform Eng" xx 2>&1); rc=$?; assert_exit "org-cap bad amount" 2 $rc
out=$(run_dag org-cap "Platform Eng" +0 2>&1); rc=$?; assert_exit "org-cap zero delta" 2 $rc
assert_contains "org-cap zero pointer" "$out" "dag set limit global 0"
out=$(run_dag org-cap "Platform Eng" 0 2>&1); rc=$?; assert_exit "org-cap bare zero" 2 $rc
assert_contains "org-cap bare zero pointer" "$out" "dag set limit global 0"
out=$(run_dag org-cap "Platform Eng" 000 2>&1); rc=$?; assert_exit "org-cap zero-padded zero" 2 $rc
out=$(run_dag org-cap "Platform Eng" -5 2>&1); rc=$?; assert_exit "org-cap negative amount" 2 $rc
assert_contains "org-cap negative plain msg" "$out" "positive integer"
if [[ "$out" == *"quote multi-word"* ]]; then _fail "org-cap numeric bad amount has no quoting hint"; else _ok; fi
out=$(run_dag org-cap "Platform Eng" 1.5 2>&1); rc=$?; assert_exit "org-cap decimal amount" 2 $rc
assert_contains "org-cap decimal plain msg" "$out" "positive integer"
out=$(run_dag org-cap -Platform 2>&1); rc=$?; assert_exit "org-cap leading-dash selector" 2 $rc
assert_contains "org-cap leading-dash msg" "$out" "must be an org_id or org name"
out=$(run_dag org-cap Platform Eng 300); rc=$?
assert_exit "org-cap unquoted multi-word with amount" 0 $rc
assert_contains "org-cap unquoted selector" "$out" "org selector: Platform Eng"
assert_contains "org-cap unquoted amount" "$out" "set cap to 300 ACUs (absolute)"
out=$(run_dag org-cap Platform Eng 2>&1); rc=$?; assert_exit "org-cap unquoted multi-word no amount" 2 $rc
assert_contains "org-cap quoting hint" "$out" "quote multi-word org names"
out=$(run_dag org-cap "Platform Eng" +007); rc=$?
assert_exit "org-cap +007 rc" 0 $rc
assert_contains "org-cap +007 normalized" "$out" "requested amount: +7 ACUs above the current cap"
out=$(run_dag org-cap "Platform Eng" 00500); rc=$?
assert_contains "org-cap absolute normalized" "$out" "set cap to 500 ACUs (absolute)"
out=$(run_dag org-cap "Platform Eng" 12345678901234567890 2>&1); rc=$?; assert_exit "org-cap 20-digit amount" 2 $rc
assert_contains "org-cap 20-digit msg" "$out" "at most 9 digits"
out=$(run_dag org-cap "Platform Eng" 999999999); rc=$?; assert_exit "org-cap 9-digit amount ok" 0 $rc
assert_contains "org-cap 9-digit context" "$out" "set cap to 999999999 ACUs (absolute)"
out=$(run_dag org-cap "Platform Eng" +300); rc=$?
assert_contains "org-cap command label" "$out" "requested shell command: dag org-cap Platform Eng +300"
assert_contains "org-cap planning-only line" "$out" "amount is planning input only"
out=$(run_dag org cap "Platform Eng" +300); rc=$?
assert_contains "org cap command label" "$out" "requested shell command: dag org cap Platform Eng +300"
out=$(run_dag org frobnicate 2>&1); rc=$?; assert_exit "org unknown subword" 2 $rc
assert_contains "org unknown subword msg" "$out" "unknown org command"
out=$(run_dag 2>&1)
assert_contains "usage org-cap" "$out" "dag org-cap <org_id|org_name> [+acus|acus]"
out=$(run_dag all commands 2>&1)
assert_contains "all-commands includes org-cap" "$out" "# Playbook: org-cap"

report
