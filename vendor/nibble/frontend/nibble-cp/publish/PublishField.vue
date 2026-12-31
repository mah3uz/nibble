<script setup lang="ts">
import { computed, onBeforeUnmount, ref, useTemplateRef, watch } from 'vue'
import { FieldDescription, FieldError } from '@/components/ui/field'
import { Label } from '@/components/ui/label'
import { isVisible } from '../conditions'
import type { FieldAction } from '../fieldtypes/actions'
import { resolveFieldtype } from '../fieldtypes/registry'
import { useCp } from '../lib/cp'
import { factReference, fillFacts, insertText, type Fact } from '../lib/facts'
import { fieldConfig, type PublishField } from '../fieldtypes/types'
import { flushFieldUpdates } from '../fieldtypes/useFieldtype'
import { getPath, joinPath } from '../lib/paths'
import { useContainer, useSectionActions } from './context'
import FieldActionButtons from './FieldActionButtons.vue'
import InsertFact from './InsertFact.vue'
import FieldInstructions from './FieldInstructions.vue'

const props = defineProps<{
  field: PublishField
  fieldPathPrefix?: string
  metaPathPrefix?: string
  readOnly?: boolean
}>()
const container = useContainer()

const path = computed(() => joinPath(props.fieldPathPrefix, props.field.handle))
const metaPath = computed(() => joinPath(props.metaPathPrefix ?? props.fieldPathPrefix, props.field.handle))
const value = computed(() => getPath(container.values.value, path.value))
const meta = computed(() => (getPath(container.meta.value, metaPath.value) ?? {}) as Record<string, unknown>)
const config = computed(() => fieldConfig(props.field))
const component = computed(() => resolveFieldtype(props.field.component))

const siblings = computed(
  () =>
    ({
      ...container.extraValues.value,
      ...((props.fieldPathPrefix
        ? getPath(container.values.value, props.fieldPathPrefix)
        : container.values.value) as Record<string, unknown>),
    }) as Record<string, unknown>,
)
const conditionContext = computed(() => ({
  values: siblings.value,
  rootValues: container.values.value,
  path: path.value,
  prefix: props.field.prefix,
}))
const visible = computed(() => isVisible(props.field, conditionContext.value))
const required = computed(
  () =>
    props.field.required ||
    (props.field.required_when
      ? isVisible(props.field.required_when as Record<string, unknown>, conditionContext.value)
      : false),
)
watch(
  visible,
  (shown) => {
    if (shown) container.unsetHiddenField(path.value)
    else container.setHiddenField(path.value, { hidden: true, omitValue: !props.field.always_save })
  },
  { immediate: true },
)
onBeforeUnmount(() => container.unsetHiddenField(path.value))

const errors = computed(() => container.errors.value[path.value] ?? [])
const readOnly = computed(
  () =>
    props.readOnly ||
    container.readOnly.value ||
    props.field.read_only ||
    (props.field.read_only_when != null && isVisible(props.field.read_only_when, conditionContext.value)),
)

const control = ref<{ fieldActions?: FieldAction[]; insertFact?: (reference: string) => void }>()
const actions = computed(() => (props.field.actions ? (control.value?.fieldActions ?? []) : []))
const sectionActions = useSectionActions()
// A field without a label has no row of its own, so its actions join its section's header.
const actionsInSection = computed(() => !!props.field.hide_display && !!sectionActions)

const showsInstructions = computed(
  () =>
    !!props.field.instructions &&
    (props.field.instructions_position === 'below' || !props.field.hide_display || actions.value.length > 0),
)
const instructionsId = computed(() => `${path.value}-instructions`)
const labelId = computed(() => `${path.value}-label`)
const errorId = computed(() => `${path.value}-error`)
const describedBy = computed(() =>
  [showsInstructions.value && instructionsId.value, errors.value.length > 0 && errorId.value].filter(Boolean).join(' '),
)
const wrapper = useTemplateRef<HTMLElement>('wrapper')

