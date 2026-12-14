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
dag --cxsh status                  # launcher selection still works for active commands
dag --deo status
dag --def status
dag --des status
dag --del budget-user budget-123 'auth0|alice' temporary 250
dag --det status
dag --defu status
```

Budget-user policies use the documented stable v3 contract; the legacy org gates remain separate.

## Budget-scoped user limits (December 10, 2026 migration)

On December 10, 2026, Cognition moved Vontier user limits to per-budget enforcement. Cognition said it would copy the existing settings unless an admin configured budget-level policies first ([migration details](https://devin.ai/blog/hierarchical-budgets)). Admins can review policies at `app.devin.ai > Enterprise Settings > Usage policies > Budgets`. `dag` does not bulk reallocate or reenforce legacy account caps. User policies belong to one active budget and apply only to ACUs from that budget's directly linked organizations; they do not inherit from parent budgets. A budget's aggregate limit still covers descendant usage.

- Find an exact user ID: `dag usage --user-email <email> --json`.
- Inspect budgets: `dag budgets` or `dag dashboard` → Budgets.
- Read or edit one policy: `dag budget-user <budget_id> <user_id> [permanent <acus>|temporary <acus>|clear]`.
- A default tier is configured on that budget. `permanent` clears a temporary override; `temporary` preserves permanent; `clear` clears both and leaves the tier unchanged. Zero intentionally blocks. Every write previews and requires `CONFIRM DAG WRITE`.
- Stable API: GET/PATCH `/v3/enterprise/usage-policies/budgets/{budget_id}/users/{user_id}`. PATCH body is `{"cycle_acu_limit":N,"kind":"permanent|temporary"}` or `{"cycle_acu_limit":null}`. Policy changes require `ManageAcuLimits` or delegated budget access. `dag usage --budget <budget_id>` also requires `ViewOrgConsumption` on each direct org.
- The old per-user v3beta1 endpoint described only its billing-org budget; the old account default is no longer enforced. Never use either or compare enterprise-wide user usage with a budget cap.

Global/group `dag usage` reports enterprise consumption only (`usage_scope: "enterprise"`) and omits retired cap fields. Budget detail reports `usage_scope: "budget"` with policy and direct-org consumption only. Dashboard snapshots use `user_limit_scope: "budget"`, null cap pressure/totals, and read live policies on demand. Restart old dashboard processes with `dag dashboard --rebuild`.

Separate legacy org-only operations (`dag set limit global`, `dag org-cap`, `dag slg`, `dag set-limits-global`) remain independent. A 409 on legacy org-limit GET means unavailable, not uncapped. Tests use isolated mocks; no live Devin calls. Read-only smoke check: `dag usage --user-email <email> --json`, then `dag budgets`.

## Commands

| Command | Purpose |
|---|---|
| `dag budgets` | Read-only budget tree |
| `dag budget-user <budget_id> <user_id> [permanent|temporary|clear]` | Read or update one user's policy on one budget |
| `dag budget <budget_id|org_id|exact_name> <monthly|temporary> <acus|clear>` | Edit a unified budget after preview and confirmation |
| `dag usage [--json] [--top <n>]` | Enterprise consumption only |
| `dag usage --user-email <email> [--json]` | Resolve user ID and show enterprise consumption |
| `dag usage --user-email <email> --budget <budget_id> [--json]` | Scoped policy and direct-org usage |
| `dag usage --group [name] [--json]` | IDP-group consumption and recent pattern |
| `dag status`, `dag dashboard`, `dag doctor` | Read-only status, local dashboard, permission checks |
| `dag org-cap`, `dag slg`, `dag set limit global` | Separate legacy org-only operations |

Account-wide user allocation routes (`set-limits`, `flat-cap`, `new-cycle`, `boost`, `over`, `warning`, `critical`) are retired and stop before agent, key, or network launch.

## Unified budgets

The beta budget API requires an enterprise service-user key with `ManageAcuLimits` or delegated budget access:

- `GET /v3beta1/enterprise/usage-policies/budgets?first=200&after=<end_cursor>` lists all pages using the official `first`/`after` cursor contract.
- `PATCH /v3beta1/enterprise/usage-policies/budgets/{budget_id}` accepts only the changed `cycle_acu_limit` and/or `temporary_cycle_acu_limit` field.
- `GET /v3beta1/enterprise/usage-policies/budgets/{budget_id}/tiers` and `/requests?status=pending` populate read-only detail panels when supported.
- Tier management uses only `POST /v3beta1/enterprise/usage-policies/budgets/{budget_id}/tiers`, `GET/PATCH /v3beta1/enterprise/usage-policies/tiers/{tier_id}`.
- Request management uses only `GET /v3beta1/enterprise/usage-policies/requests/{request_id}` and `POST .../approve` or `POST .../deny`; request IDs are positive integers.

Budget parents enforce actual usage. Child allocation totals may exceed a parent; the dashboard and `dag budget` show the warning but do not impose a zero-sum refusal. `dag dashboard` keeps legacy org Local Agent/Cloud gate totals separate from unified budget allocations; use unified budget actions when the beta feature is enabled. Legacy gate commands remain the compatibility path when it is unavailable.



## Org ceiling — zero-sum org gates

This section describes the separate legacy org gate only. It is not a unified budget ceiling; budget allocations are hierarchical. The former enterprise ACU-limit path was unavailable. This guidance applies only to independent legacy org-gate operations.

- Σ per-org `total_acus` equals the enterprise `total_acus` exactly. For the 2026-08-16 → 09-16 cycle both are 21,833.45: Vontier 7,478 + ICS 11,391 + Passport 1,358 + i360 1,185 + iNFX 359 + Hub Core 45 + Orpak 16.
- `/v3beta1/enterprise/consumption/acu-limits` returns 404, so no enterprise-level cap exists.

So the real ceiling is Σ of **every** org's gates. If one org has a 20,000 cap and the others together have 24,000, the org layer allows 44,000, not 24,000. The retired 2026-09-10 rule set Vontier to Σ of the other orgs (23,998), which made the live local ceiling 47,996.

Policy (hard rules 15–16 in `playbooks/_common.md`):

| Layer | Rule |
|---|---|
| Org caps | Σ local + cloud over every org stays `<= DAG_MONTHLY_ACU_POOL` (24,000). |
| Org rebalance | `lib/org-rebalance.jq` moves legacy org caps from donor orgs with projected-safe surplus. It does not manage user policy. |
| Unfunded room | Stays blocked at the org gate. That is the brake. |
| `dag set limit global` | Refuses growth past the ceiling (exit 3). Shrinking writes are always allowed. |
| Explicit single-org change | `dag org-cap` — zero-sum by default; pool-headroom growth only via its explicit keyword choice, ceiling-clamped. |
| Repair | `dag slg` replans every org (Vontier included) so Σ fits under the pool. |

## `dag set-limits-global` — Legacy org-only seeding for uncapped orgs

Goal: a legacy org-only allocator for currently uncapped org gates. Billing orgs with **no explicit org-level Local Agent cap** get one, computed from live current-cycle consumption and funded zero-sum by Borrowing headroom from orgs that already have explicit caps (run-rate-protected floors, no donor org cut below projected end-of-cycle consumption + buffer). Σ explicit org caps stays unchanged. Distinct from `dag set limit global <acus>`, which writes one explicit number deterministically with no planning.

Flow: org roster (`/v3/enterprise/organizations`) → per-org consumption + run-rate → classify capped vs uncapped via `/v3beta1/enterprise/organizations/{org_id}/consumption/acu-limits` (every org, Vontier included — no hierarchy) → scope confirmation → `lib/borrow-caps.jq` plan (org rows mapped into the program's row shape) → zero-sum preview incl. org **cloud-gate reset to 0** rows and Σ org caps vs the `DAG_MONTHLY_ACU_POOL` ceiling → `CONFIRM DAG WRITE` → PATCH + live-GET verify each org → org-level ledger entries. If no capped donor orgs exist, the preview offers a pool-prorate fallback instead (consumption-proportional from `DAG_MONTHLY_ACU_POOL` minus Σ org cloud caps) under the same write gate. No user limits are read or changed.

```zsh
dag set-limits-global     # canonical
dag set limits global     # same thing
dag set-limits global     # same thing
```

Argument rules:
- Takes no positional arguments — the caps are computed, not passed. `dag set limits global 3000` exits 2 and points at `dag set limit global <acus>`.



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
3. Preview: `cap_before → cap_after` per org, sums vs pool, warnings for orgs projected to hit their new gate before cycle end. Then stop.
4. After `CONFIRM DAG WRITE`: PATCH each changed org (`local_agent` key only — cloud caps untouched; cuts before raises), live-GET verify each, update the ledger's `orgs` entries, report.

```zsh
dag slg                        # recommend + set all org caps (after CONFIRM DAG WRITE)
dag set-limit-global-plan      # alias
```

Takes no arguments — `dag slg 3000` exits 2 and points at `dag set limit global <acus>` for explicit numbers.



## `dag user <email>`

Read-only consumption deep dive for one email. It reports product/day usage and optional model/IDE/activity data; it does not read legacy user limits or estimate budget cap pressure. Use `dag budgets` then `dag budget-user <budget_id> <user_id>` for policy.


Read-only. Reports:
- current-cycle ACUs from `/v3/enterprise/consumption/daily/users/{user_id}`;


- product split, daily trend, team context;
- model/IDE breakdown and activity when the optional Windsurf key exists;
- UI instruction for `dag dashboard > Budgets` and `app.devin.ai > Enterprise Settings > Usage policies > Budgets`.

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
dag.budget-user --del budget-123 'auth0|alice' temporary 250
dag.align.defu alice@corp.com      # pinned variants: dag.align.<v> / dag.routing.<v> /
dag.routing.cxsh alice@corp.com    # routing deck audit
dag.org-cap.cx "Platform Eng" +300 # <v> = claude codex devin cx(=--codex) co cf deo def des
                                   #       del det dey defu cxl* cxs* cxa* (l/m/h/u) cxm
```

