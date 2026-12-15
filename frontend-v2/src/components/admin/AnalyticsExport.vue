<template>
  <section class="card p0-export">
    <header class="export-heading"><div><span class="export-eyebrow">Данные продукта</span><h2>Период и выгрузка</h2></div><span class="utc-badge">UTC</span></header>
    <p>Выберите период для расчёта и скачивания отчёта. Обе даты включены. Администраторы и тестовые аккаунты исключены по умолчанию.</p>
    <div class="controls presets" aria-label="Быстрый выбор периода">
      <button v-for="days in [7, 14, 30, 90]" :key="days" class="btn btn-secondary" :aria-pressed="isPreset(days)" :disabled="busy" @click="preset(days)">{{ days }} дней</button>
      <button class="btn btn-secondary" :aria-pressed="mode === 'all_time'" :disabled="busy" @click="allTime">Всё доступное время</button>
    </div>
    <div class="controls">
      <label class="date-field">С <input v-model="from" type="date" @input="mode = 'range'"></label>
      <label class="date-field">По <input v-model="through" type="date" @input="mode = 'range'"></label>
      <label class="qa-field"><input v-model="includeExcluded" type="checkbox"> <span>Включить исключённые (QA)</span></label>
      <button class="btn btn-secondary" :disabled="busy" @click="generate">Рассчитать период</button>
    </div>
    <p data-testid="selected-period">Выбрано: {{ mode === 'all_time' ? 'всё доступное время' : `${dateLabel(from)} — ${dateLabel(through)} включительно (UTC)` }}.</p>
    <p v-if="busy">Подготавливаю снимок выбранного периода…</p>
    <p v-if="error" class="export-error" role="alert">{{ error }}</p>
    <template v-if="snapshot">
      <p data-testid="archive-period" :data-from="snapshot.report.period.from" :data-to-exclusive="snapshot.report.period.to_exclusive"><strong>Архив за {{ dateLabel(snapshot.report.period.from) }} — {{ dateLabel(inclusiveEnd) }} включительно (UTC)</strong>;
        {{ snapshot.report.period.calendar_days }} календарных дней, {{ snapshot.report.period.daily_rows }} строк daily.
        <strong v-if="snapshot.report.period.incomplete"> Текущий день или период неполный.</strong></p>
      <p>Рассчитано {{ snapshotDate(snapshot.report.as_of) }} UTC. Администраторы и тестовые аккаунты {{ snapshot.report.filters.include_excluded ? 'включены' : 'исключены' }}.</p>
      <div class="export-stats"><div v-for="item in metrics" :key="item.label"><strong>{{ item.value }}</strong><span>{{ item.label }}</span></div></div>
      <p>Неподтверждённые поступления отдельно: {{ rubles(snapshot.report.totals.gross_unverified_kopecks) }}. Активность — наблюдаемые содержательные действия.</p>
      <div class="export-download"><button class="btn btn-primary" :disabled="busy" @click="download"><i class="fas fa-download" aria-hidden="true"></i> Выгрузить для анализа</button><span>Закрытый ZIP · тот же период и снимок</span></div>
      <p class="export-caption">Изменение дат или фильтра сбрасывает старый архив.</p>
    </template>
  </section>
</template>

<script setup lang="ts">
import { ref, computed, onMounted, watch } from 'vue'
import { api } from '@/api/client'
import { presetRange, periodRequest, matchesPeriod, type PeriodMode, type PeriodRequest } from '@/utils/analyticsPeriod'

