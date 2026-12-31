<script setup lang="ts">
import { Link, router, usePoll } from '@inertiajs/vue3'
import { ChevronRight, CircleCheck } from '@lucide/vue'
import { watch } from 'vue'
import ListingPagination from '@/components/cp/listing/ListingPagination.vue'
import CpPanel from '@/components/cp/page/CpPanel.vue'
import EmptyState from '@/components/cp/page/EmptyState.vue'
import PageHeader from '@/components/cp/page/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from '@/components/ui/collapsible'
import { timeAgo } from '@/lib/format'
import { usePreference } from '@/lib/preferences'

type Kind = 'link' | 'section' | 'fact' | 'picture' | 'title' | 'description'
type Place = { title: string; field: string; url: string }
type Problem = { message: string; places: Place[]; find: string | null; redirect: string | null }

const props = defineProps<{
  checked_at: string | null
  running: boolean
  kind: Kind | null
  tabs: { kind: Kind; total: number }[]
  rows: Problem[]
  pagination: { page: number; per_page: number; total: number; pages: number; per_page_options: number[] }
  can: { replace: boolean; redirect: boolean }
}>()

const TITLES: Record<Kind, string> = {
  link: 'Links that lead nowhere',
  section: 'Missing sections',
  fact: 'Missing site settings',
  picture: 'Pictures without alt text',
  title: 'Search titles',
  description: 'Descriptions',
}

const tabUrl = (kind: Kind) => `/cp/content-check?kind=${kind}`
const replaceUrl = (find: string) => `/cp/find-replace?${new URLSearchParams({ find, links: '1' })}`
const redirectUrl = (from: string) => `/cp/redirects?${new URLSearchParams({ from })}`

const perPage = usePreference('listings.content_check.per_page', props.pagination.per_page)
function show(page: number) {
  router.get('/cp/content-check', { kind: props.kind, page, per_page: perPage.value }, { preserveState: true })
}
function showPerPage(count: number) {
  perPage.value = count
  show(1)
}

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
      v-if="!tabs.length"
      :icon="CircleCheck"
      :title="checked_at ? 'Nothing needs attention' : 'Checking the site…'"
      description="Links inside the site, pictures without alt text, and search titles and descriptions show up here."
    />
    <template v-else>
      <nav
        aria-label="Kinds of problem"
        class="-mt-2 mb-4 flex flex-wrap items-center gap-x-4 border-b border-gray-200 text-sm text-gray-500 dark:border-gray-700"
      >
        <Link
          v-for="tab in tabs"
          :key="tab.kind"
          :href="tabUrl(tab.kind)"
          :aria-current="tab.kind === kind ? 'page' : undefined"
          :class="[
            'relative translate-y-px px-2 py-1 hover:text-gray-600 dark:hover:text-gray-400',
            tab.kind === kind &&
              'text-gray-900 after:absolute after:inset-x-0 after:bottom-0 after:h-px after:bg-black dark:text-gray-200 dark:after:bg-white',
          ]"
          >{{ TITLES[tab.kind] }} <span class="tabular-nums">({{ tab.total }})</span></Link
        >
        <Button v-if="kind === 'picture'" variant="link" size="sm" class="ms-auto" as-child>
          <Link href="/cp/media?alt=missing">Show them in the asset library</Link>
        </Button>
      </nav>

      <CpPanel flush>
        <ul>
          <li
            v-for="row in rows"
            :key="`${row.message}/${row.places[0].url}`"
            class="border-b border-gray-100 px-4.5 py-3 text-sm last:border-0 dark:border-gray-800"
          >
            <Collapsible v-slot="{ open }" :disabled="row.places.length === 1">
              <div class="flex flex-wrap items-center gap-x-4 gap-y-2">
                <div class="min-w-0 flex-1 basis-72">
                  <template v-if="row.places.length === 1">
                    <Link :href="row.places[0].url" class="font-medium text-gray-900 hover:underline dark:text-white">{{
                      row.places[0].title
                    }}</Link>
                    <span class="text-muted-foreground"> · {{ row.places[0].field }}</span>
                    <p class="break-words text-muted-foreground">{{ row.message }}</p>
                  </template>
                  <template v-else>
                    <p class="font-medium break-words text-gray-900 dark:text-white">{{ row.message }}</p>
                    <CollapsibleTrigger
                      class="flex items-center gap-1 text-muted-foreground hover:text-gray-900 dark:hover:text-white"
                    >
                      <ChevronRight :class="['size-3.5 transition-transform', open && 'rotate-90']" />
                      In {{ row.places.length }} places
                    </CollapsibleTrigger>
                  </template>
                </div>
                <Button v-if="row.find && can.replace" variant="outline" size="sm" as-child>
                  <Link :href="replaceUrl(row.find)">{{
                    row.places.length === 1 ? 'Replace link' : 'Replace everywhere'
                  }}</Link>
                </Button>
                <Button v-if="row.redirect && can.redirect" variant="outline" size="sm" as-child>
                  <Link :href="redirectUrl(row.redirect)">Add a redirect</Link>
                </Button>
                <Button v-if="row.places.length === 1" variant="outline" size="sm" as-child>
                  <Link :href="row.places[0].url" :aria-label="`Open ${row.places[0].title}`">Open</Link>
                </Button>
              </div>
              <CollapsibleContent v-if="row.places.length > 1">
                <ul class="mt-2 space-y-1.5 ps-4.5">
                  <li v-for="(place, index) in row.places" :key="index">
                    <Link :href="place.url" class="text-gray-900 hover:underline dark:text-white">{{
                      place.title
                    }}</Link>
                    <span class="text-muted-foreground"> · {{ place.field }}</span>
                  </li>
                </ul>
              </CollapsibleContent>
            </Collapsible>
          </li>
        </ul>
      </CpPanel>
      <ListingPagination
        :page="pagination.page"
        :per-page="pagination.per_page"
        :total="pagination.total"
        :pages="pagination.pages"
        :per-page-options="pagination.per_page_options"
        @page="show"
        @per-page="showPerPage"
      />
    </template>
  </div>
</template>
