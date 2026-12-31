<script setup lang="ts">
import { posToDOMRect, type Editor, type JSONContent } from '@tiptap/core'
import { FindAndReplace } from '@tiptap/extension-find-and-replace'
import { Markdown } from '@tiptap/markdown'
import { AllSelection, NodeSelection, type EditorState } from '@tiptap/pm/state'
import { EditorContent, VueNodeViewRenderer, useEditor } from '@tiptap/vue-3'
import { BubbleMenu, FloatingMenu } from '@tiptap/vue-3/menus'
import { computed, nextTick, onBeforeUnmount, ref, useId, useTemplateRef, watch } from 'vue'
import CpIcon from '@/components/cp/icons/CpIcon.vue'
import type { AssetRow } from '@/components/cp/assets/api'
import AssetSelector from '@/components/cp/assets/AssetSelector.vue'
import CodeBlockNodeView from '@/components/cp/rich-text/CodeBlockNodeView.vue'
import ImageNodeView from '@/components/cp/rich-text/ImageNodeView.vue'
import FindReplaceBar from '../../components/FindReplaceBar.vue'
import LinkUrlInput from '../../components/LinkUrlInput.vue'
import { Button } from '@/components/ui/button'
import { Label } from '@/components/ui/label'
import { NativeSelect, NativeSelectOption } from '@/components/ui/native-select'
import { Popover, PopoverAnchor, PopoverContent } from '@/components/ui/popover'
import { Switch } from '@/components/ui/switch'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'
import { MarkdownPaste } from '@/lib/tiptap/markdownPaste'
import { readingTime } from '@/lib/tiptap/readingTime'
import { clone } from '../../lib/clone'
import { useCp } from '../../lib/cp'
import type { ItemSummary } from '../../lib/relationships'
import { rowId } from '../../lib/rowId'
import {
  RichTextCodeBlock,
  RichTextImage,
  baseExtensions,
  behaviourExtensions,
  hintExtensions,
  isFloatingToolbar,
  ruleOptions,
  setNode,
} from '../rich-text/extensions'
import {
  fetchGlobalLinks,
  findGlobalField,
  linkAttributes,
  parseGlobalRef,
  type GlobalLinkChoice,
  type GlobalLinkSet,
  type LinkDialog,
} from '../rich-text/globalLinks'
import { sharedRow, useLibrary, type SharedSummary } from '../library'
import { Facts } from '../rich-text/facts'
import SetNodeView, { type SetNodeStorage } from '../rich-text/SetNodeView.vue'
import type { PublishSetGroup } from '../types'
import { offersFullscreen, useOutsideFullscreenLayer } from '../display'
import { fieldtypeEmits, fieldtypeProps, useFieldtype } from '../useFieldtype'
import RecordSearch from './RecordSearch.vue'
import SetPicker from './SetPicker.vue'

const cp = useCp()
const props = defineProps(fieldtypeProps)
const emit = defineEmits(fieldtypeEmits)
const { update, updateMeta, isReadOnly, defineFieldActions, expose } = useFieldtype(emit, props)
defineExpose({ ...expose, insertFact })

const { offered } = useLibrary()
const groups = computed(() => offered((props.config.sets as PublishSetGroup[]) ?? []))
const hasSets = computed(() => groups.value.some((group) => group.sets.length))
const nodes = () => (Array.isArray(props.value) ? (props.value as JSONContent[]) : [])
const doc = (content: JSONContent[]): JSONContent => ({
  type: 'doc',
  content: content.length ? content : [{ type: 'paragraph' }],
})

const limit = computed(() => Number(props.config.character_limit) || 0)
const characters = ref(0)
const counterClass = computed(() => {
  const ratio = limit.value ? characters.value / limit.value : 0
  return ratio > 1 ? 'text-destructive' : ratio >= 0.9 ? 'text-amber-600' : 'text-muted-foreground'
})
const readTime = ref(1)
const storage: SetNodeStorage = {
  groups: groups.value,
  fieldPathPrefix: props.fieldPathPrefix ?? props.handle,
  metaPathPrefix: props.metaPathPrefix ?? props.fieldPathPrefix ?? props.handle,
  readOnly: isReadOnly.value,
  previews: props.config.previews !== false,
  canAdd: () => !isReadOnly.value,
  duplicate: (id) => duplicateSet(id),
  insertAfter: (pos, handle) => insertSet(handle, pos),
  insertSharedAfter: (pos, block) => insertShared(block, pos),
}

