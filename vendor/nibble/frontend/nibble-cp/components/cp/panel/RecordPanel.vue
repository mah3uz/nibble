<script setup lang="ts">
import { ref, useTemplateRef, watch } from 'vue'
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from '@/components/ui/sheet'
import { onPanelMessage, PANEL_NAME } from '@/lib/panel'

const props = defineProps<{ url: string | null; title: string }>()
const emit = defineEmits<{ close: []; saved: [id: string] }>()

const frame = useTemplateRef<HTMLIFrameElement>('frame')
const ready = ref(false)
watch(
  () => props.url,
  () => (ready.value = false),
)

onPanelMessage(
  () => frame.value?.contentWindow,
  (message) => {
    if (message.panel === 'ready') {
      ready.value = true
      frame.value?.focus()
    } else if (message.panel === 'saved') emit('saved', message.id)
    else if (message.panel === 'closed') emit('close')
  },
)

function requestClose() {
  if (ready.value) frame.value?.contentWindow?.postMessage({ panel: 'close' }, window.location.origin)
  else emit('close')
}
</script>

<template>
  <Sheet :open="!!url" @update:open="(open) => !open && requestClose()">
    <SheetContent size="half" class="gap-0">
      <SheetHeader>
        <SheetTitle>{{ title }}</SheetTitle>
        <SheetDescription class="sr-only">Saving here doesn't save the page underneath.</SheetDescription>
      </SheetHeader>
      <div class="relative min-h-0 flex-1">
        <p v-if="!ready" role="status" class="absolute inset-x-0 top-6 text-center text-sm text-gray-500">Loading…</p>
        <iframe
          v-if="url"
          ref="frame"
          :name="PANEL_NAME"
          :src="url"
          :title="title"
          class="size-full border-0"
          :class="!ready && 'opacity-0'"
        />
      </div>
    </SheetContent>
  </Sheet>
</template>
