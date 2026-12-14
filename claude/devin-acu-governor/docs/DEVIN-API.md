# Devin Live APIs used by DAG

How `dag` (devin-acu-governor) consumes the Devin Enterprise and Windsurf
analytics APIs, and what data it derives from them. Written for teams building
their own dashboards on the same APIs.

**Maintenance rule:** every time DAG starts consuming a new endpoint, or a
verified-live behavior changes, update this file in the same commit. Behaviors
marked *verified live* were curl-probed against this enterprise; trust them
over the published docs where the two disagree.

Last verified: 2026-12-02. Published docs index: <https://docs.devin.ai/llms.txt>.

---

## 1. API surfaces and authentication

| Surface | Base URL | Auth | Required for |
|---|---|---|---|
| Devin API v3 / v3beta1 | `https://api.devin.ai` | `Authorization: Bearer <cog_... key>` | Everything: consumption, roster, limits, budgets, sessions |
| Windsurf analytics | `https://server.codeium.com` | Bearer key (consumption/output) or key in POST body (UserPageAnalytics) | Per-model and per-IDE ACU breakdowns only |

- The v3 key is an **enterprise-scoped service-user key** (`cog_...`), created at
  `app.devin.ai > Settings > Service users`. One key serves all v3/v3beta1 calls.
- Scopes by operation: `ViewAccountConsumption` to read ACU limits and
  consumption; `ManageBilling` to update or delete limit settings;
  `ViewAccountMembership` for IDP group membership; the enterprise session-view
  scope (`ViewAccountSessions`, formerly `ViewOrgSessions`) for the sessions
  list; `ManageAcuLimits` or delegated budget access for the unified Budgets API.
- Key hygiene as practiced by DAG: the key never appears in argv or logs. curl
  reads the auth header from a `0700`-dir, `0600`-mode file via `-H @file`, with
  `-q` to ignore `~/.curlrc`.

Environment knobs: `DAG_API_BASE_V3` (default `https://api.devin.ai`),
`DAG_WINDSURF_API_BASE` (default `https://server.codeium.com`),
`DAG_MONTHLY_ACU_POOL` (24,000 — the contractual monthly ACU pool; the API
exposes **no balance field anywhere**, so "remaining" is always derived).

## 2. Conventions

- **Two pagination styles coexist.** Roster endpoints accept `limit=` or
  `first=` plus a cursor; pages carry `items[]`, `end_cursor`, `has_next_page`.
  Loop while `has_next_page == true`, passing `after=<end_cursor>`
  (URL-encoded — cursors are opaque and can contain reserved characters). Stop
  on a missing or repeated cursor: that is a server fault, not the end of data.
  Windsurf uses `page_size` / `page_cursor` with `data[]` + `pagination`.
- **URL-encode `user_id` in every path.** IDs can contain `|`
  (`email|abc...`, `okta|Org|xyz`).
- **Write pattern:** every PATCH is followed by a GET on the same resource to
  verify the new value. Limit PATCHes return `204` with no body; budget and
  tier PATCHes return the updated object.
- **Day boundary for daily consumption is midnight PST (08:00 UTC)**, not UTC
  midnight.
- Epochs are Unix seconds throughout.

## 3. Devin API v3 — consumption, roster, sessions

