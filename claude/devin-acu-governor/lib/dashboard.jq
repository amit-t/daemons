# dag dashboard — build the dashboard data document from Devin v3 responses.
# Invoked by lib/dashboard.zsh as:
#   jq -n --argjson now/pool/after/before --arg generated_at \
#     --slurpfile ent      <enterprise daily response> \
#     --slurpfile orgs     <organizations response> \
#     --slurpfile orgd     <stream of {org_id, daily} docs, one per org> \
#     --slurpfile orgl     <stream of {org_id, limits} docs, one per org: the
#                           v3beta1 org acu-limits settings (local_agent /
#                           cloud_agent cycle caps); limits == {} when degraded> \
#     --slurpfile users    <enterprise members/users response> \
#     --slurpfile userd    <stream of {user_id, daily} docs, one per user> \
#     --slurpfile userl    <empty collector input; retained for legacy fixtures> \
#     --slurpfile defaultl <{"scope":"budget"} for collection; markerless legacy
#                           fixtures retain their historical calculations> \
#     --slurpfile donorrec <empty collector input; retained for legacy fixtures> \
#     --slurpfile sessions <{available, items} Devin Cloud sessions for the cycle> \
#     --slurpfile modela   <{available, stale, reason, fetched_at, rows} Windsurf model/IDE analytics> \
#     --slurpfile prevc    <{available, reason, after, before, enterprise, users}
#                           previous-cycle usage for the Last Month page;
#                           degraded fetches arrive as {available:false, …}> \
#     -f lib/dashboard.jq

