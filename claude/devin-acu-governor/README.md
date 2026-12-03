# devin-acu-governor (`dag`)

`dag` governs Devin Enterprise ACU spend from the terminal.

Runtime shape:
- Most commands launch a Claude-agent playbook through `clscb` with deterministic jq math and explicit write gates.
- The parent agent is selectable per run: `dag --agent claude|codex|devin <command ...>` (shorthands `--claude`, `--codex`, `--devin`, placed before the command; global wrappers `dag--claude`/`dag--codex`/`dag--devin`/`dag--defu` from `aliases.zsh`). Default stays Claude via `clscb`; `--agent codex` uses `cxscb`; `--agent devin` uses `devin --permission-mode dangerous -- <prompt>` — dag adds the `--` separator itself for devin-family launchers (`--devin`, `--deo`, `--def`, `--des`, `--del`, `--det`, `--dey`, `--defu`), since devin only accepts the prompt as a positional past `--`.
- Model-pinned launcher profiles are also selectable before the command: `--co` launches Claude Opus through `co`, `--cf` launches Claude Fable through `cf`, `--deo` launches Devin Opus through `deo`, `--def` launches Devin Fable through `def`, `--des`/`--del`/`--det` launch Devin GPT-5.6 Sol/Luna/Terra through `des`/`del`/`det`, and `--dey` launches default-model Devin through `dey`. These are direct profile flags; canonical `--agent` values remain `claude`, `codex`, and `devin` only. `--defu` launches the cheapest enabled Devin Fusion pair through `DEFU_YOLO=1 defu`; the environment form enables dangerous mode in the standalone binary without forwarding its wrapper-only `--yolo` flag through the Profiles `defu` function, which is already dangerous. Defu owns dynamic pair selection plus its precision, boil-the-ocean, and caveman prompt, while DAG supplies the unchanged command playbook after `--`.
- Codex pins from Profiles `zsh_functions/codex-models.zsh` are selectable the same way: `--cxl`, `--cxs`, `--cxa` launch Luna/Sol/Astra (precision + SCB) at base reasoning, and an `l`/`m`/`h`/`u` suffix selects low/medium/high/ultra reasoning (`--cxll` … `--cxau`, 15 pins). `--cxm` runs the interactive `CXM` picker (choose model + reasoning, saved as Codex defaults) and then launches the playbook. Codex takes the prompt as a bare positional, so no `--` is added. Unsupported reasoning fails without launching (for example `--cxlu`: Luna has no ultra), with no silent fallback.
- The assembled playbook prompt is identical for every agent and launcher profile.
- Every agent prompt also includes Amit's durable global instructions from `~/.codex/memories/global-zsh-and-dag-instructions.md` when that file exists. Missing memory is non-fatal. That file carries shell preferences only — all DAG policy lives in `playbooks/_common.md`, which is injected into every dag session for every engine.
- `doctor`, `dashboard`, `usage`, `usage --group`, `setup-extract`, and `set limit global` run locally with zsh/curl/jq and do **not** launch an agent.
- `all commands` launches a broad Claude-agent lab seeded with the Devin docs index, the pinned ACU/UsageConfig docs, and every current DAG playbook so ad hoc tasks can graduate into exact `dag ...` commands. It can open without a Devin key for docs/design work, but live API calls require `DEVIN_COG_KEY`.

Launcher-profile examples:

```zsh
dag --co status
dag --cf status
dag --cxsh boost.org "Platform Eng"   # Codex Sol, high reasoning
dag --deo status
dag --def status
dag --des status
dag --del boost over
dag --det boost over
dag --dey set-limits-new
dag --defu status
```

Current ACU-limit contract comes from Devin docs: <https://docs.devin.ai/admin/billing/acu-limits>. Generic DAG sessions also seed from the full docs index at <https://docs.devin.ai/llms.txt> and the Windsurf/Devin Desktop UsageConfig reference at <https://docs.devin.ai/desktop/accounts/api-reference/usage-config#overview>.

## What changed for Local Agent limits

Local Agent ACU limits cover Devin Desktop, Windsurf JetBrains, and Devin CLI.

Enforcement has two independent gates:
1. per-user effective limit: individual override, else default user limit, else no per-user limit;
2. organization-level Local Agent limit for the user's billing org.

Both gates must pass. All limits reset monthly. A user override replaces the default; it does not add to it. `cycle_acu_limit: 0` blocks that scope. `local_agent: null` clears that scope.

`dag` now uses the V3 beta ACU-limit endpoints:
- `PATCH /v3beta1/enterprise/users/{user_id}/consumption/acu-limits`
- `GET /v3beta1/enterprise/users/{user_id}/consumption/acu-limits`
- `PATCH /v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits`
- `GET /v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits`

UI note printed after limit work: open `app.devin.ai > Enterprise Settings > Consumption` to view current-cycle Local Agent usage by product/user. Configured Local Agent limits are API-managed; `dag` proves writes with live GET verification.

## Commands

| Command | Mutates | Purpose |
|---|---:|---|
| `dag set-limits` | ✅ user limits + ledger | Discover active current-member engineers/user IDs, compute remaining-pool prorated caps, PATCH each active user's Local Agent override, live-GET verify each write |
| `dag set-limits <email>` | ✅ target user + donor limits + ledger | Cap only one active current-member user who has no explicit cap yet, funded zero-sum by Borrowing headroom from active capped users; no other uncapped users are capped |
| `dag set-limits-new` | ✅ user limits + ledger | Cap only active current-member users who have **no explicit cap** yet, funded zero-sum by Borrowing headroom from the lowest-consuming active capped users; PATCH recipients + donors; live-GET verify; Σ active caps unchanged |
| `dag flat-cap <acus> [org_id\|org_name\|user_id\|email\|display_name]` | ✅ scoped user limits + ledger | Flat per-user Local Agent cap via `lib/flat-cap.jq`; with no selector, every active current-member engineer is in scope; an exact case-insensitive org selector includes only users billed to that org, while a user selector includes exactly one active current-member user; roster scope approval, scoped sums, zero-sum org-gate rebalance in the same preview, `CONFIRM DAG WRITE` only after preview, live-GET verify; reductions recorded in the donor record |
| `dag new-cycle` | ✅ user limits + ledger | Start-of-cycle full reset: verify the new billing cycle is live (guarded), rebuild every active user's cap from the full monthly pool via `compute-caps.jq`, clear stale excluded-user overrides, live-GET verify, rewrite the ledger fresh |
| `dag set-limits-global` (also `dag set limits global`, `dag set-limits global`) | ✅ org limits + ledger | Org-level `set-limits-new`: seed explicit org-level Local Agent caps for orgs that have **none**, computed from live consumption and funded zero-sum by Borrowing headroom from explicitly capped orgs; PATCH + live-GET verify |
| `dag set limit global [local\|cloud] <acus> [org_id\|org_name]` | ✅ org limit | Local one-time command: set org-level agent limit(s) for one gate — `local` (default, `local_agent.cycle_acu_limit`) or `cloud` (`cloud_agent.cycle_acu_limit`); without a selector the amount applies to every org (Vontier included); refused before any PATCH (exit 3) when Σ of every org's local + cloud caps would rise above `DAG_MONTHLY_ACU_POOL`; live-GET verify each |
| `dag set-limit global [local\|cloud] <acus> [org_id\|org_name]` | ✅ org limit | Alias for `dag set limit global` |
| `dag slgl <acus> [org_id\|org_name]` | ✅ org limit | Shorthand for `dag set limit global local` |
| `dag slgc <acus> [org_id\|org_name]` | ✅ org limit | Shorthand for `dag set limit global cloud` |
| `dag slg` | ✅ org limits + ledger | Playbook twin of `dag set limit global`: recommend an org-level Local Agent cap for **every** org (prorated to live Local Agent consumption via `lib/org-caps.jq`, Σ caps ≤ `DAG_MONTHLY_ACU_POOL`, ≥ consumed + 250 floor each), preview, write all after `CONFIRM DAG WRITE`, live-GET verify each |
| `dag set-limit-global-plan` | ✅ org limits + ledger | Alias for `dag slg` |
| `dag org-cap <org_id\|org_name> [+acus\|acus]` (also `dag org cap <org> [amount]`) | ✅ org limit + ledger | Change one org's Local Agent cap via `lib/org-rebalance.jq`. Asks the funding mode before any raise preview (shrinks need no funding choice): `ZERO-SUM` (donor orgs fund it, Σ org caps unchanged), `POOL HEADROOM` (ceiling slack only, Σ grows ≤ `DAG_MONTHLY_ACU_POOL`), or `MIXED` (donors first, then slack). `+N` = delta, bare `N` = absolute, omitted = projected + 250 recommendation. Raises are refused while the layer is over the ceiling; shrinks are always allowed. Quote multi-word org names (a trailing number is read as the amount). `CONFIRM DAG WRITE` + live-GET verify |
| `dag boost <email> [acus]` | ✅ user limits + ledger + donor record | Boost one engineer by Borrowing from low consumers; PATCH recipient + donors; live-GET verify every changed user |
| `dag boost all` / `dag boost` / `dag boost-all` | ✅ user limits + ledger + donor record | One combined batch for **every** user needing attention — OVER + CRITICAL + WARNING — most urgent first, one shared donor pool, one preview, one `CONFIRM DAG WRITE`; DONOR-suppressed users (cap reduced by DAG, low real usage) are excluded and listed separately |
| `dag boost.org <org_id\|org_name>` / `dag boost org <org>` / `dag boost-org <org>` | ✅ user limits + ledger + donor record | `boost all` scoped to one organization: recipients **and** donors are only users billed to that org; donor Borrows net to zero inside the org, so the org gate moves only for forecast-funded ACUs |
| `dag boost over` / `dag over` | ✅ user limits + ledger + donor record | Boost every user currently over budget in one batch, each funded zero-sum from low consumers; discovers the over set live |
| `dag boost warning` / `dag warning` | ✅ user limits + ledger + donor record | Boost every user approaching budget (dashboard WARNING/CRITICAL: 85–100% of cap, not yet over) in one batch, each funded zero-sum from low consumers; discovers the warning set live |
| `dag boost critical` / `dag critical` | ✅ user limits + ledger + donor record | Boost only users in the red zone (dashboard CRITICAL: 95–100% of cap, not yet over) in one batch, each funded zero-sum from low consumers; discovers the critical set live |
| `dag user <email>` | ❌ read-only | Deep-dive one user's consumption, explicit/default/effective Local Agent limit, product/model/IDE burn |
| `dag align <email>` / `dag routing <email>` | ❌ read-only | Audit one user's cycle model usage against the ACU routing deck (`DAG_ROUTING_DECK`): model/effort/Fusion fit; aligned = `No routing alignment needed.`, misrouted = usage detail + a 10–20 line director-style email draft for Outlook |
| `dag usage [--json] [--top <n>]` | ❌ read-only | Local table of every user's consumed ACUs, effective Local Agent cap, and consumed/cap ratio; no agent, no writes |
| `dag usage --group [idp_group_name] [--json] [--top <n>]` | ❌ read-only | Local exact-IDP-group report; prompts when name is omitted; adds last-3-days per-user usage/product/status detail |
| `dag usage--group [idp_group_name] [--json] [--top <n>]` | ❌ read-only | Alias for `dag usage --group` |
| `dag status` | ❌ read-only | Enterprise burn, projection, org Local Agent caps, default user limit, top users/models |
| `dag status --group [idp_group_name]` | ❌ read-only | Agent status report scoped to one exact IDP group; prompts when name is omitted; emphasizes last-3-days user patterns |
| `dag status--group [idp_group_name]` | ❌ read-only | Alias-style compact spelling for `dag status --group` |
| `dag sessions [flags…]` | ❌ read-only + local artifacts | Pull every enterprise session and its full prompt trace from Devin API v3 for a time window (24h default), write raw session data + per-session traces to files, then generate one `OVERVIEW.md` executive summary of who did what |
| `dag session logs` / `dag session-logs` | ❌ read-only + local artifacts | Alias for `dag sessions` |
| `dag prompt traces` / `dag prompt-traces` | ❌ read-only + local artifacts | Alias for `dag sessions` |
| `dag models [file\|names…]` | ❌ report | Per-model burn + Admin Portal allowlist walkthrough |
| `dag all commands [task…]` | ⚠️ gated by task | Generic Devin API/DAG command lab: fetches live docs index, seeds ACU/UsageConfig docs plus all DAG playbooks, handles ad hoc tasks, and turns good tasks into exact `dag ...` commands/specs when asked to "spin it up" |
| `dag all-commands [task…]` | ⚠️ gated by task | Alias for `dag all commands` |
| `dag doctor` | ❌ probe | Probe required v3/v3beta1 key permissions plus optional Windsurf scopes |
| `dag budgets` | ❌ read-only | Live unified beta budget tree/list with account-root and child allocation context |
| `dag budget <budget_id\|org_id\|exact_name> <monthly\|temporary> <nonnegative-acus\|clear>` | ✅ unified budget | One-field beta budget edit with parent/root allocation warning and exact `CONFIRM DAG WRITE` gate; no donor cuts or zero-sum requirement |
| `dag dashboard` | ⚠️ local budget writes | Local React burn-rate + forecast dashboard with left-sidebar navigation (Overview, Budgets, Organizations, Users, Agent output, Last month), live unified budget tree/table/detail pages, explicit Save-only monthly/temporary budget edits, parent-allocation acknowledgement, filterable/sortable org + user cap tables, per-user cycle-end projection and under/close/over forecast, explicit Details-button per-user detail view with daily ACU chart, billed model/IDE split and messages, Devin Cloud session stats, an Agent output section split into addressable tab pages (`#/output/<tab>`: Overview, Daily, Splits, Members), a Last Month page (`#/last-month`) comparing every user's previous-cycle usage against this cycle's burn and projection (previous cycle cached — refetched only on cycle roll or roster growth), plus a per-org detail page at `#/org/<org_id>`; served on `127.0.0.1`; no agent; optional `--refresh` background data refresh without page reloads |
| `dag setup-extract` | ❌ local secret output | Print pasteable target-machine `security add-generic-password` commands containing the currently configured DAG keys |
| `dag help` | ❌ | Usage text |

