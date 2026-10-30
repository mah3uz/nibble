<script setup lang="ts">
import CpIcon from '@/components/cp/icons/CpIcon.vue'
import { Button } from '@/components/ui/button'
import type { FieldAction } from '../fieldtypes/actions'

defineProps<{ actions: FieldAction[] }>()
</script>

<template>
  <div class="flex items-center gap-1">
    <Button
      v-for="action in actions"
      :key="action.title"
      type="button"
      variant="ghost"
      size="icon-sm"
      class="-my-1 text-gray-500 hover:text-gray-900 dark:text-gray-400 dark:hover:text-white"
      :aria-label="action.title"
      :title="action.title"
      :disabled="action.disabled"
      @click="action.run()"
    >
      <CpIcon :name="action.icon" class="size-3.5" />
    </Button>
  </div>
</template>
