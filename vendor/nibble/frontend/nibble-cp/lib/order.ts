export type Place = 'top' | 'up' | 'down' | 'bottom'

export function moved<T>(list: T[], index: number, to: Place): T[] {
  const rest = list.filter((_, position) => position !== index)
  const target = { top: 0, up: Math.max(index - 1, 0), down: index + 1, bottom: rest.length }[to]
  return [...rest.slice(0, target), list[index], ...rest.slice(target)]
}
