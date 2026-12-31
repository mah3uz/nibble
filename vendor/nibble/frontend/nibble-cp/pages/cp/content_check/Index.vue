<script setup lang="ts">
import { Link, router, usePoll } from '@inertiajs/vue3'
import { CircleCheck } from '@lucide/vue'
import { computed, watch } from 'vue'
import CpPanel from '@/components/cp/page/CpPanel.vue'
import EmptyState from '@/components/cp/page/EmptyState.vue'
import PageHeader from '@/components/cp/page/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { timeAgo } from '@/lib/format'

type Kind = 'link' | 'section' | 'fact' | 'picture' | 'description'
type Row = { title: string; field: string; message: string; url: string }

const props = defineProps<{
  checked_at: string | null
  running: boolean
  groups: { kind: Kind; total: number; rows: Row[] }[]
}>()

const TITLES: Record<Kind, string> = {
  link: 'Links that lead nowhere',
  section: 'Links to a missing section',
  fact: 'Site settings that no longer exist',
  picture: 'Pictures without alt text',
  description: 'Pages without a description of their own',
}

const found = computed(() => props.groups.filter((group) => group.total > 0))
const { start, stop } = usePoll(2000, {}, { autoStart: false })
watch(
  () => props.running,
  (running) => (running ? start() : stop()),
  { immediate: true },
)
</script>

<template>
  <div>
    <PageHeader title="Content check" icon="clipboard" :breadcrumbs="[{ label: 'Content check' }]">
      <template #actions>
        <span class="text-sm text-muted-foreground" role="status">
          {{ running ? 'Checking…' : checked_at ? `Checked ${timeAgo(checked_at)}` : '' }}
        </span>
        <Button :disabled="running" @click="router.post('/cp/content-check')">Check again</Button>
      </template>
    </PageHeader>

    <EmptyState
      v-if="!found.length"
      :icon="CircleCheck"
      :title="checked_at ? 'Nothing needs attention' : 'Checking the site…'"
      description="Links inside the site, pictures without alt text and pages without a description show up here."
    />
    <CpPanel
      v-for="group in found"
      :key="group.kind"
      :title="`${TITLES[group.kind]} (${group.total})`"
      :description="group.total > group.rows.length ? `The first ${group.rows.length} are listed.` : undefined"
      flush
    >
      <ul>
        <li
          v-for="(row, index) in group.rows"
          :key="index"
          class="flex items-center gap-4 border-b border-gray-100 px-4.5 py-3 text-sm last:border-0 dark:border-gray-800"
        >
          <div class="min-w-0 flex-1">
            <Link :href="row.url" class="font-medium text-gray-900 hover:underline dark:text-white">{{
              row.title
            }}</Link>
            <span class="text-muted-foreground"> · {{ row.field }}</span>
            <p class="break-words text-muted-foreground">{{ row.message }}</p>
          </div>
          <Button variant="outline" size="sm" as-child>
            <Link :href="row.url" :aria-label="`Open ${row.title}`">Open</Link>
          </Button>
        </li>
      </ul>
    </CpPanel>
  </div>
</template>