| Endpoint | Method | Returns / notes |
|---|---|---|
| `/v3/enterprise/consumption/cycles` | GET | Billing-cycle boundaries: `items[]` of `{before, after}` epochs. Current cycle = the item with `after <= now < before`. Cycles run mid-month to mid-month (16th → 15th). |
| `/v3/enterprise/consumption/daily?time_after=&time_before=` | GET | Enterprise-wide ACUs: `{total_acus, consumption_by_date[]: {date, acus, acus_by_product: {devin, cascade, terminal, review}}}`. Product granularity only — no per-model or per-IDE split here. |
| `/v3/enterprise/consumption/daily/organizations/{org_id}` | GET | Same shape, one org. *Verified live:* Σ per-org `total_acus` equals the enterprise `total_acus` exactly — each ACU is billed to exactly one org, no hierarchy or double counting. |
| `/v3/enterprise/consumption/daily/users/{user_id}` | GET | Same shape, one user. URL-encode the ID. |
| `/v3/enterprise/members/users?limit=N` | GET | Roster: `items[]` of `{user_id, email, name, role_assignments[]}`. The email ↔ user_id map; required before any per-user limit write. Supports `email=` filter. |
| `/v3/enterprise/members/idp-users?first=N` | GET | IDP-derived membership: `items[]` of `{user_id, email, name, idp_role_assignments[]: {idp_group_name, role, org_id}}`. Needs `ViewAccountMembership`. The only way to scope reports to an exact IDP group. |
| `/v3/enterprise/organizations` | GET | Org roster: `items[]` of `{org_id, name, max_session_acu_limit, max_cycle_acu_limit}`. `max_cycle_acu_limit` here is **not** the enforced Local Agent cap — read v3beta1 ACU-limit settings for that. |
| `/v3/enterprise/metrics/usage` | GET | `{sessions_count, searches_count, prs_created_count, prs_merged_count}` — counts, not ACUs. |
| `/v3/enterprise/sessions` | GET | Devin Cloud sessions across every org, one cursor stream (`first=N`, opaque URL-encoded `after`), newest-first by `created_at`. Items: `session_id, url, status, status_detail, title, tags, playbook_id, org_id, user_id, service_user_id, created_at, updated_at, is_archived, acus_consumed, pull_requests[], parent_session_id, child_session_ids, category, subcategory, origin, structured_output`. |
| `/v3/organizations/{org_id}/sessions/{session_id}` | GET | Session detail. *Verified live:* returns exactly the list item — metadata only, no prompts. Prefer the list. |
| `/v3/organizations/{org_id}/sessions/{session_id}/messages` | GET | Prompt trace: `event_id, source (user\|devin), message, created_at`, oldest-first, cursor-paginated (`first`, URL-encoded `after`). `total` is always `null` — loop on `has_next_page`. `session_id` goes in raw, without a `devin-` prefix. |
| `/v3/enterprise/sessions/insights` | GET | Documented, not live-verified: session list plus `num_user_messages`, `num_devin_messages`, `session_size (xs..xl)`, and AI `analysis` (`action_items`, `issues`, `timeline`, `classification`, `suggested_prompt`, `note_usage`). DAG treats it read-only and never calls `insights/generate`. |

### Session-list filtering — verified-live trap

- The **only** server-side time filter that works is
  `created_after` / `created_before` (epochs). The window is **half-open on
  `created_at`**: `[created_after, created_before)`.
- `time_after` / `time_before` on `/v3/enterprise/sessions` are **accepted with
  HTTP 200 and silently ignored** — sending them returns the entire unfiltered
  history. Never send them to this endpoint. (On the `consumption/daily`
  endpoints they are the correct parameters.)
- Every other filter (org, user, status) is client-side: fetch the window, then
  filter locally.

### What session data cannot give you

v3 exposes the **visible conversation only**: user prompts and Devin's chat
replies. No tool calls, shell commands, command output, code edits, or internal
reasoning. The `/events` and `/logs` subresources return 404. Do not present
prompt traces as a full execution log.

## 4. Devin API v3beta1 — Local Agent ACU limits (legacy gates)

Archival reference only. Account-wide user allocation has migrated to
budget-scoped policies. Do not use the legacy user endpoints or infer a
current effective policy from them. The per-user route addresses only the
billing-org budget; the old account default is no longer enforced. Separate
org-only gate operations remain legacy compatibility utilities.

| Endpoint | Methods | Notes |
|---|---|---|
| `/v3beta1/enterprise/users/{user_id}/consumption/acu-limits` | GET / PATCH / DELETE | Legacy per-user route; billing-org scoped only. Not a budget-user policy API. |
| `/v3beta1/enterprise/users/consumption/acu-limits` | GET / PATCH / DELETE | Legacy account default; no longer enforced after migration. |
| `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits` | GET / PATCH / DELETE | Org gates. PATCH `{"local_agent":{"cycle_acu_limit":N}}` or `{"cloud_agent":{"cycle_acu_limit":N}}`. **Send only the gate being changed** — the other key is preserved only if omitted. `{"local_agent":null}` clears a gate (= unlimited). PATCH returns 204. |

Legacy semantics (archival):

- `cycle_acu_limit: 0` **blocks** usage for that scope; `null` **clears** the
  gate (unlimited). The two are opposites — do not confuse them.
- *Verified live:* there is **no enterprise-wide ACU-limit endpoint** —
  `/v3beta1/enterprise/consumption/acu-limits` returns 404. An enterprise
  ceiling must be enforced client-side as Σ over every org's gates.
- Configured limits are API-managed; the UI at
  `app.devin.ai > Enterprise Settings > Consumption` shows current-cycle usage
  by product/user but not these settings. Verify writes by GET.

## 5. Stable budget-user policies and unified budgets