const editor = useEditor({
  content: doc(nodes()),
  editable: !isReadOnly.value,
  ...ruleOptions(props.config),
  extensions: [
    ...baseExtensions.map((extension) => {
      if (extension === RichTextImage)
        return RichTextImage.extend({ addNodeView: () => VueNodeViewRenderer(ImageNodeView) })
      if (extension === RichTextCodeBlock)
        return RichTextCodeBlock.extend({ addNodeView: () => VueNodeViewRenderer(CodeBlockNodeView) })
      return extension
    }),
    setNode(SetNodeView).extend({ addStorage: () => storage, name: 'set' }),
    Markdown,
    MarkdownPaste,
    FindAndReplace.configure({ injectCSS: false, searchDebounceMs: 150 }),
    ...(props.config.takes_facts ? [Facts.configure({ facts: () => cp.value.facts })] : []),
    ...hintExtensions(props.config),
    ...behaviourExtensions(props.config),
  ],
  editorProps: {
    attributes: { class: 'nib-content prose prose-nibble' },
    scrollMargin: { top: 160, bottom: 48, left: 0, right: 0 },
    scrollThreshold: { top: 160, bottom: 48, left: 0, right: 0 },
    handleKeyDown: (view, event) => {
      if (!(event.metaKey || event.ctrlKey) || event.altKey || event.key.toLowerCase() !== 'f') return false
      const { from, to } = view.state.selection
      const selected = view.state.doc.textBetween(from, to, ' ')
      openFind(selected.includes('\n') ? '' : selected)
      return true
    },
    handleClick: (_view, pos, event) => {
      const link = (event.target as HTMLElement).closest('a')
      if (!link || event.shiftKey) return false
      setTimeout(() => {
        openLink(link)
        editor.value?.chain().setTextSelection(pos).extendMarkRange('link').run()
      })
      return false
    },
  },
  onCreate: ({ editor }) => {
    readTime.value = readingTime(editor.state.doc)
    characters.value = editor.storage.characterCount?.characters() ?? 0
  },
  onUpdate: ({ editor }) => {
    const content = editor.getJSON().content ?? []
    if (JSON.stringify(content) !== JSON.stringify(nodes())) update(content)
    readTime.value = readingTime(editor.state.doc)
    characters.value = editor.storage.characterCount?.characters() ?? 0
  },
  onFocus: ({ editor }) => {
    if (editor.state.selection instanceof AllSelection) editor.commands.setTextSelection(editor.state.doc.content.size)
  },
})
storage.readOnly = isReadOnly.value
watch(isReadOnly, (readOnly) => {
  storage.readOnly = readOnly
  editor.value?.setEditable(!readOnly)
})

// Set fields write straight to the container; patch just those nodes so the caret and node views survive.
watch(
  () => props.value,
  (value) => {
    const instance = editor.value
    if (!instance) return
    const incoming = Array.isArray(value) ? (value as JSONContent[]) : []
    const current = instance.getJSON().content ?? []
    if (JSON.stringify(incoming) === JSON.stringify(current)) return

    const sameShape =
      incoming.length === current.length && incoming.every((node, index) => node.type === current[index]?.type)
    if (!sameShape) {
      instance.commands.setContent(doc(incoming), { emitUpdate: false })
      return
    }
    const tr = instance.state.tr
    instance.state.doc.forEach((node, offset, index) => {
      const next = incoming[index]
      if (node.type.name === 'set' && JSON.stringify(node.attrs) !== JSON.stringify(next?.attrs))
        tr.setNodeMarkup(offset, undefined, next?.attrs)
      else if (node.type.name !== 'set' && JSON.stringify(node.toJSON()) !== JSON.stringify(next))
        tr.replaceWith(offset, offset + node.nodeSize, instance.schema.nodeFromJSON(next!))
    })
    if (tr.docChanged) instance.view.dispatch(tr.setMeta('addToHistory', false))
  },
)

