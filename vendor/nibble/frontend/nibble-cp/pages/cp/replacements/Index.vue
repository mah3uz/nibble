<script setup lang="ts">
import { Link, router } from '@inertiajs/vue3'
import { ChevronDown, SearchX } from '@lucide/vue'
import { computed, reactive, ref, watch } from 'vue'
import CpPanel from '@/components/cp/page/CpPanel.vue'
import EmptyState from '@/components/cp/page/EmptyState.vue'
import PageHeader from '@/components/cp/page/PageHeader.vue'
import LinkUrlInput from '@/components/LinkUrlInput.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import {
  DropdownMenu,
  DropdownMenuCheckboxItem,
  DropdownMenuContent,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { timeAgo } from '@/lib/format'
import { matchesLabel, pages, STATUS, type RunSummary } from './types'

type Match = { key: string; field: string; before: string; match: string; after: string; draft: boolean }
type Group = { key: string; title: string; url: string; live: boolean; matches: Match[] }

const props = defineProps<{
  sources: { value: string; label: string }[]
  search: { find: string; replace: string; match_case: boolean; whole_words: boolean; links: boolean; in: string[] }
  found: { total: number; truncated: boolean; limit: number; problem: string | null; groups: Group[] } | null
  recent: RunSummary[]
}>()

const form = reactive({ ...props.search, in: [...props.search.in] })
const busy = ref(false)
const where = computed(() => {
  if (!form.in.length) return 'Everywhere'
  const labels = props.sources.filter((source) => form.in.includes(source.value)).map((source) => source.label)
  return labels.length > 2 ? `${labels.length} chosen` : labels.join(', ')
})
function toggleSource(value: string, on: boolean) {
  form.in = on ? [...form.in, value] : form.in.filter((chosen) => chosen !== value)
}

const leftOut = ref(new Set<string>())
watch(
  () => props.found,
  () => (leftOut.value = new Set()),
)
const id = (group: Group, match: Match) => `${group.key}/${match.key}`
const kept = (group: Group) => group.matches.filter((match) => !leftOut.value.has(id(group, match)))
function toggle(ids: string[], on: boolean) {
  const next = new Set(leftOut.value)
  ids.forEach((one) => (on ? next.delete(one) : next.add(one)))
  leftOut.value = next
}
const groupState = (group: Group) => {
  const count = kept(group).length
  return count === 0 ? false : count === group.matches.length ? true : 'indeterminate'
}

const chosen = computed(() =>
  Object.fromEntries(
    (props.found?.groups ?? [])
      .map((group) => [group.key, kept(group).map((match) => match.key)] as const)
      .filter(([, keys]) => keys.length),
  ),
)
const chosenMatches = computed(() => Object.values(chosen.value).reduce((sum, keys) => sum + keys.length, 0))
const chosenPlaces = computed(() => Object.keys(chosen.value).length)
const live = computed(() => (props.found?.groups ?? []).filter((group) => group.live && chosen.value[group.key]).length)
const drafts = computed(() => chosenPlaces.value - live.value)
const outcome = computed(() =>
  [live.value && `${pages(live.value)} saved at once`, drafts.value && `${pages(drafts.value)} saved as a draft`]
    .filter(Boolean)
    .join(', '),
)
// What is ticked was listed for this search, so changing the search asks for a new list first.
const stale = computed(() =>
  (['find', 'replace', 'match_case', 'whole_words', 'links'] as const).some((key) => form[key] !== props.search[key]),
)

const flags = () => ({
  match_case: form.match_case ? '1' : '0',
  whole_words: form.whole_words ? '1' : '0',
  links: form.links ? '1' : '0',
})
function find() {
  router.get(
    '/cp/find-replace',
    { find: form.find, replace: form.replace, ...flags(), in: form.in },
    { preserveState: true, onStart: () => (busy.value = true), onFinish: () => (busy.value = false) },
  )
}
function replace() {
  router.post(
    '/cp/find-replace',
    { find: form.find, replace: form.replace, ...flags(), matches: chosen.value },
    { onStart: () => (busy.value = true), onFinish: () => (busy.value = false) },
  )
}
</script>