The CLI uses stable v3 budget-list, user-policy, and direct-org consumption
reads. Policies are specific to one budget and apply to that budget's directly
linked organizations; no parent user-policy inheritance is implied. The budget
aggregate still covers descendant usage. The lead independently confirmed live
GETs for the budget list, scoped user policy, and org-user consumption paths;
this review did not repeat those calls or copy live response data. Writes were
tested with mocks only. The historical `Last verified` date above is unchanged.

| Endpoint | Methods | Notes |
|---|---|---|
| `/v3/enterprise/usage-policies/budgets?first=200&after=<cursor>` | GET | Stable cursor-paginated budget list used by the CLI to resolve exact active budget IDs and their directly linked `org_ids`. |
| `/v3/enterprise/usage-policies/budgets/{budget_id}/users/{user_id}` | GET / PATCH | GET returns matching `user_id`, `cycle_acu_limit_override`, `temporary_cycle_acu_limit`, `effective_cycle_acu_limit`, `tier_cycle_acu_limit`, `tier_name`, and `limit_source`. PATCH `{"cycle_acu_limit":N,"kind":"permanent"}` sets permanent and clears temporary; `"kind":"temporary"` sets temporary and preserves permanent; `{"cycle_acu_limit":null}` clears both overrides without changing tier. Set PATCH returns 204. Use the exact budget and user IDs, URL-encoded as path segments. Requires `ManageAcuLimits` or delegated budget access. |
| `/v3/organizations/{org_id}/consumption/daily/users/{user_id}?time_after=&time_before=` | GET | User consumption inside one organization. Requires `ViewOrgConsumption`. For a budget-scoped total, aggregate only its direct `org_ids`; do not use enterprise-wide user consumption or descendants. |

The dashboard's aggregate budget tree/detail, edits, tier, and request controls
remain on the existing beta bridge endpoints below; they are separate from the
stable v3 CLI reads and budget-user policy contract.

Budgets form a
tree: an account root, children, grandchildren. A child's allocation may exceed
its parent's — the parent still enforces combined **actual usage** at its own
limit, so overallocation is legal and must be surfaced, not refused.

| Endpoint | Methods | Notes |
|---|---|---|
| `/v3beta1/enterprise/usage-policies/budgets?first=N` | GET | All budgets, cursor-paginated. Items: `budget_id`, `name`, `status (active\|archived)`, `parent_budget_id` (null = account root), linked `org_ids`, `cycle_acu_limit`, `temporary_cycle_acu_limit`. Effective limit = `temporary_cycle_acu_limit // cycle_acu_limit`; a temporary limit replaces the monthly one for the current cycle. `null` effective limit = uncapped (subject to ancestors). |
| `/v3beta1/enterprise/usage-policies/budgets/{budget_id}` | PATCH | Send **only** the changed field (`cycle_acu_limit` or `temporary_cycle_acu_limit`; `null` clears). Returns the updated budget object. |
| `/v3beta1/enterprise/usage-policies/budgets/{budget_id}/tiers` | GET / POST | Usage tiers under a budget. POST body `{"name", "cycle_acu_limit", "policy": "manual"}` returns 201 with the created tier. |
| `/v3beta1/enterprise/usage-policies/tiers/{tier_id}` | GET / PATCH | Read or update one tier (`name`, `cycle_acu_limit`). PATCH returns 200 with the updated tier. |
| `/v3beta1/enterprise/usage-policies/budgets/{budget_id}/requests?status=pending` | GET | Pending member limit-increase requests: `request_id`, `requested_cycle_acu_limit`, `current_cycle_acu_limit`, `status`. |
| `/v3beta1/enterprise/usage-policies/requests/{request_id}` | GET | One request; `status` ∈ `pending`, `approved`, `denied`. |
| `/v3beta1/enterprise/usage-policies/requests/{request_id}/approve` | POST | Body `{"cycle_acu_limit": N}`; N must not be below `current_cycle_acu_limit`. Returns 200. |
| `/v3beta1/enterprise/usage-policies/requests/{request_id}/deny` | POST | No body. Returns 200. |

Concurrency pattern DAG uses for every budget/tier/request write: re-read the
resource immediately before the write, compare against the values shown to the
operator, abort on mismatch (compare-and-swap by hand), write, then GET-verify.

UI: `app.devin.ai > Enterprise Settings > Usage policies > Budgets`.

## 6. Windsurf analytics — the only per-model / per-IDE source

