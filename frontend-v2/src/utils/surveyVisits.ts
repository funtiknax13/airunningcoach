import { api } from '@/api/client'

let started = false, hiddenAt = 0, currentUser: number | null = null, opened = false
let pending: Promise<unknown> = Promise.resolve()
function send() {
  opened = true
  pending = api.request('/api/surveys/visits', 'POST', { visit_key: crypto.randomUUID() }).catch(() => {})
  return pending
}
export function startSurveyVisits(userId: number) {
  if (started && currentUser === userId) return pending
  const first = !started
  currentUser = userId
  opened = false
  if (!first) return send()
  started = true
  const nav = performance.getEntriesByType('navigation')[0] as PerformanceNavigationTiming | undefined
  // Reloads, SPA navigation and polling are not independent foreground visits.
  if (document.visibilityState === 'visible' && nav?.type !== 'reload') send()
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') hiddenAt = Date.now()
    else if ((!opened || hiddenAt && Date.now() - hiddenAt >= 30 * 60 * 1000) && api.getToken()) {
      hiddenAt = 0; send()
    }
  })
  return pending
}
export function surveyVisitReady() { return pending }