Every agent-driven API write is gated: the agent shows endpoint, old value, new value, body, then stops — writes happen only after the user sends a same-session message containing the exact string `CONFIRM DAG WRITE` — surrounding text, including unexpanded text-expander residue like `%cdw`/`%cd`, doesn't invalidate it (see `playbooks/_common.md` "DAG execution contract"). The local `dag set limit global` command is itself the explicit one-time write command and verifies immediately.

## Unified budgets

The beta budget API requires an enterprise service-user key with `ManageAcuLimits` or delegated budget access:

- `GET /v3beta1/enterprise/usage-policies/budgets?first=200&after=<end_cursor>` lists all pages using the official `first`/`after` cursor contract.
- `PATCH /v3beta1/enterprise/usage-policies/budgets/{budget_id}` accepts only the changed `cycle_acu_limit` and/or `temporary_cycle_acu_limit` field.
- `GET /v3beta1/enterprise/usage-policies/budgets/{budget_id}/tiers` and `/requests?status=pending` populate read-only detail panels when supported.
- Tier management uses only `POST /v3beta1/enterprise/usage-policies/budgets/{budget_id}/tiers`, `GET/PATCH /v3beta1/enterprise/usage-policies/tiers/{tier_id}`.
- Request management uses only `GET /v3beta1/enterprise/usage-policies/requests/{request_id}` and `POST .../approve` or `POST .../deny`; request IDs are positive integers.

Budget parents enforce actual usage. Child allocation totals may exceed a parent; the dashboard and `dag budget` show the warning but do not impose a zero-sum refusal. `dag dashboard` keeps legacy org Local Agent/Cloud gate totals separate from unified budget allocations; use unified budget actions when the beta feature is enabled. Legacy gate commands remain the compatibility path when it is unavailable.

## `dag set-limits`

Goal: distribute `DAG_MONTHLY_ACU_POOL` (default 24,000 ACUs) across confirmed active current-member engineers, prorated by current cycle burn. Former users, non-current members, and inactive users are excluded by default so `dag` does not reserve ACUs for people who are not active members. If an excluded user still has a known stale explicit override, the default write plan clears it with `{"local_agent":null}` after confirmation.

Flow:
1. GET current cycle from `/v3/enterprise/consumption/cycles`.
2. GET roster from `/v3/enterprise/members/users`; build email ↔ `user_id` map.
3. Fetch per-user cycle consumption:
   - Windsurf key: one `server.codeium.com/api/v2alpha/analytics/consumption?product=agent&group_by=user` request.
   - No Windsurf key: loop `/v3/enterprise/consumption/daily/users/{user_id}`.
4. With Windsurf analytics, join `/api/v1/UserPageAnalytics` by email and default eligibility to rows whose `teamStatus` is active. Without that key, use current roster membership as the fallback, label active evidence unavailable, and ask the user to remove inactive users before any write.
5. Cross-check summed users against enterprise total.
6. Confirm active engineer set and show excluded inactive/former users separately.
7. Also fetch each active user's `run_rate` (last-7-day average ACUs/day) and the cycle's `days_left`. Run `lib/compute-caps.jq` on `{pool, days_left, users:[{user_id,email,consumed,run_rate,member,active}]}`; the jq program filters out `member:false` and `active:false`.
8. Read current user overrides with `GET /v3beta1/enterprise/users/{user_id}/consumption/acu-limits`.
9. Preview email, user_id, consumed, old override, new cap, delta, `projected` (cycle-end forecast), Σ caps vs pool, excluded users, stale excluded-cap cleanup rows, UI instruction — plus a "will not survive the cycle at even share — boost candidates" list of every user whose `projected` exceeds their proposed cap.
10. On confirmation, PATCH every active target user: `{"local_agent":{"cycle_acu_limit":<cap>}}`; clear stale explicit overrides for excluded users with `{"local_agent":null}` when their `user_id` is known.
11. GET each changed user limit after PATCH and confirm exact cap or cleared override.
12. Write `$DAG_STATE_DIR/allocations.json` as audit/resume data; rewrite the donor record empty with the current cycle epochs — a full re-prorate re-bases every cap, so every recorded donor is made whole.
13. List active users near/over cap; point to `dag boost` (or `dag boost over` to clear the whole over set at once, `dag boost warning` to clear the 85–100% warning band before it tips over, `dag boost critical` for only the red 95–100% zone).
14. Org-gate zero-sum rebalance (hard rule 15): `lib/org-rebalance.jq` plans org-gate moves from this run's net member-cap growth per billing org; they appear in the same preview and are written under the same `CONFIRM DAG WRITE`. Moves are zero-sum across orgs; unfunded room stays blocked at the org gate. See [Org ceiling](#org-ceiling--zero-sum-org-gates).

Proration math for eligible active members: `cap_i = floor(consumed_i) + floor((pool − eligible_total_consumed) / N)`. If nothing has been consumed, everyone active gets `floor(pool / N)`. If pool is exhausted, caps freeze at current consumption and warnings print. Excluded inactive/former users receive no cap row and no pool reservation. Every user's row also carries `projected = ceil(consumed + run_rate × days_left)` (`null` without `run_rate`); a `projected` past the proposed `cap` appends a warning naming the user, without changing any cap value — even-share proration never reacts to the forecast on its own.

```zsh
dag set-limits
```

### `dag set-limits <email>` — Cap one uncapped user by Borrowing

Targeted mode is for adding an enforceable cap to exactly one active current-member user — for example, one new hire — without re-prorating everyone and without capping other uncapped users.

Behavior:
1. Resolve `<email>` to one current-member `user_id`.
2. Fetch the target's current-cycle consumption and live explicit Local Agent override.
3. If the target already has an explicit cap, stop and report it; use `dag boost <email> [acus]` to raise an existing cap.
4. If the target is uncapped, run `lib/borrow-caps.jq` with `recipients` containing only that target and `donors` containing active capped users (with `run_rate`/`days_left` and, when the enterprise projection is under pool, a `forecast` block — see the Borrow math below). Donors are ranked highest-safe-surplus-first, then lowest consumption, and never cut below the `donor_buffer`/`min_donor_headroom`/`min_donor_cap_after` floor; donors without `run_rate` are excluded from lending by default (`require_forecast`).
5. Preview one target cap plus donor reductions, `forecast_headroom`/`forecast_funded` when a forecast block was used, and proving `zero_sum: true`/`sum_before == sum_after` when `forecast_funded == 0` (otherwise `sum_after == sum_before + forecast_funded`, and the plan is NOT zero-sum).
6. After explicit confirmation, PATCH only the target and tapped donors, then GET-verify each changed user.
7. Update the ledger and print the Enterprise Settings > Consumption UI instruction.

```zsh
dag set-limits alice@corp.com
```

## `dag set-limits-new` — Seed caps for the uncapped, by Borrowing

Goal: give an enforceable Local Agent cap to active current-member engineers who currently have **no explicit override** (they ride the inherited org/default limit) — e.g. newly-added hires — **without** disturbing existing active capped users beyond a zero-sum Borrow. Inactive/former users are excluded by default and receive no new reservation; known stale explicit overrides on excluded users are cleared after confirmation. Total Σ explicit caps for the active eligible set is unchanged, so the team never tips into overage. Use this instead of `dag set-limits` when you only want to onboard the uncapped, not re-prorate everyone.

Roles:
- **Recipients** = active current-member users whose live `local_agent.cycle_acu_limit` is **unset**. They get new caps.
- **Donors** = active current-member users whose cap **is** set, ranked highest safe surplus first, then lowest consumption. They lend cap headroom. Recipients are never donors; no donor is cut below its consumed ACUs + 10% buffer, `min_donor_headroom` (25) above its projected consumption, or `min_donor_cap_after` (50) — jq built-in backstops per hard rule 11. Donors without a `run_rate` are excluded from lending by default (`require_forecast`).
- **Excluded** = inactive users or users not in the current roster. They are shown for audit but do not get new caps and do not inflate active-member donor headroom.

Flow:
1. GET current cycle, roster, and per-user consumption (Windsurf one-shot or `daily/users/{user_id}` loop).
2. With Windsurf analytics, join `/api/v1/UserPageAnalytics` by email and default eligibility to active current members.
3. GET every user's live override and partition active users into recipients (unset) vs donors (set); put inactive/former users in the excluded audit list.
4. Confirm the recipient set (drop service accounts / non-engineers). If none, report "all active users already capped" and stop.
5. Also fetch each donor's `run_rate` (last-7-day average) and the cycle's `days_left`, and — when the enterprise linear projection is under `DAG_MONTHLY_ACU_POOL` — the live `projected_cycle_total`. Run `lib/borrow-caps.jq` on `{donor_buffer, max_headroom, min_donor_cap_after, min_donor_headroom, require_forecast, days_left, forecast?, recipients:[{user_id,email,consumed,member,active}], donors:[{user_id,email,cap,consumed,run_rate,member,active}]}`; the jq program filters out `member:false` and `active:false`.
6. Preview the recipient caps, donor Borrow table, `forecast_headroom`/`forecast_funded`, excluded inactive/former users (plus any `no_run_rate_forecast` donor exclusions), and stale excluded-cap cleanup rows; the output proves `sum_before == sum_after` (`zero_sum: true`) for the active eligible set only when `forecast_funded == 0` — with forecast funding, `zero_sum` is `false` and the preview shows the Σ-caps growth instead.
7. On confirmation, PATCH every active recipient and tapped active donor via `/v3beta1/enterprise/users/{user_id}/consumption/acu-limits`; clear stale explicit overrides for excluded users with `{"local_agent":null}` when their `user_id` is known; GET each to verify.
8. Update the ledger; report newly-capped active users, donors + given, excluded inactive/former users, cleared stale caps, and any active users left uncapped.

Borrow math (`lib/borrow-caps.jq`), zero-sum when no forecast funding is drawn:
- `even_share` — donor + forecast headroom is ample: `cap_i = floor(consumed_i) + min(share, max_headroom)`, `share = floor((Σ donor_headroom + forecast_headroom − Σ floor(consumed)) / N)` (≥ 1). The playbook passes `max_headroom: 250` by default; 250–500 only on explicit in-session user request; above 500 never — the jq built-in default of 500 is the backstop clamp.
- `min_cover` — headroom covers consumption only: `cap_i = ceil(consumed_i)`, no growth headroom (warns).
- `partial` — headroom too thin: fund the cheapest recipients first, leave the rest uncapped (listed), never create overage.

No recipient is ever capped below its own current consumption. Donor floor: `max(ceil(consumed × (1 + donor_buffer)), ceil(consumed) + min_donor_headroom, min_donor_cap_after)` — `min_donor_headroom` (25) and `min_donor_cap_after` (50) are jq built-in backstops per hard rule 11 and never raise a donor's cap. Donors may carry an optional `run_rate` (last-7-day average ACUs/day, with cycle `days_left` in the input): the donor's protected floor is then also raised to cover projected end-of-cycle consumption — `ceil((consumed + run_rate × days_left) × (1 + donor_buffer))` — so heavy burners with big nominal surplus are protected while long-idle users with little nominal headroom become safe donors. The borrow draws from the highest projected safe surplus first (consumed as tie-break). `require_forecast` (default `true`) excludes any donor lacking `run_rate` from lending entirely — reported in `donors_excluded` with reason `no_run_rate_forecast` — instead of silently falling back to a consumed-only floor; pass `require_forecast: false`, with the reason stated in the preview, to accept consumed-only floors instead.

**Forecast-headroom funding.** When the enterprise linear projection (`consumed / elapsed_days × cycle_days`, same math as the dashboard) is under `DAG_MONTHLY_ACU_POOL`, an optional `forecast: {pool, projected_cycle_total, utilization}` input (utilization 0.5 default, up to 1.0 only on explicit in-session request) funds `forecast_headroom = floor((pool − projected_cycle_total) × utilization)`. Funding is forecast-first: `forecast_funded = min(borrowed, forecast_headroom)` is drawn before any donor gives up cap headroom, so donors only cover `borrowed − forecast_funded`. `zero_sum` is `true` only when `forecast_funded == 0`; whenever forecast funding is used, `sum_after == sum_before + forecast_funded` and the plan grows Σ explicit caps rather than redistributing them.

```zsh
dag set-limits-new
```

## `dag flat-cap <acus> [selector]` — Scoped flat per-user cap with a consumption floor

Goal: normalize the selected active layer to one number. With no selector, every active current-member engineer gets the same explicit Local Agent cap (`<acus>`). An exact, case-insensitive selector can scope the run to one billing organization or one active current-member user: org scope includes only users billed to that resolved `billing_org_id`; user scope includes exactly the resolved `user_id`. A user whose current-cycle **Local Agent** consumption (`cascade + terminal`, not total ACUs) already exceeds the amount gets at least `ceil(consumed)` — a cap is never set below consumption. Writes new caps, raises caps below the flat, reduces caps above it; equal caps plan no write.

