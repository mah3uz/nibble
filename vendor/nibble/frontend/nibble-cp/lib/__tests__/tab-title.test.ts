import { describe, expect, it } from 'vitest'
import { tabTitle } from '../tab-title'

describe('tabTitle', () => {
  it('puts the page first, since a narrow tab shows only the start, and names the site', () => {
    expect(tabTitle('Redirects', 'Tidewater')).toBe('Redirects · Tidewater')
  })

  it('is never empty', () => {
    expect(tabTitle('', 'Tidewater')).toBe('Tidewater')
    expect(tabTitle(null, undefined)).toBe('Nibble')
  })
})