def ceil_(x): (x | floor) as $f | if x == $f then $f else $f + 1 end;
def r2: (. * 100 | round) / 100;
def r3: (. * 1000 | round) / 1000;
def output_num:
  if . == null then 0
  elif (type == "number") then .
  elif (type == "string") then (tonumber? // 0)
  else 0
  end;
def output_totals($rows):
  ([ $rows[]?.loc_inserted | output_num ] | add // 0) as $inserted
  | ([ $rows[]?.loc_deleted | output_num ] | add // 0) as $deleted
  | {
      loc_inserted: $inserted,
      loc_deleted: $deleted,
      net: ($inserted - $deleted)
    };
def output_groups($rows; $field):
  ($rows | group_by(.[$field] // "unknown")
   | map((.[0][$field] // "unknown") as $value
         | {($field): $value} + output_totals(.)));
def output_daily($rows):
  ($rows | group_by(.timestamp // "unknown")
   | map((.[0].timestamp // "unknown") as $date
         | {date: $date} + output_totals(.))
   | sort_by(.date));
def output_info($rows):
  output_totals($rows) + {
    daily: output_daily($rows),
    source_split: output_groups($rows; "source"),
    model_split: output_groups($rows; "model_uid"),
    ide_split: output_groups($rows; "ide"),
    os_split: output_groups($rows; "os"),
    has_rows: (($rows | length) > 0)
  };
def normalized_email:
  if type == "string" then (gsub("^\\s+|\\s+$"; "") | ascii_downcase) else "" end;
def assign_output($rows; $ids; $emails):
  $rows | map(
    . as $row
    | ($ids[($row.user_id // "")] // null) as $id_match
    | ($emails[($row.user_email // "" | normalized_email)] // null) as $email_match
    | if $id_match != null
      then $row + {
        matched_user_id: $id_match.user_id,
        matched_org_id: $id_match.billing_org_id,
        match_method: "user_id"
      }
      elif ($row.user_id // "") == "" and $email_match != null
      then $row + {
        matched_user_id: $email_match.user_id,
        matched_org_id: $email_match.billing_org_id,
        match_method: "email"
      }
      else $row + {
        matched_user_id: null,
        matched_org_id: null,
        match_method: null
      }
      end
  );
def output_section($analytics; $assigned; $members):
  ($assigned | map(select(.matched_user_id != null))
   | group_by(.matched_user_id)
   | map({key: .[0].matched_user_id, value: .})
   | from_entries) as $by_user
  | ($assigned | map(select(.matched_user_id == null))
     | group_by([.user_id // "", (.user_email // "" | normalized_email)])
     | map({
         user_id: (.[0].user_id // null),
         name: (.[0].user_email // .[0].user_id // "unknown"),
         email: (.[0].user_email // ""),
         user_email: (.[0].user_email // ""),
         billing_org_id: null,
         output: output_info(.)
       })) as $unassigned
  | ($assigned | map(select(.matched_user_id != null)) | output_totals(.)) as $matched
  | ($assigned | map(select(.matched_user_id == null)) | output_totals(.)) as $unassigned_totals
  | {
      available: ($analytics.available // false),
      stale: ($analytics.stale // false),
      state: ($analytics.state // (if ($analytics.available // false) then "fresh" else "unavailable" end)),
      reason: ($analytics.reason // null),
      fetched_at: ($analytics.fetched_at // null),
      fetched_at_epoch: ($analytics.fetched_at_epoch // null),
      data_freshness: ($analytics.data_freshness // null),
      data_freshness_epoch: (try ($analytics.data_freshness | fromdateiso8601) catch null),
      start_date: ($analytics.start_date // null),
      requested_start_date: ($analytics.requested_start_date // null),
      end_date: ($analytics.end_date // null),
      range_clamped: ($analytics.range_clamped // false),
      team_id: ($analytics.team_id // null),
      group_id: ($analytics.group_id // null),
      key_source: ($analytics.key_source // null),
      rows: $assigned,
      totals: (if ($analytics.available // false) then output_totals($assigned) else null end),
      daily: (if ($analytics.available // false) then output_daily($assigned) else [] end),
      source_split: (if ($analytics.available // false) then output_groups($assigned; "source") else [] end),
      model_split: (if ($analytics.available // false) then output_groups($assigned; "model_uid") else [] end),
      ide_split: (if ($analytics.available // false) then output_groups($assigned; "ide") else [] end),
      os_split: (if ($analytics.available // false) then output_groups($assigned; "os") else [] end),
      members: (if ($analytics.available // false)
        then ($members | map(. + {
          output: (if ($analytics.state // "") == "no_data" then null else output_info($by_user[.user_id] // []) end)
        }))
        else [] end),
      contributors: (if ($analytics.available // false) then (
        $members | map(. + {
          output: (if ($analytics.state // "") == "no_data" then null else output_info($by_user[.user_id] // []) end)
        }) + $unassigned
      ) else [] end),
      attribution: (if ($analytics.available // false) then {
        matched: $matched,
        unassigned: $unassigned_totals,
        matched_contributors: ([$assigned[] | select(.matched_user_id != null) | .matched_user_id] | unique | length),
        unmatched_contributors: ($unassigned | length)
      } else null end)
    };
# The live API serves consumption_by_date[].date as a Unix epoch (PST midnight);
# accept a "YYYY-MM-DD" string too and emit both forms.
def day_forms:
  if (. | type) == "number"
  then {epoch: ., date: (. | gmtime | strftime("%Y-%m-%d"))}
  else {epoch: (. | strptime("%Y-%m-%d") | mktime), date: .}
  end;

# consumption_by_date[] -> the daily point shape the app charts (used for both
# org and user series so the two detail views stay in lock-step).
def day_points:
  map((.date | day_forms) as $d
      | {date: $d.date,
         epoch: $d.epoch,
         acus: ((.acus // 0) | r2),
         devin: ((.acus_by_product.devin // 0) | r2),
         cascade: ((.acus_by_product.cascade // 0) | r2),
         terminal: ((.acus_by_product.terminal // 0) | r2),
         review: ((.acus_by_product.review // 0) | r2)})
  | sort_by(.epoch);

# Status order matters: forecast_over outranks critical/warning — an org whose
# projection already crosses the cap is in worse shape than one merely close.
def org_status($consumed; $limit; $projected):
  if $limit == null then "uncapped"
  elif $limit == 0 then (if $consumed > 0 then "over" else "blocked" end)
  elif $consumed >= $limit then "over"
  elif $projected > $limit then "forecast_over"
  elif ($consumed / $limit) >= 0.95 then "critical"
  elif ($consumed / $limit) >= 0.85 then "warning"
  else "ok"
  end;

# Worst-of for an org's two meters: the row-level status drives the table badge
# and the filter chips, so it must reflect the more alarming meter.
def status_rank:
  {"unavailable": -2, "cloud_off": -1, "ok": 0, "uncapped": 1, "blocked": 2, "warning": 3, "critical": 4,
   "forecast_over": 5, "over": 6}[.];
def worst_status($a; $b): if ($a | status_rank) >= ($b | status_rank) then $a else $b end;

# One enforcement meter (Local Agent or Devin Cloud): its own consumption,
# enforced cap, run rate, forecast, and status.
def org_meter($consumed; $limit; $elapsed_days; $cycle_days):
  ($consumed / $elapsed_days) as $mrate
  | ($mrate * $cycle_days) as $mproj
  | {
      consumed: ($consumed | r2),
      limit: $limit,
      daily_run_rate: ($mrate | r2),
      projected: ($mproj | r2),
      pct_limit: (if ($limit // 0) == 0 then null else (($consumed / $limit) | r3) end),
      status: org_status($consumed; $limit; $mproj)
    };

def user_status($consumed; $limit):
  if $limit == null then "uncapped"
  elif $limit == 0 then (if $consumed > 0 then "over" else "blocked" end)
  elif $consumed >= $limit then "over"
  elif ($consumed / $limit) >= 0.95 then "critical"
  elif ($consumed / $limit) >= 0.85 then "warning"
  else "ok"
  end;

# Cycle-end forecast vs the allocated (effective) cap: linear run-rate
# projection. "close" mirrors the 0.85 warning threshold — projected lands in
# the last 15% of the cap without crossing it. No cap → nothing to forecast.
def user_forecast($projected; $limit):
  if $limit == null then null
  elif $limit == 0 then (if $projected > 0 then "over" else "under" end)
  elif $projected > $limit then "over"
  elif $projected >= 0.85 * $limit then "close"
  else "under"
  end;

# DONOR-state suppression (playbooks/_common.md hard rule 13): a recorded
# current-cycle donor whose raw state is warning/critical/over ONLY because a
# DAG Borrow lowered their cap — real usage still under 85% of the cap they
# started the cycle with — shows "donor", not a pressure badge.
def donor_suppressed($raw; $consumed; $drec):
  $drec != null
  and (($drec.baseline_cap // 0) > 0)
  and (["warning", "critical", "over"] | index($raw) != null)
  and ($consumed < 0.85 * $drec.baseline_cap);

($refresh_minutes | if . == "" then null else tonumber end) as $refresh_min
| ceil_(($before - $after) / 86400) as $cycle_days
| ([$now, $before] | min) as $eff_now
| ([1, ceil_(($eff_now - $after) / 86400)] | max) as $elapsed_days
| ([0, $cycle_days - $elapsed_days] | max) as $left_days
| $ent[0] as $daily_resp
| ($daily_resp.total_acus // 0) as $consumed
| ($consumed / $elapsed_days) as $rate
| ($rate * $cycle_days) as $projected
| ($orgs[0].items // []) as $orglist
| ($orgd | map({key: .org_id, value: (.daily.total_acus // 0)}) | from_entries) as $org_consumed
| ($orgd | map({key: .org_id, value: (
    [(.daily.consumption_by_date // [])[].acus_by_product]
    | {devin: ([.[].devin // 0] | add // 0),
       cascade: ([.[].cascade // 0] | add // 0),
       terminal: ([.[].terminal // 0] | add // 0),
       review: ([.[].review // 0] | add // 0)}
  )}) | from_entries) as $org_products
| ($orgl | map({key: .org_id, value: (.limits // {})}) | from_entries) as $org_limits
| ($orgd | map({key: .org_id, value: (.daily.consumption_by_date // [])}) | from_entries) as $org_daily
# Sessions bind before the org rows: the org detail page shows per-org Devin
# Cloud session stats (all sessions in the org, service users included —
# they burn the org's cloud gate the same as humans).
| ($sessions[0] // {available: false, items: []}) as $sess
| (($sess.items // []) | map(select(.org_id != null)) | group_by(.org_id)
   | map({key: .[0].org_id,
          value: {count: length, acus: (([.[].acus_consumed // 0] | add) | r2)}})
   | from_entries) as $org_sessions
| ($orglist | map(
    . as $o
    | ($org_consumed[$o.org_id] // 0) as $c
    | ($c / $elapsed_days) as $orate
    | ($orate * $cycle_days) as $oproj
    | ($org_products[$o.org_id]
       // {devin: 0, cascade: 0, terminal: 0, review: 0}) as $p
    | ($org_limits[$o.org_id] // {}) as $olim
    # Two independent enforcement gates, so two meters:
    #   Local Agent (cascade + terminal) vs local_agent.cycle_acu_limit,
    #   Devin Cloud (devin)              vs cloud_agent.cycle_acu_limit.
    # The v3 roster's max_cycle_acu_limit equals the cloud cap and is only a
    # fallback for a degraded org acu-limits fetch — dividing the all-product
    # total by it produced the old false OVER. review counts in the totals but
    # in neither gate.
    | ($olim.local_agent.cycle_acu_limit // null) as $local_limit
    | (if ($olim | has("cloud_agent")) and ($olim.cloud_agent != null)
       then ($olim.cloud_agent.cycle_acu_limit // null)
       elif ($olim | length) == 0 then $o.max_cycle_acu_limit
       else null end) as $cloud_limit
    | (if $olim.legacy_unavailable == true
       then {consumed: (($p.cascade + $p.terminal) | r2), limit: null,
             daily_run_rate: ((($p.cascade + $p.terminal) / $elapsed_days) | r2),
             projected: (((($p.cascade + $p.terminal) / $elapsed_days) * $cycle_days) | r2),
             pct_limit: null, status: "unavailable"}
       else org_meter($p.cascade + $p.terminal; $local_limit; $elapsed_days; $cycle_days)
       end) as $local
    | (if $olim.legacy_unavailable == true
       then {consumed: ($p.devin | r2), limit: null,
             daily_run_rate: (($p.devin / $elapsed_days) | r2),
             projected: ((($p.devin / $elapsed_days) * $cycle_days) | r2),
             pct_limit: null, status: "unavailable"}
       else org_meter($p.devin; $cloud_limit; $elapsed_days; $cycle_days)
       end) as $cloud
    # Policy default keeps every org cloud gate at 0 (only `dag set limit
    # global cloud` raises it), so a zeroed idle cloud gate is deliberate:
    # rewrite blocked -> cloud_off (rank -1, never drives the row badge).
    # Cloud 0 with consumption stays "over" — that burn predates the gate.
    | (if $cloud.limit == 0 and $cloud.consumed == 0 then $cloud + {status: "cloud_off"}
       else $cloud end) as $cloud
    | {
        org_id: $o.org_id,
        name: ($o.name // $o.org_id),
        consumed: ($c | r2),
        daily_run_rate: ($orate | r2),
        projected: ($oproj | r2),
        max_session_acu_limit: $o.max_session_acu_limit,
        products: ($p | map_values(r2)),
        local: $local,
        cloud: $cloud,
        status: worst_status($local.status; $cloud.status),
        daily: (($org_daily[$o.org_id] // []) | day_points),
        sessions: (if $sess.available
                   then ($org_sessions[$o.org_id] // {count: 0, acus: 0})
                   else null end)
      }
  )) as $org_rows
# Enterprise burn not attributed to any org (users without billing_org_id).
# Org-level caps cannot see or gate it, so surface the gap instead of letting
# org totals silently disagree with the enterprise total.
| ([$org_rows[].consumed] | add // 0) as $org_attributed
| ($consumed - $org_attributed) as $unattributed
| ($users[0].items // []) as $userlist
| ($userd | map({key: .user_id, value: (.daily.total_acus // 0)}) | from_entries) as $user_consumed
| ($userl | map({key: .user_id, value: (.limits // {})}) | from_entries) as $user_limits
| ($defaultl[0].local_agent.cycle_acu_limit // null) as $default_user_limit
| (($defaultl[0].scope // "") == "budget") as $budget_user_limits
| (($donorrec[0] // {available: false, donors: {}}) | .donors // {}) as $donor_map
| ($userd | map({key: .user_id, value: (.daily.consumption_by_date // [])}) | from_entries) as $user_daily
| (($sess.items // []) | map(select(.user_id != null)) | group_by(.user_id)
   | map({key: .[0].user_id,
          value: {count: length, acus: (([.[].acus_consumed // 0] | add) | r2)}})
   | from_entries) as $user_sessions
| ($modela[0] // {available: false, rows: []}) as $ma
| (($ma.rows // []) | group_by(.user_id)
   | map({key: .[0].user_id, value: .}) | from_entries) as $ma_by_user
| (($ma.rows // []) | map(select(.user_email != "")) | group_by(.user_email)
   | map({key: .[0].user_email, value: .}) | from_entries) as $ma_by_email
| ($outputa[0] // {available: false, stale: false, state: "unavailable", reason: "missing", rows: []}) as $oa
| ($oa.rows // []) as $output_rows
| ($previousa[0] // {available: false, stale: false, state: "unavailable", reason: "missing", rows: []}) as $poa
| ($poa.rows // []) as $previous_output_rows
| ($userlist | map({
    user_id: .user_id,
    email: (.email // "" | normalized_email),
    billing_org_id: (
      if $budget_user_limits then
        ([(.role_assignments[]?.org_id // empty)] | unique | if length == 1 then .[0] else null end)
      else
        (($user_limits[.user_id] // {}).local_agent.billing_org_id)
        // (($user_limits[.user_id] // {}).billing_org_id)
        // ([(.role_assignments[]?.org_id // empty)] | first)
        // null
      end
    )
  })) as $member_keys
| ($member_keys | map(select(.user_id != "")) | group_by(.user_id)
   | map(select(length == 1) | {key: .[0].user_id, value: .[0]}) | from_entries) as $unique_member_ids
| ($member_keys | map(select(.email != "")) | group_by(.email)
   | map(select(length == 1) | {key: .[0].email, value: .[0]}) | from_entries) as $unique_member_emails
| ($output_rows | assign_output(.; $unique_member_ids; $unique_member_emails)) as $output_assigned
| ($previous_output_rows | assign_output(.; $unique_member_ids; $unique_member_emails)) as $previous_output_assigned
| ($output_assigned | map(select(.matched_user_id != null)) | group_by(.matched_user_id)
   | map({key: .[0].matched_user_id, value: .}) | from_entries) as $output_by_user
| ($output_assigned | map(select(.matched_org_id != null)) | group_by(.matched_org_id)
   | map({key: .[0].matched_org_id, value: .}) | from_entries)
  as $output_by_org
# Aggregate one user's Windsurf rows along a dimension ("model" or "ide").
| def dim_split($rows; $key):
    ($rows | group_by(.[$key])
     | map({($key): .[0][$key],
            acus: (([.[].acus] | add) | r2),
            messages: ([.[].messages] | add)})
     | sort_by(-.acus, -.messages));
  ($userlist | map(
    . as $u
    | ($user_consumed[$u.user_id] // 0) as $uc
    | ($user_limits[$u.user_id] // {}) as $lim
    | ($lim.local_agent.cycle_acu_limit // null) as $legacy_explicit_limit
    | (if $legacy_explicit_limit == null then $default_user_limit else $legacy_explicit_limit end) as $legacy_effective_limit
    | (if $budget_user_limits then null else $legacy_explicit_limit end) as $explicit_limit
    | (if $budget_user_limits then null else $default_user_limit end) as $user_default_limit
    | (if $budget_user_limits then null else $legacy_effective_limit end) as $effective_limit
    | (($user_daily[$u.user_id] // []) | day_points) as $udaily
    | (if $oa.available then ($output_by_user[$u.user_id] // []) else [] end) as $output_rows_for_user
    | ($ma_by_user[$u.user_id] // $ma_by_email[$u.email] // []) as $ma_rows
    | ($donor_map[$u.email // ""] // null) as $drec
    | ($uc / $elapsed_days * $cycle_days) as $uproj
    | (if $budget_user_limits then null else user_status($uc; $effective_limit) end) as $raw_status
    | (if $budget_user_limits then false else donor_suppressed($raw_status; $uc; $drec) end) as $suppressed
    | {
        user_id: $u.user_id,
        email: ($u.email // ""),
        name: ($u.name // $u.email // $u.user_id),
        consumed: ($uc | r2),
        explicit_cycle_acu_limit: $explicit_limit,
        default_cycle_acu_limit: $default_user_limit,
        effective_cycle_acu_limit: $effective_limit,
        cap_source: (if $budget_user_limits then null
                     elif $explicit_limit != null then "explicit"
                     elif $user_default_limit != null then "default"
                     else "uncapped" end),
        # Live API (verified 2026-08-10) nests attribution under local_agent:
        #   {"local_agent": {"cycle_acu_limit": N, "billing_org_id": "org-…"}}
        # Tolerate a top-level billing_org_id (older shape), then fall back to
        # the roster's first org-scoped role assignment so users without any
        # explicit ACU-limit setting still attribute to their org.
        billing_org_id: (if $budget_user_limits
                         then ([$u.role_assignments[]?.org_id | select(. != null)] | unique
                               | if length == 1 then .[0] else null end)
                         else ($lim.local_agent.billing_org_id
                               // $lim.billing_org_id
                               // ([$u.role_assignments[]?.org_id | select(. != null)] | first)
                               // null)
                         end),
        headroom: (if $effective_limit == null then null else (($effective_limit - $uc) | r2) end),
        pct_limit: (if ($effective_limit // 0) == 0 then null
                    else (($uc / $effective_limit) | r3) end),
        daily_run_rate: (($uc / $elapsed_days) | r2),
        projected: ($uproj | r2),
        forecast: (if $budget_user_limits then null else user_forecast($uproj; $effective_limit) end),
        status: (if $budget_user_limits then null elif $suppressed then "donor" else $raw_status end),
        raw_status: $raw_status,
        donor: (if $budget_user_limits or $drec == null then null else {
          baseline_cap: ($drec.baseline_cap // null),
          given_total: ($drec.given_total // 0),
          last_given_at: ($drec.last_given_at // null),
          suppressed: $suppressed
        } end),
        daily: $udaily,
        product_totals: {
          devin: (([$udaily[].devin] | add // 0) | r2),
          cascade: (([$udaily[].cascade] | add // 0) | r2),
          terminal: (([$udaily[].terminal] | add // 0) | r2),
          review: (([$udaily[].review] | add // 0) | r2)
        },
        sessions: (if $sess.available
                   then ($user_sessions[$u.user_id] // {count: 0, acus: 0})
                   else null end),
        output: (if $oa.available and $oa.state != "no_data" then output_info($output_rows_for_user) else null end),
        models: dim_split($ma_rows; "model"),
        ides: dim_split($ma_rows; "ide")
      }
  ) | sort_by(-.consumed, .email)) as $user_rows
| ($user_rows | map({
    user_id: .user_id,
    email: .email,
    name: .name,
    billing_org_id: .billing_org_id
  })) as $member_roster
# Org-gate overcommit: sum explicit user caps attributed to each org and
# compare against that org's Local Agent cap. Even though each user's own
# cap has headroom, the org-level Local Agent cap can still block them if
# the sum of every member's explicit cap outstrips it — surface that before
# anyone hits a mysterious block. Rebinding $org_rows here (jq's later
# binding shadows the earlier one at line 175) so `orgs:` and `warnings:`
# below both see the enriched rows.
| ($user_rows
   | map(select(.explicit_cycle_acu_limit != null and .billing_org_id != null))
   | group_by(.billing_org_id)
   | map({key: .[0].billing_org_id, value: ([.[].explicit_cycle_acu_limit] | add)})
   | from_entries) as $org_explicit_caps
| ($org_rows | map(. + {
    sum_explicit_user_caps: (if $budget_user_limits then null else ($org_explicit_caps[.org_id] // 0) end),
    user_cap_overcommit: (if $budget_user_limits or .local.limit == null then null
      else (($org_explicit_caps[.org_id] // 0) - .local.limit) end),
    output: (if $oa.available and $oa.state != "no_data" then output_info($output_by_org[.org_id] // []) else null end)
  })) as $org_rows
| {
    generated_at: $generated_at,
    user_limit_scope: (if $budget_user_limits then "budget" else "legacy" end),
    refresh: {
      enabled: ($refresh_min != null),
      interval_minutes: $refresh_min,
      interval_ms: (if $refresh_min == null then null else ($refresh_min * 60000) end)
    },
    cycle: {
      after: $after,
      before: $before,
      start_date: ($after | gmtime | strftime("%Y-%m-%d")),
      end_date: ($before | gmtime | strftime("%Y-%m-%d")),
      cycle_days: $cycle_days,
      elapsed_days: $elapsed_days,
      left_days: $left_days
    },
    pool: $pool,
    enterprise: {
      consumed: ($consumed | r2),
      remaining: (($pool - $consumed) | r2),
      daily_run_rate: ($rate | r2),
      projected_cycle_total: ($projected | r2),
      projected_over_under: (($pool - $projected) | r2),
      verdict: (if $projected > $pool then "OVER" else "UNDER" end)
    },
    cap_totals: (if $budget_user_limits then null else {
      effective_user_cycle_acu_limit: (([$user_rows[] | select(.effective_cycle_acu_limit != null) | .effective_cycle_acu_limit] | add // 0) | r2),
      capped_users: ([$user_rows[] | select(.effective_cycle_acu_limit != null)] | length),
      uncapped_users: ([$user_rows[] | select(.effective_cycle_acu_limit == null)] | length),
      zero_cap_users: ([$user_rows[] | select(.effective_cycle_acu_limit == 0)] | length)
    } end),
    product_split: (["devin", "cascade", "terminal", "review"] | map(
      . as $p
      | {product: $p,
         acus: (([($daily_resp.consumption_by_date // [])[] | (.acus_by_product[$p] // 0)] | add // 0) | r2)}
    )),
    daily: (($daily_resp.consumption_by_date // []) | map((.date | day_forms) as $d | {
      date: $d.date,
      epoch: $d.epoch,
      acus: ((.acus // 0) | r2),
      devin: ((.acus_by_product.devin // 0) | r2),
      cascade: ((.acus_by_product.cascade // 0) | r2),
      terminal: ((.acus_by_product.terminal // 0) | r2),
      review: ((.acus_by_product.review // 0) | r2)
    })),
    sessions_info: {
      available: $sess.available,
      count: (($sess.items // []) | length),
      acus: ((([($sess.items // [])[].acus_consumed // 0] | add) // 0) | r2)
    },
    # Per-session rows for the org detail page ("who used those sessions").
    # Trimmed to the fields the UI shows; sorted newest-first. created_at may
    # be an epoch or ISO string depending on the deployment — sort_by handles
    # either as long as the stream is homogeneous.
    cloud_sessions: {
      available: $sess.available,
      items: (($sess.items // []) | map({
        session_id: .session_id,
        url: (.url // null),
        title: (.title // null),
        status: (.status // null),
        status_detail: (.status_detail // null),
        user_id: (.user_id // null),
        service_user_id: (.service_user_id // null),
        org_id: (.org_id // null),
        created_at: (.created_at // null),
        updated_at: (.updated_at // null),
        acus_consumed: ((.acus_consumed // 0) | r2),
        origin: (.origin // null),
        category: (.category // null),
        subcategory: (.subcategory // null),
        is_archived: (.is_archived // false),
        playbook_id: (.playbook_id // null),
        tags: (.tags // []),
        pull_requests: (.pull_requests // [])
      }) | sort_by(.created_at) | reverse)
    },
    model_analytics: {
      available: $ma.available,
      stale: ($ma.stale // false),
      reason: ($ma.reason // null),
      fetched_at: ($ma.fetched_at // null),
      fetched_at_epoch: ($ma.fetched_at_epoch // null),
      start_date: ($ma.start_date // null),
      end_date: ($ma.end_date // null),
      # rows kept verbatim so the next refresh can reuse this section (TTL /
      # rate-limit carry-forward) without refetching the Windsurf API.
      rows: ($ma.rows // [])
    },
    output_analytics: output_section($oa; $output_assigned; $member_roster),
    previous_output_analytics: output_section($poa; $previous_output_assigned; $member_roster),
    # Previous billing cycle (Last Month page): per-user totals + enterprise
    # daily for the finished cycle, joined client-side against the current
    # roster by user_id.
    prev_cycle: (
      ($prevc[0] // {available: false, reason: "missing", users: []}) as $p
      | if ($p.available // false) != true
        then {available: false, reason: ($p.reason // "missing"), cycle: null, enterprise: null, users: []}
        else
          ceil_(($p.before - $p.after) / 86400) as $pdays
          | {
              available: true,
              reason: null,
              fetched_at: ($p.fetched_at // null),
              cycle: {
                after: $p.after,
                before: $p.before,
                start_date: ($p.after | gmtime | strftime("%Y-%m-%d")),
                end_date: ($p.before | gmtime | strftime("%Y-%m-%d")),
                cycle_days: $pdays
              },
              enterprise: {
                consumed: (($p.enterprise.total_acus // 0) | r2),
                daily: (($p.enterprise.consumption_by_date // []) | day_points)
              },
              users: (($p.users // []) | map({
                user_id: .user_id,
                consumed: ((.total_acus // 0) | r2),
                products: ((.products // {devin: 0, cascade: 0, terminal: 0, review: 0}) | map_values(r2)),
                daily: (if (.daily | type) == "array"
                        then (.daily | day_points)
                        elif (.daily.consumption_by_date | type) == "array"
                        then (.daily.consumption_by_date | day_points)
                        else null
                        end)
              }))
            }
        end
    ),
    orgs: $org_rows,
    attribution: {
      org_attributed: ($org_attributed | r2),
      unattributed: ($unattributed | r2),
      pct_unattributed: (if $consumed > 0 then (($unattributed / $consumed) | r3) else null end)
    },
    users: $user_rows,
    warnings: (
      # Per-meter, because that is how the caps enforce: a Local Agent overage
      # says nothing about Devin Cloud and vice versa.
      [$org_rows[] | . as $r
        | [["Local Agent", .local], ["Devin Cloud", .cloud]][] | . as [$g, $m]
        | if $m.status == "over"
          then "\($r.name) \($g) is OVER its cycle cap: \($m.consumed) of \($m.limit) ACUs consumed"
          elif $m.status == "forecast_over"
          then "\($r.name) \($g) is forecast to exceed its cycle cap: projected \($m.projected) vs cap \($m.limit)"
          elif $m.status == "uncapped"
          then "\($r.name) has no \($g) cycle cap (uncapped)"
          else empty end]
      + [$user_rows[] | select(.status == "over")
        | "\(.email) is OVER effective user cap: \(.consumed) of \(.effective_cycle_acu_limit) ACUs consumed"]
      + (if $unattributed > 0
         then [if $budget_user_limits
               then "\($unattributed | r2) ACUs are not present in organization totals"
               else "\($unattributed | r2) ACUs (\((($unattributed / ([$consumed, 0.0001] | max)) * 100) | round)% of enterprise burn) are attributed to no organization — users without billing_org_id; org caps cannot gate that usage"
               end]
         else [] end)
      + [$org_rows[]
         | select(.user_cap_overcommit != null and .user_cap_overcommit > 0)
         | "\(.name) org Local Agent cap \(.local.limit) < Σ member explicit user caps \(.sum_explicit_user_caps) (overcommit \(.user_cap_overcommit)) — users with personal headroom can be blocked by the org gate; that is the intended brake — boosts move org cap zero-sum from donor orgs, never raise Σ org caps past the pool"]
    )
  }