function insertSet(handle: string, pos?: number) {
  const defaults = ((props.meta.defaults as Record<string, object>) ?? {})[handle] ?? {}
  insertBlock(handle, { ...clone(defaults), type: handle }, pos)
}

function insertShared(block: SharedSummary, pos?: number) {
  const set = groups.value.flatMap((group) => group.sets).find((candidate) => candidate.handle === block.set)
  if (!set) return
  const defaults = ((props.meta.defaults as Record<string, Record<string, unknown>>) ?? {})[set.handle] ?? {}
  insertBlock(set.handle, sharedRow(set, clone(defaults), block.id), pos, block)
}

function insertBlock(handle: string, values: Record<string, unknown>, pos?: number, block?: SharedSummary) {
  const instance = editor.value
  if (!instance) return
  const id = rowId()
  updateMeta({
    ...props.meta,
    existing: {
      ...((props.meta.existing as object) ?? {}),
      [id]: ((props.meta.new as Record<string, unknown>) ?? {})[handle] ?? {},
    },
    ...(block && { shared: { ...((props.meta.shared as object) ?? {}), [block.id]: block } }),
  })
  const content = { type: 'set', attrs: { id, enabled: true, values } }
  const chain = instance.chain().focus()
  ;(pos === undefined ? chain.insertContent(content) : chain.insertContentAt(pos, content)).run()
}

function duplicateSet(id: string) {
  const instance = editor.value
  if (!instance) return
  instance.state.doc.forEach((node, offset) => {
    if (node.type.name !== 'set' || node.attrs.id !== id) return
    const copy = rowId()
    updateMeta({
      ...props.meta,
      existing: {
        ...((props.meta.existing as object) ?? {}),
        [copy]: clone(((props.meta.existing as Record<string, unknown>) ?? {})[id] ?? {}),
      },
    })
    instance
      .chain()
      .insertContentAt(offset + node.nodeSize, { type: 'set', attrs: { ...clone(node.attrs), id: copy } })
      .run()
  })
}

function insertFact(reference: string) {
  editor.value?.chain().focus().insertContent({ type: 'text', text: reference }).run()
}

const fullscreen = ref(false)
const findOpen = ref(false)
const findBar = ref<InstanceType<typeof FindReplaceBar> | null>(null)
async function openFind(prefill = '') {
  findOpen.value = true
  await nextTick()
  findBar.value?.focus(prefill)
}
function closeFind() {
  findOpen.value = false
  editor.value?.commands.focus()
}
function toggleFullscreen() {
  fullscreen.value = !fullscreen.value
  nextTick(() => editor.value?.commands.focus())
}
function onKeydown(event: KeyboardEvent) {
  if (event.key === 'Escape' && fullscreen.value && !linkOpen.value && !pickerOpen.value && !findOpen.value)
    fullscreen.value = false
}
watch(fullscreen, (on) =>
  on ? window.addEventListener('keydown', onKeydown) : window.removeEventListener('keydown', onKeydown),
)
onBeforeUnmount(() => {
  window.removeEventListener('keydown', onKeydown)
  editor.value?.destroy()
})

defineFieldActions(
  !offersFullscreen(props.config)
    ? []
    : [
        {
          title: 'Full screen',
          icon: () => (fullscreen.value ? 'fullscreen-close' : 'fullscreen-open'),
          run: toggleFullscreen,
          visible: useOutsideFullscreenLayer(),
          visibleWhenReadOnly: true,
        },
      ],
)

