export type PeriodMode = 'range' | 'all_time'
export interface PeriodRequest {
  period_mode: PeriodMode
  from_date: string | null
  to_exclusive: string | null
  include_excluded: boolean
}
function parseDay(value: string): number {
  const parsed = Date.parse(value + 'T00:00:00Z')
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value) || !Number.isFinite(parsed) || new Date(parsed).toISOString().slice(0, 10) !== value) {
    throw new Error('Проверьте даты периода')
  }
  return parsed
}
export function presetRange(days: number, now = new Date()): { from: string; through: string } {
  if (![7, 14, 30, 90].includes(days)) throw new Error('Unsupported preset')
  const today = parseDay(now.toISOString().slice(0, 10))
  return { from: new Date(today - days * 86400000).toISOString().slice(0, 10),
    through: new Date(today - 86400000).toISOString().slice(0, 10) }
}
export function periodRequest(mode: PeriodMode, from: string, through: string, includeExcluded: boolean): PeriodRequest {
  if (mode === 'all_time') return { period_mode: mode, from_date: null, to_exclusive: null, include_excluded: includeExcluded }
  const start = parseDay(from), end = parseDay(through) + 86400000
  if (end <= start) throw new Error('Начало периода должно быть не позже окончания')
  return { period_mode: mode, from_date: from, to_exclusive: new Date(end).toISOString().slice(0, 10), include_excluded: includeExcluded }
}
export function matchesPeriod(period: { from: string; to_exclusive: string; mode: string }, requested: PeriodRequest): boolean {
  return period.mode === requested.period_mode && (requested.period_mode === 'all_time' ||
    (period.from === requested.from_date && period.to_exclusive === requested.to_exclusive))
}
