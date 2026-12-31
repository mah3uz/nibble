export type Fact = { ref: string; group: string; label: string; value: string }

const PATTERN = /\{global\.([a-z0-9][a-z0-9_-]*\.[a-z][a-z0-9_]*)\}/g

export const factReference = (fact: Fact) => `{global.${fact.ref}}`

export function findFacts(text: string, facts: Fact[]) {
  return [...text.matchAll(PATTERN)].flatMap((match) => {
    const fact = facts.find((candidate) => candidate.ref === match[1])
    return fact ? [{ fact, from: match.index, to: match.index + match[0].length }] : []
  })
}

export const fillFacts = (text: string, facts: Fact[]) =>
  text.replace(PATTERN, (reference, ref) => facts.find((fact) => fact.ref === ref)?.value ?? reference)

export function groupFacts(facts: Fact[]) {
  const groups = new Map<string, Fact[]>()
  for (const fact of facts) groups.set(fact.group, [...(groups.get(fact.group) ?? []), fact])
  return [...groups].map(([title, items]) => ({ title, items }))
}

// The control's own input event carries the change, so every fieldtype handles it as typing.
export function insertText(control: HTMLInputElement | HTMLTextAreaElement, text: string) {
  const start = control.selectionStart ?? control.value.length
  control.setRangeText(text, start, control.selectionEnd ?? start, 'end')
  control.dispatchEvent(new Event('input', { bubbles: true }))
  control.focus()
}
