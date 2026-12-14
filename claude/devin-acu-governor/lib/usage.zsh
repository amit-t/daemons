#!/usr/bin/env zsh
# dag usage — local, read-only enterprise consumption report.
# User limit policies are budget-scoped and are read only with --budget.
#
# Deterministic and local: GET requests only, no API writes, no agent launch.
# All arithmetic lives in lib/usage.jq. The cog_ key travels only as a curl
# Authorization header file (0600) — never printed, logged, or written elsewhere.
#
# Requires: $daemon_dir set and lib/key-resolve.zsh sourced (bin/dag does both).
# DAG_NOW_EPOCH overrides "now" for deterministic tests.

# $1=url $2=hdr-file $3=allow404(0/1) -> body on stdout (or "{}" on tolerated 404);
# any failure quotes exact diagnostics on stderr and returns 1. The header file
# (not argv) carries the key so it never shows in process listings; -q ignores ~/.curlrc.
_dag_usage_fetch() {
  local url=$1 hdr=$2 allow404=${3:-0} response code body crc
  response=$(curl -q -sS -w $'\n%{http_code}' -H "@${hdr}" "$url" 2>"${hdr:h}/curl-err")
  crc=$?
  if (( crc != 0 )); then
    print -ru2 -- "dag usage: GET ${url} failed: curl exit ${crc}: $(<"${hdr:h}/curl-err")"
    return 1
  fi
  code=${response##*$'\n'}
  body=${response%$'\n'*}
  if [[ "$code" == 404 && "$allow404" == 1 ]]; then
    print -r -- "{}"
    return 0
  fi
  if [[ "$code" != 200 ]]; then
    print -ru2 -- "dag usage: GET ${url} failed [${code}]: ${body}"
    if [[ "$code" == 401 || "$code" == 403 ]]; then
      case "$url" in
        */v3/enterprise/members/idp-users*)
          print -ru2 -- "dag usage: permission hint: IDP lookup requires ViewAccountMembership on the Devin service-user key."
          ;;
        */v3/enterprise/members/users*)
          print -ru2 -- "dag usage: permission hint: user lookup requires ViewAccountMembership on the Devin service-user key."
          ;;
        */v3/enterprise/consumption/daily*|*/v3/enterprise/consumption/cycles*)
          print -ru2 -- "dag usage: permission hint: usage consumption requires ViewAccountConsumption on the Devin service-user key."
          ;;
      esac
    fi
    return 1
  fi
  if ! jq -e . <<<"$body" >/dev/null 2>&1; then
    print -ru2 -- "dag usage: GET ${url} returned invalid JSON: ${body}"
    return 1
  fi
  print -r -- "$body"
}

# jq @uri-encode a single string (user_id can contain '|', cursors can carry reserved chars).
_dag_uri() { jq -rn --arg s "$1" '$s|@uri'; }

_dag_usage_normalize_email() {
  jq -rn --arg s "${1:-}" '$s | gsub("^\\s+|\\s+$"; "") | ascii_downcase'
}

