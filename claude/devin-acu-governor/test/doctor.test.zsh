#!/usr/bin/env zsh
set -u
script_dir=${0:A:h}
source "${script_dir}/harness.zsh"
dag="${script_dir}/../bin/dag"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
mkdir -p "${tmpdir}/bin"

# Fake security: always miss, so env vars drive key resolution.
cat > "${tmpdir}/bin/security" <<'EOF'
#!/usr/bin/env zsh
exit 44
EOF
chmod +x "${tmpdir}/bin/security"

# Fake curl: record requests and echo an HTTP code chosen by the endpoint URL.
cat > "${tmpdir}/bin/curl" <<'EOF'
#!/usr/bin/env zsh
url=""
method="GET"
previous=""
for a in "$@"; do
  [[ "$previous" == "-X" ]] && method="$a"
  previous="$a"
  url="$a"
done
print -r -- "${method} ${url}" >> "$DOCTOR_CURL_LOG"
case "$url" in
  *consumption/cycles*)        print -rn -- "${FAKE_CYCLES:-200}" ;;
  */v3/enterprise/usage-policies/budgets?first=1) print -rn -- "${FAKE_BUDGET_POLICY_READ:-200}" ;;
  *enterprise/organizations*)  print -rn -- "${FAKE_ORGS:-200}" ;;
  *members/idp-users*)         print -rn -- "${FAKE_IDP_ROSTER:-200}" ;;
  *members/users*)             print -rn -- "${FAKE_ROSTER:-200}" ;;
  *metrics/usage*)             print -rn -- "${FAKE_METRICS:-200}" ;;
  *UserPageAnalytics*)         print -rn -- "${FAKE_TEAMS:-200}" ;;
  *analytics/consumption*)     print -rn -- "${FAKE_ANALYTICS:-200}" ;;
  *)                           print -rn -- "000" ;;
esac
EOF
chmod +x "${tmpdir}/bin/curl"
DOCTOR_CURL_LOG="${tmpdir}/curl-log"
export DOCTOR_CURL_LOG

run_doctor() {  # env overrides via FAKE_* assignments prefixed to the call
  PATH="${tmpdir}/bin:$PATH" DEVIN_COG_KEY=cogk DEVIN_SERVICE_KEY=wsk \
  FAKE_CYCLES="${FAKE_CYCLES:-200}" \
  FAKE_BUDGET_POLICY_READ="${FAKE_BUDGET_POLICY_READ:-200}" FAKE_ORGS="${FAKE_ORGS:-200}" FAKE_ROSTER="${FAKE_ROSTER:-200}" \
  FAKE_IDP_ROSTER="${FAKE_IDP_ROSTER:-200}" FAKE_METRICS="${FAKE_METRICS:-200}" FAKE_TEAMS="${FAKE_TEAMS:-200}" \
  FAKE_ANALYTICS="${FAKE_ANALYTICS:-200}" \
  zsh "$dag" doctor 2>&1
}

# 1. Everything present.
out=$(run_doctor); rc=$?
assert_exit "all rc" 0 $rc
assert_contains "all summary" "$out" "All capabilities present"
assert_contains "consumption line" "$out" "Consumption Read"
assert_contains "budget policy read line" "$out" "Budget Policy Read"
assert_contains "idp roster line" "$out" "IDP Group Read"
assert_contains "writes not probed" "$out" "writes are not probed"
assert_contains "budget policy permission hint" "$out" "ManageAcuLimits or delegated budget access"
if grep -q '^PATCH ' "${tmpdir}/curl-log"; then _fail "doctor issued a PATCH"; else _ok; fi
assert_contains "budget policy route" "$(cat "${tmpdir}/curl-log")" "GET https://api.devin.ai/v3/enterprise/usage-policies/budgets?first=1"

# 2. Required v3 capability missing (consumption 403) -> exit 3.
out=$(FAKE_CYCLES=403 run_doctor); rc=$?
assert_exit "v3 missing rc" 3 $rc
assert_contains "v3 missing word" "$out" "missing"
assert_contains "v3 missing hint" "$out" "app.devin.ai"

# 3. IDP group read missing -> exit 3 with membership-permission hint.
out=$(FAKE_IDP_ROSTER=403 run_doctor); rc=$?
assert_exit "idp missing rc" 3 $rc
assert_contains "idp missing word" "$out" "IDP Group Read"
assert_contains "idp missing hint" "$out" "ViewAccountMembership"

