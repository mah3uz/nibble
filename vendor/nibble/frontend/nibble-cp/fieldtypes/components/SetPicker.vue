<script setup lang="ts">
import { ClipboardPaste, Plus } from '@lucide/vue'
import { computed, ref } from 'vue'
import CpIcon from '@/components/cp/icons/CpIcon.vue'
import { Button } from '@/components/ui/button'
import {
  Command,
  CommandEmpty,
  CommandGroup,
  CommandInput,
  CommandItem,
  CommandList,
  CommandSeparator,
} from '@/components/ui/command'
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'
import { usePreference } from '@/lib/preferences'
import { useLibrary, type SharedSummary } from '../library'
import { pasteTarget, useCopiedSet } from '../setClipboard'
import type { PublishSetGroup } from '../types'
import LibraryPicker from './LibraryPicker.vue'

const SEARCH_FROM = 9

const props = defineProps<{
  groups: PublishSetGroup[]
  disabled?: boolean
  label?: string
  iconOnly?: boolean
  canPaste?: boolean
}>()
const emit = defineEmits<{ pick: [handle: string]; pickShared: [block: SharedSummary]; paste: [] }>()

const open = ref(false)
const tab = ref<'new' | 'library'>('new')
const { canView, locale } = useLibrary()
const copied = useCopiedSet()
const pasteable = computed(() => (props.canPaste ? pasteTarget(props.groups, copied.value) : null))
const sets = computed(() => props.groups.flatMap((group) => group.sets))
const shareable = computed(() => (canView.value ? sets.value.filter((set) => set.library) : []))
const only = computed(() =>
  sets.value.length === 1 && !pasteable.value && !shareable.value.length ? sets.value[0] : null,
)
const hasPictures = computed(() => sets.value.some((set) => set.preview_image))
const view = usePreference<'grid' | 'list'>('blocks.view', 'grid')
const asGrid = computed(() => hasPictures.value && view.value === 'grid')

function pick(handle: string) {
  open.value = false
  emit('pick', handle)
}

function pickShared(block: SharedSummary) {
  open.value = false
  emit('pickShared', block)
}

function paste() {
  open.value = false
  emit('paste')
}
</script>

<template>
  <Button
    v-if="only"
    type="button"
    variant="outline"
    :size="iconOnly ? 'icon-sm' : 'sm'"
    :disabled="disabled"
    :aria-label="iconOnly ? (label ?? `Add ${only.display}`) : undefined"
    @click="pick(only.handle)"
  >
    <Plus /><template v-if="!iconOnly">{{ label || `Add ${only.display}` }}</template>
  </Button>
  <Popover v-else v-model:open="open">
    <PopoverTrigger as-child>
      <Button
        type="button"
        variant="outline"
        :size="iconOnly ? 'icon-sm' : 'sm'"
        :disabled="disabled"
        :aria-label="iconOnly ? (label ?? 'Add block') : undefined"
      >
        <Plus /><template v-if="!iconOnly">{{ label || 'Add block' }}</template>
      </Button>
    </PopoverTrigger>
    <PopoverContent align="start" class="w-md max-w-[calc(100vw-2rem)] gap-0 p-0">
      <div v-if="shareable.length || hasPictures" class="flex items-center justify-between gap-2 border-b p-2">
        <Tabs v-if="shareable.length" v-model="tab">
          <TabsList>
            <TabsTrigger value="new">New block</TabsTrigger>
            <TabsTrigger value="library">Library</TabsTrigger>
          </TabsList>
        </Tabs>
        <span v-else class="px-2 text-sm font-medium">Blocks</span>
        <ToggleGroup
          v-if="hasPictures && tab === 'new'"
          type="single"
          variant="outline"
          size="sm"
          :model-value="view"
          @update:model-value="(value) => value && (view = value as 'grid' | 'list')"
        >
          <ToggleGroupItem value="grid" aria-label="Show pictures"><CpIcon name="layout-grid" /></ToggleGroupItem>
          <ToggleGroupItem value="list" aria-label="Show a list"><CpIcon name="layout-list" /></ToggleGroupItem>
        </ToggleGroup>
      </div>
      <LibraryPicker
        v-if="shareable.length && tab === 'library'"
        :sets="shareable"
        :locale="locale()"
        @pick="pickShared"
      />
      <Command v-else>
        <CommandInput v-if="sets.length >= SEARCH_FROM" placeholder="Search…" />
        <CommandList class="max-h-[min(28rem,60vh)]">
          <CommandEmpty>Nothing matches.</CommandEmpty>
          <template v-if="pasteable">
            <CommandGroup>
              <CommandItem :value="`Paste ${pasteable.display}`" @select="paste">
                <ClipboardPaste class="size-4 text-muted-foreground" />
                <span class="min-w-0 flex-1 truncate">Paste {{ pasteable.display }}</span>
              </CommandItem>
            </CommandGroup>
            <CommandSeparator />
          </template>
          <CommandGroup v-for="group in groups" :key="group.handle" :heading="group.display ?? undefined">
            <div :class="asGrid && 'grid grid-cols-2 gap-1'">
              <CommandItem
                v-for="set in group.sets"
                :key="set.handle"
                :value="set.handle"
                :class="asGrid ? 'flex-col items-stretch gap-2 p-2 [&>svg]:hidden' : 'items-start'"
                @select="pick(set.handle)"
              >
                <span
                  v-if="asGrid"
                  class="flex aspect-video items-center justify-center overflow-hidden rounded-md border border-gray-200 bg-gray-50 dark:border-gray-700 dark:bg-gray-850"
                >
                  <img
                    v-if="set.preview_image"
                    :src="set.preview_image"
                    alt=""
                    loading="lazy"
                    class="size-full object-contain"
                  />
                  <CpIcon v-else :name="set.icon ?? 'layout-grid'" class="size-6 text-muted-foreground" />
                </span>
                <CpIcon v-else-if="set.icon" :name="set.icon" class="mt-0.5 size-4 text-muted-foreground" />
                <span class="min-w-0 flex-1">
                  <span class="block truncate">{{ set.display }}</span>
                  <span v-if="set.instructions" class="line-clamp-2 text-xs text-muted-foreground">{{
                    set.instructions
                  }}</span>
                </span>
              </CommandItem>
            </div>
          </CommandGroup>
        </CommandList>
      </Command>
    </PopoverContent>
  </Popover>
</template>
