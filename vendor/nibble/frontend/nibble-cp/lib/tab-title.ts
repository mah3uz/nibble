export function tabTitle(title?: string | null, site?: string | null) {
  return [title?.trim(), site?.trim()].filter(Boolean).join(' · ') || 'Nibble'
}
