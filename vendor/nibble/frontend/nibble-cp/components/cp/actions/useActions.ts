import { router } from '@inertiajs/vue3'
import { useConfirm } from '@/lib/confirm'
import { REDIRECT, usedSentences, type Used } from '@/lib/takedown'
import type { ListingAction } from '../listing/types'

const TAKES_DOWN = ['trash', 'unpublish']

export function useActions(resource: () => string) {
  const confirm = useConfirm()

  async function consequences(action: ListingAction, ids: number[]) {
    if (!TAKES_DOWN.includes(action.handle)) return { description: undefined, fields: [] }

    const params = new URLSearchParams({ resource: resource() })
    ids.forEach((id) => params.append('ids[]', String(id)))
    const response = await fetch(`/cp/actions/usage?${params}`, { headers: { Accept: 'application/json' } })
    if (!response.ok) return { description: "Couldn't check whether other pages use these.", fields: [] }

    const found = (await response.json()) as { used: Used[]; total: number; addresses: boolean }
    return {
      description: usedSentences(found.used, found.total) || undefined,
      fields: found.addresses ? [REDIRECT] : [],
    }
  }

  async function run(action: ListingAction, ids: number[]) {
    let values: Record<string, string> = {}
    if (action.confirm || action.dangerous || action.fields.length) {
      const title = (action.confirm ?? `${action.label}?`).replace('{count}', String(ids.length))
      const fields = action.fields.map((field) => ({
        handle: field.handle,
        label: field.label,
        options: field.options ?? [],
      }))
      const extra = await consequences(action, ids)
      const result = await confirm({
        title,
        description: extra.description,
        confirmText: action.label,
        dangerous: action.dangerous,
        fields: [...fields, ...extra.fields],
      })
      if (!result) return
      values = result
    }
    router.post('/cp/actions', { resource: resource(), handle: action.handle, ids, values }, { preserveScroll: true })
  }

  return { run }
}
