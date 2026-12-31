<script setup lang="ts">
import { parseDate, parseDateTime, type DateValue } from '@internationalized/date'
import { CalendarIcon, X } from '@lucide/vue'
import { DateFieldInput, DateFieldRoot } from 'reka-ui'
import { useMounted } from '@vueuse/core'
import { computed, ref } from 'vue'
import { fromIso, toIsoWithOffset } from '../../lib/datetime'
import { useCp } from '../../lib/cp'
import { formatLocale, otherZoneTime } from '../../lib/format'
import { Button } from '@/components/ui/button'
import { Calendar } from '@/components/ui/calendar'
import { Popover, PopoverAnchor, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import { dateWidthClass } from '../display'
import { fieldtypeEmits, fieldtypeProps, useFieldtype } from '../useFieldtype'

const props = defineProps(fieldtypeProps)
const emit = defineEmits(fieldtypeEmits)
const { update, isReadOnly, expose } = useFieldtype(emit, props)
defineExpose(expose)

const calendarOpen = ref(false)
const timeEnabled = computed(() => props.config.time_enabled === true)
const timezone = computed(() => (props.meta.timezone as string) || Intl.DateTimeFormat().resolvedOptions().timeZone)
const zoned = computed(() => timeEnabled.value && props.meta.zoned === true)
const raw = computed(() => (typeof props.value === 'string' && props.value !== 'now' ? props.value : null))
const LOCAL = /^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})(:\d{2})?$/

const parts = computed(() => {
  if (!raw.value) return { dateIso: null as string | null, time: '' }
  const local = zoned.value ? LOCAL.exec(raw.value) : null
  if (local) return { dateIso: local[1]!, time: local[2]! }
  return timeEnabled.value ? fromIso(raw.value, timezone.value) : { dateIso: raw.value.slice(0, 10), time: '' }
})
const fieldValue = computed(() => {
  if (!parts.value.dateIso) return undefined
  return timeEnabled.value
    ? parseDateTime(`${parts.value.dateIso}T${parts.value.time || '00:00'}`)
    : parseDate(parts.value.dateIso)
})
const calendarValue = computed(() => (parts.value.dateIso ? parseDate(parts.value.dateIso) : undefined))
const mounted = useMounted()
const siteZone = useCp().value?.time_zone
const zoneNamed = computed(() => mounted.value && timeEnabled.value && !zoned.value)
const siteTime = computed(() =>
  zoneNamed.value && siteZone && raw.value && parts.value.dateIso
    ? otherZoneTime(raw.value, timezone.value, siteZone)
    : null,
)
const pad = (n: number) => String(n).padStart(2, '0')

function emitDate(dateIso: string, time = parts.value.time) {
  if (zoned.value) return update(`${dateIso}T${time || '00:00'}:00`)
  update(timeEnabled.value ? toIsoWithOffset(dateIso, time || '00:00', timezone.value) : dateIso)
}

function onFieldChange(next: DateValue | undefined) {
  if (!next) return
  const dateIso = `${next.year}-${pad(next.month)}-${pad(next.day)}`
  emitDate(dateIso, 'hour' in next ? `${pad(next.hour)}:${pad(next.minute)}` : undefined)
}
</script>

<template>
  <Popover v-model:open="calendarOpen">
    <PopoverAnchor as-child>
      <DateFieldRoot
        :id="id"
        v-slot="{ segments }"
        :model-value="fieldValue"
        :locale="formatLocale()"
        :granularity="timeEnabled ? (config.time_seconds_enabled ? 'second' : 'minute') : 'day'"
        hide-time-zone
        :disabled="isReadOnly"
        :class="dateWidthClass(config)"
        class="flex h-10 items-center overflow-x-auto overflow-y-hidden rounded-lg border border-gray-300 bg-white px-2 leading-[1.375rem] text-gray-600 shadow-ui-sm focus-within:focus-outline dark:border-gray-700 dark:bg-gray-900 dark:text-gray-300 data-disabled:border-dashed data-disabled:shadow-none"
        @update:model-value="onFieldChange"
      >
        <PopoverTrigger
          :disabled="isReadOnly"
          class="-ms-1 flex shrink-0 items-center justify-center rounded-lg p-2 text-gray-500 outline-hidden hover:bg-gray-100 focus:bg-gray-100 dark:text-gray-400 dark:hover:bg-gray-900"
          aria-label="Open calendar"
        >
          <CalendarIcon class="size-4" />
        </PopoverTrigger>
        <div class="flex flex-1 items-center text-base whitespace-nowrap uppercase">
          <template v-for="item in segments" :key="item.part">
            <DateFieldInput v-if="item.part === 'literal'" :part="item.part" class="whitespace-pre">{{
              item.value
            }}</DateFieldInput>
            <DateFieldInput
              v-else
              :part="item.part"
              class="rounded-sm px-0.25 py-0.5 focus:bg-blue-100 focus:outline-hidden data-placeholder:text-gray-600 dark:focus:bg-blue-900 dark:data-placeholder:text-gray-400"
              >{{ item.value }}</DateFieldInput
            >
          </template>
        </div>
        <span v-if="zoned" class="ms-2 shrink-0 text-sm text-gray-500 dark:text-gray-400">{{ timezone }}</span>
        <Button
          v-if="value && !isReadOnly"
          type="button"
          variant="subtle"
          size="icon-sm"
          class="-my-1.25 ms-1 -me-1"
          aria-label="Clear date"
          @click="update(null)"
          ><X
        /></Button>
      </DateFieldRoot>
    </PopoverAnchor>
    <PopoverContent align="start" class="w-[20rem] p-4">
      <Calendar
        :model-value="calendarValue"
        :locale="formatLocale()"
        :default-placeholder="calendarValue"
        :min-value="config.earliest_date ? parseDate(String(config.earliest_date)) : undefined"
        :max-value="config.latest_date ? parseDate(String(config.latest_date)) : undefined"
        @update:model-value="(picked) => picked && (emitDate(picked.toString()), (calendarOpen = false))"
      />
    </PopoverContent>
  </Popover>
  <p v-if="zoneNamed" class="mt-1.5 text-xs text-gray-500 dark:text-gray-400">
    {{ timezone.replaceAll('_', ' ') }} time<template v-if="siteTime"
      >. On the site’s clock: {{ siteTime }} ({{ siteZone!.replaceAll('_', ' ') }})</template
    >
  </p>
</template>