const floating = isFloatingToolbar(props.config)
const toolbarTarget = `nib-${useId()}`
const root = useTemplateRef<HTMLElement>('root')
const linkButton = ref<HTMLElement>()
type LinkAnchor = HTMLElement | { getBoundingClientRect: () => DOMRect }
const linkAnchor = ref<LinkAnchor | null>(null)
const linkOpen = ref(false)
const linkHref = ref('')
const hasLink = ref(false)
const linkNewWindow = ref(false)
const linkMode = ref<LinkDialog['mode'] | 'entry'>('url')
const linkCollections = computed(() => (props.config.link_collections as string[]) ?? [])
const linkEntry = ref<ItemSummary | null>(null)
const globalChoice = ref<GlobalLinkChoice>({ set: '', field: '' })
const globalSets = ref<GlobalLinkSet[]>([])
const globalFields = computed(() => globalSets.value.find((set) => set.handle === globalChoice.value.set)?.fields ?? [])
const globalField = computed(() => findGlobalField(globalSets.value, globalChoice.value))
function openLink(anchor: LinkAnchor | null = null) {
  linkAnchor.value = anchor
  const attrs = editor.value?.getAttributes('link') ?? {}
  const choice = parseGlobalRef(attrs.ref)
  linkHref.value = attrs.href ?? ''
  hasLink.value = editor.value?.isActive('link') ?? false
  linkEntry.value = null
  linkMode.value = choice ? 'global' : 'url'
  globalChoice.value = choice ?? { set: '', field: '' }
  linkNewWindow.value = attrs.target === '_blank' || props.config.target_blank === true
  linkOpen.value = true
  fetchGlobalLinks().then((sets) => (globalSets.value = sets))
}
function chooseGlobalSet(set: string) {
  globalChoice.value = { set, field: globalSets.value.find((item) => item.handle === set)?.fields[0]?.handle ?? '' }
}
function applyLink() {
  const entry = linkMode.value === 'entry'
  const dialog = {
    mode: linkMode.value === 'global' ? ('global' as const) : ('url' as const),
    href: entry ? (linkEntry.value?.url ?? '') : linkHref.value,
    choice: globalChoice.value,
    newWindow: linkNewWindow.value,
  }
  const attributes = linkAttributes(dialog, globalSets.value)
  const chain = editor.value?.chain().focus().extendMarkRange('link')
  if (attributes) chain?.setLink(attributes).run()
  else chain?.unsetLink().run()
  linkOpen.value = false
}
function removeLink() {
  editor.value?.chain().focus().extendMarkRange('link').unsetLink().run()
  linkOpen.value = false
}

const pickerOpen = ref(false)
const IMAGE_TYPES = ['jpg', 'jpeg', 'png', 'gif', 'webp', 'avif', 'svg']
function insertImage([asset]: AssetRow[]) {
  if (!asset) return
  editor.value
    ?.chain()
    .focus()
    .insertContent({
      type: 'image',
      attrs: {
        src: asset.url,
        alt: asset.alt ?? '',
        asset: String(asset.id),
        width: asset.width,
        height: asset.height,
      },
    })
    .run()
}

