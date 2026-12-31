<script setup lang="ts">
import {
  AlertCircle,
  ArrowDown,
  ArrowUp,
  ChevronDown,
  ChevronRight,
  ClipboardCopy,
  Copy,
  Eye,
  EyeOff,
  GripVertical,
  Library,
  MoreHorizontal,
  Trash2,
} from '@lucide/vue'
import { computed, ref } from 'vue'
import { toast } from 'vue-sonner'
import CpIcon from '@/components/cp/icons/CpIcon.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { getPath } from '../../lib/paths'
import PublishFields from '../../publish/PublishFields.vue'
import { useContainer } from '../../publish/context'
import {
  blockContent,
  holdsShared,
  identity,
  isShared,
  ownFields,
  pick,
  copiesQuestion,
  shareBlock,
  shareCopies,
  sharedContent,
  useLibrary,
  type SharedSummary,
} from '../library'
import { useConfirm } from '@/lib/confirm'
import { collapsedPreview } from '../replicatorSets'
import type { PublishSet, PublishSetGroup } from '../types'
import { flushFieldUpdates } from '../useFieldtype'
import SetPicker from './SetPicker.vue'
import ShareBlock from './ShareBlock.vue'
import SharedBlock from './SharedBlock.vue'

const props = withDefaults(
  defineProps<{
    row: Record<string, unknown> & { _id: string; type: string; enabled?: boolean }
    set: PublishSet | undefined
    groups: PublishSetGroup[]
    collapsed: boolean
    previews?: boolean
    readOnly: boolean
    canAdd: boolean
    canDuplicate: boolean
    menu?: boolean
    canMoveUp?: boolean
    canMoveDown?: boolean
    fieldPathPrefix: string
    metaPathPrefix: string
  }>(),
  { previews: true },
)
const emit = defineEmits<{
  toggle: []
  duplicate: []
  remove: []
  move: [delta: -1 | 1]
  copy: []
  enable: [enabled: boolean]
  addBelow: [handle: string]
  addSharedBelow: [block: SharedSummary]
  pasteBelow: []
}>()
const container = useContainer()
const { errors } = container
const { canEdit, locale, page } = useLibrary()
const confirm = useConfirm()

const shared = computed(() => isShared(props.set, props.row))
const sharedMetaPath = (id: unknown) =>
  `${props.metaPathPrefix.slice(0, props.metaPathPrefix.lastIndexOf('.existing.'))}.shared.${id}`
const block = computed(() =>
  shared.value
    ? (getPath(container.meta.value, sharedMetaPath(props.row.shared)) as SharedSummary | undefined)
    : undefined,
)
const fields = computed(() => (props.set && shared.value ? ownFields(props.set) : (props.set?.fields ?? [])))
const canShare = computed(
  () =>
    !props.readOnly && canEdit.value && !!props.set?.library && !shared.value && !holdsShared(Object.values(props.row)),
)
const sharing = ref(false)
const copying = ref(false)

const stored = () => (getPath(container.values.value, props.fieldPathPrefix) ?? {}) as Record<string, unknown>
const storedMeta = () => (getPath(container.meta.value, props.metaPathPrefix) ?? {}) as Record<string, unknown>

async function share(name: string) {
  const set = props.set!
  flushFieldUpdates()
  const row = stored()
  const result = await shareBlock({
    set: set.handle,
    locale: locale(),
    name,
    values: sharedContent(set, row),
    page: page(),
  })
  if (!result.data) return result.errors ?? {}

  if (!result.data.live) {
    toast.info('Saved to the library as a draft. This page keeps its own block until the shared one is published.')
    return null
  }
  container.setFieldMeta(sharedMetaPath(result.data.id), { ...result.data, used_by: 1 })
  container.setFieldValue(props.fieldPathPrefix, {
    ...identity(row),
    ...pick(row, set.own ?? []),
    shared: result.data.id,
  })
  toast.success('Saved to the library')
  if (result.copies) void offerCopies(result.data.id, result.copies)
  return null
}

async function offerCopies(id: string, count: number) {
  if (!(await confirm(copiesQuestion(count)))) return
  try {
    const { changed, failures } = await shareCopies(id, { page: page() })
    if (changed) toast.success(`${changed} other ${changed === 1 ? 'page uses' : 'pages use'} the shared block now`)
    if (failures.length) toast.error(`Left as they were: ${failures.join(' ')}`)
  } catch (error) {
    toast.error((error as Error).message)
  }
}

async function makeCopy() {
  copying.value = true
  try {
    const content = await blockContent(String(props.row.shared))
    flushFieldUpdates()
    const row = stored()
    const own = props.set?.own ?? []
    container.setFieldMeta(props.metaPathPrefix, { ...content.meta, ...pick(storedMeta(), own) })
    container.setFieldValue(props.fieldPathPrefix, { ...content.values, ...pick(row, own), ...identity(row) })
    toast.success('This page now has its own copy')
  } catch (error) {
    toast.error((error as Error).message)
  } finally {
    copying.value = false
  }
}

