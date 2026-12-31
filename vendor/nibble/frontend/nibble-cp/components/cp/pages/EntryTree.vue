<script setup lang="ts">
import { Link, router } from '@inertiajs/vue3'
import { useSortable } from '@vueuse/integrations/useSortable'
import { ref, useTemplateRef } from 'vue'
import { MoreHorizontal } from '@lucide/vue'
import CpIcon from '@/components/cp/icons/CpIcon.vue'
import { Button } from '@/components/ui/button'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '@/components/ui/dropdown-menu'
import { moved, type Place } from '@/lib/order'
import { statusLabel } from '@/lib/format'

export type TreeNode = {
  id: number
  title: string | null
  status: string
  uri: string | null
  parent_id: number | null
  edit_url: string
  children: TreeNode[]
}

const props = defineProps<{ nodes: TreeNode[]; collection: string; depth?: number }>()
const list = ref<TreeNode[]>(props.nodes)
const DOT: Record<string, string> = {
  published: 'bg-green-400',
  scheduled: 'bg-amber-400',
  in_review: 'bg-sky-400',
  approved: 'bg-sky-400',
}
const container = useTemplateRef<HTMLElement>('container')

useSortable(container, list, {
  handle: '[data-drag]',
  animation: 150,
  forceFallback: true,
  fallbackOnBody: true,
  dragClass: 'sortable-drag-clone',
  ghostClass: 'sortable-ghost-placeholder',
  onUpdate: save,
})

function save() {
  router.post(
    `/cp/collections/${props.collection}/entries/reorder`,
    {
      order: list.value.map((node) => ({ id: node.id, parent_id: node.parent_id })),
    },
    { preserveScroll: true },
  )
}

function place(index: number, to: Place) {
  list.value = moved(list.value, index, to)
  save()
}

const PLACES: { to: Place; label: string }[] = [
  { to: 'top', label: 'Move to top' },
  { to: 'up', label: 'Move up' },
  { to: 'down', label: 'Move down' },
  { to: 'bottom', label: 'Move to bottom' },
]
const isStuck = (index: number, to: Place) =>
  to === 'top' || to === 'up' ? index === 0 : index === list.value.length - 1
</script>

<template>
  <ul ref="container" class="space-y-1" :class="depth ? 'ms-6 mt-1' : ''" role="list">
    <li v-for="(node, index) in list" :key="node.id">
      <div
        class="flex rounded-xl bg-white text-xs shadow-sm ring-1 ring-black/2 dark:bg-gray-800 dark:shadow-none dark:ring-0"
      >
        <button
          type="button"
          data-drag
          class="flex w-6 shrink-0 cursor-grab items-center justify-center rounded-s-xl text-gray-400 hover:text-gray-600 dark:text-gray-500 dark:hover:text-gray-300"
          :aria-label="`Reorder ${node.title}`"
        >
          <CpIcon name="drag-dots" class="h-4.25 w-1.75" />
        </button>
        <div class="flex min-w-0 flex-1 items-center gap-2 px-1.5 sm:gap-3">
          <div class="flex min-w-0 grow items-center gap-2 py-3 sm:gap-3">
            <span :class="['size-2 shrink-0 rounded-full', DOT[node.status] ?? 'bg-gray-300 dark:bg-gray-600']" />
            <span class="sr-only">{{ statusLabel(node.status) }}</span>
            <Link
              :href="node.edit_url"
              class="truncate text-sm font-medium text-gray-900 hover:underline dark:text-white"
              >{{ node.title ?? 'Untitled' }}</Link
            >
          </div>
          <span
            v-if="node.uri"
            class="me-2 hidden truncate rounded-[0.1875rem] border border-gray-300 bg-gray-50 px-1.25 font-mono text-2xs text-gray-700 sm:inline dark:border-gray-700 dark:bg-gray-800 dark:text-gray-100"
            >{{ node.uri }}</span
          >
          <DropdownMenu v-if="list.length > 1">
            <DropdownMenuTrigger as-child>
              <Button variant="ghost" size="icon-sm" :aria-label="`Move ${node.title ?? 'Untitled'}`"
                ><MoreHorizontal
              /></Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end">
              <DropdownMenuItem
                v-for="option in PLACES"
                :key="option.to"
                :disabled="isStuck(index, option.to)"
                @select="place(index, option.to)"
                >{{ option.label }}</DropdownMenuItem
              >
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
      </div>
      <EntryTree
        v-if="node.children.length"
        :nodes="node.children"
        :collection="collection"
        :depth="(depth ?? 0) + 1"
      />
    </li>
  </ul>
</template>