type ToolbarButton = {
  name: string
  text: string
  svg: string
  command: (e: Editor) => void
  active?: string | [string, object]
  whenActive?: string
}
const allButtons: ToolbarButton[] = [
  {
    name: 'h2',
    text: 'Heading 2',
    svg: 'h2',
    command: (e) => e.chain().focus().toggleHeading({ level: 2 }).run(),
    active: ['heading', { level: 2 }],
  },
  {
    name: 'h3',
    text: 'Heading 3',
    svg: 'h3',
    command: (e) => e.chain().focus().toggleHeading({ level: 3 }).run(),
    active: ['heading', { level: 3 }],
  },
  {
    name: 'h4',
    text: 'Heading 4',
    svg: 'h4',
    command: (e) => e.chain().focus().toggleHeading({ level: 4 }).run(),
    active: ['heading', { level: 4 }],
  },
  {
    name: 'bold',
    text: 'Bold',
    svg: 'text-bold',
    command: (e) => e.chain().focus().toggleBold().run(),
    active: 'bold',
  },
  {
    name: 'italic',
    text: 'Italic',
    svg: 'text-italic',
    command: (e) => e.chain().focus().toggleItalic().run(),
    active: 'italic',
  },
  {
    name: 'underline',
    text: 'Underline',
    svg: 'text-underline',
    command: (e) => e.chain().focus().toggleUnderline().run(),
    active: 'underline',
  },
  {
    name: 'unorderedlist',
    text: 'Bulleted list',
    svg: 'list-ul',
    command: (e) => e.chain().focus().toggleBulletList().run(),
    active: 'bulletList',
  },
  {
    name: 'orderedlist',
    text: 'Numbered list',
    svg: 'list-ol',
    command: (e) => e.chain().focus().toggleOrderedList().run(),
    active: 'orderedList',
  },
  {
    name: 'removeformat',
    text: 'Clear formatting',
    svg: 'eraser',
    command: (e) => e.chain().focus().clearNodes().unsetAllMarks().run(),
  },
  {
    name: 'quote',
    text: 'Quote',
    svg: 'quote',
    command: (e) => e.chain().focus().toggleBlockquote().run(),
    active: 'blockquote',
  },
  { name: 'anchor', text: 'Link', svg: 'insert-link', command: () => openLink(), active: 'link' },
  { name: 'image', text: 'Image', svg: 'insert-image', command: () => (pickerOpen.value = true) },
  {
    name: 'table',
    text: 'Table',
    svg: 'add-table',
    command: (e) => e.chain().focus().insertTable({ rows: 3, cols: 3, withHeaderRow: true }).run(),
  },
  {
    name: 'strikethrough',
    text: 'Strikethrough',
    svg: 'text-strike-through',
    command: (e) => e.chain().focus().toggleStrike().run(),
    active: 'strike',
  },
  {
    name: 'code',
    text: 'Code',
    svg: 'code-inline',
    command: (e) => e.chain().focus().toggleCode().run(),
    active: 'code',
  },
  {
    name: 'codeblock',
    text: 'Code block',
    svg: 'code-block',
    command: (e) => e.chain().focus().toggleCodeBlock().run(),
    active: 'codeBlock',
  },
  {
    name: 'horizontalrule',
    text: 'Divider',
    svg: 'hr',
    command: (e) => e.chain().focus().setHorizontalRule().run(),
  },
  {
    name: 'deletetable',
    text: 'Delete table',
    svg: 'delete-table',
    command: (e) => e.chain().focus().deleteTable().run(),
    whenActive: 'table',
  },
  {
    name: 'addcolumnbefore',
    text: 'Add column before',
    svg: 'add-col-before',
    command: (e) => e.chain().focus().addColumnBefore().run(),
    whenActive: 'table',
  },
  {
    name: 'addcolumnafter',
    text: 'Add column after',
    svg: 'add-col-after',
    command: (e) => e.chain().focus().addColumnAfter().run(),
    whenActive: 'table',
  },
  {
    name: 'deletecolumn',
    text: 'Delete column',
    svg: 'delete-col',
    command: (e) => e.chain().focus().deleteColumn().run(),
    whenActive: 'table',
  },
  {
    name: 'addrowbefore',
    text: 'Add row before',
    svg: 'add-row-before',
    command: (e) => e.chain().focus().addRowBefore().run(),
    whenActive: 'table',
  },
  {
    name: 'addrowafter',
    text: 'Add row after',
    svg: 'add-row-after',
    command: (e) => e.chain().focus().addRowAfter().run(),
    whenActive: 'table',
  },
  {
    name: 'deleterow',
    text: 'Delete row',
    svg: 'delete-row',
    command: (e) => e.chain().focus().deleteRow().run(),
    whenActive: 'table',
  },
  {
    name: 'toggleheadercell',
    text: 'Header cell',
    svg: 'flip-vertical',
    command: (e) => e.chain().focus().toggleHeaderCell().run(),
    whenActive: 'table',
  },
  {
    name: 'togglecellmerge',
    text: 'Merge cells',
    svg: 'combine-cells',
    command: (e) => e.chain().focus().mergeCells().run(),
    whenActive: 'table',
  },
]
const configured = computed(() => {
  const names = Array.isArray(props.config.buttons) ? (props.config.buttons as string[]) : null
  return names
    ? allButtons.filter(
        (button) => names.includes(button.name) || (button.whenActive === 'table' && names.includes('table')),
      )
    : allButtons
})
function isActive(button: ToolbarButton) {
  if (!editor.value || !button.active) return false
  return Array.isArray(button.active) ? editor.value.isActive(...button.active) : editor.value.isActive(button.active)
}
const visibleButtons = () => configured.value.filter((b) => !b.whenActive || editor.value?.isActive(b.whenActive))
const INLINE_BUTTONS = ['bold', 'italic', 'underline', 'strikethrough', 'code', 'anchor', 'removeformat']
const bubbleButtons = computed(() => configured.value.filter((b) => INLINE_BUTTONS.includes(b.name)))
function bubbleGroups() {
  if (!floating) return [bubbleButtons.value]
  const buttons = visibleButtons()
  return [
    buttons.filter((b) => INLINE_BUTTONS.includes(b.name)),
    buttons.filter((b) => !INLINE_BUTTONS.includes(b.name)),
  ].filter((group) => group.length)
}
const floatingButtons = computed(() =>
  configured.value.filter((b) =>
    ['h2', 'h3', 'unorderedlist', 'orderedlist', 'quote', 'codeblock', 'table', 'horizontalrule'].includes(b.name),
  ),
)

