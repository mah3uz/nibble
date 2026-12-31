<script setup lang="ts">
import { Link } from '@inertiajs/vue3'
import { ChevronDown } from '@lucide/vue'
import CpIcon from '@/components/cp/icons/CpIcon.vue'
import CpListing from '@/components/cp/listing/CpListing.vue'
import type { ListingProps } from '@/components/cp/listing/types'
import PageHeader from '@/components/cp/page/PageHeader.vue'
import { Button } from '@/components/ui/button'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '@/components/ui/dropdown-menu'
import { useBreadcrumbs } from '@/lib/breadcrumbs'

defineProps<{ listing: ListingProps; kinds: { handle: string; title: string; icon: string | null; url: string }[] }>()
useBreadcrumbs([{ label: 'Library' }])
</script>

<template>
  <div class="mx-auto max-w-5xl">
    <PageHeader title="Library" icon="library">
      <template #actions>
        <Button v-if="kinds.length === 1" as-child>
          <Link :href="kinds[0]!.url">Create {{ kinds[0]!.title.toLowerCase() }}</Link>
        </Button>
        <DropdownMenu v-else-if="kinds.length">
          <DropdownMenuTrigger as-child>
            <Button>Create shared block <ChevronDown /></Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end" class="max-h-96 min-w-52 overflow-y-auto">
            <DropdownMenuItem v-for="kind in kinds" :key="kind.handle" as-child>
              <Link :href="kind.url"><CpIcon :name="kind.icon ?? 'library'" class="size-4" />{{ kind.title }}</Link>
            </DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>
      </template>
    </PageHeader>
    <p class="mb-6 text-sm text-muted-foreground">
      Blocks kept once and shown on many pages. Changing one here changes it everywhere it's used.
    </p>
    <CpListing :listing="listing" :exportable="false" />
  </div>
</template>
