import { onBeforeUnmount } from 'vue'
import { useCp } from './cp'

export const PANEL_NAME = 'nibble-panel'

export type PanelMessage = { panel: 'ready' | 'closed' } | { panel: 'saved'; id: string } | { panel: 'close' }

export function inPanel() {
  return typeof window !== 'undefined' && window.parent !== window && window.name === PANEL_NAME
}

export function usePanel() {
  return typeof window === 'undefined' ? useCp().value.panel : inPanel()
}

export function readPanelMessage(
  event: Pick<MessageEvent, 'origin' | 'source' | 'data'>,
  from: unknown,
  origin: string,
) {
  if (event.origin !== origin || !from || event.source !== from) return null
  const data = event.data as PanelMessage | null
  return data && typeof data === 'object' && 'panel' in data ? data : null
}

export function tellOpener(message: PanelMessage) {
  if (inPanel()) window.parent.postMessage(message, window.location.origin)
}

export function onPanelMessage(from: () => unknown, handler: (message: PanelMessage) => void) {
  if (typeof window === 'undefined') return
  const listener = (event: MessageEvent) => {
    const message = readPanelMessage(event, from(), window.location.origin)
    if (message) handler(message)
  }
  window.addEventListener('message', listener)
  onBeforeUnmount(() => window.removeEventListener('message', listener))
}
