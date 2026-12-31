import { computed, inject, provide, type InjectionKey } from 'vue'
import { useCp } from '../lib/cp'
import type { ItemSummary } from '../lib/relationships'
import type { PublishSet, PublishSetGroup } from './types'

export type SharedSummary = ItemSummary & { set: string; live: boolean; used_by: number }

type Row = Record<string, unknown>
type LibraryContext = { locale: () => string | undefined; page?: () => string | undefined; inside: boolean }

const IDENTITY = ['_id', 'type', 'enabled']
const LIBRARY: InjectionKey<LibraryContext> = Symbol('nibble-library')

export function provideLibrary(context: LibraryContext) {
  provide(LIBRARY, context)
}

export function useLibrary() {
  const context = inject(LIBRARY, { locale: () => undefined, inside: false })
  const cp = useCp()
  return {
    locale: context.locale,
    page: () => context.page?.(),
    canView: computed(() => !context.inside && !!cp.value.library?.view),
    canEdit: computed(() => !context.inside && !!cp.value.library?.edit),
    offered: (groups: PublishSetGroup[]) => (context.inside ? withoutLibrary(groups) : groups),
  }
}

// A shared block can't hold another, so inside the library every set is an ordinary one.
export function withoutLibrary(groups: PublishSetGroup[]) {
  return groups.map((group) => ({ ...group, sets: group.sets.map((set) => ({ ...set, library: false })) }))
}

export function isShared(set: PublishSet | undefined, row: Row) {
  return !!row.shared && !set?.fields.some((field) => field.handle === 'shared')
}

export function holdsShared(value: unknown): boolean {
  if (Array.isArray(value)) return value.some(holdsShared)
  if (typeof value !== 'object' || value === null) return false
  const row = value as Row
  return (typeof row.type === 'string' && !!row.shared) || Object.values(row).some(holdsShared)
}

export function ownFields(set: PublishSet) {
  return set.fields.filter((field) => set.own?.includes(field.handle))
}

export function pick(row: Row, handles: string[]) {
  return Object.fromEntries(Object.entries(row).filter(([handle]) => handles.includes(handle)))
}

export function identity(row: Row) {
  return pick(row, IDENTITY)
}

export function sharedContent(set: PublishSet, row: Row) {
  const kept = [...IDENTITY, ...(set.own ?? [])]
  return Object.fromEntries(Object.entries(row).filter(([handle]) => !kept.includes(handle)))
}

export function sharedRow(set: PublishSet, defaults: Row, id: string) {
  return { ...pick(defaults, set.own ?? []), type: set.handle, shared: id }
}

export function usedBy(count: number) {
  if (!count) return 'Not used yet'
  return `Used in ${count} ${count === 1 ? 'place' : 'places'}`
}

async function request<T>(url: string, options: RequestInit = {}): Promise<{ status: number; body: T }> {
  const response = await fetch(url, { ...options, headers: { Accept: 'application/json', ...options.headers } })
  if (!response.ok && response.status !== 422) throw new Error(`The library didn't answer (${response.status})`)
  return { status: response.status, body: (await response.json()) as T }
}

export async function searchLibrary(sets: string[], locale: string | undefined, query: string) {
  const params = new URLSearchParams({ q: query, locale: locale ?? '' })
  sets.forEach((set) => params.append('sets[]', set))
  return (await request<{ data: SharedSummary[] }>(`/cp/library/options?${params}`)).body.data
}

export async function blockContent(id: string) {
  return (await request<{ values: Row; meta: Row }>(`/cp/library/${encodeURIComponent(id)}/content`)).body
}

async function post<T>(url: string, body: Row) {
  const csrf = document.querySelector<HTMLMetaElement>('meta[name=csrf-token]')?.content ?? ''
  const headers = { 'Content-Type': 'application/json', 'X-CSRF-Token': csrf }
  return (await request<T>(url, { method: 'POST', headers, body: JSON.stringify(body) })).body
}

type Page = { page: string | undefined }
type Shared = { data?: SharedSummary; copies?: number; errors?: Record<string, string> }

export function shareBlock(body: { set: string; locale: string | undefined; name: string; values: Row } & Page) {
  return post<Shared>('/cp/library/share', body)
}

export function shareCopies(id: string, body: Page) {
  return post<{ changed: number; failures: string[] }>(`/cp/library/${encodeURIComponent(id)}/copies`, body)
}

export function copiesQuestion(count: number) {
  const one = count === 1
  return {
    title: `${count} other ${one ? 'page has' : 'pages have'} this same block`,
    description: `Show the shared one there too? ${one ? 'It looks' : 'They look'} the same as now, and ${one ? 'changes' : 'change'} with the shared block from then on.`,
    confirmText: 'Use the shared block',
    cancelText: 'Leave as they are',
  }
}