const initial = presetRange(14)
const from = ref(initial.from), through = ref(initial.through), mode = ref<PeriodMode>('range')
const includeExcluded = ref(false), busy = ref(false), error = ref('')
interface Snapshot {
  archive: string
  report: {
    as_of: string
    period: { from: string; to_exclusive: string; incomplete: boolean; mode: string; calendar_days: number; daily_rows: number }
    filters: { include_excluded: boolean }
    totals: Record<string, number | null>
  }
}
const snapshot = ref<Snapshot | null>(null)
let serial = 0, acceptedRequest: PeriodRequest | null = null
watch([from, through, mode, includeExcluded], () => {
  serial++; snapshot.value = null; acceptedRequest = null; busy.value = false; error.value = ''
}, { flush: 'sync' })
const inclusiveEnd = computed(() => snapshot.value ? new Date(new Date(snapshot.value.report.period.to_exclusive).getTime() - 86400000).toISOString().slice(0, 10) : '')
function rubles(value: number | null | undefined) {
  return value == null ? 'нет данных' : (value / 100).toLocaleString('ru-RU', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + ' ₽'
}
function dateLabel(value: string) { const d = new Date(value + 'T00:00:00Z'); return Number.isFinite(d.getTime()) ? d.toLocaleDateString('ru-RU', {timeZone:'UTC'}) : '—' }
function snapshotDate(value: string) { return new Date(value).toLocaleString('ru-RU',{timeZone:'UTC',dateStyle:'short',timeStyle:'short'}) }
const metrics = computed(() => { const totals = snapshot.value?.report.totals; return [
  {label:'Регистрации',value:totals?.registrations?.toLocaleString('ru-RU') ?? '—'},
  {label:'Активные пользователи',value:totals?.meaningful_active_users?.toLocaleString('ru-RU') ?? '—'},
  {label:'Успешные платежи',value:totals?.successful_payments?.toLocaleString('ru-RU') ?? '—'},
  {label:'Подтверждённые поступления',value:rubles(totals?.gross_confirmed_kopecks)}] })
function isPreset(days: number) { const r = presetRange(days); return mode.value === 'range' && from.value === r.from && through.value === r.through }
async function preset(days: number) {
  const range = presetRange(days); mode.value = 'range'; from.value = range.from; through.value = range.through
  await generate()
}
async function allTime() { mode.value = 'all_time'; await generate() }
async function generate() {
  const requestId = ++serial
  busy.value = true; error.value = ''; snapshot.value = null; acceptedRequest = null
  try {
    const body = periodRequest(mode.value, from.value, through.value, includeExcluded.value)
    const result = await api.request<Snapshot>('/api/admin/analytics/p0/snapshot', 'POST', body)
    if (requestId !== serial) return
    if (!matchesPeriod(result.report.period, body) || result.report.filters.include_excluded !== body.include_excluded) {
      throw new Error('Период или фильтр ответа не совпал с запросом. Архив не скачивается; проверьте версию сервера.')
    }
    snapshot.value = result; acceptedRequest = body
  } catch (e: unknown) { if (requestId === serial) error.value = e instanceof Error ? e.message : 'Ошибка расчёта' }
  finally { if (requestId === serial) busy.value = false }
}
async function download() {
  if (!snapshot.value || !acceptedRequest) return
  const selected = periodRequest(mode.value, from.value, through.value, includeExcluded.value)
  if (JSON.stringify(selected) !== JSON.stringify(acceptedRequest) || !matchesPeriod(snapshot.value.report.period, selected)) {
    snapshot.value = null; error.value = 'Параметры изменились. Пересчитайте период.'; return
  }
  const current = snapshot.value
  const requestId = serial
  busy.value = true; error.value = ''
  try {
    const res = await fetch('/api/admin/analytics/p0/archives/' + current.archive,
      { headers: { Authorization: 'Bearer ' + api.getToken() }, cache: 'no-store' })
    if (!res.ok) throw new Error('Архив недоступен. Пересчитайте период.')
    const blob = await res.blob()
    if (requestId !== serial || snapshot.value?.archive !== current.archive) return
    const url = URL.createObjectURL(blob), link = document.createElement('a')
    link.href = url; link.download = current.archive; link.click()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  } catch (e: unknown) { if (requestId === serial) error.value = e instanceof Error ? e.message : 'Ошибка выгрузки' }
  finally { if (requestId === serial) busy.value = false }
}
onMounted(generate)
</script>

<style scoped>
.p0-export { padding: 18px; margin-bottom: 20px; }
.p0-export { min-width:0; max-width:100%; }
.export-heading { display:flex; align-items:center; justify-content:space-between; gap:12px; margin-bottom:12px; }.export-heading h2 { font-size:1.25rem; margin-top:5px; letter-spacing:-.02em; }
.export-eyebrow { color:var(--text-3); font-size:.67rem; text-transform:uppercase; letter-spacing:.09em; font-weight:700; }.utc-badge { border:1px solid var(--border); padding:5px 9px; border-radius:8px; font-size:.72rem; color:var(--text-2); }
.p0-export p { font-size:.8rem; color:var(--text-2); line-height:1.75; overflow-wrap:anywhere; margin:10px 0; }
.controls { display: flex; flex-wrap: wrap; align-items: center; gap: 12px; margin: 8px 0; }
.controls label { font-size:.8rem; min-width:0; }.presets { gap:6px; margin:20px 0 16px; }.presets .btn { font-size:.75rem; min-height:38px; padding:8px 12px; }
.presets .btn[aria-pressed="true"] { background:var(--brand-light); color:var(--brand); border-color:var(--brand); }
.date-field { display:grid; gap:5px; flex:1 1 145px; }.date-field input { width:100%; min-width:0; background:var(--surface-2); color:var(--text); border:1px solid var(--border); border-radius:10px; min-height:42px; padding:9px; font:inherit; }
.qa-field { display:flex; align-items:center; gap:8px; flex:1 1 200px; line-height:1.5; }.qa-field input { width:17px; height:17px; flex-shrink:0; accent-color:var(--brand); }
.export-stats { display:grid; grid-template-columns:repeat(4,minmax(0,1fr)); gap:10px; margin:18px 0; }.export-stats > div { background:var(--surface-2); padding:14px; border:1px solid var(--border); border-radius:12px; min-width:0; }.export-stats strong { display:block; font-size:1.2rem; font-variant-numeric:tabular-nums; overflow-wrap:anywhere; }.export-stats span { display:block; font-size:.7rem; line-height:1.6; color:var(--text-2); margin-top:4px; }
.export-download { display:flex; flex-wrap:wrap; align-items:center; gap:12px; margin-top:18px; }.export-download span { color:var(--text-3); font-size:.72rem; }.p0-export .export-caption { font-size:.72rem; color:var(--text-3); }.p0-export .export-error { color:var(--red); background:var(--red-dim); padding:12px; border-radius:10px; }
@media(max-width:600px) { .p0-export { padding:16px; }.controls:not(.presets) { display:grid; grid-template-columns:repeat(2,minmax(0,1fr)); gap:12px; }.qa-field, .controls:not(.presets) > button { grid-column:1 / -1; }.export-stats { grid-template-columns:repeat(2,minmax(0,1fr)); }.export-stats > div { padding:12px; }.export-stats strong { font-size:1.05rem; }.export-download .btn { width:100%; white-space:normal; } }
</style>
