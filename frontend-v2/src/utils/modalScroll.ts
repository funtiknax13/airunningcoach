// Overlays may hand control to a preview. Restore body scroll only after the last closes.
const locks = new Set<symbol>()
let original = ''
export function lockModalScroll(): () => void {
  const key = Symbol('modal')
  if (!locks.size) original = document.body.style.overflow
  locks.add(key); document.body.style.overflow = 'hidden'
  return () => { if (!locks.delete(key)) return; if (!locks.size) document.body.style.overflow = original }
}
