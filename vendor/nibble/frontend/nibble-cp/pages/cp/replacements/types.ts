export type RunSummary = {
  id: number
  url: string
  find: string
  replace: string
  status: 'running' | 'done' | 'stopped' | 'undoing' | 'undone'
  changed: number
  at: string
}

export const plural = (count: number, one: string, many: string) => `${count} ${count === 1 ? one : many}`
export const pages = (count: number) => plural(count, 'place', 'places')
export const matchesLabel = (count: number) => plural(count, 'match', 'matches')

export const STATUS: Record<RunSummary['status'], string> = {
  running: 'Replacing…',
  done: 'Replaced',
  stopped: 'Stopped part of the way',
  undoing: 'Undoing…',
  undone: 'Undone',
}
