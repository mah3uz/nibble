<script setup lang="ts">
import { computed, ref, useId, watch } from 'vue'
import { Button } from '@/components/ui/button'
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { unplacedErrors } from '../relationshipMode'

const props = defineProps<{ kind: string; share: (name: string) => Promise<Record<string, string> | null> }>()
const open = defineModel<boolean>('open', { required: true })

const id = useId()
const name = ref('')
const errors = ref<Record<string, string>>({})
const saving = ref(false)
const otherErrors = computed(() => unplacedErrors(errors.value, ['library_name']))
watch(open, (isOpen) => {
  if (!isOpen) return
  name.value = ''
  errors.value = {}
})

async function save() {
  saving.value = true
  errors.value = {}
  try {
    const failed = await props.share(name.value)
    if (failed) errors.value = failed
    else open.value = false
  } catch (error) {
    errors.value = { base: (error as Error).message }
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <Dialog v-model:open="open">
    <DialogContent>
      <form class="space-y-4" @submit.prevent.stop="save">
        <DialogHeader>
          <DialogTitle>Save to library</DialogTitle>
          <DialogDescription>
            This {{ kind.toLowerCase() }} is kept once in the library, and can then be shown on any page. Changing it
            there changes it on all of them.
          </DialogDescription>
        </DialogHeader>
        <div class="space-y-1.5">
          <Label :for="id">Name</Label>
          <Input
            :id="id"
            v-model="name"
            autofocus
            autocomplete="off"
            :aria-invalid="!!errors.library_name"
            :aria-describedby="`${id}-help`"
          />
          <p v-if="errors.library_name" class="text-sm text-destructive">{{ errors.library_name }}</p>
          <p :id="`${id}-help`" class="text-xs text-muted-foreground">
            What editors will look for. Visitors never see it.
          </p>
        </div>
        <div v-if="otherErrors.length" role="alert" class="space-y-1 text-sm text-destructive">
          <p>Finish the block first:</p>
          <ul class="list-disc ps-5">
            <li v-for="message in otherErrors" :key="message">{{ message }}</li>
          </ul>
        </div>
        <DialogFooter>
          <Button type="button" variant="outline" @click="open = false">Cancel</Button>
          <Button type="submit" :disabled="saving">Save to library</Button>
        </DialogFooter>
      </form>
    </DialogContent>
  </Dialog>
</template>