# 4. Budget policy read permission failures are required capabilities.
out=$(FAKE_BUDGET_POLICY_READ=403 run_doctor); rc=$?
assert_exit "budget policy missing rc" 3 $rc
assert_contains "budget policy missing label" "$out" "Budget Policy Read"
assert_contains "budget policy missing verdict" "$out" "missing (key lacks this permission)"
out=$(FAKE_BUDGET_POLICY_READ=401 run_doctor); rc=$?
assert_exit "budget policy rejected rc" 3 $rc
assert_contains "budget policy rejected verdict" "$out" "rejected (401"

# 5. Windsurf capability missing -> exit 0 with degradation warning.
out=$(FAKE_TEAMS=403 run_doctor); rc=$?
assert_exit "ws missing rc" 0 $rc
assert_contains "ws degraded" "$out" "degrades per-model/IDE breakdown"

# 6. Analytics rate-limited (429) -> optional, still exit 0 but flagged.
out=$(FAKE_ANALYTICS=429 run_doctor); rc=$?
assert_exit "an 429 rc" 0 $rc
assert_contains "an 429 word" "$out" "rate-limited"

# 7. Skip analytics probe (avoid burning the 10/hr budget).
out=$(PATH="${tmpdir}/bin:$PATH" DEVIN_COG_KEY=cogk DEVIN_SERVICE_KEY=wsk DAG_DOCTOR_SKIP_ANALYTICS=1 \
  zsh "$dag" doctor 2>&1); rc=$?
assert_exit "skip rc" 0 $rc
assert_contains "skip word" "$out" "skipped"

# 8. No Windsurf key at all -> exit 0, notes unavailability.
out=$(PATH="${tmpdir}/bin:$PATH" DEVIN_COG_KEY=cogk DEVIN_SERVICE_KEY="" zsh "$dag" doctor 2>&1); rc=$?
assert_exit "no ws key rc" 0 $rc
assert_contains "no ws key word" "$out" "no Windsurf service key"

# 9. No cog key -> exit 1.
out=$(PATH="${tmpdir}/bin:$PATH" DEVIN_COG_KEY="" DEVIN_SERVICE_KEY=wsk zsh "$dag" doctor 2>&1); rc=$?
assert_exit "nokey rc" 1 $rc
assert_contains "nokey word" "$out" "no Devin API v3 service-user key"

# 10. Keys never leak into doctor output.
out=$(run_doctor)
if [[ "$out" == *"Bearer cogk"* || "$out" == *"Bearer wsk"* || "$out" == *"key=cogk"* ]]; then
  _fail "key leaked into doctor output"
else
  _ok
fi

# 11. Every v3 probe 401 -> key rejected (invalid/revoked), not a permission gap; exit 3.
out=$(FAKE_CYCLES=401 FAKE_ORGS=401 FAKE_BUDGET_POLICY_READ=401 FAKE_ROSTER=401 \
  FAKE_IDP_ROSTER=401 FAKE_METRICS=401 run_doctor); rc=$?
assert_exit "401 rc" 3 $rc
assert_contains "401 rejected word" "$out" "rejected (401"
assert_contains "401 invalid hint" "$out" "invalid or revoked"
assert_contains "401 store hint" "$out" "security add-generic-password -U -s devin-cog-key"
if [[ "$out" == *"key lacks this permission"* ]]; then _fail "401 reported as permission gap"; else _ok; fi
if grep -q '^PATCH ' "${tmpdir}/curl-log"; then _fail "doctor issued a PATCH during rejected-key checks"; else _ok; fi

# 12. 403 keeps the permission diagnosis and no rejected-key hint.
out=$(FAKE_CYCLES=403 run_doctor); rc=$?
assert_contains "403 permission word" "$out" "key lacks this permission"
if [[ "$out" == *"invalid or revoked"* ]]; then _fail "403 got rejected-key hint"; else _ok; fi

# 13. Windsurf 401 -> rejected, optional (exit 0).
out=$(FAKE_TEAMS=401 run_doctor); rc=$?
assert_exit "ws 401 rc" 0 $rc
assert_contains "ws 401 word" "$out" "rejected (401"

report
