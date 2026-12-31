import { expect, test } from 'vitest'
import { getSchema } from '@tiptap/core'
import { Node } from '@tiptap/pm/model'
import { EditorState, TextSelection } from '@tiptap/pm/state'
import { baseExtensions } from '../../fieldtypes/rich-text/extensions'
import { Facts, factRanges } from '../../fieldtypes/rich-text/facts'
import { factReference, fillFacts, findFacts } from '../facts'

const phone = { ref: 'site.phone', group: 'Site', label: 'Phone', value: '02 5550 1234' }
const reference = factReference(phone)

test('a reference reads as its value, and one that names nothing stays as written', () => {
  expect(fillFacts(`Call ${reference} or {global.site.fax}`, [phone])).toBe('Call 02 5550 1234 or {global.site.fax}')
  expect(findFacts(`Call ${reference}`, [phone])).toMatchObject([{ from: 5, to: 5 + reference.length }])
})

const schema = getSchema(baseExtensions)
const paragraph = (content: object[]) => ({ type: 'paragraph', content })
const doc = (...content: object[]) => Node.fromJSON(schema, { type: 'doc', content })

test('code shows a reference as it is written', () => {
  const inline = doc(paragraph([{ type: 'text', text: reference, marks: [{ type: 'code' }] }]))
  const block = doc({ type: 'codeBlock', content: [{ type: 'text', text: reference }] })
  expect([...factRanges(inline, [phone]), ...factRanges(block, [phone])]).toEqual([])
})

test('the caret steps over a chip and a selection takes the whole of it', () => {
  const plugins = Facts.configure({ facts: () => [phone] }).config.addProseMirrorPlugins!.call({
    options: { facts: () => [phone] },
  } as never)
  const state = EditorState.create({ doc: doc(paragraph([{ type: 'text', text: `ab${reference}cd` }])), plugins })
  const start = 3
  const end = start + reference.length
  const select = (from: EditorState, anchor: number, head = anchor) =>
    from.apply(from.tr.setSelection(TextSelection.create(from.doc, anchor, head)))

  expect(select(select(state, start), start + 1).selection.from).toBe(end)
  expect(select(select(state, end), end - 1).selection.from).toBe(start)
  expect(select(state, 2, start + 4).selection).toMatchObject({ from: 2, to: end })
})
