import type { Component } from 'vue'
import type { SetBlock } from './types'

export const withoutIdentity = (block: SetBlock, component?: Component) => {
  const props = { ...block } as Partial<SetBlock>
  delete props.id
  delete props.type
  if (!declares(component, 'shared')) delete props.shared
  return props
}

function declares(component: Component | undefined, name: string) {
  const props = (component as { props?: string[] | Record<string, unknown> } | undefined)?.props ?? {}
  return Array.isArray(props) ? props.includes(name) : name in props
}
