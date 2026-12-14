#!/usr/bin/env zsh
# dag usage — local read-only consumption report.
# Drives bin/dag with a stubbed curl so the whole fetch/paginate/encode/compute
# path runs offline. Asserts consumption, pagination, URL-encoding, flags,
# read-only behavior, and key non-leakage.
set -u
script_dir=${0:A:h}
source "${script_dir}/harness.zsh"
dag="${script_dir}/../bin/dag"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
mkdir -p "${tmpdir}/bin"

# Fake security: always miss, so DEVIN_COG_KEY drives key resolution.
cat > "${tmpdir}/bin/security" <<'EOF'
#!/usr/bin/env zsh
exit 44
EOF
chmod +x "${tmpdir}/bin/security"

# Stub curl. Routes by URL; records any write verb to $DAG_TEST_WRITES.
# Output mirrors real curl with -w $'\n%{http_code}': body, newline, code.
cat > "${tmpdir}/bin/curl" <<'EOF'
#!/usr/bin/env zsh
url="" prev=""
for a in "$@"; do
  [[ "$prev" == "-X" && "$a" != GET ]] && print -r -- "$a" >> "${DAG_TEST_WRITES:-/dev/null}"
  [[ "$a" == http* ]] && url=$a
  prev=$a
done
body='{}' code=404
[[ -n "${DAG_TEST_URLS:-}" ]] && print -r -- "$url" >> "$DAG_TEST_URLS"
case "$url" in
  *consumption/cycles*)
    body='{"items":[{"after":0,"before":500000}]}'; code=200 ;;
  *usage-policies/budgets?first=200*)
    if [[ "${FAKE_BUDGET_ORG_SCOPE:-}" == newline ]]; then
      body='{"items":[{"budget_id":"budget|one","name":"Budget One","status":"active","org_ids":["org-a\norg-b"]}],"has_next_page":false,"end_cursor":null}'
    elif [[ "${FAKE_BUDGET_ORG_SCOPE:-}" == dot ]]; then
      body='{"items":[{"budget_id":"budget|one","name":"Budget One","status":"active","org_ids":[".."]}],"has_next_page":false,"end_cursor":null}'
    else
      body='{"items":[
        {"budget_id":"budget|one","name":"Budget One","status":"active","org_ids":["org-a","org-b"]},
        {"budget_id":"budget-two","name":"Other Budget","status":"active","org_ids":["org-other"]}
      ],"has_next_page":false,"end_cursor":null}'
    fi
    code=200 ;;
  *usage-policies/budgets/budget%7Cone/users/u1*)
    if [[ "${FAKE_BUDGET_TIER_LIMIT:-}" == missing ]]; then
      body='{"user_id":"u1","cycle_acu_limit_override":null,"temporary_cycle_acu_limit":null,"effective_cycle_acu_limit":0,"tier_name":"Starter","limit_source":"tier"}'
    else
      body='{"user_id":"u1","cycle_acu_limit_override":null,"temporary_cycle_acu_limit":null,"effective_cycle_acu_limit":0,"tier_cycle_acu_limit":100,"tier_name":"Starter","limit_source":"tier"}'
    fi
    code=200 ;;
  *organizations/org-a/consumption/daily/users/u1*)
    body='{"total_acus":10,"consumption_by_date":[{"date":86400,"acus":10,"acus_by_product":{"devin":6,"cascade":4}}]}'; code="${FAKE_BUDGET_ORG_A_CODE:-200}" ;;
  *organizations/org-b/consumption/daily/users/u1*)
    body='{"total_acus":20,"consumption_by_date":[{"date":86400,"acus":20,"acus_by_product":{"devin":10,"cascade":10}}]}'; code="${FAKE_BUDGET_ORG_B_CODE:-200}" ;;
  *organizations/org-other/consumption/daily/users/u1*)
    body='{"total_acus":999,"consumption_by_date":[{"date":86400,"acus":999}]}'; code=200 ;;
  *users/consumption/acu-limits*)              # default per-user cap
    body='{"local_agent":{"cycle_acu_limit":300}}'; code=200 ;;
  *members/idp-users*email=idp-only%40x.io*)
    body='{"items":[
      {"user_id":"idp|only","email":"idp-only@x.io","name":"IDP Only","idp_role_assignments":[{"idp_group_name":"IDP Only","org_id":"org-idp","role":{"role_name":"Engineer"}}]}
    ],"has_next_page":false,"total":1}'; code=200 ;;
  *members/idp-users*email=missing%40x.io*)
    body='{"items":[],"has_next_page":false,"total":0}'; code=200 ;;
  *members/idp-users*)
    body='{"items":[
      {"user_id":"u1","email":"a@x.io","name":"A","idp_role_assignments":[{"idp_group_name":"Core Eng","org_id":"org-alpha","role":{"role_name":"Engineer"}}]},
      {"user_id":"okta|u3","email":"c@x.io","name":"C","idp_role_assignments":[{"idp_group_name":"Core Eng","org_id":"org-beta","role":{"role_name":"Engineer"}}]},
      {"user_id":"idp|only","email":"idp-only@x.io","name":"IDP Only","idp_role_assignments":[{"idp_group_name":"IDP Only","org_id":"org-idp","role":{"role_name":"Engineer"}}]},
      {"user_id":"u2","email":"b@x.io","name":"B","idp_role_assignments":[{"idp_group_name":"Other Eng","org_id":"org-gamma","role":{"role_name":"Engineer"}}]}
    ],"has_next_page":false,"total":4}'; code=200 ;;
  *members/users*email=a%40x.io*)
    body='{"items":[{"user_id":"u1","email":"a@x.io","name":"A"}],"has_next_page":false,"total":1}'; code=200 ;;
  *members/users*email=dot-user%40x.io*)
    body='{"items":[{"user_id":"..","email":"dot-user@x.io","name":"Dot User"}],"has_next_page":false,"total":1}'; code=200 ;;
  *members/users*email=dupe%40x.io*)
    body='{"items":[{"user_id":"dupe-1","email":"dupe@x.io","name":"Dupe One"},{"user_id":"dupe-2","email":"DUPE@x.io","name":"Dupe Two"}],"has_next_page":false,"total":2}'; code=200 ;;
  *members/users*email=authfail%40x.io*)
    body='{"items":[{"user_id":"authfail","email":"authfail@x.io","name":"Auth Fail"}],"has_next_page":false,"total":1}'; code=200 ;;
  *members/users*email=idp-only%40x.io*)
    body='{"items":[],"has_next_page":false,"total":0}'; code=200 ;;
  *members/users*email=missing%40x.io*)
    body='{"items":[],"has_next_page":false,"total":0}'; code=200 ;;
  *members/users*)
    if [[ "$url" == *after=CUR1* ]]; then
      body='{"items":[{"user_id":"u2","email":"b@x.io","name":"B"}],"has_next_page":false}'; code=200
    else
      body='{"items":[{"user_id":"u1","email":"a@x.io","name":"A"},{"user_id":"okta|u3","email":"c@x.io","name":"C"}],"has_next_page":true,"end_cursor":"CUR1"}'; code=200
    fi ;;
  *consumption/daily/users/*)
    case "$url" in
      *daily/users/u1*)          body='{"total_acus":350,"consumption_by_date":[{"date":0,"acus":200,"acus_by_product":{"devin":100,"cascade":50,"terminal":30,"review":20}},{"date":172800,"acus":60,"acus_by_product":{"devin":20,"cascade":20,"terminal":10,"review":10}},{"date":259200,"acus":90,"acus_by_product":{"devin":50,"cascade":20,"terminal":10,"review":10}}]}'; code=200 ;;
      *daily/users/okta%7Cu3*)   body='{"total_acus":50,"consumption_by_date":[{"date":0,"acus":20,"acus_by_product":{"devin":5,"cascade":5,"terminal":5,"review":5}},{"date":259200,"acus":30,"acus_by_product":{"devin":10,"cascade":10,"terminal":5,"review":5}}]}';  code=200 ;;
      *daily/users/idp%7Conly*)   body='{"total_acus":42,"consumption_by_date":[{"date":259200,"acus":42,"acus_by_product":{"devin":20,"cascade":10,"terminal":7,"review":5}}]}'; code=200 ;;
      *daily/users/authfail*)     body='{"error":"forbidden","detail":"missing consumption permission"}'; code=403 ;;
      *daily/users/u2*)          body='{"total_acus":120,"consumption_by_date":[{"date":259200,"acus":120,"acus_by_product":{"devin":100,"cascade":10,"terminal":5,"review":5}}]}'; code=200 ;;
      *)                         body='{"total_acus":0}';   code=200 ;;
    esac ;;
  *enterprise/users/*/consumption/acu-limits*) # per-user override
    case "$url" in
      *users/u2/consumption/acu-limits*) body='{"local_agent":{"cycle_acu_limit":500}}'; code=200 ;;
      *)                                 body='{}'; code=404 ;;   # no override -> inherit default
    esac ;;
