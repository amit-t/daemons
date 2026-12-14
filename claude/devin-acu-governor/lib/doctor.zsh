#!/usr/bin/env zsh
# dag doctor — probe both API keys and report which capabilities they hold.
# Deterministic and local: no agent launch, no token cost. Mutates nothing.
#
# Required — Devin API v3 cog_ key (api.devin.ai): consumption, orgs, budget policy,
# roster, IDP group roster, and metrics. Writes are not probed.
# Optional — Windsurf service key (server.codeium.com): per-model/IDE analytics
# and roster activity. Missing key or scope degrades dag but does not fail doctor.
#
# Requires lib/key-resolve.zsh to be sourced already.

# _dag_http <method> <url> <data-or-empty> <auth-header-or-empty> -> prints HTTP code
_dag_http() {
  local method=$1 url=$2 data=$3 auth=$4
  local -a args
  args=(-sS -o /dev/null -w '%{http_code}' -X "$method")
  [[ -n "$auth" ]] && args+=(-H "$auth")
  [[ -n "$data" ]] && args+=(-H "Content-Type: application/json" --data "$data")
  curl "${args[@]}" "$url" 2>/dev/null || print -rn -- "000"
}

# _dag_classify <code> <present-code>... -> ok | rejected | missing | ratelimited | unreachable | unexpected:<code>
# 401 = the key itself is not accepted (invalid/revoked); 403 = key accepted but lacks the permission.
_dag_classify() {
  local code=$1; shift
  local p
  for p in "$@"; do
    [[ "$code" == "$p" ]] && { print -r -- ok; return 0 }
  done
  case "$code" in
    401)     print -r -- rejected ;;
    403)     print -r -- missing ;;
    429)     print -r -- ratelimited ;;
    000|"")  print -r -- unreachable ;;
    *)       print -r -- "unexpected:${code}" ;;
  esac
}

# _dag_v3_line <label> <code> <verdict> -> _dag_line, counting 401 rejections in caller's $rejects
_dag_v3_line() {
  [[ "$3" == rejected ]] && (( rejects++ ))
  _dag_line "$@"
}

# _dag_line <label> <code> <verdict> -> prints a report line; returns 0 only when ok
_dag_line() {
  local label=$1 code=$2 verdict=$3 sym
  case "$verdict" in
    ok)          sym="✅ present" ;;
    rejected)    sym="❌ rejected (401 — key invalid or revoked)" ;;
    missing)     sym="❌ missing (key lacks this permission)" ;;
    ratelimited) sym="⚠️  rate-limited (429) — inconclusive, retry later" ;;
    unreachable) sym="⚠️  unreachable — network or endpoint error" ;;
    *)           sym="⚠️  ${verdict}" ;;
  esac
  print -r -- "  ${label}  [${code}]  ${sym}"
  [[ "$verdict" == ok ]]
}

