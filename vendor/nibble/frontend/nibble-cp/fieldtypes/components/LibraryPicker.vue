<script setup lang="ts">
import { useDebounceFn } from '@vueuse/core'
import { computed, onMounted, ref, watch } from 'vue'
import CpIcon from '@/components/cp/icons/CpIcon.vue'
import { Badge } from '@/components/ui/badge'
import { Command, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from '@/components/ui/command'
import { statusLabel } from '@/lib/format'
import { searchLibrary, usedBy, type SharedSummary } from '../library'
import type { PublishSet } from '../types'

const props = defineProps<{ sets: PublishSet[]; locale?: string }>()
const emit = defineEmits<{ pick: [block: SharedSummary] }>()

const query = ref('')
const blocks = ref<SharedSummary[]>([])
const loading = ref(true)
const failed = ref<string | null>(null)
const kinds = computed(() =>
  props.sets
    .map((set) => ({ set, blocks: blocks.value.filter((block) => block.set === set.handle) }))
    .filter((kind) => kind.blocks.length),
)
const empty = computed(() => {
  if (loading.value) return 'Loading…'
  if (failed.value) return failed.value
  return query.value
    ? 'Nothing matches.'
    : 'Nothing is shared yet. Use “Save to library” on a block to keep it here and show it on other pages.'
})

async function load() {
  const asked = query.value
  loading.value = true
  failed.value = null
  try {
    const found = await searchLibrary(
      props.sets.map((set) => set.handle),
      props.locale,
      asked,
    )
    if (asked === query.value) blocks.value = found
  } catch (error) {
    failed.value = (error as Error).message
    blocks.value = []
  } finally {
    loading.value = false
  }
}
const search = useDebounceFn(load, 200)
onMounted(load)
watch(query, search)
</script>

<template>
  <Command v-model:search-term="query" :filter-function="(list: unknown[]) => list">
    <CommandInput placeholder="Search the library…" />
    <CommandList class="max-h-96">
      <p v-if="!kinds.length" role="status" class="px-4 py-6 text-center text-sm text-muted-foreground">{{ empty }}</p>
      <CommandEmpty class="hidden" />
      <CommandGroup v-for="kind in kinds" :key="kind.set.handle" :heading="kind.set.display">
        <CommandItem v-for="block in kind.blocks" :key="block.id" :value="block.id" @select="emit('pick', block)">
          <CpIcon :name="kind.set.icon ?? 'library'" class="size-4 text-muted-foreground" />
          <span class="min-w-0 flex-1">
            <span class="block truncate">{{ block.title }}</span>
            <span class="block truncate text-xs text-muted-foreground">
              {{ usedBy(block.used_by) }}<template v-if="block.preview"> · {{ block.preview }}</template>
            </span>
          </span>
          <Badge v-if="!block.live" variant="secondary">{{ statusLabel(block.status ?? 'draft') }}</Badge>
        </CommandItem>
      </CommandGroup>
    </CommandList>
  </Command>
</template>
