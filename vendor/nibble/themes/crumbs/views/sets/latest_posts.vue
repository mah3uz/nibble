<script setup lang="ts">
import { computed } from 'vue'
import type { ViewProps } from '@site/types'
import PostCard from '../../components/PostCard.vue'

const props = defineProps<{
  count?: number | null
  heading?: string | null
  queries?: ViewProps['sets/latest_posts']
}>()

const posts = computed(() => {
  const { posts = [], featured = [], chosen = [] } = props.queries ?? {}
  return [...posts, ...featured, ...chosen]
})
</script>

<template>
  <section v-if="posts.length" class="not-prose my-12">
    <h2 v-if="heading" class="font-display mb-8 text-4xl uppercase">{{ heading }}</h2>
    <div class="grid gap-8 sm:grid-cols-2">
      <PostCard v-for="post in posts" :key="post.id" :post="post" />
    </div>
  </section>
</template>
