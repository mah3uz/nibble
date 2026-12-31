import { describe, expect, it } from 'vitest'
import { copiesQuestion, holdsShared, isShared, sharedContent, sharedRow, withoutLibrary } from '../library'
import { pasteTarget, pastedContent } from '../setClipboard'
import type { PublishField, PublishSet } from '../types'

const field = (handle: string) => ({ handle }) as PublishField
const quote: PublishSet = {
  handle: 'quote',
  display: 'Quote',
  instructions: null,
  icon: null,
  badge: null,
  max: null,
  library: true,
  own: ['anchor'],
  fields: [field('words'), field('anchor')],
}
const groups = [{ handle: 'main', display: null, instructions: null, icon: null, sets: [quote] }]

describe('shared blocks on a page', () => {
  it("sends a block to the library without what stays the page's own", () => {
    const row = { _id: 'a', type: 'quote', enabled: false, words: 'Superb', anchor: 'top' }
    expect(sharedContent(quote, row)).toEqual({ words: 'Superb' })
  })

  it("places a shared block with only the page's own defaults, so no unused content is stored beside it", () => {
    expect(sharedRow(quote, { words: 'Default', anchor: 'start' }, '7')).toEqual({
      type: 'quote',
      shared: '7',
      anchor: 'start',
    })
  })

  it('leaves a set with a field of its own named shared alone', () => {
    expect(isShared(quote, { shared: '7' })).toBe(true)
    expect(isShared({ ...quote, fields: [field('shared')] }, { shared: 'yes' })).toBe(false)
  })

  it('finds a shared block nested in rich text or another block, which the library would refuse', () => {
    const nested = { body: [{ type: 'set', attrs: { values: { type: 'quote', shared: '7' } } }] }
    expect(holdsShared(nested)).toBe(true)
    expect(holdsShared({ blocks: [{ type: 'quote', words: 'Mine' }] })).toBe(false)
  })

  it('pastes a shared block as shared, but not where nothing can be shared', () => {
    const copied = { type: 'quote', values: { shared: '7', anchor: 'top', words: 'Stale' }, meta: {} }
    expect(pastedContent(quote, copied).values).toEqual({ shared: '7', anchor: 'top' })
    expect(pasteTarget(groups, copied)?.handle).toBe('quote')
    expect(pasteTarget(withoutLibrary(groups), copied)).toBeNull()
  })

  it('asks about one other page and about several in their own words', () => {
    expect(copiesQuestion(1).title).toBe('1 other page has this same block')
    expect(copiesQuestion(69).title).toBe('69 other pages have this same block')
  })
})