function runBubbleButton(e: Editor, button: ToolbarButton) {
  if (button.name !== 'anchor') return button.command(e)
  const { from, to } = e.state.selection
  openLink({ getBoundingClientRect: () => posToDOMRect(e.view, from, to) })
}
function showBubbleMenu({
  editor: e,
  state,
  from,
  to,
}: {
  editor: Editor
  state: EditorState
  from: number
  to: number
}) {
  return (
    e.isEditable &&
    e.view.hasFocus() &&
    from !== to &&
    !linkOpen.value &&
    !(state.selection instanceof NodeSelection) &&
    !e.isActive('codeBlock')
  )
}
</script>

<template>
  <Teleport to="body" :disabled="!fullscreen">
    <div :id="id" ref="root" :class="['nib antialiased', { 'nib-fullscreen': fullscreen }]">
      <header
        v-show="fullscreen"
        class="fixed inset-x-0 top-0 z-45 flex h-12 items-center justify-between bg-gray-50 px-4 shadow-ui-lg dark:border-b dark:border-white/10 dark:bg-gray-925 dark:shadow-none"
      >
        <h2 class="shrink-0 text-[0.9375rem] font-medium text-gray-925 dark:text-white">{{ config.display }}</h2>
        <div :id="toolbarTarget" class="flex min-w-max items-center gap-4" />
        <div :id="`${toolbarTarget}-find`" class="absolute inset-x-0 top-full flex justify-center px-4" />
        <div class="flex items-center justify-end gap-2 py-2.5">
          <Button
            type="button"
            variant="outline"
            size="sm"
            class="px-2.5"
            aria-label="Full screen"
            tabindex="-1"
            @click="toggleFullscreen"
          >
            <CpIcon name="fullscreen-close" class="size-3.5" />
          </Button>
        </div>
      </header>

      <Teleport v-if="!floating" defer :to="`#${toolbarTarget}`" :disabled="!fullscreen">
        <div
          v-if="!isReadOnly"
          :class="['nib-toolbar', { 'border-0': fullscreen }]"
          role="toolbar"
          aria-label="Formatting"
        >
          <div class="flex flex-1 flex-wrap items-center gap-1">
            <Button
              v-for="button in visibleButtons()"
              :key="button.name"
              :ref="(el) => button.name === 'anchor' && (linkButton = (el as { $el?: HTMLElement } | null)?.$el)"
              type="button"
              variant="ghost"
              size="sm"
              :class="['nib-toolbar-button px-2!', { active: isActive(button) }]"
              :aria-label="button.text"
              :title="button.text"
              @mousedown.prevent
              @click="editor && button.command(editor)"
            >
              <CpIcon :name="button.svg" class="size-3.5!" />
            </Button>
            <SetPicker
              v-if="hasSets"
              :groups="groups"
              icon-only
              label="Add block"
              @pick="(handle) => insertSet(handle)"
              @pick-shared="(block) => insertShared(block)"
            />
          </div>
          <Button
            type="button"
            variant="ghost"
            size="sm"
            :class="['nib-toolbar-button px-2!', { active: findOpen }]"
            aria-label="Find and replace"
            title="Find and replace (Ctrl+F)"
            :aria-expanded="findOpen"
            @mousedown.prevent
            @click="findOpen ? closeFind() : openFind()"
          >
            <CpIcon name="search-magnifying-glass" class="size-3.5!" />
          </Button>
          <Teleport defer :to="`#${toolbarTarget}-find`" :disabled="!fullscreen">
            <FindReplaceBar
              v-if="findOpen && editor"
              ref="findBar"
              :editor="editor"
              :class="{ 'nib-find-floating': fullscreen }"
              @close="closeFind"
            />
          </Teleport>
        </div>
      </Teleport>

      <Teleport v-if="floating && !isReadOnly" defer :to="`#${toolbarTarget}-find`" :disabled="!fullscreen">
        <FindReplaceBar
          v-if="findOpen && editor"
          ref="findBar"
          :editor="editor"
          :class="{ 'nib-find-floating': fullscreen }"
          @close="closeFind"
        />
      </Teleport>

      <div :class="['nib-editor', { 'focus-within:focus-outline': !fullscreen }]">
        <BubbleMenu
          v-if="editor"
          :editor="editor"
          :should-show="showBubbleMenu"
          class="z-25"
          :options="{
            placement: 'top',
            offset: 10,
            flip: { boundary: root ?? undefined },
            shift: { boundary: root ?? undefined, padding: 8 },
          }"
        >
          <div
            v-show="!linkOpen"
            :class="['nib-bubble-menu', { 'max-w-80 flex-col rounded-xl! py-0.5': floating }]"
            role="toolbar"
            aria-label="Text formatting"
          >
            <div
              v-for="(group, index) in bubbleGroups()"
              :key="index"
              :class="['flex flex-wrap', { 'border-t border-white/15': index > 0 }]"
            >
              <Button
                v-for="button in group"
                :key="button.name"
                type="button"
                variant="ghost"
                size="sm"
                :class="[
                  'px-2! hover:bg-white/15 [&_svg]:opacity-100',
                  isActive(button) ? '[&_svg]:text-yellow-300' : '[&_svg]:text-white',
                ]"
                :aria-label="button.text"
                :aria-pressed="isActive(button)"
                :title="button.text"
                @mousedown.prevent
                @click="runBubbleButton(editor, button)"
              >
                <CpIcon :name="button.svg" class="size-3.5!" />
              </Button>
            </div>
          </div>
        </BubbleMenu>
        <FloatingMenu v-if="editor && !isReadOnly" :editor="editor" :options="{ placement: 'right', offset: 8 }">
          <div class="nib-floating-menu" role="toolbar" aria-label="Insert block">
            <Button
              v-for="button in floatingButtons"
              :key="button.name"
              type="button"
              variant="ghost"
              size="sm"
              class="nib-toolbar-button px-2!"
              :aria-label="button.text"
              :title="button.text"
              @mousedown.prevent
              @click="button.command(editor)"
            >
              <CpIcon :name="button.svg" class="size-3.5!" />
            </Button>
            <SetPicker
              v-if="hasSets"
              :groups="groups"
              icon-only
              label="Add block"
              @pick="(handle) => insertSet(handle)"
              @pick-shared="(block) => insertShared(block)"
            />
          </div>
        </FloatingMenu>
        <EditorContent :editor="editor" />
        <div v-if="config.always_show_set_button === true && hasSets && !isReadOnly && editor" class="mt-2">
          <SetPicker
            :groups="groups"
            label="Add block"
            @pick="(handle) => insertSet(handle, editor!.state.doc.content.size)"
            @pick-shared="(block) => insertShared(block, editor!.state.doc.content.size)"
          />
        </div>
      </div>

      <div v-if="config.reading_time || config.word_count || (limit && !isReadOnly)" class="nib-footer">
        <div v-if="config.reading_time">{{ readTime }} min read</div>
        <div v-if="limit && !isReadOnly" class="ms-auto" :class="counterClass">{{ characters }} / {{ limit }}</div>
      </div>
    </div>
  </Teleport>

  <Popover v-model:open="linkOpen">
    <PopoverAnchor :reference="linkAnchor ?? linkButton" />
    <PopoverContent class="w-96 space-y-4" :collision-boundary="root" :collision-padding="8" @open-auto-focus.prevent>
      <ToggleGroup
        type="single"
        variant="outline"
        size="sm"
        :model-value="linkMode"
        aria-label="Link to"
        @update:model-value="(value) => value && (linkMode = value as typeof linkMode)"
      >
        <ToggleGroupItem value="url">URL</ToggleGroupItem>
        <ToggleGroupItem v-if="linkCollections.length" value="entry">Page</ToggleGroupItem>
        <ToggleGroupItem value="global">Site settings</ToggleGroupItem>
      </ToggleGroup>
      <div v-if="linkMode === 'entry'" class="space-y-2">
        <Label>Page</Label>
        <RecordSearch
          type="entry"
          :scope="{ collections: linkCollections }"
          :selected-ids="linkEntry ? [linkEntry.id] : []"
          :label="linkEntry?.title ?? 'Choose a page…'"
          close-on-pick
          @pick="(item) => (linkEntry = item)"
        />
        <p v-if="linkEntry && !linkEntry.url" class="text-sm text-gray-500">This page has no address to link to.</p>
      </div>
      <div v-else-if="linkMode === 'url'" class="space-y-2">
        <Label :for="`${toolbarTarget}-href`">URL</Label>
        <LinkUrlInput :id="`${toolbarTarget}-href`" v-model="linkHref" @submit="applyLink" />
      </div>
      <template v-else>
        <p v-if="!globalSets.length" class="text-sm text-gray-500">
          None of the site settings holds a web address yet.
        </p>
        <template v-else>
          <div class="space-y-2">
            <Label :for="`${toolbarTarget}-global`">Group</Label>
            <NativeSelect
              :id="`${toolbarTarget}-global`"
              class="w-full"
              :model-value="globalChoice.set"
              @update:model-value="(value) => chooseGlobalSet(String(value))"
            >
              <NativeSelectOption value="" disabled>Choose a group</NativeSelectOption>
              <NativeSelectOption v-for="set in globalSets" :key="set.handle" :value="set.handle">
                {{ set.title }}
              </NativeSelectOption>
            </NativeSelect>
          </div>
          <div class="space-y-2">
            <Label :for="`${toolbarTarget}-global-field`">Field</Label>
            <NativeSelect
              :id="`${toolbarTarget}-global-field`"
              v-model="globalChoice.field"
              class="w-full"
              :disabled="!globalFields.length"
            >
              <NativeSelectOption v-for="field in globalFields" :key="field.handle" :value="field.handle">
                {{ field.display }}
              </NativeSelectOption>
            </NativeSelect>
          </div>
          <p v-if="globalField" class="truncate text-sm text-gray-500">
            Links to {{ globalField.address || 'nothing yet: the field is empty' }}
          </p>
        </template>
      </template>
      <label class="flex items-center gap-2 text-sm text-gray-700 dark:text-gray-300">
        <Switch v-model="linkNewWindow" size="sm" />Open in new window
      </label>
      <div class="flex justify-end gap-2">
        <Button type="button" variant="ghost" size="sm" @click="linkOpen = false">Cancel</Button>
        <Button type="button" variant="outline" size="sm" :disabled="!hasLink" @click="removeLink">Remove link</Button>
        <Button
          type="button"
          size="sm"
          :disabled="(linkMode === 'global' && !globalField) || (linkMode === 'entry' && !linkEntry?.url)"
          @click="applyLink"
        >
          Apply link
        </Button>
      </div>
    </PopoverContent>
  </Popover>

  <AssetSelector v-model:open="pickerOpen" :max-files="1" :allowed-types="IMAGE_TYPES" @select="insertImage" />
</template>
