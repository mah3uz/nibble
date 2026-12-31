<script setup lang="ts">
import { ArrowDown, ArrowUp } from '@lucide/vue'
import { computed, type Component, type FunctionalComponent } from 'vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import CodeCell from './cells/CodeCell.vue'
import DateCell from './cells/DateCell.vue'
import ImageCell from './cells/ImageCell.vue'
import ListCell from './cells/ListCell.vue'
import StatusCell from './cells/StatusCell.vue'
import TitleCell from './cells/TitleCell.vue'
import RowActions from './RowActions.vue'
import type { ListingAction, ListingColumn, ListingColumnType, ListingRow } from './types'

const RowPassthrough: FunctionalComponent = (_, { slots }) => slots.default?.()

const props = withDefaults(
  defineProps<{
    columns: ListingColumn[]
    rows: ListingRow[]
    actions: ListingAction[]
    sortColumn: string | null
    sortDirection: 'asc' | 'desc'
    selected: Set<number>
    selectable?: boolean
    rowMenu?: { component: Component; props: (row: ListingRow) => Record<string, unknown> }
  }>(),
  { selectable: true, rowMenu: undefined },
)
const colspan = computed(() => props.columns.length + (props.selectable ? 2 : 1))
const emit = defineEmits<{
  sort: [handle: string]
  'update:selected': [Set<number>]
  action: [action: ListingAction, ids: number[]]
  'row-click': [row: ListingRow]
}>()

function onRowClick(row: ListingRow, event: MouseEvent) {
  if ((event.target as HTMLElement).closest('a, button, [role="checkbox"]')) return
  emit('row-click', row)
}

const cellComponents: Partial<Record<ListingColumnType, unknown>> = {
  title: TitleCell,
  status: StatusCell,
  date: DateCell,
  list: ListCell,
  code: CodeCell,
  image: ImageCell,
}

function toggle(id: number) {
  const next = new Set(props.selected)
  if (next.has(id)) next.delete(id)
  else next.add(id)
  emit('update:selected', next)
}

const bulk = computed(() => props.actions.filter((action) => action.bulk).map((action) => action.handle))
const canSelect = (row: ListingRow) => !bulk.value.length || row.actions.some((handle) => bulk.value.includes(handle))
const selectableIds = computed(() => props.rows.filter(canSelect).map((row) => row.id))
const allSelected = computed(() => selectableIds.value.length > 0 && props.selected.size === selectableIds.value.length)

function toggleAll() {
  emit('update:selected', new Set(allSelected.value ? [] : selectableIds.value))
}
</script>

<template>
  <div class="overflow-x-auto">
    <table class="data-table" :data-has-selections="selected.size > 0 ? '' : null">
      <thead>
        <tr>
          <th v-if="selectable" class="checkbox-column">
            <Checkbox
              :model-value="allSelected"
              :disabled="!selectableIds.length"
              aria-label="Select all"
              @update:model-value="toggleAll"
            />
          </th>
          <th v-for="column in columns" :key="column.handle">
            <Button
              v-if="column.sortable"
              variant="ghost"
              size="sm"
              class="-mx-3 -mt-2 -mb-1 text-sm font-medium"
              @click="emit('sort', column.handle)"
            >
              {{ column.label }}
              <ArrowUp v-if="sortColumn === column.handle && sortDirection === 'asc'" class="size-3!" />
              <ArrowDown v-else-if="sortColumn === column.handle" class="size-3!" />
            </Button>
            <template v-else>{{ column.label }}</template>
          </th>
          <th class="actions-column" />
        </tr>
      </thead>
      <tbody>
        <slot name="prepend-rows" :colspan="colspan" />
        <component
          :is="rowMenu?.component ?? RowPassthrough"
          v-for="row in rows"
          :key="row.id"
          v-bind="rowMenu?.props(row) ?? {}"
        >
          <tr :data-row="selected.has(row.id) ? 'selected' : null" @click="onRowClick(row, $event)">
            <td v-if="selectable" class="checkbox-column">
              <Checkbox
                v-if="canSelect(row)"
                :model-value="selected.has(row.id)"
                :aria-label="`Select row ${row.id}`"
                @update:model-value="toggle(row.id)"
              />
            </td>
            <td v-for="column in columns" :key="column.handle">
              <slot
                v-if="$slots[`cell-${column.handle}`]"
                :name="`cell-${column.handle}`"
                :row="row"
                :value="row[column.handle]"
              />
              <component
                :is="cellComponents[column.type]"
                v-else-if="cellComponents[column.type]"
                :value="row[column.handle]"
                :href="column.type === 'title' ? row.edit_url : null"
              />
              <span v-else>{{ row[column.handle] ?? '—' }}</span>
            </td>
            <td class="actions-column">
              <slot name="row-actions" :row="row">
                <RowActions
                  :actions="actions"
                  :handles="row.actions"
                  @run="(action) => emit('action', action, [row.id])"
                />
              </slot>
            </td>
          </tr>
        </component>
        <tr v-if="rows.length === 0 && !$slots['prepend-rows']">
          <td :colspan="colspan" class="py-8! text-center text-gray-500!">No results.</td>
        </tr>
      </tbody>
    </table>
  </div>
</template>
