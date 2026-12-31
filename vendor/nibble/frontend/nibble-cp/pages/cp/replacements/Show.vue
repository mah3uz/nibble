<script setup lang="ts">
import { Link, router, usePoll } from '@inertiajs/vue3'
import { computed, watch } from 'vue'
import CpPanel from '@/components/cp/page/CpPanel.vue'
import PageHeader from '@/components/cp/page/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { pages, STATUS, type RunSummary } from './types'

const props = defineProps<{
  run: RunSummary & {
    working: boolean
    undoable: boolean
    asked: number
    problems: { title: string; message: string; url: string | null }[]
    changes: { title: string; url: string; live: boolean }[]
  }
}>()

const { start, stop } = usePoll(1500, {}, { autoStart: false })
watch(
  () => props.run.working,
  (working) => (working ? start() : stop()),
  { immediate: true },
)

const status = computed(() => {
  const { status, changed, asked } = props.run
  if (status === 'running') return `Replacing in ${pages(asked)}. You can leave this page and come back.`
  if (status === 'undoing') return `Putting back ${pages(changed)}. You can leave this page and come back.`
  return `${STATUS[status]} in ${pages(changed)}.`
})
</script>

<template>
  <div>
    <PageHeader
      :title="`“${run.find}” → “${run.replace}”`"
      icon="replace"
      :breadcrumbs="[{ label: 'Find and replace', url: '/cp/find-replace' }, { label: 'Result' }]"
    >
      <template #actions>
        <Button v-if="run.undoable" variant="outline" @click="router.post(`${run.url}/undo`)">Undo all</Button>
        <Button as-child><Link href="/cp/find-replace">Find something else</Link></Button>
      </template>
    </PageHeader>

    <p role="status" class="mb-6 text-sm text-muted-foreground">{{ status }}</p>

    <CpPanel v-if="run.problems.length" title="Left as they were" flush>
      <ul class="text-sm">
        <li
          v-for="(problem, index) in run.problems"
          :key="index"
          class="border-b border-gray-100 px-4.5 py-3 last:border-0 dark:border-gray-800"
        >
          <Link v-if="problem.url" :href="problem.url" class="font-medium hover:underline">{{ problem.title }}</Link>
          <p class="text-muted-foreground">{{ problem.message }}</p>
        </li>
      </ul>
    </CpPanel>

    <CpPanel v-if="run.changes.length" title="Changed" flush>
      <ul class="text-sm">
        <li
          v-for="change in run.changes"
          :key="change.url"
          class="flex items-baseline justify-between gap-3 border-b border-gray-100 px-4.5 py-3 last:border-0 dark:border-gray-800"
        >
          <Link :href="change.url" class="min-w-0 truncate font-medium hover:underline">{{ change.title }}</Link>
          <span class="shrink-0 text-muted-foreground">{{ change.live ? 'Saved' : 'In a draft' }}</span>
        </li>
      </ul>
    </CpPanel>
  </div>
</template>
