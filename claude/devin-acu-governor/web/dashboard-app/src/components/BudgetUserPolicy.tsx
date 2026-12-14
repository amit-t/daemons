import { useEffect, useRef, useState } from 'react'
import { parseLimitInput } from '../budgetMath'
import type { Budget } from '../types'

type UserPolicy = {
  user_id: string
  cycle_acu_limit_override: number | null
  temporary_cycle_acu_limit: number | null
  effective_cycle_acu_limit: number | null
  tier_cycle_acu_limit: number | null
  tier_name: string | null
  limit_source: string | null
  name?: string
}

type LimitKind = 'temporary' | 'permanent' | 'clear'

function isSafeLimit(value: unknown): value is number | null {
  return value === null || (typeof value === 'number' && Number.isSafeInteger(value) && value >= 0)
}

function isUserPolicy(value: unknown, userId: string): value is UserPolicy {
  if (!value || typeof value !== 'object') return false
  const policy = value as Partial<UserPolicy>
  return policy.user_id === userId
    && isSafeLimit(policy.cycle_acu_limit_override)
    && isSafeLimit(policy.temporary_cycle_acu_limit)
    && isSafeLimit(policy.effective_cycle_acu_limit)
}

function configured(value: number | null | undefined): string {
  return value == null ? 'None' : String(value)
}

function effective(value: number | null | undefined): string {
  return value === undefined ? 'Unknown' : value === null ? 'Unlimited' : String(value)
}