esac
printf '%s\n%s' "$body" "$code"
EOF
chmod +x "${tmpdir}/bin/curl"

writes="${tmpdir}/writes.log"; : > "$writes"
run_usage() {
  PATH="${tmpdir}/bin:$PATH" DAG_TEST_WRITES="$writes" DAG_TEST_URLS="${tmpdir}/urls.log" \
    DEVIN_COG_KEY=test-cog-key DAG_NOW_EPOCH=345600 \
    DAG_STATE_DIR="${tmpdir}/state" \
    zsh "$dag" usage "$@"
}

# 1. Default table run.
out=$(run_usage 2>/dev/null); rc=$?
assert_exit "usage rc" 0 $rc
assert_contains "usage header" "$out" "enterprise consumption"
assert_contains "usage scope note" "$out" "User limits are budget-scoped"
assert_contains "usage user a" "$out" "a@x.io"
assert_contains "usage user b (page 2)" "$out" "b@x.io"      # pagination via after=CUR1
assert_contains "usage user c" "$out" "c@x.io"
assert_contains "usage consumption total" "$out" "350"
assert_contains "usage totals" "$out" "3 users"
assert_contains "usage scope instruction" "$out" "User limits are budget-scoped"

# 2. Read-only: stub saw no write verb.
nwrites=$(wc -l < "$writes" | tr -d ' ')
assert_eq "usage no write verbs" 0 "$nwrites"

