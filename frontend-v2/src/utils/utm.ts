export interface RegistrationAnalytics {
  utm_source?: string
  utm_medium?: string
  utm_campaign?: string
  utm_content?: string
  attribution_status?: string
  analytics_session?: string
}
declare global {
  interface Window {
    CoachAnalytics?: {
      capture(): void
      metadata(): RegistrationAnalytics
      startRegistration(): Promise<unknown>
      registered(): void
      flush(): Promise<unknown>
    }
  }
}
// Already captured by the shared script BEFORE SPA redirects.
export function captureUtmFromUrl(): void {}
export function getStoredUtm(): RegistrationAnalytics {
  try { return window.CoachAnalytics?.metadata() ?? { attribution_status: 'unknown' } }
  catch { return { attribution_status: 'unknown' } }
}
export function registrationStarted(): Promise<unknown> {
  try { return (window.CoachAnalytics?.startRegistration() ?? Promise.resolve()).catch(() => undefined) }
  catch { return Promise.resolve() }
}
export function registered(): void { try { window.CoachAnalytics?.registered() } catch { /* optional telemetry */ } }
