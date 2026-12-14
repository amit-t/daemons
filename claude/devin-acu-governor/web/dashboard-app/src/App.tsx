import { useState } from 'react'
import { useDashboardData } from './useDashboardData'
import { fmt } from './format'
import { BurnChart } from './components/BurnChart'
import { UserSplitPanel } from './components/UserSplit'
import { OrgTable } from './components/OrgTable'
import { OrgDetail } from './components/OrgDetail'
import { UserTable } from './components/UserTable'
import { UserDetail } from './components/UserDetail'
import { RefreshControls } from './components/RefreshControls'
import { OutputAnalytics } from './components/OutputAnalytics'
import { Sidebar } from './components/Sidebar'
import { LastMonth } from './components/LastMonth'
import { orgCapTotals } from './orgCapTotals'
import { useRoute } from './routes'
import type { OutputAnalyticsInfo, UserOutput } from './types'
import { Budgets } from './components/Budgets'
import type { Budget } from './types'

const LEGACY_OUTPUT_ANALYTICS: OutputAnalyticsInfo = {
  available: false,
  stale: false,
  state: 'unavailable',
  reason: 'old_snapshot',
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
}

export default function App() {
  const { data, error, stale, status, manualRefreshing, refreshNow } = useDashboardData()
  // Selection is by id, not row object, so a background refresh swaps in the
  // freshly fetched row while the drawer stays open.
  const [selectedUserId, setSelectedUserId] = useState<string | null>(null)
  const [budgets, setBudgets] = useState<Budget[]>([])
  const [outputPeriod, setOutputPeriod] = useState<'current' | 'previous'>('current')
  const route = useRoute()

  if (!data) {
    return (
      <div className="boot">
        <h1 className="console-title">
          DAG <span className="dim">// ACU BURN CONSOLE</span>
        </h1>
        <p>{error ? '' : 'loading data.json…'}</p>
        {error && (
          <p className="boot-error">
            {error} — regenerate with: <code>dag dashboard</code>
          </p>
        )}
      </div>
    )
  }

  const { enterprise: ent, cycle, refresh } = data
  const budgetUserLimits = data.user_limit_scope === 'budget'
  const selectedUser = selectedUserId
    ? (data.users.find((u) => u.user_id === selectedUserId) ?? null)
    : null
  const selectedOrg =
    route.page === 'org' ? (data.orgs.find((o) => o.org_id === route.orgId) ?? null) : null
  const outputAnalytics = data.output_analytics ?? LEGACY_OUTPUT_ANALYTICS
  const previousOutputAnalytics = data.previous_output_analytics
  const historicalOutput: UserOutput | null =
    outputPeriod === 'previous' && previousOutputAnalytics
      ? (previousOutputAnalytics.members.find((member) => member.user_id === selectedUserId)?.output ?? null)
      : null
  const historicalUsage =
    outputPeriod === 'previous' && selectedUserId
      ? (data.prev_cycle?.users.find((user) => user.user_id === selectedUserId) ?? null)
      : null
  const cyclePct = Math.min(100, (cycle.elapsed_days / cycle.cycle_days) * 100)
  const burnPct = data.pool > 0 ? Math.min(100, (ent.consumed / data.pool) * 100) : 0
  const orgCaps = orgCapTotals(data.orgs, data.pool)

  const overview = (
    <>
      <div className="cards">
        <div className="card accent">
          <div className="card-label">Consumed ACUs</div>
          <div className="card-value">{fmt(ent.consumed)}</div>
          <div className="card-sub">{burnPct.toFixed(1)}% of pool</div>
        </div>
        <div className={`card ${ent.remaining < 0 ? 'bad' : ''}`}>
          <div className="card-label">Remaining of {fmt(data.pool)}</div>
          <div className={`card-value ${ent.remaining < 0 ? 'bad' : ''}`}>{fmt(ent.remaining)}</div>
        </div>
        <div className="card">
          <div className="card-label">Daily run rate</div>
          <div className="card-value">{fmt(ent.daily_run_rate)}</div>
          <div className="card-sub">ACUs / day</div>
        </div>
        {!budgetUserLimits && data.cap_totals && (
          <div className="card accent">
            <div className="card-label">Capped user total</div>
            <div className="card-value">{fmt(data.cap_totals.effective_user_cycle_acu_limit)}</div>
            <div className="card-sub">
              if {data.cap_totals.capped_users} capped user{data.cap_totals.capped_users === 1 ? '' : 's'} use full cap
              {data.cap_totals.uncapped_users > 0 ? ` · ${data.cap_totals.uncapped_users} uncapped` : ''}
            </div>
          </div>
        )}
        <div className={`card ${orgCaps.over_ceiling || orgCaps.uncapped_orgs > 0 ? 'bad' : 'accent'}`}>
          <div className="card-label">{budgetUserLimits ? 'Legacy org gates' : 'Capped org total'}</div>
          <div className="card-value">{fmt(orgCaps.limit_total)}</div>
          <div className="card-sub">
            {budgetUserLimits ? 'Known local + cloud gate caps' : 'local + cloud gates, every org'} · {orgCaps.capped_orgs} capped org{orgCaps.capped_orgs === 1 ? '' : 's'}
            {orgCaps.unavailable_orgs > 0 ? ` · ${orgCaps.unavailable_orgs} unavailable` : ''}
            {orgCaps.uncapped_orgs > 0 ? ` · ${orgCaps.uncapped_orgs} uncapped (ceiling unenforceable)` : ''}
            {orgCaps.ceiling_headroom != null
              ? orgCaps.over_ceiling
                ? ` · over ${fmt(orgCaps.ceiling ?? 0)} ceiling by ${fmt(-orgCaps.ceiling_headroom)}`
                : ` · ${fmt(orgCaps.ceiling_headroom)} under ${fmt(orgCaps.ceiling ?? 0)} ceiling`
              : ''}
          </div>
        </div>
        <div className="card">
          <div className="card-label">Projected cycle-end</div>
          <div className="card-value">{fmt(ent.projected_cycle_total)}</div>
          <div className="card-sub">
            {ent.projected_over_under >= 0 ? 'under by ' : 'over by '}
            {fmt(Math.abs(ent.projected_over_under))}
          </div>
        </div>
        <div className={`card ${ent.verdict === 'OVER' ? 'bad' : 'good'}`}>
          <div className="card-label">Verdict</div>
          <div className={`card-value ${ent.verdict === 'OVER' ? 'bad' : 'good'}`}>{ent.verdict}</div>
        </div>
      </div>

      <div className="panel-grid">
        <section className="panel">
          <h2 className="panel-title">Burn rate</h2>
          <BurnChart daily={data.daily} cycle={cycle} />
        </section>
        <section className="panel">
          {budgetUserLimits ? (
            <p>User limits are per budget. <a href="#/budgets">Open Budgets to inspect a user's policy.</a></p>
          ) : (
            <>
              <h2 className="panel-title">User split</h2>
              <UserSplitPanel users={data.users} />
            </>
          )}
        </section>
      </div>

      <section className="panel">
        <h2 className="panel-title">Warnings</h2>
        <ul className="warnings">
          {data.warnings.length === 0 ? (
            <li className="empty">
              {budgetUserLimits ? 'No org warnings.' : 'None — every org and user within cap and forecast.'}
            </li>
          ) : (
            data.warnings.map((w) => <li key={w}>{w}</li>)
          )}
        </ul>
      </section>
    </>
  )

  const orgsPage = (
    <>
      <OrgTable
        orgs={data.orgs}
        onSelect={(o) => {
          window.location.hash = `#/org/${encodeURIComponent(o.org_id)}`
        }}
      />
      {data.attribution && data.attribution.unattributed > 0 && (
        <div className="attribution-note">
          {fmt(data.attribution.unattributed)} ACUs this cycle are attributed to no organization (users without
          billing_org_id) — org caps cannot gate that usage.
        </div>
      )}
    </>
  )

  const budgetsPage = (
    <Budgets
      budgets={budgets}
      orgs={data.orgs}
      selectedId={route.page === 'budget' ? route.budgetId : undefined}
      onBudgets={setBudgets}
      refreshNow={refreshNow}
    />
  )

  const body =
    route.page === 'org' ? (
      selectedOrg ? (
        <OrgDetail
          org={selectedOrg}
          users={data.users}
          cycle={cycle}
          cloudSessions={data.cloud_sessions}
          modelAnalytics={data.model_analytics}
          budgetUserLimits={budgetUserLimits}
          outputAnalytics={outputAnalytics}
          onBack={() => {
            window.location.hash = '#/orgs'
          }}
          onSelectUser={(u) => {
            setOutputPeriod('current')
            setSelectedUserId(u.user_id)
          }}
        />
      ) : (
        <div className="boot">
          <p className="boot-error">
            org {route.orgId} is not in this snapshot — <a href="#/orgs">back to organizations</a>
          </p>
        </div>
      )
    ) : route.page === 'budgets' || route.page === 'budget' ? (
      budgetsPage
    ) : route.page === 'orgs' ? (
      orgsPage
    ) : route.page === 'users' ? (
      <UserTable
        users={data.users}
        orgs={data.orgs}
        budgetUserLimits={budgetUserLimits}
        onSelect={(u) => {
          setOutputPeriod('current')
          setSelectedUserId(u.user_id)
        }}
      />
    ) : route.page === 'output' ? (
      <OutputAnalytics
        analytics={outputAnalytics}
        previousAnalytics={previousOutputAnalytics}
        prev={data.prev_cycle}
        users={data.users}
        tab={route.tab}
        period={outputPeriod}
        onPeriodChange={setOutputPeriod}
        onSelectUser={(u) => setSelectedUserId(u.user_id)}
      />
    ) : route.page === 'last-month' ? (
      <LastMonth
        prev={data.prev_cycle}
        users={data.users}
        cycle={cycle}
        enterpriseConsumed={ent.consumed}
        onSelectUser={(u) => {
          setOutputPeriod('previous')
          setSelectedUserId(u.user_id)
        }}
      />
    ) : (
      overview
    )

  return (
    <>
      <header className="console-header">
        <h1 className="console-title">
          DAG <span className="dim">// ACU BURN CONSOLE</span>
        </h1>
        <RefreshControls
          status={status}
          stale={stale}
          generatedAt={data.generated_at}
          cycle={cycle}
          refresh={refresh}
          manualRefreshing={manualRefreshing}
          onRefresh={refreshNow}
        />
      </header>

      <div className="cycle-bar" title={`cycle ${cyclePct.toFixed(0)}% elapsed`}>
        <div className="cycle-bar-fill" style={{ width: `${cyclePct}%` }} />
      </div>

      {stale && (
        <div className="stale-banner">
          Showing the last good snapshot — background fetch of data.json is failing ({error}).
        </div>
      )}

      <div className="layout">
        <aside className="layout-side">
          <Sidebar route={route} orgCount={data.orgs.length} userCount={data.users.length} budgetCount={budgets.length} />
        </aside>
        <main className="layout-main">{body}</main>
      </div>

      {selectedUser && (
        <UserDetail
          user={selectedUser}
          cycle={cycle}
          modelAnalytics={data.model_analytics}
          outputAnalytics={outputAnalytics}
          historicalOutput={historicalOutput}
          historicalOutputAnalytics={previousOutputAnalytics}
          historicalUsage={historicalUsage}
          historicalCycle={data.prev_cycle?.cycle}
          outputPeriod={outputPeriod}
          onOutputPeriodChange={setOutputPeriod}
          orgs={data.orgs}
          budgetUserLimits={budgetUserLimits}
          onClose={() => setSelectedUserId(null)}
        />
      )}

      <footer>
        generated {data.generated_at} · local-only console · data via Devin v3 API ·
        regenerate: <code>dag dashboard</code>
      </footer>
    </>
  )
}