const cp = useCp()
const facts = computed(() => (props.field.takes_facts && !readOnly.value ? (cp.value.facts ?? []) : []))
const shownAs = computed(() => {
  if (!props.field.takes_facts || typeof value.value !== 'string') return null
  const filled = fillFacts(value.value, cp.value.facts ?? [])
  return filled === value.value ? null : filled
})
const lastFocused = ref<HTMLElement | null>(null)
const takesFacts = (element: unknown): element is HTMLInputElement | HTMLTextAreaElement =>
  element instanceof HTMLElement && 'takesFacts' in element.dataset
function insertFact(fact: Fact) {
  const reference = factReference(fact)
  if (control.value?.insertFact) return control.value.insertFact(reference)
  const target = takesFacts(lastFocused.value)
    ? lastFocused.value
    : wrapper.value?.querySelector<HTMLInputElement>('[data-takes-facts]')
  if (target) insertText(target, reference)
}

const LABELABLE = new Set(['button', 'input', 'meter', 'output', 'progress', 'select', 'textarea'])

// Fieldtypes put the id they are given on their control, so linking it here spares each one, an extension's too, a prop.
function linkDescription() {
  const target = wrapper.value?.querySelector(`#${CSS.escape(path.value)}`)
  if (!target) return
  if (describedBy.value) target.setAttribute('aria-describedby', describedBy.value)
  else target.removeAttribute('aria-describedby')
  if (!props.field.hide_display && !LABELABLE.has(target.localName) && !target.hasAttribute('aria-labelledby'))
    target.setAttribute('aria-labelledby', labelId.value)
}
watch(describedBy, linkDescription, { flush: 'post' })
</script>

<template>
  <div
    v-if="visible && field.visibility !== 'hidden'"
    ref="wrapper"
    :class="['form-group flex min-w-0 flex-col gap-2', `field-w-${field.width}`]"
    :data-field-path="path"
    :data-invalid="errors.length > 0 || undefined"
    @focusin="lastFocused = $event.target as HTMLElement"
    @focusout="flushFieldUpdates"
  >
    <Teleport v-if="actions.length && actionsInSection" defer :to="`#${sectionActions}`">
      <FieldActionButtons :actions="actions" />
    </Teleport>
    <div v-if="!field.hide_display || (actions.length && !actionsInSection)" class="flex flex-col gap-1.5">
      <div class="flex items-center justify-between gap-2">
        <Label v-if="!field.hide_display" :id="labelId" :for="path" class="block"
          >{{ field.display
          }}<template v-if="required"
            ><span class="relative -top-px ms-0.5 text-red-600" aria-hidden="true">*</span
            ><span class="sr-only"> (required)</span></template
          ></Label
        >
        <div class="ms-auto flex items-center gap-1">
          <InsertFact v-if="facts.length" :facts="facts" @insert="insertFact" />
          <FieldActionButtons v-if="actions.length && !actionsInSection" :actions="actions" />
        </div>
      </div>
      <FieldDescription
        v-if="field.instructions && field.instructions_position === 'above'"
        :id="instructionsId"
        class="st-text-trim-start"
        ><FieldInstructions :text="field.instructions"
      /></FieldDescription>
    </div>
    <component
      :is="component"
      v-if="component"
      :id="path"
      ref="control"
      :value="value"
      :config="config"
      :handle="field.handle"
      :meta="meta"
      :read-only="readOnly"
      :field-path-prefix="path"
      :meta-path-prefix="metaPath"
      @update:value="(updated: unknown) => container.setFieldValue(path, updated)"
      @update:meta="(updated: unknown) => container.setFieldMeta(metaPath, updated)"
      @vue:mounted="linkDescription"
      @vue:updated="linkDescription"
    />
    <p v-else class="text-sm text-red-600">
      This field can't be shown here ({{ field.component }}). Ask a developer to check its type.
    </p>
    <FieldDescription v-if="shownAs" class="line-clamp-3">Shows as: {{ shownAs }}</FieldDescription>
    <FieldDescription v-if="field.instructions && field.instructions_position === 'below'" :id="instructionsId"
      ><FieldInstructions :text="field.instructions"
    /></FieldDescription>
    <FieldError v-if="errors.length" :id="errorId" :errors="errors" />
  </div>
</template>
