. as $input
| ([.users[] | .consumed] | add // 0) as $total
| ([.users[] | .last3_acus // 0] | add // 0) as $last3
| (.users | map({
    email: (.email // ""),
    user_id: .user_id,
    name: (.name // ""),
    consumed: .consumed,
    idp_orgs: (.idp_orgs // []),
    idp_roles: (.idp_roles // []),
    last3_acus: (.last3_acus // null),
    last3_avg_per_day: (.last3_avg_per_day // null),
    last3_by_product: (.last3_by_product // null)
  })) as $rows
| {
    usage_scope: "enterprise",
    generated_at: .generated_at,
    pool: .pool,
    cycle: .cycle,
    group: (.group // null),
    totals: {
      users: ($rows | length),
      total_consumed: $total,
      last3_acus: (if .group_mode then $last3 else null end),
      last3_by_product: (if .group_mode then
        (reduce $input.users[] as $u
          ({devin:0,cascade:0,terminal:0,review:0};
           .devin += ($u.last3_by_product.devin // 0)
           | .cascade += ($u.last3_by_product.cascade // 0)
           | .terminal += ($u.last3_by_product.terminal // 0)
           | .review += ($u.last3_by_product.review // 0)))
        else null end)
    },
    rows: (
      if .group_mode
      then ($rows | sort_by(.last3_acus // 0, .consumed, .email) | reverse)
      else ($rows | sort_by(-.consumed, .email))
      end)
  }