Devin v3 consumption is product-level only (`devin`, `cascade`, `terminal`,
`review`). Per-model and per-IDE ACU breakdowns exist **only** here. Separate
service key (`DEVIN_SERVICE_KEY`).

| Endpoint | Method / auth | Notes |
|---|---|---|
| `/api/v2alpha/analytics/consumption` | GET, Bearer header | Params: `start_date`, `end_date` (YYYY-MM-DD, range ≤ 90 days), `product=agent` (required), optional `granularity=daily\|monthly`, `group_by=user,model_uid,ide`, `user_id`, `page_size` (≤ 10000), `page_cursor`. Rows: `user_id`, `user_email`, `model_uid`, `consumption.billed_acus` (`metadata.billing_strategy` = ACU), `consumption.message_count`. |
| `/api/v2alpha/analytics/output` | GET, Bearer header | Lines of code produced: `metric=loc_inserted,loc_deleted`, same date/product params, `granularity=daily`, `group_by=user,source,model_uid,ide,os`. Response: `{data[], pagination, metadata}`. |
| `/api/v1/UserPageAnalytics` | POST, key in JSON body `{"service_key": ...}` | Roster activity: `userTableStats[]` with `name`, `email`, `activeDays`, `teamStatus`, last-usage timestamps. |

**Rate limit: 10 requests/hour per team** on the consumption endpoint
(pagination calls exempt). Design queries so one request serves a whole
dashboard refresh; on 429, stop and schedule a retry — never burn the budget
on automatic retries. Devin v3/v3beta1 publishes no rate limit, but batch
sensibly.

## 7. Data DAG derives from these APIs

Nothing below exists as an API field; every dashboard rebuilding these numbers
derives them the same way.

| Derived value | Formula / source |
|---|---|
| Remaining pool | `DAG_MONTHLY_ACU_POOL − total_acus` for the current cycle. No API balance field exists. |
| Cycle window | From `/consumption/cycles`: the item with `after <= now < before`; days elapsed/left by epoch arithmetic. |
| Run rate | `cycle consumed / elapsed_days` (also a last-7-day variant for org rebalancing). |
| Projection | `run_rate × cycle_days`; `forecast_over` when projection exceeds the cap while consumption is still under it. |
| User/org state | Against the effective cap: `over` (consumed ≥ cap), `critical` (≥ 95%), `warning` (≥ 85%), `blocked` (cap 0), `uncapped` (no cap anywhere), else `ok`. Severity order: over > forecast_over > critical > warning > blocked > uncapped > ok. |
| Effective user cap | Explicit override if present, else the default user limit (the API never returns the merged value — merge client-side). |
| Local Agent consumption | Σ of the `cascade + terminal` products from daily consumption (`devin` = cloud sessions, `review` = Devin Review). |
| Org-layer ceiling check | Σ over every org of `local_agent + cloud_agent` gates vs the pool; an org with an unset gate makes the ceiling unenforceable — flag it. |
| Overcommit signal | Σ explicit user caps vs the org gate / pool. Users may overcommit (headroom to operate); the org layer is the hard brake. |
| Budget allocation state | Per parent: Σ of active children's effective limits vs the parent's effective limit; `null` child = uncapped, which makes the Σ unknown (`null`), not zero. |
| Per-model / per-IDE burn | Windsurf consumption rows grouped by `model_uid` / `ide`; joined to v3 identities by `user_email`. |
| Session cost attribution | `acus_consumed` per session from `/v3/enterprise/sessions`, grouped by `user_id` / `org_id` / `tags`. |

## 8. Pitfall checklist for new consumers

1. `time_after`/`time_before` on `/v3/enterprise/sessions` are silently
   ignored — use `created_after`/`created_before` (half-open).
2. Daily buckets roll at midnight **PST**, not UTC.
3. URL-encode `user_id` (contains `|`) and all cursors.
4. Limit PATCHes return 204 with no body; always GET to verify.
5. GET on user limits returns explicit settings only, not effective defaults.
6. `cycle_acu_limit: 0` blocks; `null` clears. Opposite meanings.
7. When PATCHing org gates, send only the gate key you are changing.
8. No API field for pool balance, no enterprise-wide limit endpoint (404),
   no per-session cap except `max_acu_limit` on API-created sessions.
9. Session messages expose chat only; `/events` and `/logs` are 404.
10. Windsurf consumption: 10 requests/hour/team; date range ≤ 90 days.
11. `messages.total` is always `null`; paginate on `has_next_page`.
12. Keep service keys out of argv, logs, and output; pass auth headers via
    file (`curl -H @file`) or `jq -n --arg`.
