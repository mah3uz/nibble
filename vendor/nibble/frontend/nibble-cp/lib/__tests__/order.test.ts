import { expect, it } from 'vitest'
import { moved } from '../order'

it('moves one item and keeps the others in order', () => {
  const list = ['a', 'b', 'c', 'd']
  expect(moved(list, 2, 'top')).toEqual(['c', 'a', 'b', 'd'])
  expect(moved(list, 2, 'up')).toEqual(['a', 'c', 'b', 'd'])
  expect(moved(list, 1, 'down')).toEqual(['a', 'c', 'b', 'd'])
  expect(moved(list, 0, 'bottom')).toEqual(['b', 'c', 'd', 'a'])
  expect(moved(list, 0, 'up')).toEqual(list)
  expect(moved(list, 3, 'down')).toEqual(list)
})