<template>
  <div>
    <PageHeader title="Find and replace" icon="replace" :breadcrumbs="[{ label: 'Find and replace' }]" />

    <CpPanel>
      <form class="space-y-5 text-sm" @submit.prevent="find">
        <div class="grid gap-5 sm:grid-cols-2">
          <div class="space-y-2">
            <Label for="find">{{ form.links ? 'Find links to' : 'Find' }}</Label>
            <Input
              id="find"
              v-model="form.find"
              required
              autocomplete="off"
              :placeholder="form.links ? '/old-page' : undefined"
            />
          </div>
          <div class="space-y-2">
            <Label for="replace">Replace with</Label>
            <LinkUrlInput
              v-if="form.links"
              id="replace"
              v-model="form.replace"
              placeholder="/new-page"
              @submit="find"
            />
            <Input v-else id="replace" v-model="form.replace" autocomplete="off" />
          </div>
        </div>
        <div class="flex flex-wrap items-center gap-x-6 gap-y-3">
          <label class="flex items-center gap-2"><Checkbox v-model="form.links" /> Links, not words</label>
          <template v-if="!form.links">
            <label class="flex items-center gap-2"><Checkbox v-model="form.match_case" /> Match case</label>
            <label class="flex items-center gap-2"><Checkbox v-model="form.whole_words" /> Whole words</label>
          </template>
          <DropdownMenu>
            <DropdownMenuTrigger as-child>
              <Button type="button" variant="outline" size="sm"
                ><span class="text-muted-foreground">In</span> {{ where }} <ChevronDown class="size-3.5"
              /></Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start">
              <DropdownMenuCheckboxItem
                v-for="source in sources"
                :key="source.value"
                :model-value="form.in.includes(source.value)"
                @update:model-value="(on: boolean) => toggleSource(source.value, on)"
                @select.prevent
                >{{ source.label }}</DropdownMenuCheckboxItem
              >
            </DropdownMenuContent>
          </DropdownMenu>
          <Button type="submit" class="ms-auto" :disabled="!form.find || busy">Find</Button>
        </div>
      </form>
    </CpPanel>

    <template v-if="found">
      <EmptyState
        v-if="!found.total"
        :icon="SearchX"
        title="No matches"
        :description="
          search.links
            ? 'Only content you may edit is searched, and menus aren’t. A link to a page finds every way of writing its address.'
            : 'Only text you may edit is searched. Links, addresses and slugs are left alone.'
        "
      />
      <EmptyState
        v-else-if="found.truncated"
        :icon="SearchX"
        :title="`More than ${found.limit.toLocaleString()} matches`"
        description="Search for more words, or in fewer places."
      />
      <template v-else>
        <div
          class="sticky top-14 z-10 mb-4 flex flex-wrap items-center gap-3 rounded-lg border bg-white px-4 py-3 text-sm shadow-sm dark:bg-gray-850"
        >
          <p role="status">
            <strong>{{ matchesLabel(found.total) }}</strong> in {{ pages(found.groups.length) }}
            <span v-if="found.problem && !stale" class="text-muted-foreground"> · {{ found.problem }}</span>
            <span v-else-if="outcome && !stale" class="text-muted-foreground"> · {{ outcome }}</span>
            <span v-if="stale" class="text-muted-foreground"> · Find again to use what you changed</span>
          </p>
          <Button class="ms-auto" :disabled="!chosenMatches || stale || busy || !!found.problem" @click="replace">{{
            search.replace || search.links
              ? `Replace ${matchesLabel(chosenMatches)}`
              : `Remove ${matchesLabel(chosenMatches)}`
          }}</Button>
        </div>
        <CpPanel v-for="group in found.groups" :key="group.key" flush>
          <template #title>
            <label class="flex min-w-0 items-center gap-3">
              <Checkbox
                :model-value="groupState(group)"
                @update:model-value="
                  (on) =>
                    toggle(
                      group.matches.map((match) => id(group, match)),
                      on === true,
                    )
                "
              />
              <span class="truncate">{{ group.title }}</span>
            </label>
          </template>
          <template #actions>
            <Button variant="ghost" size="sm" as-child><Link :href="group.url">Open</Link></Button>
          </template>
          <ul class="text-sm">
            <li
              v-for="match in group.matches"
              :key="match.key"
              class="border-b border-gray-100 last:border-0 dark:border-gray-800"
            >
              <label class="flex items-start gap-3 px-4.5 py-3">
                <Checkbox
                  class="mt-0.5"
                  :model-value="!leftOut.has(id(group, match))"
                  @update:model-value="(on) => toggle([id(group, match)], on === true)"
                />
                <span class="min-w-0">
                  <span class="block text-xs text-muted-foreground"
                    >{{ match.field }}{{ match.draft ? ' · in its draft' : '' }}</span
                  >
                  <span class="break-words"
                    >{{ match.before }}<del class="rounded-sm bg-red-100 px-0.5 dark:bg-red-950">{{ match.match }}</del
                    ><ins
                      v-if="search.replace"
                      class="ms-0.5 rounded-sm bg-green-100 px-0.5 no-underline dark:bg-green-950"
                      >{{ search.replace }}</ins
                    >{{ match.after }}</span
                  >
                </span>
              </label>
            </li>
          </ul>
        </CpPanel>
      </template>
    </template>

    <CpPanel v-if="!found && recent.length" title="Your recent replacements" flush>
      <ul class="text-sm">
        <li v-for="run in recent" :key="run.id" class="border-b border-gray-100 last:border-0 dark:border-gray-800">
          <Link :href="run.url" class="flex flex-wrap items-baseline gap-x-3 px-4.5 py-3 hover:bg-muted/50">
            <span class="min-w-0 truncate font-medium">“{{ run.find }}” → “{{ run.replace }}”</span>
            <span class="text-muted-foreground"
              >{{ STATUS[run.status] }} · {{ pages(run.changed) }} · {{ timeAgo(run.at) }}</span
            >
          </Link>
        </li>
      </ul>
    </CpPanel>
  </div>
</template>
