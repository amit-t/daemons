// Shape of data.json as produced by lib/dashboard.jq.

// cloud_off: the org's cloud gate is deliberately zeroed (policy default —
// only `dag set limit global cloud` raises it) with no cloud burn; neutral,
// never drives the row badge.
export type OrgStatus =
  | 'ok'
  | 'warning'
  | 'critical'
  | 'forecast_over'
  | 'over'
  | 'blocked'
  | 'uncapped'
  | 'cloud_off'
  | 'unavailable'
export type UserStatus = 'ok' | 'warning' | 'critical' | 'over' | 'blocked' | 'uncapped' | 'donor'
// Cycle-end run-rate forecast vs the allocated cap. null = uncapped.
export type UserForecast = 'under' | 'close' | 'over'
export type CapSource = 'explicit' | 'default' | 'uncapped'

export interface CycleInfo {
  after: number
  before: number
  start_date: string
  end_date: string
  cycle_days: number
  elapsed_days: number
  left_days: number
}

export interface EnterpriseInfo {
  consumed: number
  remaining: number
  daily_run_rate: number
  projected_cycle_total: number
  projected_over_under: number
  verdict: 'OVER' | 'UNDER'
}

export interface ProductSplit {
  product: string
  acus: number
}

export interface CapTotals {
  effective_user_cycle_acu_limit: number
  capped_users: number
  uncapped_users: number
  zero_cap_users: number
}

export interface DailyPoint {
  date: string
  epoch: number
  acus: number
  devin: number
  cascade: number
  terminal: number
  review: number
}

// One enforcement gate (Local Agent or Devin Cloud): its own consumption,
// enforced cycle cap, and status. Orgs carry two — the gates are independent.
export interface OrgMeter {
  consumed: number
  limit: number | null
  daily_run_rate: number
  projected: number
  pct_limit: number | null
  status: OrgStatus
}

export interface OrgProducts {
  devin: number
  cascade: number
  terminal: number
  review: number
}

export interface OutputTotals {
  loc_inserted: number
  loc_deleted: number
  net: number
}

export interface OutputDaily {
  date: string
  loc_inserted: number
  loc_deleted: number
  net: number
}

export interface OutputDimension extends OutputTotals {
  source?: string
  model_uid?: string
  ide?: string
  os?: string
}

export interface UserOutput extends OutputTotals {
  has_rows: boolean
  daily: OutputDaily[]
  source_split: OutputDimension[]
  model_split: OutputDimension[]
  ide_split: OutputDimension[]
  os_split: OutputDimension[]
}

export interface OutputMember {
  user_id: string
  email: string
  name: string
  billing_org_id: string | null
  output?: UserOutput | null
}

export interface OutputContributor {
  user_id: string | null
  user_email?: string
  email: string
  name: string
  billing_org_id: string | null
  output: UserOutput
}

export interface OutputAttribution {
  matched: OutputTotals
  unassigned: OutputTotals
  matched_contributors: number
  unmatched_contributors: number
}

export interface OutputAnalyticsInfo {
  available: boolean
  stale: boolean
  state: 'fresh' | 'no_data' | 'stale' | 'unavailable'
  reason: string | null
  fetched_at: string | null
  fetched_at_epoch: number | null
  data_freshness: string | null
  data_freshness_epoch: number | null
  start_date: string | null
  requested_start_date?: string | null
  end_date: string | null
  range_clamped?: boolean
  team_id: string | null
  group_id: string | null
  key_source: string | null
  rows: Array<{
    timestamp: string | null
    user_id: string | null
    user_email: string
    source: string
    model_uid: string
    ide: string
    os: string
    ide_version: string | null
    loc_inserted: number
    loc_deleted: number
    matched_user_id: string | null
    matched_org_id: string | null
    match_method: 'user_id' | 'email' | null
  }>
  totals: OutputTotals | null
  daily: OutputDaily[]
  source_split: OutputDimension[]
  model_split: OutputDimension[]
  ide_split: OutputDimension[]
  os_split: OutputDimension[]
  members: OutputMember[]
  contributors: Array<OutputMember | OutputContributor>
  attribution: OutputAttribution | null
}

export interface OrgRow {
  org_id: string
  name: string
  consumed: number
  daily_run_rate: number
  projected: number
  max_session_acu_limit: number | null
  products: OrgProducts
  local: OrgMeter
  cloud: OrgMeter
  status: OrgStatus
  output?: UserOutput | null
  // Optional: absent in data.json snapshots generated before the org detail
  // page existed — the page degrades to a "regenerate" hint.
  daily?: DailyPoint[]
  sessions?: UserSessions | null
}

export interface AttributionInfo {
  org_attributed: number
  unattributed: number
  pct_unattributed: number | null
}

export interface UserProductTotals {
  devin: number
  cascade: number
  terminal: number
  review: number
}

export interface UserSessions {
  count: number
  acus: number
}

export interface ModelUsage {
  model: string
  acus: number
  messages: number
}

export interface IdeUsage {
  ide: string
  acus: number
  messages: number
}

