<script setup lang="ts">
import { Link, useForm } from '@inertiajs/vue3'
import CpPanel from '@/components/cp/page/CpPanel.vue'
import PageHeader from '@/components/cp/page/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'

const props = defineProps<{ list: { resource: string; title: string; entries: boolean; url: string } }>()
const form = useForm({ resource: props.list.resource, file: null as File | null })
const pick = (event: Event) => (form.file = (event.target as HTMLInputElement).files?.[0] ?? null)
</script>

<template>
  <div>
    <PageHeader
      :title="`Import into ${list.title}`"
      :breadcrumbs="[{ label: list.title, url: list.url }, { label: 'Import' }]"
    />
    <CpPanel title="Choose a spreadsheet">
      <form class="space-y-5 text-sm" @submit.prevent="form.post('/cp/imports', { forceFormData: true })">
        <p class="max-w-prose text-muted-foreground">
          A CSV file with one {{ list.entries ? 'entry' : 'term' }} to a row and headings in the first row. Next, you
          match its columns and see what would change; nothing is saved until then. To change what is here already,
          export the list, edit it and import it back.
        </p>
        <div class="max-w-md space-y-2">
          <Label for="import-file">CSV file</Label>
          <Input id="import-file" type="file" accept=".csv,text/csv" required @change="pick" />
          <p v-if="form.errors.file" class="text-destructive" role="alert">{{ form.errors.file }}</p>
        </div>
        <div class="flex gap-2">
          <Button type="submit" :disabled="!form.file || form.processing">Continue</Button>
          <Button variant="ghost" as-child><Link :href="list.url">Cancel</Link></Button>
        </div>
      </form>
    </CpPanel>
  </div>
</template>
