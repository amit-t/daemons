import { afterEach, describe, expect, test, vi } from 'vitest'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import '@testing-library/jest-dom/vitest'
import App from './App'
import type { DashboardData, OrgRow, UserRow } from './types'

const dashboardHook = vi.hoisted(() => ({ useDashboardData: vi.fn() }))
vi.mock('./useDashboardData', () => dashboardHook)

vi.stubGlobal(
  'ResizeObserver',
  class {
    observe() {}
    unobserve() {}
    disconnect() {}
  },
)

const data = {
  generated_at: '2026-06-16T04:00:00Z',
  refresh: { enabled: false, interval_minutes: null, interval_ms: null },
  cycle: {
    after: 1778918400,
    before: 1781596800,
    start_date: '2026-05-16',
    end_date: '2026-06-15',
    cycle_days: 31,
    elapsed_days: 30,
    left_days: 1,
  },
  pool: 24000,
  enterprise: {
    consumed: 0,
    remaining: 24000,
    daily_run_rate: 0,
    projected_cycle_total: 0,
    projected_over_under: 24000,
    verdict: 'UNDER',
  },
  cap_totals: { effective_user_cycle_acu_limit: 0, capped_users: 0, uncapped_users: 0, zero_cap_users: 0 },
  product_split: [],
  daily: [],
  sessions_info: { available: false, count: 0, acus: 0 },
  model_analytics: {
    available: false,
    stale: false,
    reason: null,
    fetched_at: null,
    fetched_at_epoch: null,
    start_date: null,
    end_date: null,
  },
  output_analytics: {
    available: false,
    stale: false,
    state: 'unavailable',
    reason: 'no_output_key',
    fetched_at: null,
    fetched_at_epoch: null,
    data_freshness: null,
    data_freshness_epoch: null,
    start_date: null,
    end_date: null,
    team_id: null,
    group_id: null,
    key_source: null,
    rows: [],
    totals: null,
    daily: [],
    source_split: [],
    model_split: [],
    ide_split: [],
    os_split: [],
    members: [],
    contributors: [],
    attribution: null,
  },
  prev_cycle: {
    available: true,
    reason: null,
    cycle: { after: 1776326400, before: 1778918400, start_date: '2026-04-16', end_date: '2026-05-16', cycle_days: 30 },
    enterprise: { consumed: 1200, daily: [] },
    users: [],
  },
  orgs: [],
  attribution: { org_attributed: 0, unattributed: 0, pct_unattributed: null },
  users: [],
  warnings: [],
} as unknown as DashboardData

const spentUser: UserRow = {
  user_id: 'auth0|alice',
  email: 'alice@example.com',
  name: 'Alice',
  consumed: 42,
  explicit_cycle_acu_limit: null,
  default_cycle_acu_limit: null,
  effective_cycle_acu_limit: null,
  cap_source: null,
  billing_org_id: null,
  headroom: null,
  pct_limit: null,
  projected: 50,
  forecast: null,
  status: null,
  raw_status: null,
  donor: null,
  daily: [],
  product_totals: { devin: 42, cascade: 0, terminal: 0, review: 0 },
  sessions: null,
  models: [],
  ides: [],
}

const unavailableOrg: OrgRow = {
  org_id: 'org-unavailable',
  name: 'Unavailable Org',
  consumed: 10,
  daily_run_rate: 1,
  projected: 10,
  max_session_acu_limit: null,
  products: { devin: 0, cascade: 10, terminal: 0, review: 0 },
  local: { consumed: 10, limit: null, daily_run_rate: 1, projected: 10, pct_limit: null, status: 'unavailable' },
  cloud: { consumed: 0, limit: 500, daily_run_rate: 0, projected: 0, pct_limit: 0, status: 'ok' },
  status: 'unavailable',
}

function mockHook(overrides: Partial<DashboardData> = {}) {
  dashboardHook.useDashboardData.mockReturnValue({
    data: { ...data, ...overrides },
    error: null,
    stale: false,
    status: { state: 'static', pct: 100, phase: '', detail: '', interval_seconds: 0, next_refresh_epoch: null, updated_at_epoch: 0, generated_at: data.generated_at },
    manualRefreshing: false,
    refreshNow: vi.fn(),
  })
}

