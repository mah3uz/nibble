<script setup lang="ts">
import { ChevronDown } from '@lucide/vue'
import { computed, ref, useId, watch } from 'vue'
import { Button } from '@/components/ui/button'
import type { PublishField as Field } from '../fieldtypes/types'
import { joinPath } from '../lib/paths'
import { provideFields, useContainer, useFieldsContext } from './context'
import PublishField from './PublishField.vue'

const props = defineProps<{ fields: Field[]; fieldPathPrefix?: string; metaPathPrefix?: string; readOnly?: boolean }>()
const parent = useFieldsContext()
const container = useContainer()

const context = computed(() => ({
  fieldPathPrefix: props.fieldPathPrefix,
  metaPathPrefix: props.metaPathPrefix ?? props.fieldPathPrefix,
  readOnly: props.readOnly || parent?.value.readOnly || false,
}))
provideFields(context)

const everyday = computed(() => props.fields.filter((field) => !field.advanced))
const advanced = computed(() => props.fields.filter((field) => field.advanced))
const open = ref(false)
const advancedId = useId()

const hasError = computed(() => {
  const paths = advanced.value.map((field) => joinPath(props.fieldPathPrefix, field.handle))
  return Object.keys(container.errors.value).some((key) =>
    paths.some((path) => key === path || key.startsWith(`${path}.`)),
  )
})
watch(hasError, (found) => found && (open.value = true), { immediate: true })
</script>

<template>
  <div class="publish-fields">
    <PublishField
      v-for="field in everyday"
      :key="field.handle"
      :field="field"
      :field-path-prefix="context.fieldPathPrefix"
      :meta-path-prefix="context.metaPathPrefix"
      :read-only="context.readOnly"
    />
  </div>
  <div v-if="advanced.length" :class="{ 'mt-6': everyday.length > 0 }">
    <Button
      type="button"
      variant="ghost"
      size="sm"
      class="-ms-2 text-muted-foreground"
      :aria-expanded="open"
      :aria-controls="advancedId"
      @click="open = !open"
    >
      <ChevronDown :class="['transition-transform', !open && '-rotate-90']" />
      Advanced
    </Button>
    <!-- Kept mounted while closed, as fields hidden by a condition tell the form to leave their values out. -->
    <div v-show="open" :id="advancedId" class="publish-fields mt-4">
      <PublishField
        v-for="field in advanced"
        :key="field.handle"
        :field="field"
        :field-path-prefix="context.fieldPathPrefix"
        :meta-path-prefix="context.metaPathPrefix"
        :read-only="context.readOnly"
      />
    </div>
  </div>
</template>