# 3. Key never leaks into output.
if [[ "$out" == *test-cog-key* ]]; then _fail "usage key leaked"; else _ok; fi

# 4. JSON mode -> structured, sorted, precedence correct.
js=$(run_usage --json 2>/dev/null); rc=$?
assert_exit "usage --json rc" 0 $rc
assert_eq "usage json row count" 3 "$(jq '.rows|length' <<<"$js")"
assert_eq "usage json top email" "a@x.io" "$(jq -r '.rows[0].email' <<<"$js")"
assert_eq "usage json scope" "enterprise" "$(jq -r '.usage_scope' <<<"$js")"
assert_eq "usage json consumed" "350" "$(jq -r '.rows[0].consumed' <<<"$js")"
if jq -e '.rows[] | has("cap") or has("ratio") or has("state")' <<<"$js" >/dev/null; then _fail "usage JSON must omit retired cap fields"; else _ok; fi

# 5. --top limits rows.
out=$(run_usage --top 1 2>/dev/null); rc=$?
assert_exit "usage --top rc" 0 $rc
assert_contains "usage --top keeps top" "$out" "a@x.io"
if [[ "$out" == *b@x.io* ]]; then _fail "usage --top should drop b@x.io"; else _ok; fi

# 6. Flag validation.
out=$(run_usage --top 0 2>&1); rc=$?; assert_exit "usage --top 0" 2 $rc
out=$(run_usage --top abc 2>&1); rc=$?; assert_exit "usage --top non-int" 2 $rc
out=$(run_usage --bogus 2>&1); rc=$?; assert_exit "usage bad flag" 2 $rc
assert_contains "usage bad flag msg" "$out" "unknown flag"

# 6b. IDP group mode prompts when no group is supplied, then filters to that group
# and adds detailed current-cycle + last-3-days status columns.
out=$(print -r -- "Core Eng" | run_usage --group 2>/dev/null); rc=$?
assert_exit "usage --group prompt rc" 0 $rc
assert_contains "usage --group title" "$out" "IDP group: Core Eng"
assert_contains "usage --group last3 header" "$out" "LAST3"
assert_contains "usage --group a" "$out" "a@x.io"
assert_contains "usage --group c" "$out" "c@x.io"
if [[ "$out" == *b@x.io* ]]; then _fail "usage --group should exclude b@x.io"; else _ok; fi
assert_contains "usage --group a last3" "$out" "150"
assert_contains "usage --group totals" "$out" "Group totals: 2 users"
assert_contains "usage --group product mix" "$out" "last3 product mix"