export function BudgetUserPolicy({ budget }: { budget: Budget }) {
  const [userId, setUserId] = useState('')
  const [policy, setPolicy] = useState<UserPolicy | null>(null)
  const [kind, setKind] = useState<LimitKind>('temporary')
  const [limitText, setLimitText] = useState('')
  const [confirmation, setConfirmation] = useState('')
  const [loading, setLoading] = useState(false)
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const generation = useRef(0)
  const controller = useRef<AbortController | null>(null)

  useEffect(() => () => {
    generation.current += 1
    controller.current?.abort()
  }, [])

  const changeUserId = (value: string) => {
    generation.current += 1
    controller.current?.abort()
    setLoading(false)
    setUserId(value)
    setPolicy(null)
    setConfirmation('')
    setError(null)
  }

  const loadPolicy = async () => {
    if (!userId) return
    controller.current?.abort()
    const nextController = new AbortController()
    controller.current = nextController
    const requestGeneration = ++generation.current
    setLoading(true)
    setPolicy(null)
    setConfirmation('')
    setError(null)
    try {
      const query = new URLSearchParams({ budget_id: budget.budget_id, user_id: userId })
      const response = await fetch(`/__dag_budget_user?${query}`, { cache: 'no-store', signal: nextController.signal })
      const body: unknown = await response.json().catch(() => ({}))
      if (requestGeneration !== generation.current) return
      if (!response.ok) {
        const message = body && typeof body === 'object' && 'error' in body ? String(body.error) : `User policy unavailable (HTTP ${response.status})`
        throw new Error(message)
      }
      if (!isUserPolicy(body, userId)) throw new Error('Devin returned an invalid budget user policy')
      setPolicy(body)
    } catch (cause) {
      if (nextController.signal.aborted || requestGeneration !== generation.current) return
      setError(cause instanceof Error ? cause.message : String(cause))
    } finally {
      if (requestGeneration === generation.current) setLoading(false)
    }
  }

  const parsedLimit = parseLimitInput(limitText)
  const valueValid = kind === 'clear' || (limitText !== '' && parsedLimit.valid)
  const showValueError = kind !== 'clear' && limitText.trim() !== '' && !valueValid
  const value = kind === 'clear' ? null : parsedLimit.value
  const proposedPermanent = kind === 'permanent' ? value : kind === 'clear' ? null : policy?.cycle_acu_limit_override
  const proposedTemporary = kind === 'temporary' ? value : kind === 'clear' || kind === 'permanent' ? null : policy?.temporary_cycle_acu_limit
  const changed = Boolean(policy && (
    proposedPermanent !== policy.cycle_acu_limit_override
    || proposedTemporary !== policy.temporary_cycle_acu_limit
  ))

  const changePlan = (update: () => void) => {
    update()
    setConfirmation('')
    setError(null)
  }

  const submit = async () => {
    if (!policy || !changed || !valueValid || confirmation !== 'UPDATE USER LIMIT' || saving) return
    setSaving(true)
    setError(null)
    try {
      const response = await fetch('/__dag_budget_user_update', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'X-DAG-Write': '1' },
        body: JSON.stringify({
          budget_id: budget.budget_id,
          user_id: policy.user_id,
          kind,
          cycle_acu_limit: value,
          expected_permanent: policy.cycle_acu_limit_override,
          expected_temporary: policy.temporary_cycle_acu_limit,
          expected_effective: policy.effective_cycle_acu_limit,
          confirm: 'UPDATE USER LIMIT',
        }),
      })
      const body: unknown = await response.json().catch(() => ({}))
      if (!response.ok || !body || typeof body !== 'object' || 'partial_success' in body && body.partial_success) {
        const message = body && typeof body === 'object' && 'error' in body
          ? String(body.error)
          : `User limit update failed (HTTP ${response.status})`
        setPolicy(null)
        setConfirmation('')
        setError(`${message}. Reload the user policy before retrying.`)
        return
      }
      const verified = 'policy' in body ? body.policy : null
      if (!isUserPolicy(verified, policy.user_id)) {
        setPolicy(null)
        setConfirmation('')
        setError('User limit update returned no verified policy. Reload the user policy before retrying.')
        return
      }
      setPolicy(verified)
      setConfirmation('')
      setError(null)
    } catch (cause) {
      setPolicy(null)
      setConfirmation('')
      setError(`User limit update result may be ambiguous: ${cause instanceof Error ? cause.message : String(cause)}. Reload the user policy before retrying.`)
    } finally {
      setSaving(false)
    }
  }

  const selectedName = policy?.name || policy?.user_id
  return (
    <section className="panel user-policy-panel">
      <h2 className="panel-title">User-specific limits</h2>
      <p className="panel-note">Enter a Devin user ID manually; it may be available from <code>dag usage --json</code>. This limit applies to the selected budget only, not its children or other budgets.</p>
      <div className="user-policy-lookup">
        <label>
          User ID
          <input aria-label="User ID" value={userId} disabled={saving} onChange={(event) => changeUserId(event.target.value)} />
        </label>
        <button type="button" className="manage-button" disabled={!userId || loading || saving} onClick={() => void loadPolicy()}>
          {loading ? 'Reading…' : 'Read user policy'}
        </button>
      </div>
      {policy && (
        <div className="user-policy-readout management-panel">
          <h3>{selectedName}</h3>
          <div className="budget-card-id">{policy.user_id}</div>
          <dl className="budget-facts">
            <dt>Effective</dt><dd>{effective(policy.effective_cycle_acu_limit)}</dd>
            <dt>Permanent</dt><dd>{configured(policy.cycle_acu_limit_override)}</dd>
            <dt>Temporary</dt><dd>{configured(policy.temporary_cycle_acu_limit)}</dd>
            <dt>Tier</dt><dd>{policy.tier_name ?? 'None'} · {effective(policy.tier_cycle_acu_limit)}</dd>
            <dt>Limit source</dt><dd>{policy.limit_source ?? '—'}</dd>
          </dl>
        </div>
      )}
      <div className="user-policy-editor management-form">
        <label>
          Limit mode
          <select aria-label="Limit mode" value={kind} disabled={saving} onChange={(event) => changePlan(() => setKind(event.target.value as LimitKind))}>
            <option value="temporary">Temporary</option>
            <option value="permanent">Permanent</option>
            <option value="clear">Clear both overrides</option>
          </select>
        </label>
        <label>
          Cycle ACUs
          <input
            aria-label="Cycle ACUs"
            inputMode="numeric"
            value={limitText}
            disabled={kind === 'clear' || saving}
            onChange={(event) => changePlan(() => setLimitText(event.target.value))}
          />
        </label>
        {showValueError && <div className="form-error">Enter a nonnegative safe integer.</div>}
        {policy && (
          <div className="user-policy-preview">
            <strong>Configured limits (permanent / temporary)</strong>
            <span>{configured(policy.cycle_acu_limit_override)} / {configured(policy.temporary_cycle_acu_limit)} → {configured(proposedPermanent)} / {configured(proposedTemporary)}</span>
          </div>
        )}
        {(kind === 'permanent' || kind === 'clear') && <p className="panel-note">This change removes the temporary user override.</p>}
        <label>
          Type UPDATE USER LIMIT to confirm
          <input
            aria-label="Confirmation"
            value={confirmation}
            disabled={saving}
            onChange={(event) => setConfirmation(event.target.value)}
            autoComplete="off"
          />
        </label>
        {error && <div className="form-error">{error}</div>}
        <button
          type="button"
          className="primary"
          disabled={!policy || !changed || !valueValid || confirmation !== 'UPDATE USER LIMIT' || loading || saving}
          onClick={() => void submit()}
        >
          {saving ? 'Updating…' : 'Update user limit'}
        </button>
      </div>
    </section>
  )
}
