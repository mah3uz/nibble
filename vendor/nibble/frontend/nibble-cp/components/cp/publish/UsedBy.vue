<script setup lang="ts">
import { Button } from '@/components/ui/button'
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import type { Usage } from './context'

defineProps<{ usage: Usage }>()
</script>

<template>
  <Popover>
    <PopoverTrigger as-child>
      <Button type="button" variant="ghost" size="sm">
        Used in {{ usage.total }} {{ usage.total === 1 ? 'place' : 'places' }}
      </Button>
    </PopoverTrigger>
    <PopoverContent align="end" class="w-80 p-2">
      <ul class="max-h-80 space-y-0.5 overflow-y-auto">
        <li v-for="item in usage.items" :key="`${item.edit_url}${item.title}`">
          <component
            :is="item.edit_url ? 'a' : 'div'"
            :href="item.edit_url ?? undefined"
            :target="item.edit_url ? '_blank' : undefined"
            class="block rounded-md px-2 py-1.5 text-sm"
            :class="item.edit_url && 'hover:bg-gray-100 dark:hover:bg-gray-800'"
          >
            <span class="block truncate text-gray-900 dark:text-gray-200">{{ item.title }}</span>
            <span class="block truncate text-xs text-gray-500">{{ item.label }}</span>
          </component>
        </li>
      </ul>
      <p v-if="usage.total > usage.items.length" class="px-2 py-1.5 text-xs text-gray-500">
        {{ usage.total - usage.items.length }} more not listed here.
      </p>
    </PopoverContent>
  </Popover>
</template>
