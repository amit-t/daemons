import type { OrgRow } from './types'

export interface OrgCapTotals {
  // Σ over every org of (local gate limit + cloud gate limit); a null gate adds 0.
  limit_total: number
  capped_orgs: number
  uncapped_orgs: number
  unavailable_orgs: number
  // Σ org caps vs the ceiling (the monthly pool): null when no ceiling given.
  ceiling: number | null
  // True only when the known subtotal alone exceeds the ceiling.
  over_ceiling: boolean
  // ceiling - known limit_total; null if any org meter is unavailable.
  ceiling_headroom: number | null
}

// Org-level gate totals, computed client-side from org rows so older snapshots
// still render. Unavailable meters are excluded from the known sum and make
// ceiling headroom unknown; complete legacy gate totals remain comparable to
// the monthly pool.
export function orgCapTotals(orgs: OrgRow[], ceiling?: number | null): OrgCapTotals {
  let limitTotal = 0
  let capped = 0
  let unavailable = 0
  for (const o of orgs) {
    if (o.local.status === 'unavailable' || o.cloud.status === 'unavailable') {
      unavailable += 1
      continue
    }
    const hasCap = o.local.limit != null || o.cloud.limit != null
    if (hasCap) capped += 1
    limitTotal += (o.local.limit ?? 0) + (o.cloud.limit ?? 0)
  }
  const total = Math.round(limitTotal * 100) / 100
  const hasCeiling = ceiling != null && ceiling > 0
  return {
    limit_total: total,
    capped_orgs: capped,
    uncapped_orgs: orgs.length - capped - unavailable,
    unavailable_orgs: unavailable,
    ceiling: hasCeiling ? ceiling : null,
    over_ceiling: hasCeiling ? total > ceiling : false,
    ceiling_headroom: hasCeiling && unavailable === 0 ? Math.round((ceiling - total) * 100) / 100 : null,
  }
}
