# Playbook: slg (Plan and set org-level Local Agent caps for every org)

Legacy org-only planner: recommend an explicit **org-level Local Agent cap** for every billing organization, distributing `DAG_MONTHLY_ACU_POOL` proportionally to current-cycle org consumption, then PATCH and live-verify after the write gate. `dag set limit global <acus>` writes one deterministic org value; `dag slg` plans the org layer and does not read or modify user policies.

All numbers come from `org_caps_jq` (hard rule 1). Every org is in scope, Vontier included — there is no parent/child org hierarchy (hard rule 16). Σ proposed local caps never exceeds `pool − reserved` (reserved = Σ org cloud caps), so Σ local + cloud over every org stays `<= DAG_MONTHLY_ACU_POOL` — the legacy org ceiling. This command replans org gates only; it does not compare member limits to org caps.

## Steps

1. **Cycle dates.** GET `/v3/enterprise/consumption/cycles`. Current cycle = item with `after <= now < before`. Compute `days_left` from epoch arithmetic and show the calculation (hard rule 9).
2. **Org roster.** GET `/v3/enterprise/organizations` — `items[]` of `{org_id, name, max_session_acu_limit, max_cycle_acu_limit}`. Every billing org is in scope, Vontier included: each ACU bills to exactly one org, so Vontier gets a prorated share of its own attributed consumption like any other org (hard rule 16).
3. **Per-org Local Agent consumption.** For each org, GET `/v3/enterprise/consumption/daily/organizations/{org_id}` with the cycle's `time_after`/`time_before`. The org gate governs Local Agent only, so `local_consumed` = Σ over `consumption_by_date[]` of `acus_by_product.cascade + acus_by_product.terminal` — **not** `total_acus` (that includes Devin Cloud and review, which the cloud gate covers). Also derive `run_rate` (last-7-day average Local Agent ACUs/day) from the same endpoint with `time_after = now − 7d`.
4. **Current org limits.** For every org, GET `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits`. Record `local_agent.cycle_acu_limit` as `cap_before` (null when unset). Record each org's `cloud_agent.cycle_acu_limit`; `reserved` = Σ explicit cloud caps. `slg` never touches the cloud gate (policy keeps it at 0; `dag set limit global cloud` is the only raiser), but cloud caps count toward the ceiling. Also compute `sum_layer_before` = Σ every org's local + cloud caps and show it against the ceiling.
5. **Plan the distribution.** Build the `org_caps_jq` input:
   ```json
   {"pool": <DAG_MONTHLY_ACU_POOL>, "reserved": <Σ org cloud caps>, "min_headroom": 250, "days_left": <days left>,
    "orgs": [{"org_id": ..., "name": ..., "local_consumed": ..., "run_rate": ..., "cap_before": ...}, ...]}
   ```
   `orgs` carries every org, Vontier included.
   Run `jq -f <org_caps_jq>`. The default plan passes `"min_headroom": 250`; a value between 250 and 500 may be passed only when explicitly requested in this session, and above 500 is never valid (org-only headroom rule 11). Show the exact jq command and complete JSON output (hard rule 1).
   - `{error}` output (pool cannot cover every org's floor): report the shortfall and stop — suggest raising `DAG_MONTHLY_ACU_POOL` or lowering consumption expectations; never scale an org below its own consumption to force a fit.
6. **Preview and confirm.** Show proposed org rows, `mode`, sums, pool, reserved cloud caps, unallocated amount, layer total, and every `warnings[]` line verbatim. State that cloud gates are untouched. Print the legacy org UI instruction (hard rule 10), then stop for `CONFIRM DAG WRITE` (hard rule 2).
7. **PATCH every changed org.** For each org where `cap_after != cap_before`, PATCH `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits` with body `{"local_agent":{"cycle_acu_limit":<cap_after>}}` — the body carries only the `local_agent` key so the cloud gate is preserved. Skip orgs whose cap is already the proposed value and say so. PATCH cuts before raises, so Σ org caps never passes through a state above its final value.
8. **Live verify.** GET each changed org's ACU-limit resource after its PATCH; confirm `local_agent.cycle_acu_limit == cap_after` (hard rule 4). On the first failed PATCH or verification GET, quote the exact response body, perform no further PATCH or ledger update in this run, report applied / failed / unattempted rows, and offer a re-plan for only the remainder (hard rule 8).
9. **Update ledger.** Refresh org-level entries under the ledger's `orgs` key with `{org_id, name, cap, consumed}` and an updated timestamp, separate from per-user entries. Re-read the file and show the changed entries.
10. **Report.** Final table of applied org caps, `sum_after + reserved` versus the pool, unallocated slack, and any org projected to hit its gate early. Point to `dag set limit global <acus> [org]` or `dag set-limits-global` for other legacy org-only operations.
