<script setup lang="ts">
import { Braces } from '@lucide/vue'
import { computed } from 'vue'
import { Button } from '@/components/ui/button'
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuGroup,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { groupFacts, type Fact } from '../lib/facts'

const props = defineProps<{ facts: Fact[] }>()
const emit = defineEmits<{ insert: [fact: Fact] }>()
const groups = computed(() => groupFacts(props.facts))
let chosen: Fact | null = null
const choose = (fact: Fact) => (chosen = fact)

// The menu gives focus back to its button as it closes, so the words go in after that.
function onClose(event: Event) {
  if (!chosen) return
  event.preventDefault()
  emit('insert', chosen)
  chosen = null
}
</script>

<template>
  <DropdownMenu>
    <DropdownMenuTrigger as-child>
      <Button
        type="button"
        variant="ghost"
        size="icon-sm"
        class="-my-1 text-gray-500 hover:text-gray-900 dark:text-gray-400 dark:hover:text-white"
        aria-label="Insert a site setting"
        title="Insert a site setting"
        ><Braces class="size-3.5"
      /></Button>
    </DropdownMenuTrigger>
    <DropdownMenuContent align="end" class="max-w-80" @close-auto-focus="onClose">
      <DropdownMenuGroup v-for="group in groups" :key="group.title">
        <DropdownMenuLabel>{{ group.title }}</DropdownMenuLabel>
        <DropdownMenuItem v-for="fact in group.items" :key="fact.ref" @select="choose(fact)">
          <span class="shrink-0">{{ fact.label }}</span>
          <span class="ms-auto truncate ps-4 text-muted-foreground">{{ fact.value }}</span>
        </DropdownMenuItem>
      </DropdownMenuGroup>
    </DropdownMenuContent>
  </DropdownMenu>
</template>