dag_doctor() {
  local v3base="${DAG_API_BASE_V3:-https://api.devin.ai}"
  local wsbase="${DAG_API_BASE:-https://server.codeium.com}"
  local cog_key windsurf_key today code verdict
  integer fails=0 warns=0 rejects=0

  if ! cog_key=$(dag_resolve_cog_key); then
    print -ru2 -- "dag doctor: no Devin API v3 service-user key (cog_...) found (see 'dag help' for setup)."
    return 1
  fi

  today=$(date +%F)
  local cog_auth="Authorization: Bearer ${cog_key}"

  print -r -- "dag doctor — probing API keys"
  print -r -- "  writes are not probed."
  print -r -- ""
  print -r -- "Devin API v3 (api.devin.ai, cog_ key) — required:"
  print -r -- "  Budget policy access requires ManageAcuLimits or delegated budget access."

  # ManageBilling — consumption cycles.
  code=$(_dag_http GET "${v3base}/v3/enterprise/consumption/cycles" "" "$cog_auth")
  verdict=$(_dag_classify "$code" 200)
  _dag_v3_line "Consumption Read " "$code" "$verdict" || (( fails++ ))

  # Org read — organizations list.
  code=$(_dag_http GET "${v3base}/v3/enterprise/organizations" "" "$cog_auth")
  verdict=$(_dag_classify "$code" 200)
  _dag_v3_line "Org Read         " "$code" "$verdict" || (( fails++ ))

  # Budget policy read — establishes access to the budget controls used by DAG.
  code=$(_dag_http GET "${v3base}/v3/enterprise/usage-policies/budgets?first=1" "" "$cog_auth")
  verdict=$(_dag_classify "$code" 200)
  _dag_v3_line "Budget Policy Read " "$code" "$verdict" || (( fails++ ))

  # Roster — enterprise members.
  code=$(_dag_http GET "${v3base}/v3/enterprise/members/users?limit=1" "" "$cog_auth")
  verdict=$(_dag_classify "$code" 200)
  _dag_v3_line "Roster Read      " "$code" "$verdict" || (( fails++ ))

  # IDP group roster — needed by usage/status --group.
  code=$(_dag_http GET "${v3base}/v3/enterprise/members/idp-users?first=1" "" "$cog_auth")
  verdict=$(_dag_classify "$code" 200)
  _dag_v3_line "IDP Group Read   " "$code" "$verdict" || (( fails++ ))

  # ViewAccountMetrics — usage metrics.
  code=$(_dag_http GET "${v3base}/v3/enterprise/metrics/usage" "" "$cog_auth")
  verdict=$(_dag_classify "$code" 200)
  _dag_v3_line "Metrics Read     " "$code" "$verdict" || (( fails++ ))

  print -r -- ""
  print -r -- "Windsurf analytics (server.codeium.com, service key) — optional:"

  if ! windsurf_key=$(dag_resolve_service_key); then
    print -r -- "  (no Windsurf service key — per-model/IDE breakdown and roster activity unavailable)"
    (( warns++ ))
  else
    local billing
    billing=$(jq -n --arg k "$windsurf_key" '{service_key: $k}')

    # Teams Read-only — UserPageAnalytics (roster activity: activeDays, last-usage).
    code=$(_dag_http POST "${wsbase}/api/v1/UserPageAnalytics" "$billing" "")
    verdict=$(_dag_classify "$code" 200)
    _dag_line "Teams Read-only  " "$code" "$verdict" || (( warns++ ))

    # Analytics Read — consumption (per-model/IDE ACUs). Burns 1 of 10/hr unless skipped.
    if [[ -n "${DAG_DOCTOR_SKIP_ANALYTICS:-}" ]]; then
      print -r -- "  Analytics Read     [skip]  ⏭  skipped (would consume 1 of 10/hr consumption calls)"
    else
      code=$(_dag_http GET \
        "${wsbase}/api/v2alpha/analytics/consumption?start_date=${today}&end_date=${today}&product=agent&page_size=1" \
        "" "Authorization: Bearer ${windsurf_key}")
      verdict=$(_dag_classify "$code" 200)
      _dag_line "Analytics Read   " "$code" "$verdict" || (( warns++ ))
    fi
  fi

  print -r -- ""
  if (( fails == 0 && warns == 0 )); then
    print -r -- "✅ All capabilities present. dag is ready."
    return 0
  fi
  if (( fails == 0 )); then
    print -r -- "✅ Required Devin v3 capabilities present. dag is ready."
    print -r -- "⚠️  ${warns} non-blocking warning(s) above (inconclusive or optional-unavailable)."
    print -r -- "   Missing Windsurf capability degrades per-model/IDE breakdown; key setup:"
    print -r -- "   https://windsurf.com/team/settings (Analytics Read + Teams Read-only)."
    return 0
  fi
  print -r -- "❌ ${fails} required capability(ies) missing or uncertain."
  if (( rejects > 0 )); then
    print -r -- "   ${rejects} probe(s) returned 401: the stored cog_ key is invalid or revoked, not short of permissions."
    print -r -- "   Store a valid key: security add-generic-password -U -s ${DAG_COG_KEYCHAIN_SERVICE:-devin-cog-key} -a \"\$USER\" -w 'cog_…'"
    print -r -- "   (on another Mac: dag setup-extract prints the commands)."
    (( rejects == fails )) && return 3
  fi
  print -r -- "   Recreate the cog_ key at app.devin.ai > Settings > Service users (enterprise-scoped)"
  print -r -- "   with permissions for consumption, ManageAcuLimits or delegated budget access, ViewOrgSessions, ViewAccountMetrics, and ViewAccountMembership."
  return 3
}