## `dag usage`

Local, deterministic, read-only consumption analytics. Global and group reports never infer user caps. Default mode sorts by consumed ACUs; group mode retains recent three-day ACUs, product mix, and role detail.

```zsh
dag usage --json
dag usage --user-email alice@corp.com --json
dag usage --user-email alice@corp.com --budget budget-123 --json
```

Email resolution uses exact enterprise roster lookup, roster scan, then IDP fallback. Budget mode paginates active budgets, requires exactly one selected ID, reads that user's policy, then aggregates daily ACUs from only the selected budget's direct `org_ids`. No descendants, guessed billing org, enterprise-wide user consumption, or legacy default is used. Required direct-org reads fail closed without publishing partial JSON.

JSON markers: `usage_scope: "enterprise"` for global/group/user-email reports and `usage_scope: "budget"` for scoped detail. Legacy cap, ratio, donor, and pressure fields are removed.

s AI session analysis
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
- current DAG playbooks (`budget-user`, `budget`, `user`, `status`, `sessions`, `models`, `all-commands`);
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

Required `cog_` probes (writes are not probed):
- Consumption Read: `GET /v3/enterprise/consumption/cycles`
- Org Read: `GET /v3/enterprise/organizations`
- Budget Policy Read: `GET /v3/enterprise/usage-policies/budgets?first=1`
- Roster Read: `GET /v3/enterprise/members/users?limit=1`
- IDP Group Read: `GET /v3/enterprise/members/idp-users?first=1`
- Metrics Read: `GET /v3/enterprise/metrics/usage`

