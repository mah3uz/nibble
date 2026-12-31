<script setup lang="ts">
import { AlertTriangle } from '@lucide/vue'
import { computed, ref } from 'vue'
import StatusIndicator from '@/components/cp/page/StatusIndicator.vue'
import RecordPanel from '@/components/cp/panel/RecordPanel.vue'
import { Button } from '@/components/ui/button'
import type { RecordStatus } from '@/components/cp/publish/context'
import { findRelationship } from '../../lib/relationships'
import { usedBy, type SharedSummary } from '../library'

const props = defineProps<{ block: SharedSummary | undefined; readOnly: boolean; copying: boolean }>()
const emit = defineEmits<{ copy: []; refreshed: [block: SharedSummary] }>()

const editing = ref(false)
const problem = computed(() => {
  if (!props.block) return "This shared block has been deleted or can't be used here, so the page leaves it out."
  return props.block.live ? null : "This shared block isn't published, so the page leaves it out until it is."
})

async function refresh(id: string) {
  const block = await findRelationship('block', id).catch(() => null)
  if (block) emit('refreshed', block as SharedSummary)
}
</script>

<template>
  <div class="space-y-3">
    <p v-if="problem" role="status" class="flex items-start gap-2 text-sm text-amber-700 dark:text-amber-400">
      <AlertTriangle class="mt-0.5 size-4 shrink-0" />{{ problem }}
    </p>
    <template v-if="block">
      <div>
        <p class="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm">
          <span class="font-medium">{{ block.title }}</span>
          <StatusIndicator :status="(block.status ?? 'draft') as RecordStatus" />
          <span class="text-muted-foreground">{{ usedBy(block.used_by) }}</span>
        </p>
        <p v-if="block.preview" class="mt-1 text-sm text-muted-foreground">{{ block.preview }}</p>
      </div>
      <div class="flex flex-wrap gap-2">
        <Button v-if="block.open_url" type="button" variant="outline" size="sm" @click="editing = true">
          Edit shared block
        </Button>
        <Button
          v-if="block.open_url && !readOnly"
          type="button"
          variant="ghost"
          size="sm"
          :disabled="copying"
          @click="emit('copy')"
        >
          Make a copy for this page
        </Button>
      </div>
      <RecordPanel
        :url="editing ? block.open_url! : null"
        :title="block.title"
        @close="editing = false"
        @saved="refresh"
      />
    </template>
  </div>
</template>
