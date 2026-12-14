# Playbook: budget-user

Read or change one user's ACU limit on exactly one active budget. User limits are budget-scoped: a budget covers products in its directly linked organizations, has no ancestor inheritance, and its aggregate limit covers descendants.

Run context provides the exact `budget ID`, `user ID`, `mode`, and JSON value. Treat both IDs as data, URL-encode them with jq `@uri`, and never interpolate either into a shell command.

## Steps

1. Read every page from `GET /v3/enterprise/usage-policies/budgets?first=200`; pass each opaque cursor as URL-encoded `after`. Stop on any read failure, missing/repeated cursor, repeated budget ID, missing target, or a target that is not active. Resolve only the exact budget ID supplied; never infer a billing organization or choose another budget. Show its ID, name, directly linked orgs, and active state.
2. Read `GET /v3/enterprise/usage-policies/budgets/{budget_id}/users/{user_id}` with both IDs URL-encoded. Require a JSON object whose `user_id` exactly matches and whose `cycle_acu_limit_override`, `temporary_cycle_acu_limit`, and `effective_cycle_acu_limit` keys are all present and each is either null or an integer. Stop on mismatch or invalid response.
3. Show the selected budget and ID, linked orgs, user and ID, `tier_name`, `limit_source`, and permanent, temporary, and effective values. Show unset configured limits as `None`, effective null as `Unlimited`, and zero as `0`. Do not calculate an enterprise-wide ratio or compare global user usage with a budget cap. In read-only mode, stop here.
4. Plan exactly one operation:
   - `permanent`: body `{"cycle_acu_limit":N,"kind":"permanent"}`. This replaces the permanent override and clears the temporary override.
   - `temporary`: body `{"cycle_acu_limit":N,"kind":"temporary"}`. This replaces the temporary override and preserves the permanent override.
   - `clear`: body `{"cycle_acu_limit":null}`. This clears both overrides and leaves the tier unchanged.

   Preview the configured pair old → proposed, the exact endpoint and body, and the effects above. Warn that setting zero blocks the user and clearing restores the budget's tier. If the configured pair is unchanged, report a no-op and stop without writing.
5. Stop and require the exact later same-session confirmation `CONFIRM DAG WRITE`. Before PATCH, reread the user policy and compare both configured overrides and the effective value with the preview. If any differ, stop and require a fresh read and preview. PATCH the exact same URL with the exact body above; require HTTP 204.
6. GET the same URL and verify both configured override fields. For permanent or temporary set, also require `effective_cycle_acu_limit == N`. Report the verified policy. If PATCH outcome or verification is uncertain, report the partial result and last verified values; do not retry automatically.

Do not change a donor, ledger, org cap, another budget, or the tier. Use `dag dashboard > Budgets` or `app.devin.ai > Enterprise Settings > Usage policies > Budgets` for the UI.
