<script setup lang="ts">
import { Link, router, usePoll } from '@inertiajs/vue3'
import { computed, reactive, ref, watch } from 'vue'
import CpPanel from '@/components/cp/page/CpPanel.vue'
import PageHeader from '@/components/cp/page/PageHeader.vue'
import { Alert, AlertDescription } from '@/components/ui/alert'
import { Button } from '@/components/ui/button'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'

type Report = {
  rows: number
  added: number
  changed: number
  unchanged: number
  drafts: number
  refused: number
  changes: { row: number; title: string; new: boolean; fields: string[] }[]
  problems: { row: number; title: string | null; message: string }[]
}

const props = defineProps<{
  list: { resource: string; title: string; entries: boolean; url: string }
  url: string
  filename: string
  stage: 'matching' | 'checking' | 'checked' | 'importing' | 'done'
  error: string | null
  report: Report | null
  total: number
  headers: { name: string; samples: string[] }[]
  columns: { handle: string; label: string }[]
  keys: string[]
  mapping: Record<string, string>
  identity: string | null
}>()

const SKIP = 'skip'
const ID = { handle: 'id', label: 'ID' }
const choices = computed(() => [ID, ...props.columns])
const label = (handle: string) => choices.value.find((column) => column.handle === handle)?.label ?? handle

const mapping = reactive(
  Object.fromEntries(props.headers.map((_, index) => [index, props.mapping[String(index)] ?? SKIP])) as Record<
    number,
    string
  >,
)
const mapped = computed(() => Object.values(mapping).filter((handle) => handle !== SKIP))
const repeated = computed(() => mapped.value.filter((handle, index) => mapped.value.indexOf(handle) !== index))
const keyChoices = computed(() => props.keys.filter((handle) => mapped.value.includes(handle)))
const key = ref(props.identity ?? '')
watch(
  keyChoices,
  (handles) => {
    if (!handles.includes(key.value)) key.value = handles[0] ?? ''
  },
  { immediate: true },
)

const working = computed(() => props.stage === 'checking' || props.stage === 'importing')
const noun = (count: number) =>
  props.list.entries ? (count === 1 ? 'entry' : 'entries') : count === 1 ? 'term' : 'terms'
const toSave = computed(() => (props.report ? props.report.added + props.report.changed : 0))

const { start, stop } = usePoll(1500, {}, { autoStart: false })
watch(working, (now) => (now ? start() : stop()), { immediate: true })

function send(confirm: boolean) {
  const chosen = Object.fromEntries(Object.entries(mapping).filter(([, handle]) => handle !== SKIP))
  router.patch(
    props.url,
    { mapping: chosen, key: key.value, confirm: confirm ? '1' : '0' },
    { preserveState: true, preserveScroll: true },
  )
}
</script>

