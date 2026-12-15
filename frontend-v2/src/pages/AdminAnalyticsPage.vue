<template>
  <AppLayout title="Аналитика">
    <template #header-actions>
      <RouterLink to="/admin" class="btn btn-secondary btn-sm admin-header-link" :aria-label="t('admin.analytics.backToSupport')" :title="t('admin.analytics.backToSupport')">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M19 12H5m7-7-7 7 7 7" /></svg><span>{{ t('admin.analytics.backToSupport') }}</span>
      </RouterLink>
      <a href="/sqladmin/" class="btn btn-secondary btn-sm admin-header-link" :aria-label="t('admin.support.sqlAdmin')" :title="t('admin.support.sqlAdmin')">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" aria-hidden="true"><ellipse cx="12" cy="5" rx="8" ry="3" /><path d="M4 5v7c0 4 16 4 16 0V5M4 12v7c0 4 16 4 16 0v-7" /></svg><span>{{ t('admin.support.sqlAdmin') }}</span>
      </a>
    </template>
    <div class="analytics-workspace">
      <nav class="analytics-tabs" role="tablist" aria-label="Разделы аналитики">
        <button id="analytics-tab-overview" role="tab" :aria-selected="activeTab === 'overview'" aria-controls="analytics-panel-overview" :tabindex="activeTab === 'overview' ? 0 : -1" @click="setTab('overview')" @keydown="pageTabKey($event, 'overview')"><i class="fas fa-chart-simple" aria-hidden="true"></i> Обзор</button>
        <button id="analytics-tab-surveys" role="tab" :aria-selected="activeTab === 'surveys'" aria-controls="analytics-panel-surveys" :tabindex="activeTab === 'surveys' ? 0 : -1" @click="setTab('surveys')" @keydown="pageTabKey($event, 'surveys')"><i class="far fa-comment-dots" aria-hidden="true"></i> Опросы</button>
      </nav>
      <section v-if="overviewVisited" v-show="activeTab === 'overview'" id="analytics-panel-overview" role="tabpanel" aria-labelledby="analytics-tab-overview">
        <AnalyticsExport />
        <details class="analytics-guide"><summary>Как читать сводку ниже</summary><p>Карточки объединяют показатели за всё время и последние 30 дней. Premium включает пробный и подарочный доступ. Денежные суммы ниже основаны на записях платежей; подтверждённые поступления за выбранный период — в блоке выгрузки выше.</p></details>
        <div v-if="loading" class="card empty-state"><p>{{ t('common.loading') }}</p></div>
        <div v-else-if="loadError" class="card load-error" role="alert"><p>{{ loadError }}</p><button class="btn btn-secondary" @click="loadOverview">Повторить</button></div>
        <template v-else>
      <!-- ── Обзор ── -->
      <div class="section-label">{{ t('admin.analytics.overview') }}</div>
      <div class="stat-grid">
        <div class="card stat-card"><div class="stat-val">{{ overview?.total_users }}</div><div class="stat-lbl">{{ t('admin.analytics.totalUsers') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.verified_users }}</div><div class="stat-lbl">{{ t('admin.analytics.verifiedUsers') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.premium_active }}</div><div class="stat-lbl">{{ t('admin.analytics.premiumActive') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.signups_today }}</div><div class="stat-lbl">{{ t('admin.analytics.signupsToday') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.signups_7d }}</div><div class="stat-lbl">{{ t('admin.analytics.signups7d') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.signups_30d }}</div><div class="stat-lbl">{{ t('admin.analytics.signups30d') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.dau }}</div><div class="stat-lbl">{{ t('admin.analytics.dau') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.wau }}</div><div class="stat-lbl">{{ t('admin.analytics.wau') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.mau }}</div><div class="stat-lbl">{{ t('admin.analytics.mau') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.revenue_30d_rub }} ₽</div><div class="stat-lbl">{{ t('admin.analytics.revenue30d') }}</div></div>
        <div class="card stat-card"><div class="stat-val">{{ overview?.revenue_total_rub }} ₽</div><div class="stat-lbl">{{ t('admin.analytics.revenueTotal') }}</div></div>
      </div>

      <!-- ── Регистрации ── -->
      <div class="section-label">{{ t('admin.analytics.registrations') }}</div>
      <div class="card">
        <BarChart :series="regSeries" />
      </div>
      <div class="card source-table">
        <div class="source-title">{{ t('admin.analytics.bySource') }}</div>
        <div v-for="s in registrations?.by_source" :key="s.utm_source" class="source-row">
          <span class="source-name">{{ s.utm_source === '(direct)' ? t('admin.analytics.direct') : s.utm_source }}</span>
          <div class="source-bar-wrap"><div class="source-bar" :style="{ width: sourcePct(s.count) + '%' }"></div></div>
          <span class="source-count">{{ s.count }}</span>
        </div>
      </div>

      <!-- ── ИИ ── -->
      <div class="section-label">{{ t('admin.analytics.aiUsage') }}</div>
      <div class="card">
        <BarChart :series="chatSeries" color="var(--brand)" :label="t('admin.analytics.chat')" />
        <BarChart :series="planSeries" color="var(--blue)" :label="t('admin.analytics.plan')" />
      </div>

      <!-- ── Retention ── -->
      <div class="section-label">{{ t('admin.analytics.retention') }}</div>
      <p class="hint">{{ t('admin.analytics.retentionHint') }}</p>
      <div class="card retention-desktop">
        <table class="cohort-table">
          <thead>
            <tr>
              <th>{{ t('admin.analytics.cohortWeek') }}</th>
              <th>{{ t('admin.analytics.cohortSize') }}</th>
              <th v-for="w in 5" :key="w">{{ t('admin.analytics.week') }} {{ w - 1 }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="c in retention?.cohorts" :key="c.cohort_week">
              <td>{{ c.cohort_week }}</td>
              <td>{{ c.size }}</td>
              <td v-for="(v, i) in c.retention" :key="i" :style="cohortCellStyle(v)">
                {{ v === null ? '—' : v + '%' }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div class="retention-mobile">
        <article v-for="c in retention?.cohorts" :key="c.cohort_week" class="card cohort-card">
          <header><strong>{{ c.cohort_week }}</strong><span>{{ userCount(c.size) }}</span></header>
          <div class="cohort-weeks"><div v-for="(v, i) in c.retention" :key="i"><small>Нед. {{ i }}</small><strong :style="cohortCellStyle(v)">{{ v === null ? '—' : v + '%' }}</strong></div></div>
        </article>
        <p v-if="!retention?.cohorts.length" class="hint">Пока нет когорт для сравнения.</p>
      </div>

      <!-- ── Воронка ── -->
      <div class="section-label">{{ t('admin.analytics.funnel') }}</div>
      <div class="card funnel">
        <div v-for="s in funnel?.steps" :key="s.step" class="funnel-row">
          <span class="funnel-label">{{ (t(`admin.analytics.funnelSteps.${s.step}`)) }}</span>
          <div class="funnel-bar-wrap"><div class="funnel-bar" :style="{ width: s.pct_of_registered + '%' }"></div></div>
          <span class="funnel-count">{{ s.count }} <small>({{ s.pct_of_registered }}%)</small></span>
        </div>
      </div>
        </template>
      </section>
      <section v-if="surveysVisited" v-show="activeTab === 'surveys'" id="analytics-panel-surveys" role="tabpanel" aria-labelledby="analytics-tab-surveys"><SurveyAdmin /></section>
    </div>
  </AppLayout>
</template>

<script setup lang="ts">
import AnalyticsExport from '@/components/admin/AnalyticsExport.vue'
import SurveyAdmin from '@/components/admin/SurveyAdmin.vue'
import { ref, computed, onMounted, watch, nextTick } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import AppLayout from '@/components/layout/AppLayout.vue'
import BarChart from '@/components/admin/BarChart.vue'
import { adminAnalyticsApi } from '@/api'
import type { AdminOverview, AdminRegistrations, AdminAiUsage, AdminRetention, AdminFunnel } from '@/api/types'

const { t } = useI18n()
const route = useRoute(), router = useRouter()
const activeTab = computed(() => route.query.tab === 'surveys' ? 'surveys' : 'overview')
const overviewVisited = ref(activeTab.value === 'overview'), surveysVisited = ref(activeTab.value === 'surveys')
async function setTab(tab: 'overview' | 'surveys') { await router.replace({ query: {...route.query,tab: tab === 'surveys' ? tab : undefined} }); window.scrollTo({top:0,behavior:'instant'}) }
function pageTabKey(e: KeyboardEvent, tab: 'overview' | 'surveys') {
  if (!['ArrowLeft','ArrowRight','Home','End'].includes(e.key)) return
  e.preventDefault(); const target = e.key === 'Home' ? 'overview' : e.key === 'End' ? 'surveys' : tab === 'overview' ? 'surveys' : 'overview'
  setTab(target); nextTick(() => document.getElementById(`analytics-tab-${target}`)?.focus())
}
watch(activeTab, tab => { if (tab === 'surveys') surveysVisited.value = true; else { overviewVisited.value = true; if (!loaded && !loading.value) loadOverview() } })

const loading = ref(false), loadError = ref('')
let loaded = false
const overview = ref<AdminOverview | null>(null)
const registrations = ref<AdminRegistrations | null>(null)
const aiUsage = ref<AdminAiUsage | null>(null)
const retention = ref<AdminRetention | null>(null)
const funnel = ref<AdminFunnel | null>(null)

async function loadOverview() {
  loading.value = true; loadError.value = ''
  try {
  const [o, r, a, ret, f] = await Promise.all([
    adminAnalyticsApi.overview(),
    adminAnalyticsApi.registrations(30),
    adminAnalyticsApi.aiUsage(30),
    adminAnalyticsApi.retention(8),
    adminAnalyticsApi.funnel(),
  ])
  overview.value = o
  registrations.value = r
  aiUsage.value = a
  retention.value = ret
  funnel.value = f
  loaded = true
  } catch (e) { loadError.value = e instanceof Error ? e.message : 'Не удалось загрузить сводку' }
  finally { loading.value = false }
}
onMounted(() => { if (activeTab.value === 'overview') loadOverview() })

const regSeries = computed(() => registrations.value?.series.map(d => ({ label: d.date, value: d.count })) ?? [])
const chatSeries = computed(() => aiUsage.value?.series.map(d => ({ label: d.date, value: d.chat })) ?? [])
const planSeries = computed(() => aiUsage.value?.series.map(d => ({ label: d.date, value: d.plan })) ?? [])

const maxSourceCount = computed(() => Math.max(1, ...(registrations.value?.by_source.map(s => s.count) ?? [1])))
function sourcePct(count: number) {
  return Math.round((count / maxSourceCount.value) * 100)
}
function userCount(n: number) { const form = new Intl.PluralRules('ru').select(n); return `${n} ${form === 'one' ? 'пользователь' : form === 'few' ? 'пользователя' : 'пользователей'}` }

function cohortCellStyle(v: number | null) {
  if (v === null) return { opacity: 0.35 }
  // 0% -> прозрачный, 100% -> насыщенный брендовый
  const alpha = Math.max(0.08, Math.min(1, v / 100))
  return { background: `color-mix(in srgb, var(--brand) ${Math.round(alpha * 100)}%, transparent)` }
}
</script>

<style scoped>
.analytics-workspace, .analytics-workspace > section { min-width:0; max-width:100%; }
.analytics-tabs { display:flex; gap:6px; border-bottom:1px solid var(--border); margin-bottom:26px; }
.analytics-tabs button { font:inherit; font-size:.9rem; font-weight:600; color:var(--text-2); background:none; border:0; border-bottom:2px solid transparent; padding:14px 22px; min-height:48px; cursor:pointer; }
.analytics-tabs button i { margin-right:8px; }.analytics-tabs button[aria-selected="true"] { color:var(--brand); border-bottom-color:var(--brand); }
.analytics-tabs button:focus-visible { outline:2px solid var(--brand); outline-offset:-3px; }
.admin-header-link { display:inline-flex; gap:6px; }
.admin-header-link svg { width:16px; height:16px; }
.analytics-guide { color:var(--text-2); font-size:.78rem; line-height:1.75; padding:14px 16px; border:1px solid var(--border); border-radius:12px; background:var(--surface-2); margin:18px 0; }
.analytics-guide summary { cursor:pointer; font-weight:600; }.analytics-guide p { margin-top:8px; }
.load-error { color:var(--red); display:grid; gap:12px; justify-items:start; }
.analytics-workspace .card { min-width:0; max-width:100%; }
.section-label { font-weight: 600; font-size: 0.9rem; color: var(--text-2); margin: 24px 0 10px; text-transform: uppercase; letter-spacing: 0.02em; }
.section-label:first-child { margin-top: 0; }
.hint { font-size: 0.82rem; color: var(--text-3); margin: -4px 0 10px; }

.stat-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap: 10px; }
.stat-card { padding: 14px; text-align: left; }
.stat-val { font-size: 1.5rem; font-weight: 700; overflow-wrap:anywhere; font-variant-numeric:tabular-nums; }
.stat-lbl { font-size: 0.78rem; color: var(--text-3); margin-top: 2px; }

.source-table { margin-top: 10px; }
.source-title { font-weight: 600; font-size: 0.85rem; margin-bottom: 10px; }
.source-row { display:grid; grid-template-columns:minmax(0,120px) minmax(0,1fr) max-content; align-items:center; gap:10px; padding:8px 0; }
.source-name { min-width:0; overflow-wrap:anywhere; font-size:.85rem; }
.source-bar-wrap { min-width:0; height: 10px; background: var(--surface-3); border-radius: 5px; overflow: hidden; }
.source-bar { height: 100%; background: var(--brand); border-radius: 5px; }
.source-count { text-align:right; font-size:.85rem; font-weight:600; font-variant-numeric:tabular-nums; }

.cohort-table { width: 100%; border-collapse: collapse; font-size: 0.82rem; }
.cohort-table th, .cohort-table td { padding: 8px 10px; text-align: center; white-space: nowrap; }
.cohort-table th { color: var(--text-3); font-weight: 600; font-size: 0.75rem; text-transform: uppercase; }
.cohort-table td:first-child, .cohort-table th:first-child { text-align: left; }

.funnel-row { display:grid; grid-template-columns:minmax(0,180px) minmax(0,1fr) max-content; align-items:center; gap:10px; padding:10px 0; }
.funnel-label { font-size:.85rem; min-width:0; overflow-wrap:anywhere; }
.funnel-bar-wrap { min-width:0; height: 14px; background: var(--surface-3); border-radius: 7px; overflow: hidden; }
.funnel-bar { height: 100%; background: var(--brand); border-radius: 7px; }
.funnel-count { text-align:right; font-size:.85rem; font-weight:600; font-variant-numeric:tabular-nums; }
.funnel-count small { color: var(--text-3); font-weight: 400; }
.retention-desktop { overflow-x:auto; }.retention-mobile { display:none; }
@media(max-width:760px) { .admin-header-link span { display:none; }.admin-header-link { width:34px; min-height:34px; padding:6px; justify-content:center; } }
@media(max-width:600px) {
  .analytics-tabs { margin-bottom:20px; }.analytics-tabs button { flex:1; padding:12px 10px; }
  .stat-grid { grid-template-columns:repeat(2,minmax(0,1fr)); }.stat-card { min-width:0; padding:14px 12px; }.stat-val { font-size:1.25rem; }
  .source-row, .funnel-row { grid-template-columns:minmax(0,1fr) max-content; row-gap:7px; }
  .source-name, .funnel-label { grid-column:1; }.source-count, .funnel-count { grid-column:2; grid-row:1; }
  .source-bar-wrap, .funnel-bar-wrap { grid-column:1 / -1; grid-row:2; }
  .retention-desktop { display:none; }.retention-mobile { display:grid; gap:10px; }
  .cohort-card { padding:14px; }.cohort-card header { display:flex; flex-wrap:wrap; gap:6px 12px; justify-content:space-between; font-size:.78rem; }.cohort-card header span { color:var(--text-2); }
  .cohort-weeks { display:grid; grid-template-columns:repeat(5,minmax(0,1fr)); gap:5px; margin-top:12px; }
  .cohort-weeks small { display:block; font-size:.6rem; color:var(--text-3); text-align:center; margin-bottom:5px; }
  .cohort-weeks strong { display:block; padding:8px 2px; border-radius:7px; text-align:center; font-size:.7rem; font-variant-numeric:tabular-nums; }
}
</style>
