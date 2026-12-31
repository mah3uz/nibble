<script setup lang="ts">
import { router } from '@inertiajs/vue3'
import CpIcon from '@/components/cp/icons/CpIcon.vue'
import { useActions } from '@/components/cp/actions/useActions'
import CpListing from '@/components/cp/listing/CpListing.vue'
import type { ListingProps } from '@/components/cp/listing/types'
import PageHeader from '@/components/cp/page/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { useBreadcrumbs } from '@/lib/breadcrumbs'
import { useConfirm } from '@/lib/confirm'

type TrashRow = { key: string; title: string | null; referrers: number }

const props = defineProps<{ listing: ListingProps; empty: boolean }>()
const confirm = useConfirm()
const { run } = useActions(() => props.listing.handle)
useBreadcrumbs([{ label: 'Trash' }])

function emptyTrash() {
  const { label, pagination } = props.listing
  const confirm = `Delete all ${label} (${pagination.total}) for good? This can't be undone.`
  run({ handle: 'empty', label: 'Delete for good', confirm, dangerous: true, bulk: false, fields: [] }, [])
}

async function purge(row: TrashRow) {
  const ok = await confirm({
    title: `Delete "${row.title ?? 'Untitled'}" for good?`,
    description: "This can't be undone.",
    confirmText: 'Delete for good',
    dangerous: true,
  })
  if (ok) router.delete(`/cp/trash/${row.key}/purge`)
}
</script>

<template>
  <div class="mx-auto max-w-5xl">
    <div v-if="empty" class="mx-auto max-w-md py-14">
      <h1 class="mb-8 flex items-center justify-center gap-3 text-[25px] font-medium">
        <CpIcon name="trash" class="size-5 text-gray-500" />Trash
      </h1>
      <div class="rounded-2xl bg-gray-150 p-1.5 dark:bg-gray-950/35">
        <p class="rounded-xl bg-white p-5 text-sm shadow-ui-sm dark:bg-gray-900">
          The trash is empty. Deleted entries, terms and assets wait here, where they can be restored or deleted for
          good.
        </p>
      </div>
    </div>

    <template v-else>
      <PageHeader title="Trash" icon="trash">
        <template #actions>
          <Button v-if="listing.pagination.total" variant="outline" @click="emptyTrash">Empty trash</Button>
        </template>
      </PageHeader>
      <CpListing :listing="listing" :exportable="false">
        <template #cell-title="{ row }">
          <span class="font-medium">{{ (row.title as string | null) ?? 'Untitled' }}</span>
          <span v-if="row.referrers" class="block text-xs text-amber-700 dark:text-amber-400">
            Used by {{ row.referrers }} other {{ row.referrers === 1 ? 'item' : 'items' }}
          </span>
        </template>
        <template #cell-group="{ value }">
          <span class="text-sm text-gray-600 capitalize dark:text-gray-400">{{ value }}</span>
        </template>
        <template #row-actions="{ row }">
          <div class="flex justify-end gap-2">
            <Button variant="outline" size="sm" @click="router.post(`/cp/trash/${row.key}/restore`)">Restore</Button>
            <Button variant="ghost" size="sm" class="text-destructive" @click="purge(row as unknown as TrashRow)">
              Delete
            </Button>
          </div>
        </template>
      </CpListing>
    </template>
  </div>
</template>