# 6c. IDP group mode accepts unquoted multi-word names before later flags.
js=$(run_usage --group Core Eng --json 2>/dev/null); rc=$?
assert_exit "usage --group json rc" 0 $rc
assert_eq "usage --group json name" "Core Eng" "$(jq -r '.group.name' <<<"$js")"
assert_eq "usage --group json row count" 2 "$(jq '.rows|length' <<<"$js")"
assert_eq "usage --group json total last3" "180" "$(jq -r '.totals.last3_acus' <<<"$js")"
assert_eq "usage --group json a last3" "150" "$(jq -r '.rows[]|select(.email=="a@x.io").last3_acus' <<<"$js")"

# 6e. --user-email resolves a normalized direct members/users email query, then
# prints one user's cycle total plus daily/product breakdown.
out=$(run_usage --user-email " A@X.IO " 2>/dev/null); rc=$?
assert_exit "usage --user-email direct rc" 0 $rc
assert_contains "usage --user-email title" "$out" "dag usage --user-email — user: a@x.io"
assert_contains "usage --user-email user id" "$out" "user_id: u1"
assert_contains "usage --user-email source" "$out" "lookup: members/users exact email query"
assert_contains "usage --user-email total" "$out" "total: 350 ACUs"
assert_contains "usage --user-email daily header" "$out" "DATE"
assert_contains "usage --user-email daily product" "$out" "DEVIN"
assert_contains "usage --user-email day one" "$out" "1970-01-01"
assert_contains "usage --user-email product number" "$out" "100"

# 6f. --user-email JSON keeps the same selected-user detail machine-readable.
js=$(run_usage --user-email a@x.io --json 2>/dev/null); rc=$?
assert_exit "usage --user-email json rc" 0 $rc
assert_eq "usage --user-email json email" "a@x.io" "$(jq -r '.user.email' <<<"$js")"
assert_eq "usage --user-email json id" "u1" "$(jq -r '.user.user_id' <<<"$js")"
assert_eq "usage --user-email json total" "350" "$(jq -r '.usage.total_acus' <<<"$js")"
assert_eq "usage --user-email json days" "3" "$(jq -r '.usage.daily|length' <<<"$js")"
assert_eq "usage --user-email json devin total" "170" "$(jq -r '.usage.product_totals.devin' <<<"$js")"
assert_eq "usage --user-email enterprise scope" "enterprise" "$(jq -r '.usage_scope' <<<"$js")"
if jq -e 'has("effective_cap") or has("default_cap") or has("override")' <<<"$js" >/dev/null; then _fail "user detail must omit retired cap fields"; else _ok; fi
if grep -E 'v3beta1/enterprise/users.*/consumption/acu-limits|v3beta1/enterprise/users/consumption/acu-limits' "${tmpdir}/urls.log" >/dev/null; then
  _fail "usage called a legacy account-wide or per-user limit endpoint"
else
  _ok
fi

# 6g. --user-email falls back to IDP-derived users when direct enterprise lookup has no exact match.
out=$(run_usage --user-email idp-only@x.io 2>/dev/null); rc=$?
assert_exit "usage --user-email idp fallback rc" 0 $rc
assert_contains "usage --user-email idp title" "$out" "idp-only@x.io"
assert_contains "usage --user-email idp encoded id" "$out" "user_id: idp|only"
assert_contains "usage --user-email idp source" "$out" "lookup: idp-users exact email query"
assert_contains "usage --user-email idp total" "$out" "total: 42 ACUs"

# 6h. --user-email reports useful stable failures.
out=$(run_usage --user-email not-an-email 2>&1); rc=$?
assert_exit "usage --user-email invalid rc" 2 $rc
assert_contains "usage --user-email invalid msg" "$out" "must be an email"

out=$(run_usage --user-email "" 2>&1); rc=$?
assert_exit "usage --user-email empty rc" 2 $rc
assert_contains "usage --user-email empty msg" "$out" "must be an email"

