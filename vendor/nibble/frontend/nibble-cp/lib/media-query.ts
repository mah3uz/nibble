import { useMediaQuery, useMounted } from '@vueuse/core'
import { computed } from 'vue'

// The server can't know the screen, and Vue keeps a class the server rendered, so the answer waits for the page to mount.
export function useViewportQuery(query: string) {
  const matches = useMediaQuery(query)
  const mounted = useMounted()
  return computed(() => mounted.value && matches.value)
}