Verdicts: `401` = **rejected** (the key itself is invalid or revoked; summary prints the keychain store command), `403` = **missing** (key accepted, permission absent), `429` = rate-limited, `000` = unreachable. Doctor checks budget-policy read access only; it never probes a write.

Optional Windsurf probes:
- Teams Read-only: `POST /api/v1/UserPageAnalytics`
- Analytics Read: one low-cost consumption request unless `DAG_DOCTOR_SKIP_ANALYTICS=1`

```zsh
dag doctor
DAG_DOCTOR_SKIP_ANALYTICS=1 dag doctor
```

## `dag dashboard`

Local snapshot dashboard with confirmed budget and budget-user policy actions through a localhost-only proxy. Collection retains consumption/org enrichments but does not fetch account-wide user limits or donor records; user policies load on demand in Budgets. Use `dag dashboard --rebuild` after app source changes.

The app navigates through **Overview**, **Budgets**, **Organizations**, **Users**, **Agent output**, and **Last month**. Budget mode keeps spend analytics but hides legacy user-cap totals, filters, headroom, status, and forecast. User policy controls are under the selected active budget.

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

- enterprise consumption cards and burn chart; no capped-user total in budget mode;
- interactive daily burn chart (stacked per-product bars, plus a cumulative + forecast view with the pool reference line) and a product-split donut;
- organization table: sortable columns, status filter chips, and legacy org gate meters; an org-limit `409` is unavailable rather than uncapped;
- an org-total comparison warning when enterprise burn differs from the organization totals; budget mode says only that ACUs are not present in organization totals and does not infer why;
- user table: consumption, affiliation, optional independent projection, and details; budget mode omits cap, headroom, status, source, percentage, filters, and cap forecast;
- top-bar refresh status: a live **`next refresh in 4m 32s`** countdown to the next backend refetch, a **`Refreshing N%`** progress bar (with the current phase, e.g. `user dailies (19/40)`) that replaces the `Refresh now` button while the backend is fetching, immediate `Refreshing…` feedback after manual clicks, and a `data refreshed X ago` resting state with a `Refresh now` button for static snapshots;
- org-only warnings and org-gate metrics remain legacy; no user-cap warning or cross-budget overcommit inference;
- **per-user detail view**: click a user row's `Details` button to open a drawer with that user's daily ACU line chart over the cycle, an independent projected-consumption card, Devin Cloud session stats (sessions initiated this cycle + their summed ACUs, from `/v3/enterprise/sessions`), the user's product split (devin/cascade/terminal/review), and — when the optional Windsurf service key is configured — the model split and surface split (Devin Desktop / Windsurf / JetBrains / Devin CLI) of their Devin Desktop & Local usage, with billed ACUs and message counts per row. Close with `Esc`, the `✕` button, or a click outside;
- **agent output analytics**: its own sidebar page split into addressable tab pages — `#/output` (Overview: accepted inserted/deleted/net LoC cards, Desktop vs CLI source totals, member-attribution disclosure), `#/output/daily` (daily output), `#/output/splits` (source/model/IDE/OS splits), `#/output/members` (searchable per-member table with accepted inserted/deleted/net lines, total ACUs, Local Agent ACUs, net per Local Agent ACU, combined `CLI / Desktop` source net, and a Details action). The Current cycle / Last month switch applies across output tabs and labels the previous billing-cycle dates. The ratio denominator is Local Agent ACUs (`cascade + terminal`), not total ACUs; missing output, usage, or a non-positive denominator renders `—`. The legacy `#agent-output` anchor still lands on the page. The API is team-scoped; organization and member values are explicitly member-attributed estimates. Unmatched and non-roster contributors remain in the team total and are disclosed separately rather than assigned to an organization;
- **last month page** (`#/last-month`): every roster user's previous-cycle ACU usage (total, Devin Cloud, Local Agent) beside this cycle's consumed and projected ACUs, with a Δ column comparing the run-rate projection against the finished previous cycle (red up / green down), free-text search, and sorting. Header cards show last month's enterprise total vs this cycle so far. The previous cycle is immutable, so the backend fetches it once per cycle roll into `prev-cycle-cache.json` next to `data.json` and reuses the cache on every refresh, refetching only when the cycle rolls or the roster gains users the cache has never seen; a missing previous cycle (first cycle) or a failed fetch renders an explicit state and never breaks the dashboard;
- **output freshness and failure states**: source data freshness from the analytics API is shown separately from local snapshot fetch time. Current and previous output are fetched independently; the finished previous-cycle output is cached in `data.json.previous_output_analytics` by its cycle window and key source, and is invalidated on cycle rollover or key-source change. Missing keys, no data, authentication failures, stale carry-forward snapshots, and old snapshots without output analytics are explicit UI states; unknown output is never shown as zero;
- **per-user output detail**: the user drawer shows current-cycle accepted inserted/deleted/net LoC with source, model, IDE, and OS splits, or the selected previous billing-cycle output with its billing-cycle calendar window and historical total/Local Agent ACUs; a dated lifecycle table compares accepted net, Local Agent ACUs, and net per Local Agent ACU for every date bucket in either series, with `—` for missing/invalid inputs. Current daily usage remains clearly labelled current cycle, and previous daily usage is never substituted from the current cycle;
- **per-org output detail**: the org page shows accepted LoC attributed to its currently billed members plus source, model, IDE, and OS splits, labeled as an estimate rather than organization billing;
- **per-org detail page**: click an org row's `Details` button to open a full page (hash route `#/org/<org_id>`, bookmarkable, survives reload) with legacy org gate cards, the org's daily burn chart (stacked product bars over the cycle), product split, a **Local Agent activity panel** — per-member cascade+terminal ACU bars tagged with each member's top model, with Windsurf message counts, plus the org's full model split (GPT, Claude, and every other model members drive), because Local Agent (Devin Desktop / Windsurf plugins / Devin CLI) has **no session-list API** and would otherwise be invisible next to the cloud session table — a **members table** showing consumption and unambiguous org affiliation (not budget scope), plus a `Details` button into the per-user drawer, and the org's **Devin Cloud session list** for the cycle — created time, title (with an `open` link to the session), resolved user (member email, service user, or raw id), origin, status, ACUs, and PR count, sortable and text-filterable. Service-user sessions count toward the org's session stats (they burn the org's cloud gate). Snapshots generated before this page existed degrade with a "regenerate with `dag dashboard`" hint.

In budget mode, user cap fields and totals are null rather than uncapped; user pressure warnings are suppressed. A legacy org-limit 409 is represented as unavailable and does not fall back to deprecated roster caps.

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

**Transient-failure resilience.** GETs retry gateway/overload classes with bounded backoff. Legacy org-limit HTTP 409 is marked unavailable without roster-cap fallback. Other hard read failures remain fatal and quote the exact response body.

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
   - **ViewAccountConsumption** — read enterprise consumption;
   - **ManageAcuLimits** or delegated budget access — read and manage budget user policies;
   - **ViewOrgConsumption** on direct budget organizations — read scoped user consumption;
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
| `DAG_STATE_DIR` | `~/.local/state/devin-acu-governor` | Dashboard state directory; legacy donor/ledger files are not user-policy inputs |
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
- User-policy changes are scoped to one active budget and require live preflight, exact confirmation, and verification.
- Keys never appear in prompts, stdout, generated dashboard files, or ledgers.

## Future parity hardening (untested)

For the strongest Claude/Codex startup parity, the engines could run in customization-minimal modes — `claude --bare` / `--safe-mode`, `codex exec --ignore-user-config` — with all needed runtime configuration injected explicitly via the dag prompt. Untested against the real `clscb`/`cxscb` wrappers' auth/permission behavior; inspect the wrappers before enabling.

## API surface touched

The endpoint and permission reference is [`docs/DEVIN-API.md`](docs/DEVIN-API.md). Active user policy calls use stable `/v3/enterprise/usage-policies/budgets/{budget_id}/users/{user_id}` GET/PATCH and direct-org daily consumption. Legacy org-only reads/writes remain separate. The tracked PDF was regenerated on 2026-12-14 from this Markdown with Python-Markdown 3.7 (tables and fenced code) and headless Chrome using an isolated temporary profile; no repository dependency was added.

Update the API guide whenever an endpoint or verified behavior changes.

## Files

| Path | Responsibility |
|---|---|
| `bin/dag` | Dispatch, arg validation, env load, prompt assembly, local command dispatch |
| `lib/key-resolve.zsh` | Keychain/env key resolution |
| `lib/local-agent-limits.zsh` | Local `dag set limit global` implementation + live GET verification |
| `lib/doctor.zsh` | Local capability probe |
| `lib/dashboard.zsh` / `lib/dashboard.jq` | Dashboard data fetch + forecast and output-attribution math, one-time app build, localhost server |
| `lib/usage.zsh` / `lib/usage.jq` | Enterprise consumption and direct-org budget-scoped user analytics |
| `lib/sessions.zsh` | `dag sessions` flag parsing, time-window resolution, artifact-path planning, Run-context lines (no API calls, no writes) |
| `web/dashboard-app/` | React dashboard app (Vite + recharts); `dist/` and `node_modules/` are gitignored, built on first `dag dashboard` run |
| `lib/compute-caps.jq` | Retired user-allocation math retained for historical reference; not used by active routes |




| `docs/DEVIN-API.md` | Consumer-facing Devin API reference: endpoints, scopes, shapes, verified-live pitfalls, derived metrics (kept current with every new endpoint) |
| `docs/DEVIN-API.pdf` | Shareable export of `DEVIN-API.md`; update only with a reproducible local renderer |
| `playbooks/_common.md` | API contract, safety rules, UI instructions |
| `playbooks/{budget-user,budget,user,status,sessions,models,all-commands}.md` | Active agent command flows |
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
DAG_PRINT_LAUNCHER=1 DEVIN_COG_KEY=x dag --del status
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag budget-user budget-123 'auth0|alice'
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag sessions                # default 24h window
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag sessions --hours 72
DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag prompt traces --insights
DAG_SESSIONS_NOW=1785000000 DAG_PRINT_PROMPT=1 DEVIN_COG_KEY=x dag sessions   # pinned, reproducible epochs
dag usage --user-email alice@corp.com --json  # read-only smoke check; no policy write
```

Test coverage includes budget-user CLI validation, direct-org usage aggregation and failure atomicity, collector no-legacy-call behavior, budget-mode null-cap snapshots, 409 org-limit unavailable state, budget-policy read permissions, and React budget-mode visibility.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `dag: no Devin API v3 service-user key` | Store `cog_…` in Keychain or `DEVIN_COG_KEY`. |
| Every doctor probe `rejected (401 — key invalid or revoked)` | Stored `cog_` key is stale or revoked (common on a second Mac after a key rotation). Store the current key under `devin-cog-key`; `dag setup-extract` on a working Mac prints the command. |
| `Budget Policy Read missing` in doctor | Key lacks `ManageAcuLimits` or delegated budget access. |
| A budget-policy write is rejected | Confirm `ManageAcuLimits` or delegated access on that budget; doctor does not probe writes. |
| `IDP Group Read missing` in doctor | Key lacks `ViewAccountMembership`; `dag usage --user-email` IDP fallback, `dag usage --group`, and `dag status --group` need it. |
| Only one org should change | Pass `org_id` or exact org name; omitting selector intentionally updates all orgs. |
| Verification mismatch after PATCH | The API did not persist the requested limit; output quotes the GET body. Do not assume success. |
| Agent output analytics 429 | The output endpoint allows 10 initial requests/hr/team. The dashboard reuses a same-cycle snapshot within `DAG_OUTPUT_ANALYTICS_TTL_MINUTES`; retry later or inspect the stale/unavailable state. |
| Legacy org-limit GET returns `409` | The org has no available legacy org gate; the dashboard marks it unavailable and does not fall back to roster caps. |
| Dashboard exits on `504`/`502`/`503` for required cycle, consumption, or roster reads | Those reads are required; transient retries are exhausted. Re-run, or raise `DAG_FETCH_RETRIES`/`DAG_FETCH_RETRY_SLEEP`. |
