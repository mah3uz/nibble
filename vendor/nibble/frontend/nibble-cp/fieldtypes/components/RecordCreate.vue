<script setup lang="ts">
import { computed, ref } from 'vue'
import { Button } from '@/components/ui/button'
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '@/components/ui/dropdown-menu'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { NativeSelect, NativeSelectOption } from '@/components/ui/native-select'
import { createRelationship, type CreateTarget, type ItemSummary } from '../../lib/relationships'
import { unplacedErrors } from '../relationshipMode'

const props = defineProps<{ type: string; targets: CreateTarget[] }>()
const emit = defineEmits<{ created: [item: ItemSummary]; open: [target: CreateTarget] }>()

const open = ref(false)
const targetHandle = ref('')
const title = ref('')
const values = ref<Record<string, string>>({})
const errors = ref<Record<string, string>>({})
const saving = ref(false)

const target = computed(() => props.targets.find((item) => item.handle === targetHandle.value) ?? props.targets[0])
const noun = computed(() => target.value.label.toLowerCase())
const otherErrors = computed(() =>
  unplacedErrors(errors.value, ['title', ...target.value.fields.map((field) => field.handle)]),
)

const inPanel = computed(() => props.targets.every((item) => item.url))

function show() {
  if (inPanel.value) return emit('open', props.targets[0])
  targetHandle.value = props.targets[0].handle
  title.value = ''
  values.value = {}
  errors.value = {}
  open.value = true
}

async function save() {
  saving.value = true
  errors.value = {}
  try {
    const result = await createRelationship(props.type, {
      target: target.value.handle,
      title: title.value,
      values: values.value,
    })
    if (result.errors) errors.value = result.errors
    else if (result.item) {
      open.value = false
      emit('created', result.item)
    }
  } catch (error) {
    errors.value = { title: (error as Error).message }
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <DropdownMenu v-if="inPanel && targets.length > 1">
    <DropdownMenuTrigger as-child>
      <Button type="button" variant="ghost" size="sm">Create a new item</Button>
    </DropdownMenuTrigger>
    <DropdownMenuContent align="start">
      <DropdownMenuItem v-for="item in targets" :key="item.handle" @select="emit('open', item)">{{
        item.label
      }}</DropdownMenuItem>
    </DropdownMenuContent>
  </DropdownMenu>
  <Button v-else type="button" variant="ghost" size="sm" @click="show">
    Create a new {{ (targets.length === 1 ? targets[0].label : 'item').toLowerCase() }}
  </Button>
  <Dialog v-model:open="open">
    <DialogContent>
      <form class="space-y-4" @submit.prevent="save">
        <DialogHeader>
          <DialogTitle>Create a new {{ noun }}</DialogTitle>
          <DialogDescription>It is selected for this field once it is created.</DialogDescription>
        </DialogHeader>
        <div v-if="targets.length > 1" class="space-y-1.5">
          <Label for="relationship-create-target">Type</Label>
          <NativeSelect id="relationship-create-target" v-model="targetHandle" class="w-full">
            <NativeSelectOption v-for="item in targets" :key="item.handle" :value="item.handle">{{
              item.label
            }}</NativeSelectOption>
          </NativeSelect>
        </div>
        <div class="space-y-1.5">
          <Label for="relationship-create-title">Title</Label>
          <Input id="relationship-create-title" v-model="title" autofocus autocomplete="off" />
          <p v-if="errors.title" class="text-sm text-destructive">{{ errors.title }}</p>
        </div>
        <div v-for="field in target.fields" :key="field.handle" class="space-y-1.5">
          <Label :for="`relationship-create-${field.handle}`">{{ field.display }}</Label>
          <Input
            :id="`relationship-create-${field.handle}`"
            v-model="values[field.handle]"
            :type="field.type === 'integer' ? 'number' : 'text'"
          />
          <p v-if="errors[field.handle]" class="text-sm text-destructive">{{ errors[field.handle] }}</p>
        </div>
        <div v-if="otherErrors.length" role="alert" class="space-y-1 text-sm text-destructive">
          <p>It can't be created from here:</p>
          <ul class="list-disc ps-5">
            <li v-for="message in otherErrors" :key="message">{{ message }}</li>
          </ul>
        </div>
        <DialogFooter>
          <Button type="button" variant="outline" @click="open = false">Cancel</Button>
          <Button type="submit" :disabled="saving">Create</Button>
        </DialogFooter>
      </form>
    </DialogContent>
  </Dialog>
</template>