- **Planner:** `lib/flat-cap.jq` computes every cap, sum, and per-org delta (hard rule 1). Hard rule 11 holds: a flat amount above `max_headroom` (default 250, backstop 500) clamps low consumers to `consumed + max_headroom`, with a warning.
- **Resolution:** compare a present selector case-insensitively and exactly against live `org_id`/org name and current-member `user_id`/email/display name. Missing or ambiguous matches stop without writes; the command never guesses. A quoted multiword selector remains one argument.
- **Scope:** active current-member engineers only. The roster preview shows the included and excluded/inactive users in the selected scope, and keeps out-of-scope users out of the write set. Scope approval never authorizes writes.
- **Not zero-sum at the user layer:** Σ explicit user caps moves to wherever the flat lands it (`sum_before → sum_after`, `delta` shown). The org gates still move zero-sum via `lib/org-rebalance.jq` in the same preview and the same `CONFIRM DAG WRITE`; Σ org caps stays ≤ `DAG_MONTHLY_ACU_POOL`, unfunded room is reported blocked (hard rules 15–16).
- **Reductions are recorded:** every lowered cap lands in the donor record (`recipient: "flat-cap batch"`, sticky `baseline_cap`), so the DONOR suppression keeps reduced users out of later boost discovery (hard rule 13).

```zsh
dag flat-cap 250                  # enterprise scope; preview, then CONFIRM DAG WRITE
dag flat-cap 250 "Hub Core"       # exact org name; only users billed to Hub Core
dag flat-cap 250 alice@corp.com   # exact current-member email; one user scope
dag flat-cap 250 "Alice Smith"    # exact current-member display name; one user scope
dag.flat-cap 250                  # dotted global wrapper (aliases.zsh); selectors hoist
dag.flat-cap --defu 250
dag.flat-cap.codex 250            # pinned engine variants: dag.flat-cap.<v>, same <v> set as dag.align.<v>
```

Takes one positive integer and at most one quoted selector. `dag flat-cap 0` and empty or option-looking selectors exit 2 locally. Unknown or ambiguous names stop during live roster resolution, before planning or writes. The included/excluded roster and scoped sums must be previewed first. `CONFIRM DAG WRITE` is accepted only after that preview and does not allow out-of-scope mutation.

The global dotted wrapper forwards the same selector unchanged and hoists launcher selectors from any argument position:

```zsh
dag.flat-cap 250 "Hub Core"
dag.flat-cap 250 "Hub Core" --defu
dag.flat-cap.defu 250 "Hub Core"
dag.flat-cap.cx 250 "Hub Core"        # Codex parent pin
dag.flat-cap.cxsh 250 alice@corp.com
```

## Org ceiling — zero-sum org gates

Each ACU is billed to exactly one org, and each org gate caps only the usage billed to that org. There is no parent/child hierarchy and no enterprise-wide limit API. Evidence, captured live on 2026-09-24:

- Σ per-org `total_acus` equals the enterprise `total_acus` exactly. For the 2026-08-16 → 09-16 cycle both are 21,833.45: Vontier 7,478 + ICS 11,391 + Passport 1,358 + i360 1,185 + iNFX 359 + Hub Core 45 + Orpak 16.
- `/v3beta1/enterprise/consumption/acu-limits` returns 404, so no enterprise-level cap exists.

So the real ceiling is Σ of **every** org's gates. If one org has a 20,000 cap and the others together have 24,000, the org layer allows 44,000, not 24,000. The retired 2026-09-10 rule set Vontier to Σ of the other orgs (23,998), which made the live local ceiling 47,996.

Policy (hard rules 15–16 in `playbooks/_common.md`):

| Layer | Rule |
|---|---|
| Per-user caps | May sum past the pool: that is the room people get to work. |
| Org caps | Σ local + cloud over every org stays `<= DAG_MONTHLY_ACU_POOL` (24,000). |
| Boost family | `lib/org-rebalance.jq` moves org cap from donor orgs with projected-safe surplus. Donors keep `ceil(max(consumed, projected)) + 250`. The move is in the same preview and uses the same `CONFIRM DAG WRITE`. There is no follow-up "raise the org" proposal. |
| Unfunded room | Stays blocked at the org gate. That is the brake. |
| `dag set limit global` | Refuses growth past the ceiling (exit 3). Shrinking writes are always allowed. |
| Explicit single-org change | `dag org-cap` — zero-sum by default; pool-headroom growth only via its explicit keyword choice, ceiling-clamped. |
| Repair | `dag slg` replans every org (Vontier included) so Σ fits under the pool. |

## `dag set-limits-global` — Seed org-level caps for uncapped orgs, by Borrowing

Goal: the org-level counterpart of `dag set-limits-new`. Billing orgs with **no explicit org-level Local Agent cap** get one, computed from live current-cycle consumption and funded zero-sum by Borrowing headroom from orgs that already have explicit caps (run-rate-protected floors, no donor org cut below projected end-of-cycle consumption + buffer). Σ explicit org caps stays unchanged. Distinct from `dag set limit global <acus>`, which writes one explicit number deterministically with no planning.

