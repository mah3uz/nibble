import { Extension } from '@tiptap/core'
import { Plugin, PluginKey, TextSelection } from '@tiptap/pm/state'
import type { Node } from '@tiptap/pm/model'
import { Decoration, DecorationSet } from '@tiptap/pm/view'
import { findFacts, type Fact } from '@/lib/facts'

export function factRanges(doc: Node, facts: Fact[]) {
  const ranges: { from: number; to: number; fact: Fact }[] = []
  doc.descendants((node, pos, parent) => {
    if (!node.isText || parent?.type.spec.code || node.marks.some((mark) => mark.type.spec.code)) return
    for (const found of findFacts(node.text ?? '', facts))
      ranges.push({ fact: found.fact, from: pos + found.from, to: pos + found.to })
  })
  return ranges
}

function chip(fact: Fact) {
  const element = document.createElement('span')
  element.className = 'nib-fact'
  element.textContent = fact.value
  element.title = `${fact.group} · ${fact.label}`
  return element
}

// Stored as plain text, drawn as a chip that the caret steps over and Backspace removes whole.
export const Facts = Extension.create<{ facts: () => Fact[] }>({
  name: 'facts',
  addOptions: () => ({ facts: () => [] }),
  addKeyboardShortcuts() {
    const remove = (edge: 'from' | 'to') => () => {
      const { selection, doc } = this.editor.state
      if (!selection.empty) return false
      const range = factRanges(doc, this.options.facts()).find((candidate) => candidate[edge] === selection.from)
      return range ? this.editor.commands.deleteRange({ from: range.from, to: range.to }) : false
    }
    return { Backspace: remove('to'), Delete: remove('from') }
  },
  addProseMirrorPlugins() {
    const facts = this.options.facts
    return [
      new Plugin({
        key: new PluginKey('facts'),
        props: {
          decorations: (state) =>
            DecorationSet.create(
              state.doc,
              factRanges(state.doc, facts()).flatMap(({ from, to, fact }) => [
                Decoration.widget(from, () => chip(fact), { key: `${fact.ref}:${fact.value}`, side: 1 }),
                Decoration.inline(from, to, { class: 'nib-fact-reference' }),
              ]),
            ),
        },
        appendTransaction: (_transactions, before, state) => {
          const { from, to } = state.selection
          if (!(state.selection instanceof TextSelection)) return null
          const ranges = factRanges(state.doc, facts())
          const inside = (pos: number) => ranges.find((range) => pos > range.from && pos < range.to)
          const start = inside(from)
          const end = inside(to)
          if (!start && !end) return null
          if (from !== to)
            return state.tr.setSelection(TextSelection.create(state.doc, start?.from ?? from, end?.to ?? to))
          const forwards = before.selection.from <= start!.from
          return state.tr.setSelection(TextSelection.create(state.doc, forwards ? start!.to : start!.from))
        },
      }),
    ]
  },
})
