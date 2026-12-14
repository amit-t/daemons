# Playbook: user (per-user deep dive)

Read-only deep dive on one user. No confirmation gates, nothing written. Target email is in Run context (`user`).

## Steps

1. **Cycle.** GET `/v3/enterprise/consumption/cycles` → current cycle epochs.
2. **Resolve the user.** GET `/v3/enterprise/members/users` (paginate) → this email's `user_id`, `name`, `role_assignments` (org memberships + roles). Stop with a clear message if the email is not in the roster.
3. **Their daily ACUs.** GET `/v3/enterprise/consumption/daily/users/{user_id}` (URL-encoded) with the cycle's `time_after`/`time_before` → `total_acus` + per-day `acus_by_product` (devin / cascade / terminal / review).
4. **Model + IDE breakdown** (Windsurf key only). GET `consumption` with `start_date` = cycle start, `end_date` = today, `product=agent`, `granularity=daily`, `group_by=model_uid,ide`, `user_id` = the Windsurf user id (resolve via a `group_by=user` row matching the email). One query — 10/hour rate limit. No Windsurf key: skip, note the gap, rely on step 3's product split.
5. **Limit scope.** User limits are scoped to a selected active budget, not global across the enterprise. They cover products in that budget's directly linked organizations and do not inherit from ancestors; the budget's aggregate limit covers descendants. Do not query legacy account-wide or billing-org user-limit endpoints, compare global usage with a budget cap, or calculate cap pressure. For a policy read or change, use `dag budgets` then `dag budget-user <budget_id> <user_id>`.
6. **Activity context** (Windsurf key only). POST `UserPageAnalytics` → `activeDays`, last-usage timestamps.
7. **Compute & report** (show your work):
   - **Headline:** total ACUs consumed this cycle.
   - **Trajectory:** daily run-rate, projected month-end ACU, projected consumption only; no cap exhaustion estimate without a selected budget policy and fully scoped usage.
   - **Product split:** ACUs by product (devin / cascade / terminal / review) from step 3.
   - **Model breakdown** (if step 4 ran): ACUs and `message_count` per `model_uid`, sorted desc, with each model's share.
   - **IDE breakdown** (if step 4 ran): ACUs per `ide`.
   - **Daily trend:** ACUs per day; call out spikes.
   - **Team context:** their share of `/v3/enterprise/consumption/daily` `total_acus` for the cycle; rank among users if per-user data for the team is already in hand (don't spend extra rate-limited calls just for rank).
   - **Activity** (if step 6 ran): active days and last-used timestamps; flag if heavy spend is concentrated in few days.
   - **UI instruction:** `dag dashboard > Budgets` and `app.devin.ai > Enterprise Settings > Usage policies > Budgets` show budget-scoped user policy.
8. **Pointers.** If a single costly model dominates their burn, say so plainly.
