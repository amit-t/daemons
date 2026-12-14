import { afterEach, describe, expect, test, vi } from 'vitest'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import '@testing-library/jest-dom/vitest'
import { BudgetUserPolicy } from './BudgetUserPolicy'
import type { Budget } from '../types'

const budget: Budget = {
  budget_id: 'selected-budget',
  name: 'Selected budget',
  parent_budget_id: 'account',
  org_ids: ['org-a'],
  status: 'active',
  cycle_acu_limit: 100,
  temporary_cycle_acu_limit: null,
}

const loadedPolicy = {
  user_id: 'auth0|alice',
  cycle_acu_limit_override: 0,
  temporary_cycle_acu_limit: null,
  effective_cycle_acu_limit: null,
  tier_cycle_acu_limit: 120,
  tier_name: 'Starter',
  limit_source: 'tier',
}

afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

describe('budget user policy controls', () => {
  test('shows invalid amount feedback only after a nonempty invalid value is entered', () => {
    render(<BudgetUserPolicy budget={budget} />)

    expect(screen.queryByText('Enter a nonnegative safe integer.')).not.toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Cycle ACUs'), { target: { value: 'not-a-number' } })
    expect(screen.getByText('Enter a nonnegative safe integer.')).toBeInTheDocument()
    fireEvent.change(screen.getByLabelText('Cycle ACUs'), { target: { value: '0' } })
    expect(screen.queryByText('Enter a nonnegative safe integer.')).not.toBeInTheDocument()
  })

  test('reads a manually selected user and formats explicit zero and unlimited values', async () => {
    const fetchMock = vi.fn(() => Promise.resolve(new Response(JSON.stringify(loadedPolicy), { status: 200 })))
    vi.stubGlobal('fetch', fetchMock)
    render(<BudgetUserPolicy budget={budget} />)

    fireEvent.change(screen.getByLabelText('User ID'), { target: { value: 'auth0|alice' } })
    fireEvent.click(screen.getByRole('button', { name: 'Read user policy' }))

    expect((await screen.findAllByText('auth0|alice')).length).toBeGreaterThan(0)
    expect(screen.getByText('Unlimited')).toBeInTheDocument()
    expect(screen.getByText('0')).toBeInTheDocument()
    expect(screen.getByText('None')).toBeInTheDocument()
    expect(screen.getByText(/Starter/)).toBeInTheDocument()
    expect(fetchMock).toHaveBeenCalledWith(
      '/__dag_budget_user?budget_id=selected-budget&user_id=auth0%7Calice',
      expect.objectContaining({ cache: 'no-store' }),
    )
  })

  test('requires exact confirmation and submits the selected budget, loaded user, and expected policy', async () => {
    const verifiedPolicy = { ...loadedPolicy, temporary_cycle_acu_limit: 90, effective_cycle_acu_limit: 90 }
    const fetchMock = vi.fn((input: RequestInfo | URL, _init?: RequestInit) => {
      if (String(input).startsWith('/__dag_budget_user?')) {
        return Promise.resolve(new Response(JSON.stringify(loadedPolicy), { status: 200 }))
      }
      if (String(input) === '/__dag_budget_user_update') {
        return Promise.resolve(new Response(JSON.stringify({ ok: true, policy: verifiedPolicy }), { status: 200 }))
      }
      return Promise.resolve(new Response('{}', { status: 404 }))
    })
    vi.stubGlobal('fetch', fetchMock)
    render(<BudgetUserPolicy budget={budget} />)

    fireEvent.change(screen.getByLabelText('User ID'), { target: { value: 'auth0|alice' } })
    fireEvent.click(screen.getByRole('button', { name: 'Read user policy' }))
    await screen.findByText(/Starter/)
    fireEvent.change(screen.getByLabelText('Cycle ACUs'), { target: { value: '90' } })
    fireEvent.click(screen.getByRole('button', { name: 'Update user limit' }))
    expect(fetchMock.mock.calls.some(([input]) => String(input) === '/__dag_budget_user_update')).toBe(false)

    fireEvent.change(screen.getByLabelText('Confirmation'), { target: { value: 'UPDATE USER LIMIT' } })
    fireEvent.click(screen.getByRole('button', { name: 'Update user limit' }))
    await waitFor(() => expect(fetchMock.mock.calls.some(([input]) => String(input) === '/__dag_budget_user_update')).toBe(true))

    const request = fetchMock.mock.calls.find(([input]) => String(input) === '/__dag_budget_user_update')
    expect(request?.[1]).toEqual(expect.objectContaining({
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-DAG-Write': '1' },
      body: JSON.stringify({
        budget_id: 'selected-budget',
        user_id: 'auth0|alice',
        kind: 'temporary',
        cycle_acu_limit: 90,
        expected_permanent: 0,
        expected_temporary: null,
        expected_effective: null,
        confirm: 'UPDATE USER LIMIT',
      }),
    }))
    expect((await screen.findAllByText('90')).length).toBeGreaterThan(0)
  })

  test('clears loaded policy after partial failure and requires reload before retry', async () => {
    let updateCalls = 0
    let readCalls = 0
    const fetchMock = vi.fn((input: RequestInfo | URL) => {
      if (String(input).startsWith('/__dag_budget_user?')) {
        readCalls += 1
        return Promise.resolve(new Response(JSON.stringify(loadedPolicy), { status: 200 }))
      }
      if (String(input) === '/__dag_budget_user_update') {
        updateCalls += 1
        return Promise.resolve(new Response(JSON.stringify({ partial_success: true, error: 'live verification failed' }), { status: 502 }))
      }
      return Promise.resolve(new Response('{}', { status: 404 }))
    })
    vi.stubGlobal('fetch', fetchMock)
    render(<BudgetUserPolicy budget={budget} />)

    fireEvent.change(screen.getByLabelText('User ID'), { target: { value: 'auth0|alice' } })
    fireEvent.click(screen.getByRole('button', { name: 'Read user policy' }))
    await screen.findByText(/Starter/)
    fireEvent.change(screen.getByLabelText('Cycle ACUs'), { target: { value: '90' } })
    fireEvent.change(screen.getByLabelText('Confirmation'), { target: { value: 'UPDATE USER LIMIT' } })
    fireEvent.click(screen.getByRole('button', { name: 'Update user limit' }))

    expect(await screen.findByText(/live verification failed/i)).toBeInTheDocument()
    expect(screen.queryByText(/Starter/)).not.toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Update user limit' })).toBeDisabled()
    expect(updateCalls).toBe(1)
    fireEvent.click(screen.getByRole('button', { name: 'Read user policy' }))
    await waitFor(() => expect(readCalls).toBe(2))
    expect(await screen.findByText(/Starter/)).toBeInTheDocument()
  })

  test('clears policy on user ID change and suppresses a stale read response', async () => {
    let resolveAlice: ((response: Response) => void) | undefined
    const bobPolicy = { ...loadedPolicy, user_id: 'auth0|bob', tier_name: 'Bob Tier' }
    const fetchMock = vi.fn((input: RequestInfo | URL, _init?: RequestInit) => {
      if (String(input).includes('user_id=auth0%7Calice')) {
        return new Promise<Response>((resolve) => { resolveAlice = resolve })
      }
      return Promise.resolve(new Response(JSON.stringify(bobPolicy), { status: 200 }))
    })
    vi.stubGlobal('fetch', fetchMock)
    render(<BudgetUserPolicy budget={budget} />)

    fireEvent.change(screen.getByLabelText('User ID'), { target: { value: 'auth0|alice' } })
    fireEvent.click(screen.getByRole('button', { name: 'Read user policy' }))
    fireEvent.change(screen.getByLabelText('User ID'), { target: { value: 'auth0|bob' } })
    resolveAlice?.(new Response(JSON.stringify(loadedPolicy), { status: 200 }))
    expect(screen.queryByText('Starter')).not.toBeInTheDocument()

    fireEvent.click(screen.getByRole('button', { name: 'Read user policy' }))
    expect(await screen.findByText(/Bob Tier/)).toBeInTheDocument()
    expect(screen.queryByText(/Starter/)).not.toBeInTheDocument()
  })
})