Flow: org roster (`/v3/enterprise/organizations`) → per-org consumption + run-rate → classify capped vs uncapped via `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits` (every org, Vontier included — no hierarchy) → scope confirmation → `lib/borrow-caps.jq` plan (org rows mapped into the program's row shape) → zero-sum preview incl. org **cloud-gate reset to 0** rows and Σ org caps vs the `DAG_MONTHLY_ACU_POOL` ceiling → `CONFIRM DAG WRITE` → PATCH + live-GET verify each org → org-level ledger entries. If no capped donor orgs exist, the preview offers a pool-prorate fallback instead (consumption-proportional from `DAG_MONTHLY_ACU_POOL` minus Σ org cloud caps) under the same write gate. Flags any org whose Σ per-user caps exceeds its proposed org cap.

```zsh
dag set-limits-global     # canonical
dag set limits global     # same thing
dag set-limits global     # same thing
```

Argument rules:
- Takes no positional arguments — the caps are computed, not passed. `dag set limits global 3000` exits 2 and points at `dag set limit global <acus>`.

## `dag new-cycle` — Start-of-cycle full reset

Run once at the start of every billing cycle. Resets all Local Agent limits and rebuilds the whole cap table from `DAG_MONTHLY_ACU_POOL` (default 24,000) and the current active engineer count — at cycle start consumed ≈ 0, so every confirmed active engineer gets an even `floor(pool / N)` cap.

Flow:
1. **Fresh-cycle guard.** GET `/v3/enterprise/consumption/cycles` and confirm a new cycle is actually current: cycle start within ~3 days **or** consumed total near zero. If the old cycle is still running, the playbook warns loudly and requires explicit confirmation — default is to stop and suggest `dag set-limits`.
2. Full roster + per-user consumption + activity filter (same pattern as `set-limits`); confirm the active engineer set.
3. Rebuild the cap table from scratch with `lib/compute-caps.jq` on the **full** pool (not the remaining pool).
4. Clear stale explicit overrides on excluded inactive/former users with `{"local_agent":null}`.
5. **Zero every org's cloud gate**: read each org's `cloud_agent.cycle_acu_limit` and reset any non-zero (or unset) gate to `0` — the new cycle starts with Devin Cloud blocked at org level; only `dag set limit global cloud` raises it later.
6. Preview (user caps + org cloud-gate reset table), explicit confirmation, PATCH every active user and every non-zero org cloud gate, live-GET verify each write.
7. **Rewrite the ledger fresh** with the new cycle's epochs — old-cycle data is never merged.

```zsh
dag new-cycle
```

Takes no arguments — `dag new-cycle whatever` exits 2.

## `dag set limit global [local|cloud] <acus> [org_id|org_name]`

One-time local command for the org-level agent gates. No agent launch. The optional gate word picks which gate is written: `local` (default) writes `local_agent.cycle_acu_limit`, `cloud` writes `cloud_agent.cycle_acu_limit`. Each PATCH body carries only its own gate key, so the other gate is never disturbed.

**Org ceiling** (hard rule 16): Σ of every org's `local_agent` + `cloud_agent` caps, Vontier included, may not rise above `DAG_MONTHLY_ACU_POOL`. The command live-GETs every org's gates first and refuses with exit 3 — before any PATCH — when the write would push that Σ above the pool **and** above its current value. Writes that shrink an already-over layer are allowed and print how far over it remains. Orgs with no explicit `local_agent` cap are flagged: they are unlimited, so the ceiling is unenforceable until they are capped.

Behavior:
1. Resolves the `cog_` key.
2. GETs `/v3/enterprise/organizations`; with no selector every org is targeted, otherwise the selector matches one org by `org_id` or exact case-insensitive name.
3. GETs every org's `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits` and prints `Σ org caps before → after` vs the ceiling; refuses (exit 3) on growth past the ceiling.
4. PATCHes each target with `{"local_agent":{"cycle_acu_limit":N}}` (or `cloud_agent` for the cloud gate).
5. GETs each changed resource and confirms `<gate>_agent.cycle_acu_limit == N`, then prints UI instructions.

Examples:

```zsh
dag set limit global 2400                  # every org's Local Agent cap → 2400 (10 orgs × 2400 = 24000 fits)
dag set limit global local 2400 org-xyz789 # explicit gate + org id
dag set limit global cloud 0               # zero every org's Devin Cloud gate
dag set-limit global cloud 500 "Platform Eng"  # alias + raise one org's cloud gate (counts toward the ceiling)
dag slgl 2400                              # shorthand: set limit global local
dag slgc 0                                 # shorthand: set limit global cloud
```

`0` is allowed and blocks that gate's usage for the org until increased or cleared. Policy default: org cloud gates stay at `0` (see `playbooks/_common.md`, hard rule 16); this command's `cloud` form is the only deliberate raiser.

## `dag org-cap <org_id|org_name> [+acus|acus]` — Change one org's cap

Explicit single-org counterpart of `dag slg`. `dag org cap <org> [amount]` is an alias. Quote multi-word org names: a trailing number is read as the amount, so an unquoted name ending in a number would be misread (`dag org-cap "Platform Eng" +300`).

- **Amount:** `+N` raises the cap by N, bare `N` sets it absolute, omitted lets `lib/org-rebalance.jq` recommend `projected + 250`. The amount is planning input only. `0` is rejected (a zero cap is a block; use `dag set limit global 0 <org>`).
- **Funding choice, asked before any raise preview (shrinks need no funding choice):** `ZERO-SUM` (donor orgs fund the raise, Σ org caps unchanged), `POOL HEADROOM` (ceiling slack only, Σ grows by the slack used, never past `DAG_MONTHLY_ACU_POOL`), `MIXED` (donors first, then slack), or `CANCEL`. The choice is not write authorization.
- **Shrink / no-op:** an absolute `N` below the current cap is a shrink (no funding choice); equal to the current cap is a no-op and stops.
- **Uncapped target:** `+N` is invalid (no cap to be above); give an absolute amount. The first explicit cap counts as Σ growth that must be funded.
- **Full shortfall:** the requested cap is never silently absorbed; any `unfunded` remainder stays blocked at the org gate.
- **Target headroom:** with the amount omitted, the 250 default may be raised to 500 only on your explicit request; above 500 is never allowed.
- **Guards:** raises are refused while Σ org caps is over the ceiling (repair with `dag slg`); shrinks are always allowed; cloud gates are never touched.
- **Write:** preview, then `CONFIRM DAG WRITE`; donor cuts PATCH before the raise, each org is live-GET verified, and org ledger entries are refreshed.

```
dag org-cap "Platform Eng"        # recommend an amount, then ask the funding mode
dag org-cap "Platform Eng" +300   # raise by 300
dag org-cap "Platform Eng" 1200   # set absolute 1200
dag.org-cap "Platform Eng" +300   # dotted global wrapper (aliases.zsh); selectors hoist
dag.org-cap.codex Acme 1200       # pinned engine variants: dag.org-cap.<v>, same <v> set
                                  # as dag.align.<v> (claude codex devin cx co cf deo def
                                  # des del det dey defu, all cx* pins)
```

## `dag slg` — Plan and set org caps for every org

Playbook twin of `dag set limit global <acus>`: instead of the user supplying one number, the agent session computes a recommended org-level Local Agent cap for **every billing org** and writes the whole layer in one confirmed batch. Distinct from `dag set-limits-global`, which only seeds caps for currently-uncapped orgs zero-sum — `slg` replans every org, capped or not.

Flow (playbook `playbooks/slg.md`):
1. Read the cycle, the full org roster (Vontier included — it gets a prorated share of its own attributed consumption), per-org Local Agent consumption (`cascade + terminal` only — the org gate does not govern Devin Cloud), last-7-day run rates, and each org's current explicit caps.
2. Run `lib/org-caps.jq`: every org gets a floor of `ceil(consumed) + min_headroom` (default 250, ≤ 500 by policy — no org is ever insta-blocked), and the remaining budget (`DAG_MONTHLY_ACU_POOL` − `reserved`, where `reserved` = Σ org cloud caps) is distributed proportionally to consumption share (evenly when all orgs are idle). Σ proposed local caps + reserved never exceeds `DAG_MONTHLY_ACU_POOL`; rounding slack is reported as `unallocated`, never silently spent. If the pool cannot cover every floor, the program errors with the shortfall and nothing is written.
3. Preview: `cap_before → cap_after` per org, sums vs pool, warnings for orgs projected to hit their new gate before cycle end, and flags where Σ member per-user caps exceeds the proposed org cap. Then stop.
4. After `CONFIRM DAG WRITE`: PATCH each changed org (`local_agent` key only — cloud caps untouched; cuts before raises), live-GET verify each, update the ledger's `orgs` entries, report.

```zsh
dag slg                        # recommend + set all org caps (after CONFIRM DAG WRITE)
dag set-limit-global-plan      # alias
```

Takes no arguments — `dag slg 3000` exits 2 and points at `dag set limit global <acus>` for explicit numbers.

## `dag boost <email> [acus]` — Boost + Borrow

Goal: raise one legitimate heavy user's enforceable Local Agent user limit without increasing total allocation, by borrowing ACUs from the lowest consumers.

Flow:
1. Resolve target email to `user_id` from roster.
2. Fetch per-user consumption and live current user limits; derive each donor's `run_rate` (last-7-day average ACUs/day) and the cycle's `days_left`.
3. Rank Borrow donors by highest projected safe surplus (consumed as tie-break) when run rates are supplied; lowest consumers first otherwise.
4. Run `lib/boost-plan.jq`:
   - recommended cap = `ceil(projected_month_end × 1.15)` unless `[acus]` is passed (a passed `[acus]` is planning input only, never write authorization), always clamped to `consumed + max_headroom` — the playbook passes `max_headroom: 250` by default, 250–500 only on explicit in-session request, above 500 never (jq's built-in 500 default is the backstop); the clamp also applies to an explicit `[acus]` and emits a warning;
   - donor floor = `max(ceil(consumed + donor_buffer × share), ceil(consumed) + min_donor_headroom, min_donor_cap_after)`, raised again to `ceil((consumed + run_rate × days_left) × 1.1)` when the donor's `run_rate` is known — `min_donor_headroom` (25) and `min_donor_cap_after` (50) are jq built-in backstops (hard rule 11); projected heavy burners are protected, long-idle low-headroom users become safe donors;
   - `require_forecast` (default `true`) excludes any donor without `run_rate` from the pool entirely — their consumed-only floor can't be trusted against end-of-cycle burn — listed in `donors_excluded_no_forecast`; pass `require_forecast: false` in-session, with the reason stated in the preview, to accept consumed-only floors instead;
   - when the enterprise linear projection is under `DAG_MONTHLY_ACU_POOL`, an optional `forecast` block (`{pool, projected_cycle_total, utilization}`, utilization 0.5 default) funds `forecast_headroom = floor((pool − projected_cycle_total) × utilization)` **before** any donor is drawn down (rule 14), further clamped by an optional `forecast.remaining` to a shared budget still unspent this run — how `dag boost all` keeps a sequential batch from having every recipient re-spend the same full headroom — the preview shows `forecast_headroom`/`forecast_funded`/`donor_funded` and states the plan is NOT zero-sum whenever `forecast_funded > 0`;
   - output proves `sum_before == sum_after` when fully funded with no forecast funding; with forecast funding, `sum_after − sum_before == forecast_funded`.
5. Preview recipient Boost and donor Borrow table.
6. On confirmation, PATCH recipient and donors via `/v3beta1/enterprise/users/{user_id}/consumption/acu-limits`.
7. GET every changed user limit after PATCH and confirm planned caps.
8. Update ledger and print UI instruction.

```zsh
dag boost alice@corp.com         # recommend amount from alice's run-rate
dag boost alice@corp.com 50      # boost alice by exactly 50 ACUs, funded from low consumers
```

Argument rules:
- `<email>` must look like an email (`*@*.*`) — else exit 2.
- `[acus]`, if given, must be a positive integer — else exit 2. Omit it to use the recommendation.

## `dag boost over` — Boost everyone over budget at once

Goal: do exactly what `dag boost` does, but for *every* user currently over their Local Agent cap — without naming anyone. The over set is discovered live each run, so you never enumerate the heavy users yourself.

Over set = state `OVER` from `dag usage`: a user with a finite effective cap (explicit override, else org default) whose `consumed >= cap` (a `cap == 0` blocked user with `consumed > 0` counts too). Unlimited/None caps are never over.

Flow:
1. Fetch roster, per-user consumption, and live current user limits.
2. Select the over set (`consumed >= effective cap`). If empty, report "no users over budget" and stop.
3. Report the over set first — email, consumed, cap, ratio, over-by — sorted most-over first, with the count.
4. Rank lowest consumers as a single shared Borrow donor pool; track each donor's remaining headroom as it is spent across recipients.
5. Run `lib/boost-plan.jq` per recipient (most-over first), carrying donor `cap_after` forward so the batch stays zero-sum (`Σ caps before == Σ caps after`).
6. Show one combined Boost/Borrow preview. Per-recipient `shortfall > 0` offers the same choices as `boost` (partial, more donors, or pool-headroom overage).
7. On one confirmation covering the whole batch, PATCH every recipient and donor, GET-verify each, update the ledger, print the UI instruction.

```zsh
dag boost over    # boost whoever is over budget right now, each funded zero-sum
dag over          # same thing, shorter
```

Argument rules:
- Takes no positional arguments — `dag boost over alice@corp.com` exits 2. The recipients are whoever is over at run time.

## `dag boost warning` — Boost everyone approaching budget before they go over

Goal: the proactive counterpart of `dag boost over` — run the same batch Boost + Borrow flow for every user the dashboard flags as approaching their Local Agent cap, before anyone tips into `OVER`.

Warning set = the dashboard's `warning` + `critical` badges (`lib/dashboard.jq` `user_status`): a user with a finite non-zero effective cap (explicit override, else org default) and `0.85 <= consumed / cap < 1`. Users already at or past their cap belong to `dag boost over` and are reported separately, never folded into this run. Unlimited/None caps and `cap == 0` users are never in the warning set.

Flow:
1. Fetch roster, per-user consumption, and live current user limits.
2. Select the warning set (`0.85 <= ratio < 1`). If empty, report "no users in the warning band" and stop. Any `OVER` users are listed with a pointer to `dag boost over`.
3. Report the warning set first — email, consumed, cap, ratio, dashboard badge (`critical` ≥ 95%, else `warning`), remaining headroom — sorted highest ratio first, with the count.
4. Rank lowest consumers as a single shared Borrow donor pool; track each donor's remaining headroom as it is spent across recipients.
5. Run `lib/boost-plan.jq` per recipient (highest ratio first), carrying donor `cap_after` forward so the batch stays zero-sum (`Σ caps before == Σ caps after`). A warning-band user whose run-rate projection stays under their current cap is dropped from the plan — the badge alone does not move ACUs.
6. Show one combined Boost/Borrow preview. Per-recipient `shortfall > 0` offers the same choices as `boost` (partial, more donors, or pool-headroom overage).
7. On one confirmation covering the whole batch, PATCH every recipient and donor, GET-verify each, update the ledger, print the UI instruction.

```zsh
dag boost warning    # boost whoever is at 85–100% of cap right now, each funded zero-sum
dag warning          # same thing, shorter
```

Argument rules:
- Takes no positional arguments — `dag boost warning alice@corp.com` exits 2. The recipients are whoever is in the warning band at run time.

## `dag boost critical` — Boost only the red zone about to go over

Goal: the urgent subset of `dag boost warning` — the same batch Boost + Borrow flow, restricted to the dashboard's red `critical` badge (`0.95 <= consumed / cap < 1`), the users who will tip into `OVER` next. Yellow-band users (85–95%) are counted with a pointer to `dag boost warning`; `OVER` users with a pointer to `dag boost over`; neither is folded into this run.

Flow is identical to `boost warning` with the narrower band: report the critical set first (including estimated days until `OVER` when run-rate is known), shared donor pool excluding both warning and critical bands, `lib/boost-plan.jq` per recipient, one zero-sum batch preview, one `CONFIRM DAG WRITE` for the whole batch, PATCH + GET-verify + ledger.

```zsh
dag boost critical    # boost whoever is at 95–100% of cap right now, each funded zero-sum
dag critical          # same thing, shorter
```

Argument rules:
- Takes no positional arguments — `dag boost critical alice@corp.com` exits 2. The recipients are whoever is in the critical band at run time.

## `dag boost all` — One plan for everyone needing attention

Goal: one command that looks at every attention label at once. Bare `dag boost` (and `dag boost all` / `dag boost-all`) discovers the `OVER`, `CRITICAL`, and `WARNING` sets live and prepares a single combined Boost + Borrow plan for all of them: one shared donor pool, one zero-sum batch preview, one `CONFIRM DAG WRITE`.

Recipients are ordered most urgent first — over (most-over first), then critical, then warning (highest ratio first). Recipients whose run-rate projection stays under their current cap are dropped from the plan with a note; a badge alone never moves ACUs. DONOR-suppressed users (see the donor record below) are excluded from every recipient set and listed separately.

```zsh
dag boost            # bare boost = boost all
dag boost all        # same thing, explicit
dag boost-all        # alias
```

Argument rules:
- Takes no positional arguments — `dag boost all alice@corp.com` exits 2. Use `dag boost <email>` for one target.

## `dag boost.org <org_id|org_name>` — Boost all, inside one organization

Goal: the `dag boost all` flow limited to one org. Recipients (`OVER`, `CRITICAL`, `WARNING`) and donors are both drawn only from users billed to that org, so no other org's users are read as candidates or PATCHed.

Flow (playbook `playbooks/boost-org.md`):
1. Resolve the selector via `GET /v3/enterprise/organizations`: exact `org_id` first, else exact case-insensitive `name`. No match or an ambiguous name stops the run and lists every org — never a substring guess.
2. Membership = the user's `billing_org_id` from `GET /v3beta1/enterprise/users/{user_id}/consumption/acu-limits`, else the user's first accessible org (the same attribution the org-gate rebalance uses).
3. Everything else is `boost all`: DONOR suppression (hard rule 13), bands, most-urgent-first ordering, `lib/boost-plan.jq` per recipient with the org-only donor pool, one batch preview, one `CONFIRM DAG WRITE`, PATCH + GET-verify, ledger + donor record.
4. Org gate: donor-funded Boosts net to zero inside the org, so `org_rebalance_jq` needs a move only for the batch's `forecast_funded` ACUs; otherwise the preview states `writes` is empty.

```zsh
dag boost.org "Platform Eng"   # org name (quoted or bare words)
dag boost.org org_abc123       # exact org_id
dag boost org Platform Eng     # alias
dag boost-org "Platform Eng"   # alias
```

Argument rules:
- The org is required — bare `dag boost.org` exits 2. An email or a `--flag` in place of the org exits 2.
- `CHANGE DONORS` on a shortfall stays inside the org; to borrow across orgs, run `dag boost all`.

## Donor record — cycle-scoped Borrow memory + DONOR state

Every Borrow lowers somebody's cap. Without memory, a consistent donor (cap reduced far below what they started with, real usage tiny) eventually trips the dashboard's `warning`/`critical`/`over` labels and gets pointlessly re-boosted every cycle review. The donor record fixes that.

- **File:** `$DAG_STATE_DIR/donors.json` (`donor_record` in every playbook's Run context). JSON, no database.
- **Written by:** every flow that reduces a user cap — `boost`, `boost all`, `boost.org`, `boost over/warning/critical`, targeted `set-limits <email>`, `set-limits-new`, `flat-cap` — right after the confirmed PATCHes and ledger update. Each entry keeps a **sticky `baseline_cap`** (the cap before the first reduction this cycle), latest `cap_after`, `given_total`, and per-reduction history.
- **DONOR state:** a recorded donor whose raw state is `warning`/`critical`/`over` but whose `consumed < 0.85 × baseline_cap` is labeled `donor` (dashboard) / `DONOR` (`dag usage`) instead — the pressure badge is an artifact of the DAG reduction, not real usage. They drop out of the dashboard's warning/critical/over chips and warnings, and out of every `boost over/warning/critical/all` recipient discovery. They remain first-class Borrow donor candidates. Once real usage reaches 85% of the baseline, suppression ends and normal states apply.
- **Billing-cycle wipe:** the record is valid only while its `cycle_start` matches the live cycle's start epoch (cycles run mid-month to mid-month, e.g. the 16th through the 15th). A stale record is ignored everywhere and overwritten on the next donor write; `dag new-cycle` rewrites it empty. No cron needed — the wipe is the cycle comparison.
- A recipient whose boost restores their cap to `baseline_cap` or above gets their donor entry removed — they are made whole.

Policy lives in `playbooks/_common.md` (Donor record section + hard rule 13); consumers are `lib/dashboard.jq` (status `donor`, `raw_status`, `donor` fields per user row), `lib/usage.jq` (`DONOR` state, `n_donor` total), and every boost-family playbook.

## `dag user <email>`

Read-only. Reports:
- current-cycle ACUs from `/v3/enterprise/consumption/daily/users/{user_id}`;
- explicit user override and billing org from `/v3beta1/enterprise/users/{user_id}/consumption/acu-limits`;
- default user limit from `/v3beta1/enterprise/users/consumption/acu-limits`;
- effective per-user Local Agent limit, headroom, % used, trajectory;
- product split, daily trend, team context;
- model/IDE breakdown and activity when the optional Windsurf key exists;
- UI instruction for Enterprise Settings > Consumption.

```zsh
dag user alice@corp.com
```

## `dag align <email>` — ACU routing alignment audit

Read-only. Alias: `dag routing <email>`. Classifies the user's current-cycle model usage (Windsurf per-model breakdown — the Windsurf key is required for a verdict) against the routing deck inlined into the prompt from `DAG_ROUTING_DECK` (default: the daemon's own portable copy at `docs/DEVIN-ROUTING.md`; override in `environment.env` or the shell to track an external deck).

Checks per the deck: model choice per tier (routine/normal/hard), effort level (Medium default; XHigh/Max on frontier Claude = misrouted), avoid-list models (Sonnet 5), legacy models, Fast variants, and whether Fusion (Fable 5.1 + SWE-2 Medium) is the right route for frontier-solo-heavy usage.

Output:
- **Aligned** (misrouted share < 10%, no avoid-list model in top 5): the exact line `No routing alignment needed.` plus a short confirmation. No email.
- **Misrouted**: a ≤ 50-line chat report (model table with deck verdicts, cost-per-task deltas, one primary recommendation) followed by a fenced 10–20 line plain-text email draft — director register, subject `ACU routing alignment — <first name>`, concrete ACU numbers, one ask — ready to paste into Outlook.

A missing/unreadable deck is non-fatal: the prompt flags `routing deck: ABSENT` and the session stops after the usage report.

```zsh
dag align alice@corp.com
dag routing alice@corp.com
dag.align alice@corp.com     # dotted global wrapper (aliases.zsh)
dag.routing alice@corp.com
dag.align --defu alice@corp.com    # every launcher selector works, any position:
dag.align alice@corp.com --cxlh    # --agent x, --claude/--codex/--devin, --co/--cf,
dag.boost --del alice@corp.com 50  # --deo/--def/--des/--del/--det/--dey, --defu, --cx* pins
dag.align.defu alice@corp.com      # pinned variants: dag.align.<v> / dag.routing.<v> /
dag.routing.cxsh alice@corp.com    # dag.org-cap.<v> / dag.flat-cap.<v>
dag.org-cap.cx "Platform Eng" +300 # <v> = claude codex devin cx(=--codex) co cf deo def des
                                   #       del det dey defu cxl* cxs* cxa* (l/m/h/u) cxm
```

## `dag usage`

Local, deterministic, read-only. One table of **every** enterprise user with current-cycle consumed ACUs, effective Local Agent cap, and consumed/cap ratio. No agent launch, no token cost, no writes. All arithmetic lives in `lib/usage.jq`.

Flow:
1. Resolve the `cog_` key.
2. GET current cycle from `/v3/enterprise/consumption/cycles`.
3. GET the default per-user Local Agent cap from `/v3beta1/enterprise/users/consumption/acu-limits` (inherited when a user has no override).
4. GET the roster from `/v3/enterprise/members/users` (cursor pagination via `after`/`end_cursor`).
5. Per user: GET `/v3/enterprise/consumption/daily/users/{user_id}` for cycle consumption and GET `/v3beta1/enterprise/users/{user_id}/consumption/acu-limits` for the explicit override (`user_id` is URL-encoded; a `404` means no override).
6. `lib/usage.jq` resolves each user's effective cap (override → default → none), computes `ratio = consumed/cap`, tags state, and sorts most-pressured first.

Effective cap precedence: explicit per-user override, else default user limit, else none (an override replaces, not adds to, the default). State tags: `OVER` (ratio ≥ 1), `NEAR` (≥ 0.8), `DONOR` (recorded current-cycle donor with `consumed < 0.85 × baseline_cap` — would be OVER/NEAR only because DAG reduced their cap; see the donor record section), `OK`, `UNLIMITED` (no cap → `∞`, sorts last), `BLOCKED` (cap 0, unused).

```zsh
dag usage                 # full table, sorted by consumed/cap ratio desc
dag usage --top 10        # only the 10 most-pressured users
dag usage --json          # structured rows + totals (no table), for piping to jq
```

Columns: `EMAIL  CONSUMED  CAP  USED%  SOURCE  STATE`, then a totals line (`sum_caps`, `OVER/NEAR/UNLIMITED/BLOCKED` counts) and the Enterprise Settings UI instruction. No Windsurf key needed — Devin v3 per-user consumption covers it.

### `dag usage --user-email`

Local, deterministic, read-only. Resolves one email address to a Devin `user_id`, then prints that user's current-cycle ACU total and daily breakdown. Email input is trimmed, lowercased for lookup, and rejected before API calls when it is empty or not email-like.

Flow:
1. Resolve the `cog_` key.
2. GET current cycle and the default per-user Local Agent cap, same as `dag usage`.
3. Resolve the email in this order:
   - exact email query against `/v3/enterprise/members/users`;
   - paginated `/v3/enterprise/members/users` roster scan, filtered client-side by exact email;
   - paginated exact email query against `/v3/enterprise/members/idp-users` for IDP-derived users.
4. Fail closed on no exact match (`exit 1`) or duplicate exact matches (`exit 1`, listing visible `user_id`s).
5. GET `/v3/enterprise/consumption/daily/users/{user_id}` for the current cycle, and GET `/v3beta1/enterprise/users/{user_id}/consumption/acu-limits` for the explicit cap override.
6. Render total ACUs, effective Local Agent cap, and daily rows with product columns (`devin`, `cascade`, `terminal`, `review`) when present in the v3 response.

Date behavior: uses the active billing cycle returned by `/v3/enterprise/consumption/cycles`; there are no custom date flags. Tests pin the clock with `DAG_NOW_EPOCH`.

```zsh
dag usage --user-email alice@corp.com
dag usage --user-email Alice@Corp.com --json
```

Columns: `DATE  ACUS  DEVIN  CASCADE  TERMINAL  REVIEW`, followed by product totals and the Enterprise Settings UI instruction. Permission/auth failures exit `1` and print the HTTP status/body plus a permission hint; tokens are never printed.

### `dag usage --group`

Local, deterministic, read-only. Filters the report to users whose enterprise membership includes an exact IDP group assignment. `--group` prompts for the group name when omitted; group names with spaces can be passed either quoted or as bare words before later flags.

Flow:
1. Resolve the `cog_` key.
2. GET current cycle and the default per-user Local Agent cap, same as `dag usage`.
3. GET `/v3/enterprise/members/idp-users` with cursor pagination, then keep only rows whose `idp_role_assignments[].idp_group_name` exactly matches the requested group.
4. Per matching user: GET current-cycle `/v3/enterprise/consumption/daily/users/{user_id}` and explicit `/v3beta1/enterprise/users/{user_id}/consumption/acu-limits`.
5. Compute effective cap, current-cycle consumed ACUs, cap state, last-3-days ACUs, last-3-days average/day, and last-3-days product mix (`devin`, `cascade`, `terminal`, `review`).
6. Sort the visible table by last-3-days burn, then pressure.

```zsh
dag usage --group                       # prompt: IDP group name
dag usage --group "Platform Eng"        # exact IDP group match
dag usage --group Platform Eng --json   # unquoted multi-word group before later flags
dag usage--group "Platform Eng" --top 5 # compact spelling
```

Columns: `EMAIL  CYCLE  LAST3  3D/DAY  DEVIN  CASCADE  TERMINAL  REVIEW  CAP  USED%  STATE  ROLES`, then group totals and last-3-days product mix. If no users match, the command exits 1 and prints visible IDP group names as guidance.

## `dag status`

Read-only. Reports:
- enterprise ACUs consumed, remaining vs `DAG_MONTHLY_ACU_POOL`, run-rate, projected cycle-end, UNDER/OVER verdict;
- product split;
- org consumption plus Local Agent org limits from `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits`;
- default user Local Agent limit;
- top-10 users and per-model burn when the Windsurf key exists;
- fresh ledger exposure if present;
- UI instruction for Enterprise Settings > Consumption.

```zsh
dag status
dag status --group              # prompt: IDP group name, then launch scoped status playbook
dag status --group "Core Eng"   # scoped exact-IDP-group status
dag status--group Core Eng      # compact spelling
```

`dag status --group` keeps `dag status` agent-driven, but seeds the playbook with the exact IDP group name and a GET-only scope. The agent must resolve membership through `/v3/enterprise/members/idp-users`, then report only those users with current-cycle usage/status and a detailed last-3-days pattern. It does not write.

## `dag sessions` — session logs + prompt traces

Read-only forensic extraction of what the enterprise actually ran. It pulls every Devin Cloud session inside a time window, pulls each session's full chronological prompt trace, writes the raw API responses to disk as a series of files, and then writes one `OVERVIEW.md` executive summary on top of them.

Aliases: `dag session logs`, `dag session-logs`, `dag prompt traces`, `dag prompt-traces` — identical behavior, they only change the `requested shell command` line in the prompt.

```zsh
dag sessions                                        # last 24 hours, all orgs, with traces
dag sessions --hours 72                             # widen the window
dag sessions --days 7 --insights                    # a week, plus Devin's AI session analysis
dag sessions --since 2026-07-01 --until 2026-07-07  # explicit calendar window
dag sessions --since 1784000000                     # explicit epoch, running up to now
dag session logs --org "Platform Eng" --no-traces   # metadata only, one org
dag prompt-traces --user alice@corp.com --out ./audit
```

| Flag | Default | Meaning |
|---|---|---|
| `--hours <n>` | `24` | Window length in hours, 1–8760 |
| `--days <n>` | — | Window length in days, 1–365 (converted to hours) |
| `--since <d>` | — | Window start: `YYYY-MM-DD` (00:00:00 local) or a Unix epoch |
| `--until <d>` | now | Window end: `YYYY-MM-DD` (the **following** local midnight — the API window is half-open, so `--since 07-01 --until 07-07` covers all seven days with the 7th included) or a Unix epoch. Requires `--since` |
| `--org <id\|name>` | all orgs | Scope to one org; names resolve through `/v3/enterprise/organizations` |
| `--user <email>` | all users | Scope to one user; the email resolves through `/v3/enterprise/members/users` |
| `--origin <o>` | all origins | One of `webapp, slack, teams, api, linear, jira, automation, cli, desktop, code_scan, other` |
| `--out <dir>` | `$DAG_STATE_DIR/sessions/<run id>` | Artifact directory |
| `--no-traces` | traces on | Session metadata only; skip the per-session message fetch |
| `--insights` | off | Also read `/v3/enterprise/sessions/insights` for message counts, session size, and Devin's AI analysis |
| `--max-sessions <n>` | unlimited | Keep the highest-ACU `n` sessions; the dropped count is recorded in the manifest **and** the overview |

`--hours`, `--days`, and `--since` are mutually exclusive. The window is resolved to exact epochs by `lib/sessions.zsh` before the agent starts, so the agent never does date arithmetic — it receives `created_after`/`created_before` values and a fixed artifact layout in Run context. `DAG_SESSIONS_NOW` pins "now" for deterministic tests and replays.

### Verified API semantics

These were curl-verified live against the enterprise on 2026-07-28 and drive the playbook's flow:

- `GET /v3/enterprise/sessions` returns **every org in one cursor stream** (`first=N`, opaque URL-encoded `after`, loop while `has_next_page`), newest-first by `created_at`. The per-org endpoint exists but costs N calls for the same data.
- The window filter is `created_after`/`created_before`, Unix epoch seconds, **half-open `[created_after, created_before)`** — lower bound inclusive, upper exclusive. That is why a bare `--until` date resolves to the following midnight.
- `time_after`/`time_before` are **accepted and silently ignored** — HTTP 200 with a byte-identical unfiltered body. The playbook forbids them; sending one would quietly report all of history as if it were the window.
- Window membership is by `created_at` only. A session created before the window but updated inside it is not included; the overview says so and points at `--since`/`--hours`.
- Every other documented filter (`user_ids`, `org_ids`, `origins`, …) is unverified here, and unknown parameters are ignored rather than rejected — so `--org`/`--user`/`--origin` are applied **client-side** on the fetched window. Correctness over one saved round trip.
- Session **detail** (`/v3/organizations/{org_id}/sessions/{session_id}`) returns byte-for-byte the list item — metadata only, no prompts. The playbook does not call it.
- Prompt traces come from `GET /v3/organizations/{org_id}/sessions/{session_id}/messages`, using the raw `session_id` with **no `devin-` prefix**. Events are oldest-first, `total` is always `null` (loop on `has_next_page`, never a count), and cursors must be URL-encoded.
- Session rows carry an opaque `user_id` (containing `|`) and no email, so the roster from `/v3/enterprise/members/users` is what turns the report into "who did what". Unmatched ids are reported under `service_user_id` or the raw id rather than dropped.

### What a prompt trace does *not* contain

The messages endpoint exposes the **visible conversation only** — user prompts and Devin's chat replies. Devin API v3 exposes no tool calls, shell commands, command output, code edits, browser actions, or internal reasoning; the `/events` and `/logs` subresources both return `404`. A coding session that burned thousands of ACUs still exposes only its handful of chat events. `OVERVIEW.md` is required to state this, so nobody mistakes the output for a full execution log. Attachments appear inline inside the message string as `ATTACHMENT:{"url":…,"fileSize":…}`; there is no separate attachment field.

### Artifacts

Everything lands in the output directory under fixed names:

| Path | Content |
|---|---|
| `manifest.json` | Run metadata: window and its basis, filters, endpoints called, page counts, pre/post-filter item counts, per-session trace status, truncation record, error count |
| `sessions.json` | The enterprise-stream session index for the window, session objects verbatim from the API |
| `sessions.ndjson` | The same objects, one per line, for `jq`/`grep` streaming |
| `insights.json` | `/v3/enterprise/sessions/insights` output — only when `--insights` was passed and the call succeeded |
| `traces/<session_id>.json` | Self-contained raw record: `{session_id, org_id, session: <list metadata>, messages: [<verbatim, oldest-first>]}` |
| `traces/<session_id>.md` | Readable transcript of the same trace |
| `users.json` / `organizations.json` | Roster snapshots used for the `user_id` → email and `org_id` → name maps |
| `errors.log` | One line per failed call: timestamp, status, endpoint, exact response body. Empty on a clean run |
| `OVERVIEW.md` | The executive summary, written last |

`OVERVIEW.md` follows a fixed template: executive summary, at-a-glance metrics, **who did what** (per-user table plus a short narrative of each person's actual tasks, drawn from session titles and opening prompts), org breakdown, work themes, notable sessions, prompt-trace observations, risks and anomalies, recommended next `dag` commands, and a coverage/caveats section that states every gap.

### Safety notes

- **API-read-only.** No PATCH/POST/PUT/DELETE against any Devin endpoint. `--insights` reads existing analysis; it never calls `insights/generate`.
- **Raw before summary.** `sessions.json` and every `traces/*.json` are verbatim API output; the overview is derived from them, never the reverse. A failed fetch goes to `errors.log` — it is never filled in with an estimate.
- **No silent truncation.** Any cap, fetch failure, or missing trace appears in both `manifest.json` and the overview's caveats section. So do the two structural limits: the `created_at` window basis and the visible-conversation-only trace depth.
- **The output directory is sensitive.** It contains full prompt text, which can include user-pasted credentials. The playbook `chmod 700`s the directory, flags any session whose trace looks like it holds a secret, and never reproduces the secret in `OVERVIEW.md`.
- Requires the enterprise session-view scope on the `cog_` service user — `ViewOrgSessions` in `dag doctor`, `ViewAccountSessions` in the current API reference — plus `ViewAccountMembership` for the roster map that turns opaque `user_id`s into names. The configured DAG key held both at verification time. A `403` stops the run with the exact response body and the permission to add.

## `dag models [file | names…]`

Read-only model governance. Requires the optional Windsurf key for model-level ACU burn.

```zsh
dag models
dag models claude-sonnet-4-6 swe-1.6
dag models ./allowlist.txt
```

Model enable/disable is still Admin Portal UI work unless Devin ships an API. The playbook re-checks docs before giving final instructions.

## `dag all commands [task…]`

Generic Devin API/DAG command lab. It launches a Claude-agent session with:
- the common `dag` API contract and write-safety rules;
- the complete current DAG playbooks (`set-limits`, `set-limits-new`, `flat-cap`, `boost`, `over`, `warning`, `user`, `status`, `models`);
- startup instructions to fetch `https://docs.devin.ai/llms.txt` before making API claims;
- pinned documentation seeds for ACU limits, API overview/auth/pagination, and UsageConfig;
- a "spin it up" contract for promoting useful ad hoc work into either an exact existing `dag ...` command or a ready-to-implement new command spec.

```zsh
dag all commands
dag all commands "design a weekly session spend audit"
dag all-commands "find the cleanest API path for repository indexing drift"
```

Use it when you are not sure which specialized DAG command exists yet, or when you want to explore a new Devin admin/API workflow before baking it into a dedicated command. It still follows the common hard rules: reads can proceed, but PATCH/POST/DELETE calls require explicit endpoint/target/body confirmation and live verification.

Unlike the specialized API commands, `dag all commands` can start without `DEVIN_COG_KEY`; the prompt marks that state as docs/design mode and tells the agent to ask for key setup before live API calls.

## `dag doctor`

Local deterministic diagnostic. No agent launch.

Required `cog_` probes:
- Consumption Read: `GET /v3/enterprise/consumption/cycles`
- Org Read: `GET /v3/enterprise/organizations`
- ACU Limit Read: `GET /v3beta1/enterprise/users/consumption/acu-limits`
- ACU Limit Write: PATCH nonexistent org ACU-limit resource; `404/422` proves authz, `403` is inconclusive and verified at real write time
- Roster Read: `GET /v3/enterprise/members/users?limit=1`
- IDP Group Read: `GET /v3/enterprise/members/idp-users?first=1`
- Metrics Read: `GET /v3/enterprise/metrics/usage`

Verdicts: `401` = **rejected** (the key itself is invalid or revoked; summary prints the keychain store command), `403` = **missing** (key accepted, permission absent), `429` = rate-limited, `000` = unreachable. A `401` on the ACU Limit Write probe is a rejection, not the `403` inconclusive case.

Optional Windsurf probes:
- Teams Read-only: `POST /api/v1/UserPageAnalytics`
- Analytics Read: one low-cost consumption request unless `DAG_DOCTOR_SKIP_ANALYTICS=1`

```zsh
dag doctor
DAG_DOCTOR_SKIP_ANALYTICS=1 dag doctor
```

## `dag dashboard`

Local snapshot dashboard with explicitly confirmed server-backed budget writes — a React app (`web/dashboard-app/`, Vite + recharts) served from a localhost-only HTTP server. Fetches cycle, enterprise daily consumption, orgs, per-org daily consumption, per-org ACU-limit settings (Local Agent + Devin Cloud cycle caps), enterprise users, each user's current-cycle daily ACUs, the default per-user Local Agent cap, each user's explicit Local Agent override, the cycle's Devin Cloud sessions, the previous cycle's enterprise + per-user usage (cached — a finished cycle is immutable), optionally the per-user billed model/IDE ACU split and messages with the Windsurf key, and one cycle-scoped accepted agent-output report into `data.json`, stages the built app next to it under `$DAG_STATE_DIR/dashboard/latest/` by default, and serves it at `http://127.0.0.1:8642/`. Consumption and legacy gate figures remain snapshot/read-only; unified budget mutations require explicit Save, local write headers, live preflight, and verification. Local-only by design: the server binds `127.0.0.1` and nothing is deployed.

The app navigates through a left sidebar: **Overview** (KPI cards, burn chart, user split, warnings), **Budgets** (live account tree/table/detail, tier and pending-request management, and explicitly confirmed monthly/temporary limit editing), **Organizations** (org table + attribution note), **Users** (user cap table), **Agent output** (tab pages), and **Last month** (previous-cycle comparison). Every page is a hash route, bookmarkable and reload-safe.

```zsh
dag dashboard
dag dashboard --no-open
dag dashboard --out /tmp/dag-dashboard
dag dashboard --json-only
dag dashboard --port 9000
dag dashboard --refresh 30
dag dashboard --refresh 5 --no-open --out /tmp/dag-dashboard
dag dashboard --rebuild
dag budgets
dag budget <budget_id|org_id|exact_name> monthly 1200
dag budget <budget_id|org_id|exact_name> temporary clear
```

The dashboard shows:

- enterprise consumed/remaining/run-rate/projection/verdict cards with cycle progress, plus a capped-user-total card showing the sum of finite effective user caps (the ACUs consumed if capped users all use their full caps);
- interactive daily burn chart (stacked per-product bars, plus a cumulative + forecast view with the pool reference line) and a product-split donut;
- organization table: sortable columns, status filter chips, and **two enforcement meters per org** — Local Agent consumption (`cascade` + `terminal`) against the org's `local_agent.cycle_acu_limit`, and Devin Cloud consumption (`devin`) against `cloud_agent.cycle_acu_limit` (both from `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits`); the row status is the worse of the two meters. The v3 roster's `max_cycle_acu_limit` is the cloud-only cap and is used only as a fallback when the org acu-limits fetch degrades — dividing all-product consumption by it produced false `OVER` badges;
- an attribution-gap note + warning when enterprise burn exceeds the org-attributed sum (users without `billing_org_id`; org caps cannot gate that usage);
- user cap table: free-text search (name/email/org), status and cap-source filter chips, sortable columns, headroom and % of cap, where effective cap is explicit user override if present, otherwise the default per-user Local Agent cap; plus a **Projected** column (linear run-rate projection of cycle-end ACUs: `consumed / elapsed_days × cycle_days`) and a **Forecast** badge vs the allocated cap — `under`, `close` (projected inside the last 15% of the cap, mirroring the 0.85 warning threshold), or `over` (projected past the cap); uncapped users show no forecast, and snapshots generated before the column show `—` until regenerated; the billing-org column shows the org name (linked to its `#/org/<org_id>` page; the raw id sits in the tooltip and is the fallback when the org is missing from the snapshot); each email has an adjacent explicit `Copy` button, and each row has a dedicated `Details` button for opening the drawer;
- top-bar refresh status: a live **`next refresh in 4m 32s`** countdown to the next backend refetch, a **`Refreshing N%`** progress bar (with the current phase, e.g. `user dailies (19/40)`) that replaces the `Refresh now` button while the backend is fetching, immediate `Refreshing…` feedback after manual clicks, and a `data refreshed X ago` resting state with a `Refresh now` button for static snapshots;
- warnings for org cap risk and users already over effective cap, plus an **org-gate overcommit** warning per org: each org row carries `sum_explicit_user_caps` (Σ every member's explicit per-user Local Agent cap) and `user_cap_overcommit` (`sum_explicit_user_caps − local.limit`, `null` when the org has no local cap set); a positive overcommit means members with personal headroom left can still be blocked by the org gate — the intended brake; the warning says boosts move org cap zero-sum and never raise Σ org caps past the pool;
- **per-user detail view**: click a user row's `Details` button to open a drawer with that user's daily ACU line chart over the cycle (with a dashed "cap pace" reference line), a projected-at-cycle-end card (daily run rate + the same under/close/over forecast badge), Devin Cloud session stats (sessions initiated this cycle + their summed ACUs, from `/v3/enterprise/sessions`), the user's product split (devin/cascade/terminal/review), and — when the optional Windsurf service key is configured — the model split and surface split (Devin Desktop / Windsurf / JetBrains / Devin CLI) of their Devin Desktop & Local usage, with billed ACUs and message counts per row. Close with `Esc`, the `✕` button, or a click outside;
- **agent output analytics**: its own sidebar page split into addressable tab pages — `#/output` (Overview: accepted inserted/deleted/net LoC cards, Desktop vs CLI source totals, member-attribution disclosure), `#/output/daily` (daily output), `#/output/splits` (source/model/IDE/OS splits), `#/output/members` (searchable per-member table with accepted inserted/deleted/net lines, total ACUs, Local Agent ACUs, net per Local Agent ACU, combined `CLI / Desktop` source net, and a Details action). The Current cycle / Last month switch applies across output tabs and labels the previous billing-cycle dates. The ratio denominator is Local Agent ACUs (`cascade + terminal`), not total ACUs; missing output, usage, or a non-positive denominator renders `—`. The legacy `#agent-output` anchor still lands on the page. The API is team-scoped; organization and member values are explicitly member-attributed estimates. Unmatched and non-roster contributors remain in the team total and are disclosed separately rather than assigned to an organization;
- **last month page** (`#/last-month`): every roster user's previous-cycle ACU usage (total, Devin Cloud, Local Agent) beside this cycle's consumed and projected ACUs, with a Δ column comparing the run-rate projection against the finished previous cycle (red up / green down), free-text search, and sorting. Header cards show last month's enterprise total vs this cycle so far. The previous cycle is immutable, so the backend fetches it once per cycle roll into `prev-cycle-cache.json` next to `data.json` and reuses the cache on every refresh, refetching only when the cycle rolls or the roster gains users the cache has never seen; a missing previous cycle (first cycle) or a failed fetch renders an explicit state and never breaks the dashboard;
- **output freshness and failure states**: source data freshness from the analytics API is shown separately from local snapshot fetch time. Current and previous output are fetched independently; the finished previous-cycle output is cached in `data.json.previous_output_analytics` by its cycle window and key source, and is invalidated on cycle rollover or key-source change. Missing keys, no data, authentication failures, stale carry-forward snapshots, and old snapshots without output analytics are explicit UI states; unknown output is never shown as zero;
- **per-user output detail**: the user drawer shows current-cycle accepted inserted/deleted/net LoC with source, model, IDE, and OS splits, or the selected previous billing-cycle output with its billing-cycle calendar window and historical total/Local Agent ACUs; a dated lifecycle table compares accepted net, Local Agent ACUs, and net per Local Agent ACU for every date bucket in either series, with `—` for missing/invalid inputs. Current daily usage remains clearly labelled current cycle, and previous daily usage is never substituted from the current cycle;
- **per-org output detail**: the org page shows accepted LoC attributed to its currently billed members plus source, model, IDE, and OS splits, labeled as an estimate rather than organization billing;
- **per-org detail page**: click an org row's `Details` button to open a full page (hash route `#/org/<org_id>`, bookmarkable, survives reload) with both enforcement gates as cards (consumed/cap, meter, projection), the org's daily burn chart (stacked product bars over the cycle), product split, a **Local Agent activity panel** — per-member cascade+terminal ACU bars tagged with each member's top model, with Windsurf message counts, plus the org's full model split (GPT, Claude, and every other model members drive), because Local Agent (Devin Desktop / Windsurf plugins / Devin CLI) has **no session-list API** and would otherwise be invisible next to the cloud session table — a **members table** (every user carrying that `billing_org_id`: consumed, Local Agent ACUs, Cloud ACUs, cloud session count + session ACUs, % of cap, status, and a `Details` button into the per-user drawer), and the org's **Devin Cloud session list** for the cycle — created time, title (with an `open` link to the session), resolved user (member email, service user, or raw id), origin, status, ACUs, and PR count, sortable and text-filterable. Service-user sessions count toward the org's session stats (they burn the org's cloud gate). Snapshots generated before this page existed degrade with a "regenerate with `dag dashboard`" hint.

Dashboard cap statuses follow the same zero-cap contract as `dag usage`: no cap is `uncapped`; a zero cap with zero consumed ACUs is `blocked` and does **not** emit an over-cap warning; a zero cap with any consumed ACUs is `over`; positive caps become `over` when consumed ACUs meet or exceed the cap, with `warning`/`critical` thresholds before that. One override: a user in the current-cycle donor record (`$DAG_STATE_DIR/donors.json`) whose `consumed < 0.85 × baseline_cap` shows `donor` instead of `warning`/`critical`/`over` — their pressure is an artifact of a DAG cap reduction. The row keeps `raw_status` and a `donor` object (baseline, given total), the user drawer shows a donor note, and suppressed donors are excluded from the over-cap warnings list. A record from a previous cycle is ignored (the billing-cycle wipe).

**First run builds the app once** (`npm install && npm run build` in `web/dashboard-app/`; requires Node.js). Later runs reuse the build; `--rebuild` forces a fresh one (run after pulling app changes).

`--refresh <minutes>` accepts `5`, `10`, `15`, or `30`. It keeps the command running and refetches `data.json` on that cadence **in the background**. Both the terminal and the browser get live feedback through a small `status.json` written next to `data.json`:

- **Terminal.** Between refreshes a single self-rewriting line counts down — `⟳ next refresh in 4m 32s · Ctrl-C to stop`. During a refresh it shows phase progress — `⟳ refreshing 47% · user dailies (19/40)` — across the cycle/daily/org/user fetches, so the long first fetch (before the browser even opens) is no longer a silent wait. Each completed refresh then prints a ruled block that repeats the links, so a dashboard left running for a day never buries them under scrollback:

  ```
  ────────────────────────────────────────────────────────────────
  ✓ refreshed at 15:12:30  ·  Sun 2026-08-02  ·  refresh #7
    dashboard  http://127.0.0.1:8642/  ·  ⌘-click to open
    data       /Users/you/.local/state/devin-acu-governor/dashboard/latest/data.json
    next       in 10m  ·  ~15:22:30
  ────────────────────────────────────────────────────────────────
  ```

  The same history is appended to `refresh.log` next to `data.json` (one `<ISO timestamp>  refresh #N  <url>  <data path>` line per refresh, trimmed to the last 1000 lines once it passes 2000), so the URL survives the terminal. The `next` line is omitted for static/manual refreshes, and the very first block — written before the port is bound — has no `dashboard` line; the `Dashboard serving:` header prints immediately after it. The trailing `·  ⌘-click to open` marker is deliberate: it keeps the URL off the end of the line, where terminals that re-join hard-wrapped URLs would splice the next line's `data` label onto a ⌘-click (`http://…/data` → 404).
- **Browser.** The app polls `status.json` every second and turns `next_refresh_epoch` into the same `next refresh in …` countdown. Clicking `Refresh now` sends a same-origin, header-gated POST to a localhost-only `__dag_refresh_now` endpoint, which interrupts the backend countdown and queues an immediate refetch; the app hides the button and shows `Refreshing…` until `status.json` catches up. When the backend starts fetching, the button is replaced by a `Refreshing N%` progress bar (with the current phase); when the new snapshot lands, the app pulls the fresh `data.json` (detected via a changed `generated_at`) and returns to `data refreshed X ago` — no page reloads.

`Refresh now` works with or without `--refresh`: in refresh mode it breaks the countdown and starts the next backend fetch early; in static mode it asks the still-running dashboard process to fetch a fresh snapshot on demand. If the app is served by an older/static file server without the endpoint, it falls back to re-pulling the latest written `data.json`. Stop with `Ctrl-C`; the server is killed with the command (also on TERM/HUP).

Port: default `8642`; pin with `--port <n>` or `DAG_DASHBOARD_PORT`. If the default port is busy, a free one is picked automatically (warned on stderr).

Generated files in the output dir: `data.json` (the snapshot), `status.json` (the live refresh/countdown channel), `refresh.log` (one line per completed refresh, bounded), `prev-cycle-cache.json` (the immutable previous-cycle usage, reused across refreshes), plus the staged app build (`index.html`, `assets/`). Manual refresh uses a local signal file beside those artifacts; consumption reads remain snapshot/read-only while explicitly confirmed unified budget writes use the local server's protected proxy. `--json-only` writes `data.json` + `status.json` — no build, no server, no browser.

**Transient-failure resilience.** Every GET retries gateway/overload classes — HTTP `429`, `502`, `503`, `504` (e.g. a `504 Gateway Time-out` with an HTML body), and curl transport errors — with bounded linear backoff (`DAG_FETCH_RETRIES`, default 3; `DAG_FETCH_RETRY_SLEEP` seconds × attempt, default 2). If the two per-user ACU-limit endpoints still fail transiently after retries, the dashboard **degrades instead of aborting**: a failed per-user override falls back to the default cap (`cap_source: default`), and a failed default-cap endpoint leaves uncapped users marked `uncapped`. Each degradation prints a warning to stderr. Hard errors (`4xx`/`500`) and any other endpoint remain fatal and quote the exact response body — a single flaky user-limit call no longer takes down the whole dashboard.

**Detail-view enrichments degrade, never abort.** The two data sources that exist only for the per-user detail drawer are treated as optional:

- *Devin Cloud sessions* (`/v3/enterprise/sessions`, needs **ViewOrgSessions**): any failure — including a key without the permission — marks `sessions_info.available: false`; user rows carry `sessions: null` and the drawer shows `—`.
- *Previous-cycle usage* (the Last Month page): any failure degrades to `prev_cycle.available: false` with reason `fetch_failed` (retried on the next refresh) and `no_previous_cycle` when the API reports no earlier cycle; the rest of the dashboard is unaffected.
- *Agent output analytics* (`GET https://server.codeium.com/api/v2alpha/analytics/output?metric=loc_inserted,loc_deleted&…`, with **Use Local Analytics API** or **Analytics Read**): the dashboard prefers the Windsurf service key and falls back to the Devin `cog_` key. It makes one cycle-scoped query with `granularity=daily`, `group_by=user,source,model_uid,ide,os`, `page_size=10000`, follows cursor pages without extra quota usage, and caches successful current output sections for `DAG_OUTPUT_ANALYTICS_TTL_MINUTES` (default 60). It separately fetches the finished previous billing-cycle window using the previous cycle's start date and the UTC calendar date of `previous.before − 86400`; because billing resets may occur away from midnight UTC, this daily-granularity API window is a calendar approximation of the epoch boundary and excludes the next cycle's calendar date. Rows are stored in `data.json.previous_output_analytics`; matching previous windows are reused indefinitely because the cycle is immutable. A failed refetch carries forward only a complete prior snapshot from the same cycle and key source as `stale: true`; partial pages are never cached, and previous-output failures degrade independently of current output. The API is rate-limited to **10 initial requests/hour/team**.
- Cache reuse is skipped when the key source changes between Windsurf and cog. The snapshot stores only the source label and authenticated team metadata, never a key or key identifier; rotated keys within the same source cannot be distinguished without another authenticated service query.
- *Windsurf model/IDE analytics* (`GET https://server.codeium.com/api/v2alpha/analytics/consumption?…&group_by=user,model_uid,ide`, needs the optional Windsurf service key with **Analytics Read**): without the key the drawer simply omits the model split (`model_analytics.reason: no_windsurf_key`). The endpoint is rate-limited to **10 requests/hour/team**, so the dashboard fetches it at most once per `DAG_MODEL_ANALYTICS_TTL_MINUTES` (default 20) and otherwise reuses the section from the previous `data.json`. If a refetch is refused (e.g. the rate limit), the previous snapshot is carried forward and flagged `stale: true` in the UI; with no previous snapshot it degrades to `available: false`. Billed ACUs and message counts remain independent from accepted output LoC.

## One-time setup — keys

### Required: Devin API v3 service-user key (`cog_…`)

1. Open `app.devin.ai > Settings > Service users`.
2. Create an enterprise-scoped service user with:
   - **ViewAccountConsumption** — read ACU-limit settings;
   - **ManageBilling** — update/delete ACU-limit settings;
   - **ViewOrgSessions** — consumption/session context;
   - **ViewAccountMetrics** — metrics probe;
   - **ViewAccountMembership** — enterprise/IDP membership for `usage`, `usage --user-email`, `usage --group`, and `status --group`.
3. Store the key:

```zsh
security add-generic-password -s devin-cog-key -a "$USER" -w 'cog_…'
```

Fallback: `export DEVIN_COG_KEY=cog_…`. Keychain wins when both exist.

### Migrating keys to another Mac

`dag setup-extract` prints pasteable zsh commands that set both DAG keychain items on a target machine. It intentionally prints live secrets to stdout; run only in a trusted terminal and paste directly into the other Mac.

```zsh
dag setup-extract
```

Output shape:

```zsh
security add-generic-password -U -s devin-cog-key -a "$USER" -w '...'
security add-generic-password -U -s devin-service-key -a "$USER" -w '...'
# Verify after installing dag on target: dag doctor
```

If either source key is missing, the command exits non-zero and prints no setup commands.

### Optional: Windsurf service key

Used for per-model/IDE breakdown and roster activity.

```zsh
security add-generic-password -s devin-service-key -a "$USER" -w '<paste-key>'
```

Fallback: `export DEVIN_SERVICE_KEY=<key>`.

Keys are exported only into child commands/sessions — never printed, logged, or embedded in prompts. Dashboard stores the Authorization header in a 0600 temp file to keep the key out of process args.

## Configuration

`environment.env` holds defaults; shell environment variables override per run.

| Variable | Default | Meaning |
|---|---:|---|
| `DAG_MONTHLY_ACU_POOL` | `24000` | Monthly ACU pool to distribute |
| `DAG_LAUNCHER` | `clscb` | Default agent launcher for playbook commands when no selector is given |
| `DAG_LAUNCHER_CLAUDE` | `clscb` | Launcher used by `--agent claude` |
| `DAG_LAUNCHER_CODEX` | `cxscb` | Launcher used by `--agent codex` |
| `DAG_LAUNCHER_DEVIN` | `devin --permission-mode dangerous` | Launcher used by `--agent devin` (dag appends `--` before the prompt for devin-family launchers) |
| `DAG_LAUNCHER_CO` | `co` | Claude Opus profile launcher used by `--co` |
| `DAG_LAUNCHER_CF` | `cf` | Claude Fable profile launcher used by `--cf` |
| `DAG_LAUNCHER_DEO` | `deo` | Devin Opus profile launcher used by `--deo` |
| `DAG_LAUNCHER_DEF` | `def` | Devin Fable profile launcher used by `--def` |
| `DAG_LAUNCHER_DES` | `des` | Devin GPT-5.6 Sol profile launcher used by `--des` |
| `DAG_LAUNCHER_DEL` | `del` | Devin GPT-5.6 Luna profile launcher used by `--del` |
| `DAG_LAUNCHER_DET` | `det` | Devin GPT-5.6 Terra profile launcher used by `--det` |
| `DAG_LAUNCHER_DEY` | `dey` | Default-model Devin profile launcher used by `--dey` |
| `DAG_LAUNCHER_DEFU` | `DEFU_YOLO=1 defu` | Cheapest-enabled-Fusion Devin launcher used by `--defu`; DAG appends `--` before its assembled prompt |
| `DAG_LAUNCHER_CX<PIN>` | same-named Profiles function | Codex pin launcher for `--cx<pin>`, e.g. `DAG_LAUNCHER_CXSH` for `--cxsh` (default `cxsh`) |
| `DAG_LAUNCHER_CXM` | `CXM --` | Interactive Codex model picker used by `--cxm`; the prompt follows its `--` |
| `DAG_PRINT_LAUNCHER` | unset | For agent commands, print the resolved launcher and exit |
| `DAG_COG_KEYCHAIN_SERVICE` | `devin-cog-key` | Keychain item for Devin `cog_` key |
| `DAG_KEYCHAIN_SERVICE` | `devin-service-key` | Keychain item for optional Windsurf key |
| `DAG_STATE_DIR` | `~/.local/state/devin-acu-governor` | Ledger (`allocations.json`), donor record (`donors.json`), dashboard state directory |
| `DAG_ROUTING_DECK` | `<daemon>/docs/DEVIN-ROUTING.md` | Routing policy file inlined into `dag align` prompts (portable repo copy; sync it when the source deck in the github-productivity-experiment project changes); missing file = non-fatal, prompt flags it ABSENT |
| `DAG_PRINT_PROMPT` | unset | For agent commands, print prompt and exit; useful for verifying included playbooks, run context, and global instructions |
| `DAG_DOCTOR_SKIP_ANALYTICS` | unset | Skip Windsurf analytics probe |
| `DAG_NOW_EPOCH` | unset | Pin dashboard "now" for deterministic tests |
| `DAG_SESSIONS_NOW` | unset | Pin `dag sessions` "now" epoch for deterministic tests and replayed runs |
| `DAG_API_BASE_V3` | `https://api.devin.ai` | Devin v3/v3beta1 base URL |
| `DAG_API_BASE` | `https://server.codeium.com` | Windsurf base URL |
| `DAG_FETCH_RETRIES` | `3` | Dashboard: retries for transient fetch failures (429/502/503/504, transport) |
| `DAG_FETCH_RETRY_SLEEP` | `2` | Dashboard: backoff seconds × attempt between transient retries |
| `DAG_DASHBOARD_PORT` | unset | Dashboard: pin the local server port (same as `--port`) |
| `DAG_DASHBOARD_DEFAULT_PORT` | `8642` | Dashboard: port tried when none is pinned |
| `DAG_DASHBOARD_APP_DIR` | `web/dashboard-app` | Dashboard: React app source/build directory |
| `DAG_DASHBOARD_NPM` | `npm` | Dashboard: npm command for the one-time app build |
| `DAG_DASHBOARD_PYTHON` | `python3` | Dashboard: python used for the localhost static server |
| `DAG_DASHBOARD_REFRESH_SECONDS` | unset | Dashboard test hook: override the `--refresh` cadence in seconds |
| `DAG_DASHBOARD_LOOP_REFRESHES` | unset | Dashboard test hook: stop after N refresh-loop iterations |
| `DAG_MODEL_ANALYTICS_TTL_MINUTES` | `20` | Dashboard: minimum minutes between Windsurf model-analytics refetches (endpoint allows 10 req/hr/team) |
| `DAG_OUTPUT_ANALYTICS_TTL_MINUTES` | `60` | Dashboard: minimum minutes between agent-output analytics refetches (initial endpoint query allows 10 req/hr/team) |
| `DAG_WINDSURF_API_BASE` | `https://server.codeium.com` | Dashboard: agent-output analytics base URL |

## Safety model

- Agent writes require explicit confirmation.
- Local global command is explicit and verifies immediately.
- Reads gate writes: any failed read stops writes and quotes exact response body.
- Every write is verified with a GET of the same ACU-limit resource.
- Math lives in jq, not agent mental arithmetic.
- Direct cap headroom policy in every flow: default plans pass `max_headroom: 250` to the jq programs; 250–500 only on explicit in-session user request; above 500 never — the jq built-in 500 default is the backstop clamp, and raising it means changing repository policy, not a session instruction.
- Writes require an in-session message containing the exact string `CONFIRM DAG WRITE` after the preview (extra text or `%cdw`/`%cd` expander residue alongside it is fine); shell commands, scope confirmations, and requested increments are planning input only.
- `playbooks/_common.md` carries a DAG execution contract: the assembled prompt is the complete DAG policy for the session, conflicting saved memories/global instructions are ignored, and dag sessions never modify, commit, or push repository files. The one carve-out is report artifacts: a playbook that names a Run-context output directory (currently only `sessions`) may write its report files there without a `CONFIRM DAG WRITE` token, because those are local read-only reporting artifacts rather than API or ledger state.
- `dag sessions` is API-read-only and writes only into its own output directory; that directory holds verbatim prompt text and is `chmod 700`ed, with suspected credentials flagged by session id and never reproduced in the overview.
- Windsurf consumption calls are rate-limit aware.
- Every confirmed cap reduction is recorded in the cycle-scoped donor record (hard rule 13); DONOR-state users (reduced cap, low real usage) are never re-boosted by band discovery and never shown as warning/critical/over.
- Keys never appear in prompts, stdout, generated dashboard files, or ledgers.

## Future parity hardening (untested)

For the strongest Claude/Codex startup parity, the engines could run in customization-minimal modes — `claude --bare` / `--safe-mode`, `codex exec --ignore-user-config` — with all needed runtime configuration injected explicitly via the dag prompt. Untested against the real `clscb`/`cxscb` wrappers' auth/permission behavior; inspect the wrappers before enabling.

## API surface touched

Full consumer-facing reference — endpoints, auth scopes, response shapes, verified-live pitfalls, and the metrics DAG derives — lives in [`docs/DEVIN-API.md`](docs/DEVIN-API.md). Update that file in the same commit whenever a new endpoint is consumed or a verified-live behavior changes. A shareable export is committed as [`docs/DEVIN-API.pdf`](docs/DEVIN-API.pdf); regenerate it after edits with headless Chrome (`--headless --no-pdf-header-footer --print-to-pdf`) from an HTML rendering of the Markdown.

| Endpoint | Method | Used by |
|---|---|---|
| `/v3/enterprise/consumption/cycles` | GET | all agent commands, dashboard, usage, doctor |
| `/v3/enterprise/consumption/daily` | GET | set-limits, status, user context, dashboard |
| `/v3/enterprise/consumption/daily/organizations/{org_id}` | GET | status, dashboard |
| `/v3/enterprise/consumption/daily/users/{user_id}` | GET | set-limits fallback, boost fallback, user, dashboard, usage |
| `/v3/enterprise/members/users` | GET | set-limits, boost, user, dashboard, usage, doctor |
| `/v3/enterprise/members/idp-users` | GET | usage `--user-email` fallback, usage `--group`, status `--group`, doctor |
| `/v3/enterprise/organizations` | GET | status, global command, dashboard, doctor |
| `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits` | GET/PATCH | global command, status, optional org guardrails |
| `/v3beta1/enterprise/users/{user_id}/consumption/acu-limits` | GET/PATCH | set-limits, boost, user, dashboard, usage |
| `/v3beta1/enterprise/users/consumption/acu-limits` | GET | status, user, dashboard, usage, doctor |
| `/v3beta1/enterprise/usage-policies/budgets` | GET | budget, dashboard Budgets tab |
| `/v3beta1/enterprise/usage-policies/budgets/{budget_id}` | PATCH | budget, dashboard budget edits |
| `/v3beta1/enterprise/usage-policies/budgets/{budget_id}/tiers` | GET/POST | dashboard tier panels + tier creation |
| `/v3beta1/enterprise/usage-policies/tiers/{tier_id}` | GET/PATCH | dashboard tier updates + verification |
| `/v3beta1/enterprise/usage-policies/budgets/{budget_id}/requests` | GET | dashboard pending-request panel |
| `/v3beta1/enterprise/usage-policies/requests/{request_id}` | GET | dashboard request decisions (pre-write re-read + verify) |
| `/v3beta1/enterprise/usage-policies/requests/{request_id}/approve` or `/deny` | POST | dashboard request decisions |
| `/v3/enterprise/metrics/usage` | GET | doctor |
| `/v3/enterprise/sessions` | GET | sessions (all-org stream, `created_after`/`created_before` window), dashboard (per-user Devin Cloud session stats; degrades if unavailable) |
| `/v3/organizations/{org_id}/sessions/{session_id}/messages` | GET | sessions (prompt traces; raw `session_id`, oldest-first, `total` always null) |
| `/v3/enterprise/sessions/insights` | GET | sessions `--insights` (message counts, session size, AI analysis; documented, not live-verified) |
| `/api/v2alpha/analytics/consumption` | GET | set-limits, boost, user, status, models, dashboard (per-user model/IDE split; TTL-cached) |
| `/api/v2alpha/analytics/output` | GET | dashboard (cycle-scoped accepted inserted/deleted LoC; cursor-paginated and TTL-cached) |
| `/api/v1/UserPageAnalytics` | POST | user, doctor |
| `https://docs.devin.ai/llms.txt` | GET | all commands, models doc re-check |
| `https://docs.devin.ai/admin/billing/acu-limits` | GET | all commands seed, common contract source |
| `https://docs.devin.ai/desktop/accounts/api-reference/usage-config#overview` | GET | all commands seed |

## Files

| Path | Responsibility |
|---|---|
| `bin/dag` | Dispatch, arg validation, env load, prompt assembly, local command dispatch |
| `lib/key-resolve.zsh` | Keychain/env key resolution |
| `lib/local-agent-limits.zsh` | Local `dag set limit global` implementation + live GET verification |
| `lib/doctor.zsh` | Local capability probe |
| `lib/dashboard.zsh` / `lib/dashboard.jq` | Dashboard data fetch + forecast and output-attribution math, one-time app build, localhost server |
| `lib/usage.zsh` / `lib/usage.jq` | Local `dag usage` per-user consumed-vs-cap fetch + ratio table math |
| `lib/sessions.zsh` | `dag sessions` flag parsing, time-window resolution, artifact-path planning, Run-context lines (no API calls, no writes) |
| `web/dashboard-app/` | React dashboard app (Vite + recharts); `dist/` and `node_modules/` are gitignored, built on first `dag dashboard` run |
| `lib/compute-caps.jq` | Per-user cap proration, preserving `user_id` |
| `lib/flat-cap.jq` | Flat per-user cap plan for `dag flat-cap` (consumption floor, hard-rule-11 clamp, per-org deltas) |
| `lib/boost-plan.jq` | Boost + Borrow zero-sum plan |
| `lib/boost-check.jq` | Pool-headroom check for overage path |
| `lib/borrow-caps.jq` | Zero-sum cap-seeding for `set-limits-new` and targeted `set-limits <email>` (uncapped users funded by Borrowing from lowest consumers) |
| `docs/DEVIN-API.md` | Consumer-facing Devin API reference: endpoints, scopes, shapes, verified-live pitfalls, derived metrics (kept current with every new endpoint) |
| `docs/DEVIN-API.pdf` | Shareable PDF export of `DEVIN-API.md`; regenerate on doc changes |
| `playbooks/_common.md` | API contract, safety rules, UI instructions |
| `playbooks/{set-limits,set-limits-new,flat-cap,org-cap,new-cycle,boost,boost-all,boost-org,over,warning,critical,user,status,sessions,models,all-commands}.md` | Agent command flows |
| `test/` | zsh tests + fixtures |

## Exit codes

| Code | Meaning |
|---:|---|
| `0` | Success/help/print-prompt/local read success |
| `1` | Missing key or read/write/verification failure |
| `2` | Usage error |
| `3` | `dag doctor`: required capability missing/uncertain |
| `127` | global wrapper cannot find daemon entrypoint |

## Verification

```zsh
zsh claude/devin-acu-governor/test/run.zsh
zsh -n claude/devin-acu-governor/bin/dag
zsh -n claude/devin-acu-governor/lib/*.zsh
DAG_PRINT_LAUNCHER=1 DEVIN_COG_KEY=x dag --co status
DAG_PRINT_LAUNCHER=1 DEVIN_COG_KEY=x dag --def status
DAG_PRINT_LAUNCHER=1 DEVIN_COG_KEY=x dag --des status
DAG_PRINT_LAUNCHER=1 DEVIN_COG_KEY=x dag --del boost over
DAG_PRINT_LAUNCHER=1 DEVIN_COG_KEY=x dag --det boost over
DAG_PRINT_LAUNCHER=1 DEVIN_COG_KEY=x dag --dey set-limits-new
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag set-limits
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag set-limits alice@corp.com
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag new-cycle
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag sessions                # default 24h window
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag sessions --hours 72
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag prompt traces --insights
DAG_SESSIONS_NOW=1785000000 DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag sessions   # pinned, reproducible epochs
DEVIN_COG_KEY=x dag set limit global 2400 org-xyz789   # live command; use only with real intent
```

Test coverage spans key resolution, setup-extract command generation, cap math (including per-user `projected` cycle-end forecast and its "exceeds proposed cap" warning), Boost/Borrow math (including the consumed+500 headroom clamp with and without an explicit increment, donor `run_rate` projected floors, `min_donor_headroom`/`min_donor_cap_after` backstops, `require_forecast` donor exclusion, forecast-headroom funding and its non-zero-sum accounting, and projected-surplus donor ranking), zero-sum cap-seeding math (`set-limits-new` and targeted `set-limits <email>` prompt/validation, including forecast-headroom funding), CLI prompt assembly (`new-cycle` guard/ledger context and no-arg validation included), all-commands docs/playbook seeding, no-key docs/design mode, global org Local Agent limit write+verify and org-ceiling refusal, zero-sum org-gate rebalance math (`org-rebalance.jq`), doctor v3beta1 + IDP membership probes and 401-rejected vs 403-missing verdicts, dashboard artifact/error/read-only behavior including transient-504 retry-recovery, graceful per-user/default ACU-limit degradation, and the org-gate overcommit warning (`sum_explicit_user_caps`/`user_cap_overcommit`), `dag usage` ratio/group/user-email math + pagination + URL-encoding + read-only/key-leak guards, `dag sessions` dispatch across all four aliases, window resolution (default 24h, `--hours`/`--days`/epoch/date forms, half-open `--until` boundary, mutual-exclusion and range validation), filter/option flag validation, artifact-path planning, key-leak and launcher-selection guards, prompt assembly of the output-file contract, executive-summary template, and the live-verified API semantics (half-open `created_at` window, banned `time_after`/`time_before`, client-side filtering, visible-conversation-only trace depth). Dashboard-server verification: `python3 -m unittest discover -s claude/devin-acu-governor/test -p 'test_dashboard_server.py'`; dashboard UI verification: `pnpm --dir claude/devin-acu-governor/web/dashboard-app exec vitest run`.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `dag: no Devin API v3 service-user key` | Store `cog_…` in Keychain or `DEVIN_COG_KEY`. |
| Every doctor probe `rejected (401 — key invalid or revoked)` | Stored `cog_` key is stale or revoked (common on a second Mac after a key rotation). Store the current key under `devin-cog-key`; `dag setup-extract` on a working Mac prints the command. |
| `ACU Limit Read missing` in doctor | Key lacks `ViewAccountConsumption`. |
| `ACU Limit Write missing` or real PATCH 403 | Key lacks `ManageBilling`, wrong key family, or wrong org scope. |
| `IDP Group Read missing` in doctor | Key lacks `ViewAccountMembership`; `dag usage --user-email` IDP fallback, `dag usage --group`, and `dag status --group` need it. |
| Only one org should change | Pass `org_id` or exact org name; omitting selector intentionally updates all orgs. |
| Verification mismatch after PATCH | The API did not persist the requested limit; output quotes the GET body. Do not assume success. |
| Agent output analytics 429 | The output endpoint allows 10 initial requests/hr/team. The dashboard reuses a same-cycle snapshot within `DAG_OUTPUT_ANALYTICS_TTL_MINUTES`; retry later or inspect the stale/unavailable state. |
| `dashboard: GET … [504] transient; retry` | Devin edge returned a gateway timeout; the fetch auto-retries. Persistent on a per-user ACU-limit endpoint degrades to the default cap (warns on stderr) rather than aborting. Raise `DAG_FETCH_RETRIES` if your gateway is slow. |
| Dashboard exits on `504`/`502`/`503` for cycles/daily/orgs | Those reads are required; transient retries are exhausted. Re-run, or raise `DAG_FETCH_RETRIES`/`DAG_FETCH_RETRY_SLEEP`. |
