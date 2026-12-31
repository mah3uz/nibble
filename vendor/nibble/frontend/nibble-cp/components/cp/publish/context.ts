export type { PublishBlueprint, PublishField, PublishSection, PublishTab } from '@nibble-cp/fieldtypes/types'

export type RecordStatus = 'draft' | 'in_review' | 'approved' | 'scheduled' | 'published' | 'unpublished'

export type EditMeta = {
  id: number | null
  status: RecordStatus
  ended?: boolean
  live: boolean
  lock_version: number
  permalink: string | null
  locale?: string
  updated_at: string | null
  updated_by: string | null
  workflow: 'simple' | 'review'
  workflow_status: RecordStatus | null
}

export type DraftMeta = { updated_at: string; user: string | null; stale: boolean } | null

export type Can = { edit: boolean; publish: boolean; delete: boolean; review: boolean }

export type Usage = { total: number; items: { title: string; label: string; edit_url: string | null }[] }

export type EditUrls = {
  update: string
  publish: string | null
  unpublish: string | null
  submit: string | null
  approve: string | null
  reject: string | null
  discard: string | null
  trash: string | null
  duplicate?: string | null
  preview: string | null
  versions: string | null
  comments: string | null
  listing: string
  create_another: string | null
}