out=$(run_usage --user-email missing@x.io 2>&1); rc=$?
assert_exit "usage --user-email not found rc" 1 $rc
assert_contains "usage --user-email not found msg" "$out" "no user found for email missing@x.io"
assert_contains "usage --user-email not found scope" "$out" "members/users and idp-users"

out=$(run_usage --user-email dupe@x.io 2>&1); rc=$?
assert_exit "usage --user-email duplicate rc" 1 $rc
assert_contains "usage --user-email duplicate msg" "$out" "multiple users found for email dupe@x.io"
assert_contains "usage --user-email duplicate id 1" "$out" "dupe-1"
assert_contains "usage --user-email duplicate id 2" "$out" "dupe-2"

out=$(run_usage --user-email authfail@x.io 2>&1); rc=$?
assert_exit "usage --user-email auth failure rc" 1 $rc
assert_contains "usage --user-email auth failure status" "$out" "failed [403]"
assert_contains "usage --user-email auth failure permission" "$out" "ViewAccountConsumption"

# 6d. Alternate compact command spelling is accepted.
out=$(PATH="${tmpdir}/bin:$PATH" DAG_TEST_WRITES="$writes" \
  DEVIN_COG_KEY=test-cog-key DAG_NOW_EPOCH=345600 zsh "$dag" usage--group Core Eng 2>/dev/null); rc=$?
assert_exit "usage--group alias rc" 0 $rc
assert_contains "usage--group alias title" "$out" "IDP group: Core Eng"
nwrites=$(wc -l < "$writes" | tr -d ' ')
assert_eq "usage --group no write verbs" 0 "$nwrites"

# 6e. Missing group fails with known group guidance.
out=$(run_usage --group Missing Group 2>&1); rc=$?
assert_exit "usage --group missing rc" 1 $rc
assert_contains "usage --group missing msg" "$out" "no users found for IDP group 'Missing Group'"
assert_contains "usage --group missing candidates" "$out" "Core Eng"

# 6i. Budget scope aggregates only the selected budget's directly linked orgs,
# preserves an explicit zero effective policy, and never calls legacy limits or
# the enterprise-wide user-consumption route.
: > "${tmpdir}/urls.log"
js=$(run_usage --user-email a@x.io --budget 'budget|one' --json); rc=$?
assert_exit "budget usage rc" 0 $rc
assert_eq "budget usage scope" "budget" "$(jq -r '.usage_scope' <<<"$js")"
assert_eq "budget selected exact id" "budget|one" "$(jq -r '.budget.budget_id' <<<"$js")"
assert_eq "budget direct org list" "org-a,org-b" "$(jq -r '.budget.org_ids|join(",")' <<<"$js")"
assert_eq "budget aggregate total" "30" "$(jq -r '.usage.total_acus' <<<"$js")"
assert_eq "budget aggregate one date" "1" "$(jq -r '.usage.daily|length' <<<"$js")"
assert_eq "budget aggregate date ACUs" "30" "$(jq -r '.usage.daily[0].acus' <<<"$js")"
assert_eq "budget aggregate devin" "16" "$(jq -r '.usage.product_totals.devin' <<<"$js")"
assert_eq "budget aggregate cascade" "14" "$(jq -r '.usage.product_totals.cascade' <<<"$js")"
assert_eq "budget effective zero retained" "0" "$(jq -r '.user_policy.effective_cycle_acu_limit' <<<"$js")"
assert_contains "budget lookup URL encoded" "$(<"${tmpdir}/urls.log")" "/budgets/budget%7Cone/users/u1"
assert_contains "budget first org direct usage" "$(<"${tmpdir}/urls.log")" "/organizations/org-a/consumption/daily/users/u1"
assert_contains "budget second org direct usage" "$(<"${tmpdir}/urls.log")" "/organizations/org-b/consumption/daily/users/u1"
if grep -qE 'org-other|v3beta1/enterprise/users/.*/acu-limits|v3/enterprise/consumption/daily/users/u1' "${tmpdir}/urls.log"; then
  _fail "budget scope leaked to another org or a legacy/global user endpoint"
else
  _ok
fi

