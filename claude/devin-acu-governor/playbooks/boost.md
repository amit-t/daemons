# Retired: boost

Account-wide Local Agent user allocation is retired. Do not use the former planner or write path. Find a user ID with `dag usage --user-email <email> --json`, choose an active budget with `dag budgets`, then use `dag budget-user <budget_id> <user_id>`. Budget-wide defaults belong to that budget's default tier.
