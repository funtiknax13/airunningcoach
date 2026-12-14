<template>
  <section class="card p0-export">
    <h3>Проверяемая аналитика P0.1</h3>
    <p>Период UTC, обе выбранные даты включены. Администраторы и явно отмеченные тестовые аккаунты исключены по умолчанию.</p>
    <div class="controls">
      <button v-for="days in [7, 14, 30, 90]" :key="days" class="btn btn-secondary" :disabled="busy" @click="preset(days)">{{ days }} дней</button>
      <button class="btn btn-secondary" :disabled="busy" @click="allTime">Всё доступное время</button>
    </div>
    <div class="controls">
      <label>С <input v-model="from" type="date" @input="mode = 'range'"></label>
      <label>По <input v-model="through" type="date" @input="mode = 'range'"></label>
      <label><input v-model="includeExcluded" type="checkbox"> Включить исключённые (QA)</label>
      <button class="btn btn-secondary" :disabled="busy" @click="generate">Рассчитать период</button>
    </div>
    <p data-testid="selected-period">Выбрано: {{ mode === 'all_time' ? 'всё доступное время' : `${from} — ${through} включительно (UTC)` }}.</p>
    <p v-if="busy">Подготавливаю снимок выбранного периода…</p>
    <p v-if="error" role="alert">{{ error }}</p>
    <template v-if="snapshot">
      <p data-testid="archive-period"><strong>Архив за {{ snapshot.report.period.from }} — {{ inclusiveEnd }} включительно (UTC)</strong>;
        {{ snapshot.report.period.calendar_days }} календарных дней, {{ snapshot.report.period.daily_rows }} строк daily.
        <strong v-if="snapshot.report.period.incomplete"> Текущий день или период неполный.</strong></p>
      <p>Снимок {{ snapshot.report.as_of }}. Фильтр QA в этом снимке: {{ snapshot.report.filters.include_excluded ? 'включён' : 'выключен' }}.</p>
      <p>Новые аккаунты: {{ snapshot.report.totals.registrations }};
        содержательно активные (прокси): {{ snapshot.report.totals.meaningful_active_users }};
        успешные платежи: {{ snapshot.report.totals.successful_payments }}.
        Подтверждённая сумма: {{ rubles(snapshot.report.totals.gross_confirmed_kopecks) }};
        отдельно неподтверждённая: {{ rubles(snapshot.report.totals.gross_unverified_kopecks) }}.</p>
      <button class="btn btn-primary" :disabled="busy" @click="download">Выгрузить для анализа</button>
      <p>ZIP содержит именно указанный диапазон и снимок. Изменение дат или фильтра сбрасывает старый архив. Архив закрытый.</p>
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
.p0-export p { font-size: .85rem; color: var(--text-2); }
.controls { display: flex; flex-wrap: wrap; align-items: center; gap: 12px; margin: 8px 0; }
.controls label { font-size: .85rem; }
</style>
