<script setup lang="ts">
import { router } from '@inertiajs/vue3'
import { computed, ref, watch } from 'vue'
import { Button } from '@/components/ui/button'
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import type { PublishField } from '@nibble-cp/fieldtypes/types'
import { flushFieldUpdates } from '@nibble-cp/fieldtypes/useFieldtype'
import PublishContainer from '@nibble-cp/publish/PublishContainer.vue'
import PublishFields from '@nibble-cp/publish/PublishFields.vue'

const props = defineProps<{ resource: string; ids: number[] }>()
const open = defineModel<boolean>('open', { required: true })
const emit = defineEmits<{ done: [] }>()

const NO_BLUEPRINT = { handle: 'bulk', title: '', tabs: [] }
const fields = ref<PublishField[]>([])
const meta = ref<Record<string, unknown>>({})
const values = ref<Record<string, unknown>>({})
const chosen = ref('')
const failed = ref(false)
const processing = ref(false)

const field = computed(() => fields.value.find((one) => one.handle === chosen.value))
const many = computed(() => `${props.ids.length} ${props.ids.length === 1 ? 'item' : 'items'}`)

watch(open, async (isOpen) => {
  if (!isOpen) return
  chosen.value = ''
  values.value = {}
  failed.value = false
  const response = await fetch(`/cp/actions/fields?${new URLSearchParams({ resource: props.resource })}`, {
    headers: { Accept: 'application/json' },
  })
  failed.value = !response.ok
  if (!response.ok) return
  const found = (await response.json()) as { fields: PublishField[]; meta: Record<string, unknown> }
  fields.value = found.fields
  meta.value = found.meta
})

function pick(handle: string) {
  chosen.value = handle
  values.value = { [handle]: fields.value.find((one) => one.handle === handle)?.type === 'toggle' ? false : null }
}

function save() {
  flushFieldUpdates()
  router.post(
    '/cp/actions',
    {
      resource: props.resource,
      handle: 'edit_field',
      ids: props.ids,
      values: { field: chosen.value, value: values.value[chosen.value] ?? null } as never,
    },
    {
      preserveScroll: true,
      onStart: () => (processing.value = true),
      onFinish: () => (processing.value = false),
      onSuccess: () => {
        open.value = false
        emit('done')
      },
    },
  )
}
</script>

<template>
  <Dialog v-model:open="open">
    <DialogContent class="sm:max-w-lg">
      <DialogHeader>
        <DialogTitle>Edit a field of {{ many }}</DialogTitle>
        <DialogDescription>
          {{
            failed
              ? "The fields couldn't be loaded. Close this and try again."
              : 'What you enter replaces what each one has now. Leave it empty to clear the field.'
          }}
        </DialogDescription>
      </DialogHeader>
      <form id="bulk-field" class="@container/panel space-y-4" @submit.prevent="save">
        <div class="space-y-2">
          <Label for="bulk-field-choice">Field</Label>
          <Select :model-value="chosen" @update:model-value="(handle) => pick(String(handle))">
            <SelectTrigger id="bulk-field-choice" class="w-full"><SelectValue placeholder="Choose…" /></SelectTrigger>
            <SelectContent>
              <SelectItem v-for="one in fields" :key="one.handle" :value="one.handle">{{ one.display }}</SelectItem>
            </SelectContent>
          </Select>
        </div>
        <PublishContainer
          v-if="field"
          :key="field.handle"
          v-model="values"
          v-model:meta="meta"
          :blueprint="NO_BLUEPRINT"
          :errors="{}"
          name="bulk-field"
        >
          <PublishFields :fields="[field]" />
        </PublishContainer>
      </form>
      <DialogFooter>
        <Button variant="ghost" @click="open = false">Cancel</Button>
        <Button type="submit" form="bulk-field" :disabled="!field || processing">Change {{ many }}</Button>
      </DialogFooter>
    </DialogContent>
  </Dialog>
</template>