<template>
  <div>
    <PageHeader
      :title="`Import into ${list.title}`"
      :breadcrumbs="[{ label: list.title, url: list.url }, { label: 'Import' }]"
    />
    <Alert v-if="error" variant="destructive" class="mb-6"
      ><AlertDescription>{{ error }}</AlertDescription></Alert
    >

    <p v-if="working" role="status" class="mb-6 text-sm text-muted-foreground">
      {{ stage === 'checking' ? 'Checking' : 'Importing' }} {{ total }} rows… You can leave this page and come back.
    </p>

    <template v-if="report">
      <CpPanel :title="stage === 'done' ? 'Imported' : 'What this would do'">
        <div class="space-y-4 text-sm">
          <ul class="space-y-1">
            <li>
              <strong>{{ report.added }}</strong> {{ noun(report.added) }} added{{
                list.entries && report.added ? ', as drafts' : ''
              }}
            </li>
            <li>
              <strong>{{ report.changed }}</strong> {{ noun(report.changed) }} changed{{
                report.drafts ? `, ${report.drafts} of them live: their changes wait in a draft` : ''
              }}
            </li>
            <li>
              <strong>{{ report.unchanged }}</strong> left as they are
            </li>
            <li>
              <strong>{{ report.refused }}</strong> {{ report.refused === 1 ? 'row' : 'rows' }} refused
            </li>
          </ul>
          <div v-if="stage === 'checked'" class="flex gap-2">
            <Button :disabled="!toSave" @click="send(true)">Import {{ toSave }} {{ noun(toSave) }}</Button>
            <Button variant="ghost" as-child><Link :href="list.url">Cancel</Link></Button>
          </div>
          <Button v-if="stage === 'done'" as-child
            ><Link :href="list.url">Go to {{ list.title }}</Link></Button
          >
        </div>
      </CpPanel>

      <CpPanel
        v-if="report.problems.length"
        title="Refused rows"
        :description="
          report.refused > report.problems.length ? `The first ${report.problems.length} are listed.` : undefined
        "
        flush
      >
        <ul class="text-sm">
          <li
            v-for="problem in report.problems"
            :key="problem.row"
            class="border-b border-gray-100 px-4.5 py-3 last:border-0 dark:border-gray-800"
          >
            <span class="font-medium">Row {{ problem.row }}{{ problem.title ? ` · ${problem.title}` : '' }}</span>
            <p class="text-muted-foreground">{{ problem.message }}</p>
          </li>
        </ul>
      </CpPanel>

      <CpPanel
        v-if="report.changes.length"
        title="Changes"
        :description="toSave > report.changes.length ? `The first ${report.changes.length} are listed.` : undefined"
        flush
      >
        <ul class="text-sm">
          <li
            v-for="change in report.changes"
            :key="change.row"
            class="border-b border-gray-100 px-4.5 py-3 last:border-0 dark:border-gray-800"
          >
            <span class="font-medium">{{ change.title }}</span>
            <span class="text-muted-foreground"> · {{ change.new ? 'new' : change.fields.join(', ') }}</span>
          </li>
        </ul>
      </CpPanel>
    </template>

    <CpPanel v-if="stage === 'matching' || stage === 'checked'" :title="`Match the columns of ${filename}`">
      <form class="space-y-6 text-sm" @submit.prevent="send(false)">
        <ul class="space-y-4">
          <li
            v-for="(header, index) in headers"
            :key="index"
            class="grid items-center gap-2 sm:grid-cols-[1fr_16rem] sm:gap-6"
          >
            <div class="min-w-0">
              <Label :for="`column-${index}`">{{ header.name }}</Label>
              <p class="truncate text-muted-foreground">{{ header.samples.join(' · ') || 'Empty' }}</p>
            </div>
            <Select v-model="mapping[index]">
              <SelectTrigger :id="`column-${index}`" class="w-full"><SelectValue /></SelectTrigger>
              <SelectContent>
                <SelectItem :value="SKIP">Don't import</SelectItem>
                <SelectItem v-for="column in choices" :key="column.handle" :value="column.handle">{{
                  column.label
                }}</SelectItem>
              </SelectContent>
            </Select>
          </li>
        </ul>
        <p v-if="repeated.length" class="text-destructive" role="alert">
          {{ label(repeated[0]!) }} is matched to more than one column.
        </p>
        <div class="max-w-md space-y-2 border-t pt-5">
          <Label for="import-key">Rows are the same {{ noun(1) }} when they share the same</Label>
          <Select v-model="key" :disabled="!keyChoices.length">
            <SelectTrigger id="import-key" class="w-full"
              ><SelectValue placeholder="Match a column first"
            /></SelectTrigger>
            <SelectContent>
              <SelectItem v-for="handle in keyChoices" :key="handle" :value="handle">{{ label(handle) }}</SelectItem>
            </SelectContent>
          </Select>
          <p class="text-muted-foreground">A row that matches nothing here is added.</p>
        </div>
        <Button
          type="submit"
          :variant="stage === 'checked' ? 'outline' : 'default'"
          :disabled="!key || !!repeated.length"
        >
          {{ stage === 'checked' ? 'Check again' : 'Check the file' }}
        </Button>
      </form>
    </CpPanel>
  </div>
</template>
