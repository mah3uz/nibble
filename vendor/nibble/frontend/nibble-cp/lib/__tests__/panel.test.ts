import { describe, expect, it } from 'vitest'
import { leaveThen } from '../dirty-guard'
import { inPanel, readPanelMessage } from '../panel'

const frame = {}
const origin = 'https://example.test'

describe('messages between a page and its panel', () => {
  it('are read only from the frame the page opened, on the same site', () => {
    const event = { origin, source: frame as Window, data: { panel: 'saved', id: '4' } }
    expect(readPanelMessage(event, frame, origin)).toEqual({ panel: 'saved', id: '4' })
    expect(readPanelMessage({ ...event, origin: 'https://evil.test' }, frame, origin)).toBeNull()
    expect(readPanelMessage({ ...event, source: {} as Window }, frame, origin)).toBeNull()
    expect(readPanelMessage({ ...event, source: null }, undefined, origin)).toBeNull()
  })

  it('ignore what other scripts post', () => {
    expect(readPanelMessage({ origin, source: frame as Window, data: 'hello' }, frame, origin)).toBeNull()
    expect(readPanelMessage({ origin, source: frame as Window, data: { type: 'x' } }, frame, origin)).toBeNull()
  })
})

describe('closing a panel', () => {
  it('goes straight through when no form holds unsaved changes', () => {
    let closed = false
    leaveThen(() => (closed = true))
    expect(closed).toBe(true)
  })

  it('is not in a panel on an ordinary page', () => {
    expect(inPanel()).toBe(false)
  })
})