describe('left-side navigation', () => {
  afterEach(() => {
    cleanup()
    vi.restoreAllMocks()
    window.location.hash = ''
  })

  test('sidebar exposes every section with its hash route', () => {
    mockHook()
    render(<App />)

    const nav = screen.getByRole('navigation', { name: 'Dashboard sections' })
    expect(nav).toBeInTheDocument()
    expect(screen.getByRole('link', { name: /overview/i })).toHaveAttribute('href', '#/')
    expect(screen.getByRole('link', { name: /organizations/i })).toHaveAttribute('href', '#/orgs')
    expect(screen.getAllByRole('link', { name: /users/i })[0]).toHaveAttribute('href', '#/users')
    expect(screen.getByRole('link', { name: /agent output/i })).toHaveAttribute('href', '#/output')
    expect(screen.getByRole('link', { name: /last month/i })).toHaveAttribute('href', '#/last-month')
  })

  test('navigates to live Budgets route and marks sidebar selection', async () => {
    mockHook()
    vi.stubGlobal('fetch', vi.fn(() => Promise.resolve({
      ok: true,
      json: () => Promise.resolve({ items: [{ budget_id: 'account', name: 'Account', parent_budget_id: null, org_ids: [], status: 'active', cycle_acu_limit: 100, temporary_cycle_acu_limit: null }] }),
    })))
    render(<App />)
    fireEvent.click(screen.getByRole('link', { name: /budgets/i }))
    await waitFor(() => expect(window.location.hash).toBe('#/budgets'))
    expect(await screen.findByRole('heading', { name: 'Budgets' })).toBeInTheDocument()
    expect(screen.getByRole('link', { name: /budgets/i })).toHaveAttribute('aria-current', 'page')
  })

  test('default route shows the overview KPI cards', () => {
    mockHook()
    render(<App />)

    expect(screen.getByText('Consumed ACUs')).toBeInTheDocument()
    expect(screen.getByText('Capped user total')).toBeInTheDocument()
  })

  test('#/output renders the agent output page', () => {
    mockHook()
    window.location.hash = '#/output'
    render(<App />)

    expect(document.getElementById('agent-output')).toBeInTheDocument()
    expect(screen.queryByText('Consumed ACUs')).not.toBeInTheDocument()
  })

  test('legacy #agent-output anchor still lands on the output page', () => {
    mockHook()
    window.location.hash = '#agent-output'
    render(<App />)

    expect(document.getElementById('agent-output')).toBeInTheDocument()
  })

  test('#/last-month renders the comparison page', () => {
    mockHook()
    window.location.hash = '#/last-month'
    render(<App />)

    expect(screen.getByRole('heading', { name: /last month/i })).toBeInTheDocument()
    expect(screen.getByText('Last month total')).toBeInTheDocument()
    expect(screen.getByText('1,200')).toBeInTheDocument()
  })

  test('budget mode hides user-cap overview metrics and links to Budgets', () => {
    mockHook({ user_limit_scope: 'budget', cap_totals: null })
    render(<App />)

    expect(screen.queryByText('Capped user total')).not.toBeInTheDocument()
    expect(screen.getByRole('link', { name: /open budgets to inspect a user's policy/i })).toHaveAttribute('href', '#/budgets')
  })

  test('budget mode labels org gate totals as known caps and calls out unavailable orgs', () => {
    mockHook({ user_limit_scope: 'budget', cap_totals: null, orgs: [unavailableOrg] })
    render(<App />)

    expect(screen.getByText('Legacy org gates')).toBeInTheDocument()
    expect(screen.getByText(/Known local \+ cloud gate caps · 0 capped orgs · 1 unavailable/)).toBeInTheDocument()
    expect(screen.queryByText(/under 24,000 ceiling/)).not.toBeInTheDocument()
  })

  test('budget-mode Users view keeps consumption and hides legacy cap metrics', () => {
    mockHook({ user_limit_scope: 'budget', cap_totals: null, users: [spentUser] })
    window.location.hash = '#/users'
    render(<App />)

    expect(screen.getByText('42')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: /open budgets to inspect a user's policy/i })).toHaveAttribute('href', '#/budgets')
    for (const label of ['Effective cap', 'Headroom', '% of cap', 'Status', 'Forecast', 'Cap source']) {
      expect(screen.queryByRole('columnheader', { name: label })).not.toBeInTheDocument()
    }
  })
})
