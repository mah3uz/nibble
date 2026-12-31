<script setup lang="ts">
import { Head, usePage } from '@inertiajs/vue3'
import { computed } from 'vue'
import { injectBreadcrumbs } from '@/lib/breadcrumbs'
import { tabTitle } from '@/lib/tab-title'

const props = defineProps<{ title?: string | null }>()
const page = usePage<{ cp_site_name?: string }>()
const breadcrumbs = injectBreadcrumbs()
const text = computed(() => tabTitle(props.title ?? breadcrumbs.value.at(-1)?.label, page.props.cp_site_name))
</script>

<template>
  <Head :title="text" />
</template>