// Cycle-scoped donor record (lib/dashboard.jq joins DAG_STATE_DIR/donors.json):
// present when DAG Borrows reduced this user's cap in the current cycle.
// suppressed=true means the row's status was rewritten to 'donor' because
// consumed < 0.85 × baseline_cap — the pressure badge was a reduction artifact.
export interface UserDonorInfo {
  baseline_cap: number | null
  given_total: number
  last_given_at: string | null
  suppressed: boolean
}

export interface UserRow {
  user_id: string
  email: string
  name: string
  consumed: number
  explicit_cycle_acu_limit: number | null
  default_cycle_acu_limit: number | null
  effective_cycle_acu_limit: number | null
  cap_source: CapSource | null
  billing_org_id: string | null
  headroom: number | null
  pct_limit: number | null
  // Optional: absent in data.json snapshots generated before the forecast
  // column — the UI renders '—' until the snapshot is regenerated.
  daily_run_rate?: number
  projected?: number
  forecast?: UserForecast | null
  status: UserStatus | null
  // Optional: absent in data.json snapshots generated before the donor record.
  raw_status?: UserStatus | null
  donor?: UserDonorInfo | null
  daily: DailyPoint[]
  product_totals: UserProductTotals
  sessions: UserSessions | null
  models: ModelUsage[]
  ides: IdeUsage[]
  output?: UserOutput | null
}

export interface SessionsInfo {
  available: boolean
  count: number
  acus: number
}

// One Devin Cloud session row (trimmed by lib/dashboard.jq from
// /v3/enterprise/sessions). created_at/updated_at arrive as a Unix epoch on
// the verified deployment but an ISO string is tolerated.
export interface CloudSession {
  session_id: string
  url: string | null
  title: string | null
  status: string | null
  status_detail: string | null
  user_id: string | null
  service_user_id: string | null
  org_id: string | null
  created_at: number | string | null
  updated_at: number | string | null
  acus_consumed: number
  origin: string | null
  category: string | null
  subcategory: string | null
  is_archived: boolean
  playbook_id: string | null
  tags: string[]
  pull_requests: unknown[]
}

export interface CloudSessionsInfo {
  available: boolean
  items: CloudSession[]
}

export interface ModelAnalyticsInfo {
  available: boolean
  stale: boolean
  reason: string | null
  fetched_at: string | null
  fetched_at_epoch: number | null
  start_date: string | null
  end_date: string | null
}

// Previous billing cycle ("Last Month" page). Backend fetches it once per
// cycle roll and caches it next to data.json — a finished cycle is immutable.
export interface PrevCycleUser {
  user_id: string
  consumed: number
  products: UserProductTotals
  daily?: DailyPoint[] | null
}

export interface PrevCycleCycle {
  after: number
  before: number
  start_date: string
  end_date: string
  cycle_days: number
}

export interface PrevCycleInfo {
  available: boolean
  reason: string | null
  fetched_at?: string | null
  cycle: PrevCycleCycle | null
  enterprise: { consumed: number; daily: DailyPoint[] } | null
  users: PrevCycleUser[]
}

export interface RefreshInfo {
  enabled: boolean
  interval_minutes: number | null
  interval_ms: number | null
}

export type BudgetStatus = 'active' | 'inactive' | string

export interface Budget {
  budget_id: string
  name: string
  parent_budget_id: string | null
  org_ids: string[]
  status: BudgetStatus
  cycle_acu_limit: number | null
  temporary_cycle_acu_limit: number | null
}

export interface BudgetDetail {
  tiers: Array<Record<string, unknown>>
  requests: Array<Record<string, unknown>>
  availability: { tiers?: boolean; requests?: boolean }
  tiers_error?: string
  requests_error?: string
}

// status.json — the live refresh channel written by lib/dashboard.zsh next to
// data.json. Polled ~1s by the app to drive the countdown + progress bar.
export interface RefreshStatusFile {
  state: 'counting_down' | 'refreshing' | 'static'
  pct: number
  phase: string
  detail: string
  interval_seconds: number
  next_refresh_epoch: number | null
  updated_at_epoch: number
  generated_at: string | null
}

export interface DashboardData {
  generated_at: string
  // Legacy: emitted only by snapshots from the retired parent-org rule
  // (2026-09-10..2026-09-24). Ignored — every org counts toward Σ org caps.
  parent_org_id?: string | null
  refresh: RefreshInfo
  cycle: CycleInfo
  pool: number
  enterprise: EnterpriseInfo
  cap_totals: CapTotals | null
  user_limit_scope?: 'budget' | 'legacy'
  product_split: ProductSplit[]
  daily: DailyPoint[]
  sessions_info: SessionsInfo
  // Optional: absent in snapshots generated before the org detail page.
  cloud_sessions?: CloudSessionsInfo
  model_analytics: ModelAnalyticsInfo
  output_analytics?: OutputAnalyticsInfo
  previous_output_analytics?: OutputAnalyticsInfo
  // Optional: absent in snapshots generated before the Last Month page.
  prev_cycle?: PrevCycleInfo
  orgs: OrgRow[]
  attribution: AttributionInfo
  users: UserRow[]
  warnings: string[]
}