# Required org failures publish no partial JSON.
: > "${tmpdir}/urls.log"
out=$(FAKE_BUDGET_ORG_B_CODE=500 run_usage --user-email a@x.io --budget 'budget|one' --json \
  > "${tmpdir}/budget-failed.stdout" 2> "${tmpdir}/budget-failed.stderr"); rc=$?
assert_exit "budget required org failure" 1 $rc
assert_eq "budget failure publishes no output" "" "$(<"${tmpdir}/budget-failed.stdout")"

# Malformed direct-org scope and a dot-segment user ID must fail before any
# consumption URL can be constructed.
for bad_scope in newline dot; do
  : > "${tmpdir}/urls.log"
  out=$(FAKE_BUDGET_ORG_SCOPE="$bad_scope" run_usage --user-email a@x.io --budget 'budget|one' --json 2>&1); rc=$?
  assert_exit "budget ${bad_scope} org scope rejected" 1 $rc
  if grep -F '/consumption/daily/users/' "${tmpdir}/urls.log" >/dev/null; then
    _fail "budget ${bad_scope} org scope made a consumption call"
  else
    _ok
  fi
done

: > "${tmpdir}/urls.log"
out=$(run_usage --user-email dot-user@x.io --budget 'budget|one' --json 2>&1); rc=$?
assert_exit "budget dot user ID rejected" 1 $rc
assert_contains "budget dot user validation" "$out" "invalid resolved user ID"
if grep -E 'usage-policies/budgets|consumption/daily/users' "${tmpdir}/urls.log" >/dev/null; then
  _fail "budget dot user ID reached a scoped policy/consumption URL"
else
  _ok
fi

out=$(FAKE_BUDGET_TIER_LIMIT=missing run_usage --user-email a@x.io --budget 'budget|one' 2>&1); rc=$?
assert_exit "budget missing tier limit text rc" 0 $rc
assert_contains "budget missing tier limit is unknown" "$out" "tier cap Unknown"

# Scope validation rejects malformed IDs and incompatible report modes pre-network.
: > "${tmpdir}/urls.log"
out=$(run_usage --user-email a@x.io --budget .. 2>&1); rc=$?
assert_exit "budget dot ID rejected" 2 $rc
out=$(run_usage --user-email a@x.io --budget 'bad/id' 2>&1); rc=$?
assert_exit "budget slash ID rejected" 2 $rc
out=$(run_usage --user-email a@x.io --budget '' 2>&1); rc=$?
assert_exit "budget empty ID rejected" 2 $rc
out=$(run_usage --user-email a@x.io --budget '-option' 2>&1); rc=$?
assert_exit "budget option-like ID rejected" 2 $rc
out=$(run_usage --user-email a@x.io --budget 'bad?query' 2>&1); rc=$?
assert_exit "budget query ID rejected" 2 $rc
out=$(run_usage --user-email a@x.io --budget 'bad#fragment' 2>&1); rc=$?
assert_exit "budget fragment ID rejected" 2 $rc
out=$(run_usage --user-email a@x.io --budget $'bad\001id' 2>&1); rc=$?
assert_exit "budget control ID rejected" 2 $rc
out=$(run_usage --budget budget 2>&1); rc=$?
assert_exit "budget requires email mode" 2 $rc
out=$(run_usage --user-email a@x.io --budget budget --group Core 2>&1); rc=$?
assert_exit "budget rejects group" 2 $rc
out=$(run_usage --user-email a@x.io --budget budget --top 1 2>&1); rc=$?
assert_exit "budget rejects top" 2 $rc
assert_eq "invalid budget input makes no calls" "0" "$(wc -l < "${tmpdir}/urls.log" | tr -d ' ')"

# 7. Missing cog key -> exit 1 with setup hint.
out=$(PATH="${tmpdir}/bin:$PATH" DEVIN_COG_KEY="" DAG_NOW_EPOCH=1000 zsh "$dag" usage 2>&1); rc=$?
assert_exit "usage no key rc" 1 $rc
assert_contains "usage no key hint" "$out" "devin-cog-key"

# 8. help text advertises the command.
out=$(PATH="${tmpdir}/bin:$PATH" zsh "$dag" help 2>&1)
assert_contains "help lists usage" "$out" "dag usage"
assert_contains "help lists usage group" "$out" "dag usage --group"
assert_contains "help lists usage user email" "$out" "dag usage --user-email <email>"

report
