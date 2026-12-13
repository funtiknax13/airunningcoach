<template>
  <section class="card p0-export">
    <h3>Проверяемая аналитика P0</h3>
    <p>Период UTC, обе выбранные даты включены. Администраторы и явно отмеченные тестовые аккаунты исключены по умолчанию.</p>
    <div class="controls">
      <label>С <input v-model="from" type="date"></label>
      <label>По <input v-model="through" type="date"></label>
      <label><input v-model="includeExcluded" type="checkbox"> Включить исключённые (QA)</label>
      <button class="btn btn-secondary" :disabled="busy" @click="generate(false)">Рассчитать период</button>
      <button class="btn btn-secondary" :disabled="busy" @click="generate(true)">Всё доступное время</button>
    </div>
    <p v-if="error" role="alert">{{ error }}</p>
    <template v-if="snapshot">
      <p>Снимок {{ snapshot.report.as_of }} · {{ snapshot.report.period.from }} — {{ inclusiveEnd }}
        <strong v-if="snapshot.report.period.incomplete"> · текущий день неполный</strong></p>
      <p>Новые аккаунты: {{ snapshot.report.totals.registrations }};
        содержательно активные (прокси): {{ snapshot.report.totals.meaningful_active_users }};
        успешные платежи: {{ snapshot.report.totals.successful_payments }}.
        Подтверждённая сумма: {{ (snapshot.report.totals.gross_confirmed_kopecks / 100).toFixed(2) }} ₽;
        отдельно неподтверждённая: {{ (snapshot.report.totals.gross_unverified_kopecks / 100).toFixed(2) }} ₽.</p>
      <button class="btn btn-primary" :disabled="busy" @click="download">Выгрузить для анализа</button>
      <p>ZIP содержит именно этот снимок. До начала сбора события недоступны; Premium не означает оплату. Архив закрытый.</p>
    </template>
  </section>
</template>

<script setup lang="ts">
import { ref, computed, onMounted } from 'vue'
import { api } from '@/api/client'

const through = ref(new Date(Date.now() - 86400000).toISOString().slice(0, 10))
const from = ref(new Date(Date.now() - 7 * 86400000).toISOString().slice(0, 10))
const includeExcluded = ref(false), busy = ref(false), error = ref('')
interface Snapshot {
  archive: string
  report: {
    as_of: string
    period: { from: string; to_exclusive: string; incomplete: boolean }
    totals: Record<string, number>
  }
}
const snapshot = ref<Snapshot | null>(null)
const inclusiveEnd = computed(() => snapshot.value ? new Date(new Date(snapshot.value.report.period.to_exclusive).getTime() - 86400000).toISOString().slice(0, 10) : '')
async function generate(all: boolean) {
  busy.value = true; error.value = ''; snapshot.value = null
  try {
    if (!all && (!from.value || !through.value || from.value > through.value)) throw new Error('Проверьте даты периода')
    snapshot.value = await api.request<Snapshot>('/api/admin/analytics/p0/snapshot', 'POST', {
      from_date: all ? null : from.value,
      to_exclusive: all ? null : new Date(new Date(through.value).getTime() + 86400000).toISOString().slice(0, 10),
      include_excluded: includeExcluded.value,
    })
  } catch (e: unknown) { error.value = e instanceof Error ? e.message : 'Ошибка расчёта' }
  finally { busy.value = false }
}
async function download() {
  if (!snapshot.value) return
  busy.value = true; error.value = ''
  try {
    const res = await fetch('/api/admin/analytics/p0/archives/' + snapshot.value.archive,
      { headers: { Authorization: 'Bearer ' + api.getToken() }, cache: 'no-store' })
    if (!res.ok) throw new Error('Архив недоступен. Пересчитайте период.')
    const url = URL.createObjectURL(await res.blob()), link = document.createElement('a')
    link.href = url; link.download = snapshot.value.archive; link.click()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  } catch (e: unknown) { error.value = e instanceof Error ? e.message : 'Ошибка выгрузки' }
  finally { busy.value = false }
}
onMounted(() => generate(true))
</script>

<style scoped>
.p0-export { padding: 18px; margin-bottom: 20px; }
.p0-export p { font-size: .85rem; color: var(--text-2); }
.controls { display: flex; flex-wrap: wrap; align-items: center; gap: 12px; }
.controls label { font-size: .85rem; }
</style>