const preview = computed(() =>
  shared.value
    ? (block.value?.title ?? 'Deleted shared block')
    : collapsedPreview(props.set?.fields ?? [], props.row, props.previews),
)
const name = computed(() => props.set?.display ?? props.row.type)
const toggleLabel = computed(() => (props.collapsed && preview.value ? `${name.value}: ${preview.value}` : name.value))
const hasError = computed(() => Object.keys(errors.value).some((path) => path.startsWith(`${props.fieldPathPrefix}.`)))
</script>

<template>
  <div
    class="rounded-lg border border-gray-300 bg-white shadow-ui-sm dark:border-gray-700 dark:bg-gray-900"
    :class="{ 'opacity-60': row.enabled === false }"
    :data-set="row.type"
  >
    <div class="flex items-center gap-2 rounded-t-lg bg-gray-50 px-2 py-1.5 dark:bg-gray-850">
      <GripVertical v-if="!readOnly" class="drag-handle size-4 shrink-0 cursor-grab text-muted-foreground" />
      <button
        type="button"
        class="flex min-w-0 flex-1 items-center gap-1.5 text-left text-sm"
        :aria-expanded="!collapsed"
        :aria-label="toggleLabel"
        @click="emit('toggle')"
      >
        <ChevronDown v-if="!collapsed" class="size-4 shrink-0" /><ChevronRight v-else class="size-4 shrink-0" />
        <CpIcon v-if="set?.icon" :name="set.icon" class="size-4 text-muted-foreground" />
        <span class="font-medium">{{ name }}</span>
        <span v-if="collapsed && preview" class="truncate text-muted-foreground">— {{ preview }}</span>
      </button>
      <Badge v-if="shared" variant="secondary"><Library />Shared</Badge>
      <AlertCircle
        v-if="shared && !block?.live"
        class="size-4 shrink-0 text-amber-600"
        aria-label="The page leaves this block out"
      />
      <Badge v-if="set?.badge" variant="secondary">{{ set.badge }}</Badge>
      <AlertCircle v-if="hasError" class="size-4 shrink-0 text-destructive" aria-label="Has errors" />
      <SetPicker
        v-if="canAdd"
        :groups="groups"
        :disabled="readOnly"
        icon-only
        :can-paste="menu"
        label="Add block below"
        @pick="(handle) => emit('addBelow', handle)"
        @pick-shared="(picked) => emit('addSharedBelow', picked)"
        @paste="emit('pasteBelow')"
      />
      <Button
        type="button"
        size="icon-sm"
        variant="ghost"
        :disabled="readOnly"
        :aria-label="row.enabled === false ? 'Turn block on' : 'Turn block off'"
        @click="emit('enable', row.enabled === false)"
      >
        <EyeOff v-if="row.enabled === false" /><Eye v-else />
      </Button>
      <Button
        type="button"
        size="icon-sm"
        variant="ghost"
        :disabled="readOnly || !canDuplicate"
        aria-label="Duplicate block"
        @click="emit('duplicate')"
        ><Copy
      /></Button>
      <Button
        type="button"
        size="icon-sm"
        variant="ghost"
        :disabled="readOnly"
        aria-label="Remove block"
        @click="emit('remove')"
        ><Trash2
      /></Button>
      <DropdownMenu v-if="menu || canShare">
        <DropdownMenuTrigger as-child>
          <Button type="button" size="icon-sm" variant="ghost" :aria-label="`Actions for ${name}`"
            ><MoreHorizontal
          /></Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="end" class="min-w-44">
          <template v-if="menu">
            <DropdownMenuItem :disabled="!canMoveUp" @select="emit('move', -1)"><ArrowUp />Move up</DropdownMenuItem>
            <DropdownMenuItem :disabled="!canMoveDown" @select="emit('move', 1)"
              ><ArrowDown />Move down</DropdownMenuItem
            >
            <DropdownMenuSeparator />
            <DropdownMenuItem @select="emit('copy')"><ClipboardCopy />Copy block</DropdownMenuItem>
          </template>
          <DropdownMenuItem v-if="canShare" @select="sharing = true"><Library />Save to library</DropdownMenuItem>
        </DropdownMenuContent>
      </DropdownMenu>
    </div>
    <ShareBlock v-if="canShare" v-model:open="sharing" :kind="name" :share="share" />
    <div v-if="!collapsed" class="space-y-4 border-t p-4">
      <SharedBlock
        v-if="shared"
        :block="block"
        :read-only="readOnly || !set"
        :copying="copying"
        @copy="makeCopy"
        @refreshed="(fresh) => container.setFieldMeta(sharedMetaPath(fresh.id), fresh)"
      />
      <PublishFields
        v-if="set && fields.length"
        :fields="fields"
        :field-path-prefix="fieldPathPrefix"
        :meta-path-prefix="metaPathPrefix"
        :read-only="readOnly"
      />
      <p v-else-if="!set" class="text-sm text-red-600">
        This block type is no longer available, so it can't be edited. Remove it, or ask a developer to bring it back.
      </p>
    </div>
  </div>
</template>
