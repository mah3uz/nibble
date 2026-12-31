import type { ConfirmField } from './confirm'

export type Used = { title: string; total: number; by: string[] }

export const REDIRECT: ConfirmField = {
  handle: 'redirect_to',
  label: 'Send visitors to another page (optional)',
  placeholder: '/another-page',
  options: [],
}

function names(shown: string[], total: number) {
  const rest = total - shown.length
  if (!shown.length) return `${total} ${total === 1 ? 'place' : 'places'}`
  return new Intl.ListFormat('en').format(rest > 0 ? [...shown, `${rest} more`] : shown)
}

export function usedSentence(total: number, shown: string[]) {
  return total ? `It is used by ${names(shown, total)}, which will no longer show it. ` : ''
}

export function usedSentences(used: Used[], total: number) {
  const rest = total - used.length
  return [
    ...used.map((item) => `“${item.title}” is used by ${names(item.by, item.total)}.`),
    ...(rest > 0 ? [`${rest} more ${rest === 1 ? 'is' : 'are'} used elsewhere.`] : []),
    ...(total ? ['Those places will no longer show them.'] : []),
  ].join(' ')
}