_dag_usage_valid_email() {
  local email="${1:-}"
  [[ -n "$email" && "$email" =~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' ]]
}

_dag_usage_filter_email_matches() {  # $1=email $2=lookup-source; JSON page on stdin -> ndjson matches.
  local email=$1 source=$2
  jq -c --arg email "$email" --arg source "$source" '
    .items[]?
    | select((.email // "" | ascii_downcase) == $email)
    | select((.user_id // "") != "")
    | {user_id, email, name: (.name // ""), lookup_source: $source}
  '
}

_dag_usage_resolve_stage() {  # $1=email $2=matches-file; emits match or returns 3 for no match.
  local email=$1 matches_file=$2 count
  count=$(wc -l < "$matches_file" | tr -d ' ')
  if (( count == 0 )); then
    return 3
  fi
  if (( count > 1 )); then
    print -ru2 -- "dag usage: multiple users found for email ${email}; refusing to guess."
    jq -r '"  - user_id: \(.user_id)  email: \(.email)  source: \(.lookup_source)"' "$matches_file" >&2
    return 1
  fi
  cat "$matches_file"
}

_dag_usage_resolve_user_email() {  # $1=base $2=hdr $3=normalized-email $4=workdir -> one JSON user.
  local base=$1 hdr=$2 email=$3 work=$4 enc_email page url cursor enc matches
  enc_email=$(_dag_uri "$email")

  # Prefer exact email query on the enterprise users endpoint.
  matches="${work}/email-matches-users-query.ndjson"
  : > "$matches"
  cursor=""
  while :; do
    url="${base}/v3/enterprise/members/users?limit=100&email=${enc_email}"
    if [[ -n "$cursor" ]]; then
      enc=$(_dag_uri "$cursor")
      url+="&after=${enc}"
    fi
    page=$(_dag_usage_fetch "$url" "$hdr") || return 1
    _dag_usage_filter_email_matches "$email" "members/users exact email query" <<<"$page" >> "$matches"
    [[ "$(jq -r '.has_next_page // false' <<<"$page")" == "true" ]] || break
    cursor=$(jq -r '.end_cursor // empty' <<<"$page")
    [[ -n "$cursor" ]] || break
  done
  _dag_usage_resolve_stage "$email" "$matches"
  case $? in
    0) return 0 ;;
    1) return 1 ;;
  esac

  # Fallback: scan enterprise users because older API variants may ignore or not
  # narrow by email query.
  matches="${work}/email-matches-users-scan.ndjson"
  : > "$matches"
  cursor=""
  while :; do
    url="${base}/v3/enterprise/members/users?limit=100"
    if [[ -n "$cursor" ]]; then
      enc=$(_dag_uri "$cursor")
      url+="&after=${enc}"
    fi
    page=$(_dag_usage_fetch "$url" "$hdr") || return 1
    _dag_usage_filter_email_matches "$email" "members/users roster scan" <<<"$page" >> "$matches"
    [[ "$(jq -r '.has_next_page // false' <<<"$page")" == "true" ]] || break
    cursor=$(jq -r '.end_cursor // empty' <<<"$page")
    [[ -n "$cursor" ]] || break
  done
  _dag_usage_resolve_stage "$email" "$matches"
  case $? in
    0) return 0 ;;
    1) return 1 ;;
  esac

  # Final fallback: IDP-derived enterprise members. Existing --group support
  # already depends on this endpoint and permission.
  matches="${work}/email-matches-idp-query.ndjson"
  : > "$matches"
  cursor=""
  while :; do
    url="${base}/v3/enterprise/members/idp-users?first=200&email=${enc_email}"
    if [[ -n "$cursor" ]]; then
      enc=$(_dag_uri "$cursor")
      url+="&after=${enc}"
    fi
    page=$(_dag_usage_fetch "$url" "$hdr") || return 1
    _dag_usage_filter_email_matches "$email" "idp-users exact email query" <<<"$page" >> "$matches"
    [[ "$(jq -r '.has_next_page // false' <<<"$page")" == "true" ]] || break
    cursor=$(jq -r '.end_cursor // empty' <<<"$page")
    [[ -n "$cursor" ]] || break
  done
  _dag_usage_resolve_stage "$email" "$matches"
  case $? in
    0) return 0 ;;
    1) return 1 ;;
  esac

  print -ru2 -- "dag usage: no user found for email ${email} in members/users and idp-users lookup scope."
  return 1
}

_dag_usage_valid_scope_id() {
  local value="${1:-}"
  [[ -n "$value" && "$value" != -* && "$value" != "." && "$value" != ".." &&
    "$value" != *'/'* && "$value" != *'?'* && "$value" != *'#'* &&
    "$value" != *[[:cntrl:]]* ]]
}

_dag_usage_resolve_budget() {  # $1=base $2=header $3=exact id $4=workdir
  local base=$1 hdr=$2 budget_id=$3 work=$4 pages="${4}/budget-pages.jsonl"
  local cursor="" enc url page has_next seen="${4}/budget-cursors.txt"
  : > "$pages" && : > "$seen" || return 1
  while true; do
    url="${base}/v3/enterprise/usage-policies/budgets?first=200"
    if [[ -n "$cursor" ]]; then
      enc=$(_dag_uri "$cursor") || return 1
      url+="&after=${enc}"
    fi
    page=$(_dag_usage_fetch "$url" "$hdr") || return 1
    if ! jq -e 'type=="object" and (.items|type=="array") and
      (.has_next_page|type=="boolean") and
      (if .has_next_page then (.end_cursor|type=="string" and length>0) else true end)' \
      <<<"$page" >/dev/null; then
      print -ru2 -- "dag usage: malformed budget page: ${page}"
      return 1
    fi
    print -r -- "$page" >> "$pages" || return 1
    has_next=$(jq -r '.has_next_page' <<<"$page")
    [[ "$has_next" == true ]] || break
    cursor=$(jq -r '.end_cursor' <<<"$page")
    if [[ -z "$cursor" ]] || grep -Fxq -- "$cursor" "$seen"; then
      print -ru2 -- "dag usage: missing or repeated budget cursor"
      return 1
    fi
    print -r -- "$cursor" >> "$seen"
  done
  jq -sce --arg id "$budget_id" '
    [.[].items[]] as $items
    | ([$items[].budget_id] | length == (unique | length)) as $unique_ids
    | if (all($items[]; (.budget_id|type=="string" and length>0)) | not) or ($unique_ids | not)
      then error("malformed or duplicate budget IDs")
      else [$items[] | select(.budget_id==$id and .status=="active")] as $matches
      | if ($matches|length)!=1 then error("budget ID is missing, repeated, or not active")
        elif ($matches[0].org_ids|type)!="array"
          or (any($matches[0].org_ids[]; type!="string" or length==0))
          or (any($matches[0].org_ids[]; if type=="string" then test("[[:cntrl:]]") else false end))
          or (($matches[0].org_ids|length)!=(($matches[0].org_ids|unique)|length))
        then error("budget has invalid or duplicate linked org IDs")
        else $matches[0] | {budget_id, name:(.name // ""), org_ids}
        end
      end' "$pages" 2>/dev/null || {
        print -ru2 -- "dag usage: target budget is missing, inactive, or malformed"
        return 1
      }
}

_dag_usage_budget_user_data() {  # $1=base $2=hdr $3=budget JSON $4=user id $5=after $6=before $7=work
  local base=$1 hdr=$2 budget=$3 user_id=$4 after=$5 before=$6 work=$7
  local bid enc_bid enc_uid url policy oid enc_oid body
  bid=$(jq -r '.budget_id' <<<"$budget")
  _dag_usage_valid_scope_id "$user_id" || {
    print -ru2 -- "dag usage: invalid resolved user ID"
    return 1
  }
  enc_bid=$(_dag_uri "$bid") && enc_uid=$(_dag_uri "$user_id") || return 1
  url="${base}/v3/enterprise/usage-policies/budgets/${enc_bid}/users/${enc_uid}"
  policy=$(_dag_usage_fetch "$url" "$hdr") || return 1
  if ! jq -e --arg id "$user_id" '
    . as $policy
    | $policy.user_id == $id
      and all(["cycle_acu_limit_override","temporary_cycle_acu_limit","effective_cycle_acu_limit"][];
        . as $field
        | $policy | has($field)
          and (.[$field] | . == null or (type=="number" and .>=0 and floor==.)))' \
    <<<"$policy" >/dev/null; then
    print -ru2 -- "dag usage: Devin returned an invalid budget user policy"
    return 1
  fi
  print -r -- "$policy" > "${work}/budget-user-policy.json" || return 1
  : > "${work}/budget-user-dailies.json" || return 1
  while IFS= read -r oid; do
    _dag_usage_valid_scope_id "$oid" || {
      print -ru2 -- "dag usage: invalid linked org ID"
      return 1
    }
    enc_oid=$(_dag_uri "$oid") || return 1
    body=$(_dag_usage_fetch \
      "${base}/v3/organizations/${enc_oid}/consumption/daily/users/${enc_uid}?time_after=${after}&time_before=${before}" \
      "$hdr") || return 1
    if ! jq -e '(.total_acus|type=="number" and .>=0) and
      (.consumption_by_date|type=="array") and
      all(.consumption_by_date[]; (.date|type=="number") and (.acus|type=="number" and .>=0))' \
      <<<"$body" >/dev/null; then
      print -ru2 -- "dag usage: invalid budget-scoped daily consumption response for org ${oid}"
      return 1
    fi
    print -r -- "$body" >> "${work}/budget-user-dailies.json" || return 1
  done < <(jq -r '.org_ids[]' <<<"$budget")
  jq -s '{total_acus: ([.[].total_acus] | add // 0), consumption_by_date: ([.[].consumption_by_date[]] | group_by(.date) | map({date: .[0].date, acus: ([.[].acus] | add), acus_by_product: (map(.acus_by_product // {} | to_entries[]) | group_by(.key) | map({key: .[0].key, value: (map(.value // 0) | add)}) | from_entries)}))}' \
    "${work}/budget-user-dailies.json"
}

_dag_usage_user_detail_json() {  # stdin: validated consumption body; args = user, after, before, gen, scope, budget, policy
  local user_json=$1 after=$2 before=$3 gen=$4 scope=$5 budget=${6:-null} policy=${7:-null}
  jq -c \
    --argjson user "$user_json" \
    --argjson after "$after" \
    --argjson before "$before" \
    --arg generated_at "$gen" \
    --arg scope "$scope" --argjson budget "$budget" --argjson policy "$policy" '
    def products($d): {
      devin: ($d.acus_by_product.devin // 0),
      cascade: ($d.acus_by_product.cascade // 0),
      terminal: ($d.acus_by_product.terminal // 0),
      review: ($d.acus_by_product.review // 0)
    };
    (.consumption_by_date // [] | map({
      date: (.date // 0),
      acus: (.acus // 0),
      acus_by_product: products(.)
    }) | sort_by(.date)) as $daily
    | ((.total_acus // ([$daily[].acus] | add // 0))) as $total
    | {
        usage_scope: $scope,
        generated_at: $generated_at,
        cycle: {after: $after, before: $before},
        user: {
          email: $user.email,
          user_id: $user.user_id,
          name: ($user.name // ""),
          lookup_source: $user.lookup_source
        },
        budget: $budget,
        user_policy: $policy,
        usage: {
          total_acus: $total,
          daily: $daily,
          product_totals: (reduce $daily[] as $d (
            {devin:0, cascade:0, terminal:0, review:0};
            .devin += ($d.acus_by_product.devin // 0)
            | .cascade += ($d.acus_by_product.cascade // 0)
            | .terminal += ($d.acus_by_product.terminal // 0)
            | .review += ($d.acus_by_product.review // 0)
          ))
        }
      }'
}

_dag_usage_render_user_email() {  # $1=data-json $2=after_d $3=before_d
  local data=$1 after_d=$2 before_d=$3
  local email uid name source generated total scope
  email=$(jq -r '.user.email' <<<"$data")
  uid=$(jq -r '.user.user_id' <<<"$data")
  name=$(jq -r '.user.name // ""' <<<"$data")
  source=$(jq -r '.user.lookup_source' <<<"$data")
  generated=$(jq -r '.generated_at' <<<"$data")
  total=$(jq -r '(.usage.total_acus * 10 | round) / 10' <<<"$data")
  scope=$(jq -r '.usage_scope' <<<"$data")

  print -r -- "dag usage --user-email — user: ${email}"
  if [[ -n "$name" ]]; then
    print -r -- "  user_id: ${uid}   name: ${name}   lookup: ${source}"
  else
    print -r -- "  user_id: ${uid}   lookup: ${source}"
  fi
  print -r -- "  cycle: ${after_d} → ${before_d}   generated: ${generated}"
  print -r -- "  total: ${total} ACUs"
  if [[ "$scope" == budget ]]; then
    jq -r '.budget as $b | .user_policy as $p |
      "  budget: \($b.name) (\($b.budget_id)) · direct orgs: \($b.org_ids|join(", "))",
      "  user policy: effective \(if $p.effective_cycle_acu_limit == null then "Unlimited" else $p.effective_cycle_acu_limit end) · permanent \($p.cycle_acu_limit_override // "None") · temporary \($p.temporary_cycle_acu_limit // "None") · tier \($p.tier_name // "unknown") (\($p.limit_source // "unknown")) · tier cap \(if ($p|has("tier_cycle_acu_limit")) then (if $p.tier_cycle_acu_limit == null then "Unlimited" else $p.tier_cycle_acu_limit end) else "Unknown" end)"' <<<"$data"
  fi
  print -r -- ""

  local rows
  rows=$(jq -r '
    def r1($x): (($x*10)|round)/10;
    def day:
      if (.date | type) == "number" then (.date | strftime("%Y-%m-%d"))
      else (.date | tostring) end;
    (["DATE","ACUS","DEVIN","CASCADE","TERMINAL","REVIEW"]),
    (.usage.daily[] | [
      day,
      (r1(.acus)|tostring),
      (r1(.acus_by_product.devin // 0)|tostring),
      (r1(.acus_by_product.cascade // 0)|tostring),
      (r1(.acus_by_product.terminal // 0)|tostring),
      (r1(.acus_by_product.review // 0)|tostring)
    ]) | @tsv' <<<"$data")
  print -r -- "$rows" | column -t -s $'\t'
  print -r -- ""

  jq -r '.usage.product_totals |
    "product totals: devin \((.devin*10|round)/10)  cascade \((.cascade*10|round)/10)  terminal \((.terminal*10|round)/10)  review \((.review*10|round)/10)"' <<<"$data"
  print -r -- "User limits are budget-scoped; use dag budget-user <budget_id> <user_id>."
}

_dag_usage_prompt_group() {
  local label=$1 group
  if [[ -t 0 ]]; then
    print -rn -- "${label}: IDP group name: " >&2
    IFS= read -r group
  else
    IFS= read -r group || group=""
  fi
  if [[ -z "$(print -r -- "$group" | tr -d '[:space:]')" ]]; then
    print -ru2 -- "${label}: IDP group name is required"
    return 2
  fi
  print -r -- "$group"
}

dag_usage_report() {
  local json_only=0 top=0 group_mode=0 group_name="" user_mode=0 user_email_raw="" user_email=""
  local budget_mode=0 budget_id=""
  while (( $# )); do
    case "$1" in
      --json) json_only=1 ;;
      --user-email=*)
        user_mode=1
        user_email_raw="${1#--user-email=}"
        ;;
      --user-email)
        user_mode=1
        shift
        if [[ -z "${1+x}" ]]; then
          print -ru2 -- "dag usage: --user-email requires an email address"
          return 2
        fi
        user_email_raw="$1"
        ;;
      --budget=*)
        budget_mode=1
        budget_id="${1#--budget=}"
        ;;
      --budget)
        budget_mode=1
        shift
        if [[ -z "${1+x}" ]]; then
          print -ru2 -- "dag usage: --budget requires an exact budget ID"
          return 2
        fi
        budget_id="$1"
        ;;
      --group=*)
        group_mode=1
        group_name="${1#--group=}"
        if [[ -z "$(print -r -- "$group_name" | tr -d '[:space:]')" ]]; then
          print -ru2 -- "dag usage: --group requires an IDP group name"
          return 2
        fi
        ;;
      --group)
        group_mode=1
        shift
        local -a group_parts
        group_parts=()
        while (( $# )) && [[ "$1" != --* ]]; do
          group_parts+=("$1")
          shift
        done
        if (( ${#group_parts} > 0 )); then
          group_name="${(j: :)group_parts}"
        else
          group_name=$(_dag_usage_prompt_group "dag usage") || return $?
        fi
        continue
        ;;
      --top)
        shift
        if [[ -z "${1:-}" || "$1" != <1-> ]]; then
          print -ru2 -- "dag usage: --top requires a positive integer"
          return 2
        fi
        top=$1
        ;;
      *)
        print -ru2 -- "dag usage: unknown flag '$1' (expected --json, --top <n>, --group [idp-group-name], --user-email <email>, --budget <budget_id>)"
        return 2
        ;;
    esac
    shift
  done

  if (( user_mode && group_mode )); then
    print -ru2 -- "dag usage: --user-email cannot be combined with --group"
    return 2
  fi
  if (( budget_mode && (! user_mode || group_mode || top > 0) )); then
    print -ru2 -- "dag usage: --budget is allowed only with --user-email, and not with --group or --top"
    return 2
  fi
  if (( user_mode )); then
    user_email=$(_dag_usage_normalize_email "$user_email_raw")
    if ! _dag_usage_valid_email "$user_email"; then
      print -ru2 -- "dag usage: --user-email must be an email address (got: ${user_email_raw:-<missing>})"
      return 2
    fi
  fi
  if (( budget_mode )) && ! _dag_usage_valid_scope_id "$budget_id"; then
    print -ru2 -- "dag usage: invalid budget ID"
    return 2
  fi

  local key
  if ! key=$(dag_resolve_cog_key); then
    print -ru2 -- "dag usage: no Devin API v3 service-user key (cog_...) found."
    print -ru2 -- "  Keychain: security add-generic-password -s ${DAG_COG_KEYCHAIN_SERVICE:-devin-cog-key} -a \"\$USER\" -w 'cog_...'"
    print -ru2 -- "  Or: export DEVIN_COG_KEY=cog_..."
    return 1
  fi

  local base="${DAG_API_BASE_V3:-https://api.devin.ai}"
  local now="${DAG_NOW_EPOCH:-$(date +%s)}"
  local pool="${DAG_MONTHLY_ACU_POOL:-24000}"

  local work hdr
  work=$(mktemp -d) || return 1
  {
    hdr="${work}/auth-header"
    print -r -- "Authorization: Bearer ${key}" > "$hdr" || return 1
    chmod 600 "$hdr"

    # 1. Current billing cycle.
    local cycles after before
    cycles=$(_dag_usage_fetch "${base}/v3/enterprise/consumption/cycles" "$hdr") || return 1
    after=$(jq -r --argjson now "$now" \
      '[.items[]? | select(.after <= $now and $now < .before)][0].after // empty' <<<"$cycles")
    before=$(jq -r --argjson now "$now" \
      '[.items[]? | select(.after <= $now and $now < .before)][0].before // empty' <<<"$cycles")
    if [[ -z "$after" || -z "$before" ]]; then
      print -ru2 -- "dag usage: no current billing cycle (now=${now}) in response: ${cycles}"
      return 1
    fi

    if (( user_mode )); then
      local generated_at after_d before_d resolved uid encid cbody budget policy policy_body data scope budget_json
      generated_at=$(date -u -r "$now" +%Y-%m-%dT%H:%M:%SZ)
      after_d=$(date -r "$after" +%F)
      before_d=$(date -r "$before" +%F)

      resolved=$(_dag_usage_resolve_user_email "$base" "$hdr" "$user_email" "$work") || return $?
      uid=$(jq -r '.user_id' <<<"$resolved")
      if (( budget_mode )) && ! _dag_usage_valid_scope_id "$uid"; then
        print -ru2 -- "dag usage: invalid resolved user ID"
        return 1
      fi
      encid=$(_dag_uri "$uid")

      scope=enterprise
      budget_json=null
      policy=null
      if (( budget_mode )); then
        budget=$(_dag_usage_resolve_budget "$base" "$hdr" "$budget_id" "$work") || return 1
        policy_body=$(_dag_usage_budget_user_data "$base" "$hdr" "$budget" "$uid" "$after" "$before" "$work") || return 1
        policy=$(<"${work}/budget-user-policy.json")
        cbody="$policy_body"
        scope=budget
        budget_json=$budget
      else
        cbody=$(_dag_usage_fetch \
          "${base}/v3/enterprise/consumption/daily/users/${encid}?time_after=${after}&time_before=${before}" \
          "$hdr" 1) || return 1
      fi
      data=$(_dag_usage_user_detail_json "$resolved" "$after" "$before" "$generated_at" "$scope" "$budget_json" "$policy" <<<"$cbody") || {
        print -ru2 -- "dag usage: failed to compute user usage detail"
        return 1
      }

      if (( json_only )); then
        print -r -- "$data"
        return 0
      fi

      _dag_usage_render_user_email "$data" "$after_d" "$before_d"
      return 0
    fi

    # 3. Roster (cursor pagination). In --group mode, the roster comes from the
    # enterprise IDP membership endpoint and is filtered by exact IDP group name.
    local roster="${work}/roster.ndjson"
    : > "$roster"
    local cursor="" url page enc
    if (( group_mode )); then
      local idp_all="${work}/idp-users.ndjson"
      : > "$idp_all"
      while :; do
        url="${base}/v3/enterprise/members/idp-users?first=200"
        if [[ -n "$cursor" ]]; then
          enc=$(_dag_uri "$cursor")
          url+="&after=${enc}"
        fi
        page=$(_dag_usage_fetch "$url" "$hdr") || return 1
        jq -c '.items[]?' <<<"$page" >> "$idp_all"
        jq -c --arg group "$group_name" '
          .items[]?
          | select([.idp_role_assignments[]?.idp_group_name] | index($group))
          | {
              user_id, email, name,
              idp_orgs: ([.idp_role_assignments[]? | select(.idp_group_name == $group) | .org_id] | unique),
              idp_roles: ([.idp_role_assignments[]? | select(.idp_group_name == $group) | .role.role_name] | unique)
            }' <<<"$page" >> "$roster"
        [[ "$(jq -r '.has_next_page // false' <<<"$page")" == "true" ]] || break
        cursor=$(jq -r '.end_cursor // empty' <<<"$page")
        [[ -n "$cursor" ]] || break
      done
    else
      while :; do
        url="${base}/v3/enterprise/members/users?limit=100"
        if [[ -n "$cursor" ]]; then
          enc=$(_dag_uri "$cursor")
          url+="&after=${enc}"
        fi
        page=$(_dag_usage_fetch "$url" "$hdr") || return 1
        jq -c '.items[]? | {user_id, email, name}' <<<"$page" >> "$roster"
        [[ "$(jq -r '.has_next_page // false' <<<"$page")" == "true" ]] || break
        cursor=$(jq -r '.end_cursor // empty' <<<"$page")
        [[ -n "$cursor" ]] || break
      done
    fi

    local n_users
    n_users=$(wc -l < "$roster" | tr -d ' ')
    if [[ "$n_users" == 0 ]]; then
      if (( group_mode )); then
        local known
        known=$(jq -rs 'map(.idp_role_assignments[]?.idp_group_name) | unique | .[:20] | join(", ")' "$idp_all")
        [[ -n "$known" ]] || known="<none visible>"
        print -ru2 -- "dag usage: no users found for IDP group '${group_name}'"
        print -ru2 -- "dag usage: known IDP groups: ${known}"
      else
        print -ru2 -- "dag usage: roster is empty"
      fi
      return 1
    fi
    if (( group_mode )); then
      print -ru2 -- "dag usage: fetching consumption for ${n_users} user(s) in IDP group '${group_name}'..."
    else
      print -ru2 -- "dag usage: fetching consumption for ${n_users} user(s)..."
    fi

    # 4. Per-user current-cycle consumption.
    local users="${work}/users.ndjson"
    : > "$users"
    local line uid email name encid cbody consumed i=0
    local last3_after=$(( now - (3 * 86400) ))
    local last3_acus last3_by_product idp_orgs idp_roles
    while IFS= read -r line; do
      uid=$(jq -r '.user_id' <<<"$line")
      email=$(jq -r '.email // ""' <<<"$line")
      name=$(jq -r '.name // ""' <<<"$line")
      encid=$(_dag_uri "$uid")
      (( i++ ))
      print -rnu2 -- $'\r'"  ${i}/${n_users}"

      cbody=$(_dag_usage_fetch \
        "${base}/v3/enterprise/consumption/daily/users/${encid}?time_after=${after}&time_before=${before}" \
        "$hdr" 1) || { print -ru2 -- ""; return 1; }
      consumed=$(jq -c '.total_acus // 0' <<<"$cbody")

      if (( group_mode )); then
        last3_acus=$(jq -c --argjson cutoff "$last3_after" \
          '[.consumption_by_date[]? | select((.date // 0) >= $cutoff) | (.acus // 0)] | add // 0' \
          <<<"$cbody")
        last3_by_product=$(jq -c --argjson cutoff "$last3_after" '
          reduce (.consumption_by_date[]? | select((.date // 0) >= $cutoff)) as $d
          ({devin:0, cascade:0, terminal:0, review:0};
            .devin += ($d.acus_by_product.devin // 0)
            | .cascade += ($d.acus_by_product.cascade // 0)
            | .terminal += ($d.acus_by_product.terminal // 0)
            | .review += ($d.acus_by_product.review // 0))' <<<"$cbody")
        idp_orgs=$(jq -c '.idp_orgs // []' <<<"$line")
        idp_roles=$(jq -c '.idp_roles // []' <<<"$line")
        jq -nc --arg email "$email" --arg user_id "$uid" --arg name "$name" \
          --argjson consumed "$consumed" \
          --argjson last3_acus "$last3_acus" --argjson last3_by_product "$last3_by_product" \
          --argjson idp_orgs "$idp_orgs" --argjson idp_roles "$idp_roles" \
          '{email:$email, user_id:$user_id, name:$name, consumed:$consumed,
            last3_acus:$last3_acus, last3_by_product:$last3_by_product,
            idp_orgs:$idp_orgs, idp_roles:$idp_roles}' \
          >> "$users"
      else
        jq -nc --arg email "$email" --arg user_id "$uid" --arg name "$name" \
          --argjson consumed "$consumed" \
          '{email:$email, user_id:$user_id, name:$name, consumed:$consumed}' \
          >> "$users"
      fi
    done < "$roster"
    print -ru2 -- ""

    # 5. Compute table (all arithmetic in jq).
    local generated_at
    generated_at=$(date -u -r "$now" +%Y-%m-%dT%H:%M:%SZ)

    local data
    data=$(jq -n \
      --argjson pool "$pool" --arg gen "$generated_at" \
      --argjson after "$after" --argjson before "$before" \
      --argjson group_mode "$group_mode" \
      --slurpfile users "$users" \
      '{pool:$pool, generated_at:$gen, cycle:{after:$after, before:$before},
        group_mode:$group_mode, users:$users[0:]}' \
      | jq -f "${daemon_dir}/lib/usage.jq") || {
        print -ru2 -- "dag usage: failed to compute usage table (lib/usage.jq)"
        return 1
      }
    if (( group_mode )); then
      data=$(jq --arg group "$group_name" --argjson last3_after "$last3_after" \
        '. + {group:{name:$group, last3_days:3, last3_after:$last3_after}}' <<<"$data")
    fi

    if (( json_only )); then
      print -r -- "$data"
      return 0
    fi

    # 6. Render.
    local after_d before_d
    after_d=$(date -r "$after" +%F)
    before_d=$(date -r "$before" +%F)
    if (( group_mode )); then
      local last3_after_d now_d
      last3_after_d=$(date -r "$last3_after" +%F)
      now_d=$(date -r "$now" +%F)
      print -r -- "dag usage --group — IDP group: ${group_name}"
      print -r -- "  cycle: ${after_d} → ${before_d}   last3: ${last3_after_d} → ${now_d}   pool: ${pool} ACUs   generated: ${generated_at}"
      print -r -- "  User limits are budget-scoped; use dag budget-user <budget_id> <user_id>."
      print -r -- ""

      local rows
      rows=$(jq -r '
        def r1($x): (($x*10)|round)/10;
        (["EMAIL","CYCLE","LAST3","3D/DAY","DEVIN","CASCADE","TERMINAL","REVIEW","ROLES"]),
        (.rows[] | [
          .email,
          (r1(.consumed)|tostring),
          (r1(.last3_acus // 0)|tostring),
          (r1(.last3_avg_per_day // 0)|tostring),
          (r1(.last3_by_product.devin // 0)|tostring),
          (r1(.last3_by_product.cascade // 0)|tostring),
          (r1(.last3_by_product.terminal // 0)|tostring),
          (r1(.last3_by_product.review // 0)|tostring),
          ((.idp_roles // []) | join(","))
        ]) | @tsv' <<<"$data")
      if (( top > 0 )); then
        rows=$(print -r -- "$rows" | head -n $(( top + 1 )))
      fi
      print -r -- "$rows" | column -t -s $'\t'
      print -r -- ""

      jq -r '.totals |
        "Group totals: \(.users) users  cycle \((.total_consumed*10|round)/10)  last3 \((.last3_acus*10|round)/10)"' <<<"$data"
      jq -r '.totals.last3_by_product |
        "last3 product mix: devin \((.devin*10|round)/10)  cascade \((.cascade*10|round)/10)  terminal \((.terminal*10|round)/10)  review \((.review*10|round)/10)"' <<<"$data"
      return 0
    fi

    print -r -- "dag usage — enterprise consumption"
    print -r -- "  cycle: ${after_d} → ${before_d}   pool: ${pool} ACUs   generated: ${generated_at}"
    print -r -- "  User limits are budget-scoped; use dag budget-user <budget_id> <user_id>."
    print -r -- ""

    local rows
    rows=$(jq -r '
      def r1($x): (($x*10)|round)/10;
      (["EMAIL","CONSUMED"]),
      (.rows[] | [
        .email,
        (r1(.consumed)|tostring)
      ]) | @tsv' <<<"$data")
    if (( top > 0 )); then
      rows=$(print -r -- "$rows" | head -n $(( top + 1 )))
    fi
    print -r -- "$rows" | column -t -s $'\t'
    print -r -- ""

    jq -r '.totals | "Totals: \(.users) users  consumed \((.total_consumed*10|round)/10) ACUs"' <<<"$data"
    return 0
  } always {
    rm -rf "$work"
  }
}
