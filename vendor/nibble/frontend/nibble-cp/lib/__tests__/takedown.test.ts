import { describe, expect, it } from 'vitest'
import { usedSentence, usedSentences } from '../takedown'

describe('what taking something down will break', () => {
  it('names the places, and counts those not shown or not allowed to be named', () => {
    expect(usedSentence(3, ['Home', 'Main menu'])).toBe(
      'It is used by Home, Main menu, and 1 more, which will no longer show it. ',
    )
    expect(usedSentence(2, [])).toBe('It is used by 2 places, which will no longer show it. ')
    expect(usedSentence(0, [])).toBe('')
  })

  it('says it for each of several, and nothing when none is used', () => {
    expect(usedSentences([{ title: 'About', total: 1, by: ['Home'] }], 3)).toBe(
      '“About” is used by Home. 2 more are used elsewhere. Those places will no longer show them.',
    )
    expect(usedSentences([], 0)).toBe('')
  })
})
