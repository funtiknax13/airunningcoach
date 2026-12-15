<template>
  <section class="surveys-workspace" aria-labelledby="surveys-heading">
    <header class="workspace-heading">
      <div><p class="eyebrow">Обратная связь</p><h2 id="surveys-heading">Опросы пользователей</h2>
        <p class="muted">Три короткие анкеты. Выберите кампанию, чтобы посмотреть условия, вопросы и результаты.</p></div>
      <button class="btn btn-secondary refresh" :disabled="loading" @click="load"><i class="fas fa-rotate" aria-hidden="true"></i> Обновить</button>
    </header>
    <div v-if="stats" class="launch-banner" :class="{ live: stats.enabled }" role="status">
      <i :class="stats.enabled ? 'fas fa-circle-check' : 'fas fa-circle-pause'" aria-hidden="true"></i>
      <div><strong>{{ stats.enabled ? 'Общий показ опросов включён' : 'Общий показ опросов выключен' }}</strong>
        <p>{{ stats.enabled ? 'Новые приглашения получают пользователи, подходящие под условия запущенных кампаний.' : 'Можно изучить результаты, подготовить кампании и проверить предпросмотр. Новые приглашения пока не выдаются.' }}</p></div>
    </div>
    <div v-if="error" class="error-box" role="alert">{{ error }} <button class="text-button" @click="load">Повторить</button></div>
    <div v-if="!stats && loading" class="survey-tiles" aria-busy="true"><div v-for="n in 3" :key="n" class="card tile-skeleton">Загружаем кампанию…</div></div>
    <div v-if="stats" class="survey-tiles">
      <button v-for="campaign in stats.campaigns" :key="campaign.campaign_code" type="button" class="survey-tile" :data-campaign="campaign.campaign_code" @click="select(campaign.campaign_code)">
        <div class="tile-top"><span class="campaign-icon"><svg viewBox="0 0 24 24" aria-hidden="true"><path :d="iconPath(campaign.campaign_code)" /></svg></span>
          <span class="status-pill" :class="status(campaign).kind"><span class="status-dot"></span>{{ status(campaign).label }}</span></div>
        <h3>{{ campaign.name }}</h3><p class="tile-description">{{ campaign.description }}</p>
        <div class="tile-reward"><i class="fas fa-gift" aria-hidden="true"></i> {{ campaign.reward_days }} дня Premium <span>· {{ questionCount(campaign) }}</span></div>
        <div class="tile-stats"><div><strong>{{ count(metric(campaign.campaign_code)?.completed_users) }}</strong><span>ответили</span></div>
          <div><strong>{{ pct(metric(campaign.campaign_code)?.completion_ratio) }}</strong><span>из увидевших</span></div></div>
        <footer><span>Условия и результаты</span><span aria-hidden="true">→</span></footer>
      </button>
    </div>
    <p v-if="stats" class="workspace-footnote">За всю доступную историю, без администраторов и тестовых аккаунтов. Снимок: {{ dateTime(stats.as_of) }}. Фильтр периода вкладки «Обзор» сюда не применяется.</p>
    <Teleport to="body">
      <div v-if="selected && !previewData" class="campaign-overlay" @click.self="close" @keydown.esc.stop.prevent="close">
        <section ref="dialog" role="dialog" aria-modal="true" aria-labelledby="campaign-title" class="campaign-dialog" tabindex="-1" @keydown.tab="trapFocus">
          <header class="dialog-header"><div class="dialog-title"><p class="eyebrow">Кампания · приоритет {{ selected.priority }}</p><h2 id="campaign-title">{{ selected.name }}</h2>
            <span class="status-pill" :class="status(selected).kind"><span class="status-dot"></span>{{ status(selected).label }}</span></div>
            <button type="button" class="icon-button" aria-label="Закрыть кампанию" @click="close">×</button></header>
          <div class="dialog-intro"><span class="reward-pill"><i class="fas fa-gift" aria-hidden="true"></i> {{ selected.reward_days }} дня Premium за ответ</span><p class="muted">{{ selected.description }}</p></div>
          <div class="detail-tabs" role="tablist" aria-label="Разделы кампании">
            <button v-for="tab in detailTabs" :id="`campaign-tab-${tab.id}`" :key="tab.id" role="tab" :aria-selected="pane === tab.id" :aria-controls="`campaign-panel-${tab.id}`" :tabindex="pane === tab.id ? 0 : -1" @click="pane = tab.id" @keydown="tabKey($event, tab.id)">{{ tab.label }}</button>
          </div>
          <div v-if="actionError" class="error-box dialog-error" role="alert">{{ actionError }}</div>
          <div :id="`campaign-panel-${pane}`" ref="paneBody" role="tabpanel" :aria-labelledby="`campaign-tab-${pane}`" class="dialog-content">
            <template v-if="pane === 'conditions'">
              <section class="detail-section"><h3>Кому показывается</h3><ul class="condition-list"><li v-for="item in selected.conditions" :key="item"><i class="fas fa-check" aria-hidden="true"></i><span>{{ item }}</span></li></ul></section>
              <section class="detail-section"><h3>Общие условия</h3><ul class="plain-list"><li v-for="item in selected.shared_conditions" :key="item">{{ item }}</li></ul></section>
              <section class="detail-section"><h3>Правила участия</h3><ul class="plain-list"><li v-for="item in selected.participation_rules" :key="item">{{ item }}</li></ul></section>
              <div class="control-panel"><div><strong>{{ status(selected).label }}</strong><p>{{ selected.enabled ? stats?.enabled ? 'Кампания выдаёт новые приглашения подходящим пользователям.' : 'Кампания подготовлена. Для выдачи приглашений нужно общее включение показов на сервере.' : 'Новые приглашения по этой кампании не выдаются.' }}</p></div>
                <button class="btn" :class="selected.enabled ? 'btn-secondary' : 'btn-primary'" :disabled="busy" @click="toggle(selected)">{{ busy ? 'Сохраняем…' : selected.enabled ? 'Выключить кампанию' : stats?.enabled ? 'Запустить кампанию' : 'Подготовить кампанию' }}</button></div>
            </template>
            <template v-else-if="pane === 'questions'">
              <h3>Анкета · {{ questionCount(selected) }}</h3><p class="muted">Один вариант ответа в каждом вопросе. Награда одинакова для всех ответов.</p>
              <section v-for="(q, index) in selected.questions" :key="q.code" class="question-card"><span class="question-number">Вопрос {{ index + 1 }}</span><h4>{{ q.title }}</h4>
                <ol class="answer-options"><li v-for="choice in q.choices" :key="choice.code"><span class="radio-outline" aria-hidden="true"></span>{{ choice.label }}</li></ol></section>
              <div class="comment-explanation"><strong>Хочешь что-нибудь добавить?</strong><p>В конце анкеты — необязательный комментарий до 500 символов с напоминанием не указывать личные данные.</p></div>
              <button class="btn btn-primary preview-button" :disabled="busy" @click="preview(selected.campaign_code)"><i class="fas fa-eye" aria-hidden="true"></i> Предпросмотр</button><p class="caption">Откроется реальный интерфейс анкеты. Ответы не сохраняются, Premium не начисляется.</p>
            </template>
            <template v-else-if="pane === 'results'">
              <h3>Результаты за всё время</h3><div class="result-stats"><div v-for="item in resultMetrics" :key="item.label" class="result-stat"><strong>{{ item.value }}</strong><span>{{ item.label }}</span></div></div>
              <p class="caption">Конверсия — доля завершивших среди увидевших приглашение. «—» означает отсутствие наблюдаемого знаменателя или данных.</p>
              <section v-for="q in selected.questions" :key="q.code" class="detail-section"><h4>{{ q.title }}</h4>
                <div v-for="a in distribution(selected.campaign_code, q.code)" :key="a.answer_code" class="answer-result"><div><span>{{ a.answer_label }}</span><strong>{{ count(a.response_count) }} <small>{{ pct(a.response_ratio) }}</small></strong></div><div class="answer-track"><span :style="{width: ((a.response_ratio || 0) * 100) + '%'}"></span></div></div>
              </section>
            </template>
            <template v-else>
              <h3>Комментарии к этой анкете</h3><p class="caption">Только для администратора. Хранятся до 90 дней и не попадают в аналитический ZIP.</p>
              <p v-if="commentsLoading" class="empty-message" role="status">Загружаем комментарии…</p>
              <div v-else-if="commentsError" class="error-box" role="alert">{{ commentsError }} <button class="text-button" @click="loadComments">Повторить</button></div>
              <template v-else>
                <p v-if="!comments.length" class="empty-message"><i class="far fa-comment" aria-hidden="true"></i> Комментариев пока нет</p>
                <article v-for="item in comments" :key="item.id" class="comment-card ym-hide-content"><time>{{ dateTime(item.created_at) }}</time><p class="plain-comment">{{ item.comment }}</p>
                  <div v-if="confirmDelete === item.id" class="delete-confirm"><span>Удалить этот комментарий?</span><button class="text-button danger" :disabled="busy" @click="remove(item.id)">Удалить</button><button class="text-button" :disabled="busy" @click="confirmDelete = null">Отмена</button></div>
                  <button v-else class="text-button danger" @click="confirmDelete = item.id">Удалить комментарий</button></article>
                <p v-if="deletedMessage" class="caption" role="status">Комментарий удалён. Ответы и статистика сохранены.</p>
                <nav v-if="total > 25" class="comment-pagination" aria-label="Страницы комментариев"><button class="btn btn-secondary" :disabled="page === 1 || busy" @click="changePage(-1)">Назад</button><span>{{ page }} / {{ Math.ceil(total / 25) }}</span><button class="btn btn-secondary" :disabled="page * 25 >= total || busy" @click="changePage(1)">Далее</button></nav>
              </template>
            </template>
          </div>
          <footer class="dialog-footer"><span>Версия {{ selected.campaign_version }} · {{ questionCount(selected) }}</span><button class="btn btn-secondary" @click="close">Закрыть</button></footer>
        </section>
      </div>
    </Teleport>
    <SurveyCard v-if="previewData" :preview="previewData" auto-open @preview-close="previewData = null" />
  </section>
</template>

<script setup lang="ts">
import { ref, computed, watch, nextTick, onMounted, onUnmounted } from 'vue'
import { api } from '@/api/client'
import { lockModalScroll } from '@/utils/modalScroll'
import SurveyCard, { type Invitation } from '@/components/SurveyCard.vue'
type Pane = 'conditions' | 'questions' | 'results' | 'comments'
type Metric = { campaign_code: string; invited_users: number | null; shown_users: number | null; snoozed_users: number | null; dismissed_users: number | null; completed_users: number | null; completion_ratio: number | null; premium_days_granted: number | null; rewarded_users: number | null }
type Answer = { campaign_code: string; question_code: string; answer_code: string; answer_label: string; response_count: number | null; response_ratio: number | null }
type Campaign = Invitation & { enabled: boolean; name: string; campaign_version: number; priority: number; description: string; conditions: string[]; shared_conditions: string[]; participation_rules: string[] }
type Comment = {id: number; created_at: string; comment: string}
const stats = ref<{enabled: boolean; as_of: string; campaigns: Campaign[]; 'surveys.csv': Metric[]; 'survey_answers.csv': Answer[]} | null>(null)
const selectedCode = ref<string | null>(null), selected = computed(() => stats.value?.campaigns.find(c => c.campaign_code === selectedCode.value))
const pane = ref<Pane>('conditions'), previewData = ref<Invitation | null>(null), dialog = ref<HTMLElement>(), paneBody = ref<HTMLElement>()
const loading = ref(false), busy = ref(false), error = ref(''), actionError = ref('')
const comments = ref<Comment[]>([]), page = ref(1), total = ref(0), commentsLoading = ref(false), commentsError = ref('')
const confirmDelete = ref<number | null>(null), deletedMessage = ref(false)
const detailTabs: {id: Pane; label: string}[] = [{id:'conditions',label:'Условия'},{id:'questions',label:'Вопросы'},{id:'results',label:'Результаты'},{id:'comments',label:'Комментарии'}]
let commentRequest = 0, previewRequest = 0, releaseScroll: (() => void) | undefined, previousFocus: HTMLElement | null = null
watch(() => !!selected.value && !previewData.value, open => {
  if (open) { releaseScroll = lockModalScroll(); nextTick(() => dialog.value?.focus()) }
  else { releaseScroll?.(); releaseScroll = undefined }
})
function status(c: Campaign) { return !c.enabled ? {kind:'off',label:'Выключен'} : stats.value?.enabled ? {kind:'running',label:'Запущен'} : {kind:'ready',label:'Готов к запуску'} }
function iconPath(code: string) { return code === 'returning_user_v1' ? 'M9 10H4V5M4 10a8 8 0 1 1 1 8' : code === 'active_free_v1' ? 'M3 7l4 4 5-7 5 7 4-4-2 12H5L3 7z' : 'M16 8l-3 5-5 3 3-5 5-3zM12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20' }
function count(value: number | null | undefined) { return value == null ? '—' : value.toLocaleString('ru-RU') }
function pct(value: number | null | undefined) { return value == null ? '—' : (value * 100).toLocaleString('ru-RU',{maximumFractionDigits:1}) + '%' }
function dateTime(value: string) { return new Date(value).toLocaleString('ru-RU',{dateStyle:'short',timeStyle:'short'}) }
function questionCount(c: Invitation) { return c.questions.length === 1 ? '1 вопрос' : `${c.questions.length} вопроса` }
function metric(code: string) { return stats.value?.['surveys.csv'].find(r => r.campaign_code === code) }
function distribution(code: string, question: string) { return stats.value?.['survey_answers.csv'].filter(r => r.campaign_code === code && r.question_code === question) || [] }
const resultMetrics = computed(() => { const m = selected.value ? metric(selected.value.campaign_code) : undefined; return [
  {label:'Приглашены',value:count(m?.invited_users)},{label:'Увидели',value:count(m?.shown_users)},{label:'Отложили',value:count(m?.snoozed_users)},{label:'Отказались',value:count(m?.dismissed_users)},
  {label:'Заполнили',value:count(m?.completed_users)},{label:'Конверсия',value:pct(m?.completion_ratio)},{label:'Получили награду',value:count(m?.rewarded_users)},{label:'Дней Premium выдано',value:count(m?.premium_days_granted)}] })
function select(code: string) { previewRequest++; previousFocus = document.activeElement as HTMLElement; pane.value = 'conditions'; actionError.value = ''; selectedCode.value = code }
function close() { previewRequest++; selectedCode.value = null; commentRequest++; nextTick(() => previousFocus?.focus()) }
function trapFocus(e: KeyboardEvent) {
  const controls = dialog.value?.querySelectorAll<HTMLElement>('button:not(:disabled):not([tabindex="-1"]), a[href], input, textarea'); if (!controls?.length) return
  const first = controls[0], last = controls[controls.length - 1]
  if (e.shiftKey && (document.activeElement === first || document.activeElement === dialog.value)) { e.preventDefault(); last?.focus() }
  else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first?.focus() }
}
function tabKey(e: KeyboardEvent, id: Pane) {
  const i = detailTabs.findIndex(t => t.id === id), n = e.key === 'ArrowRight' ? (i + 1) % 4 : e.key === 'ArrowLeft' ? (i + 3) % 4 : e.key === 'Home' ? 0 : e.key === 'End' ? 3 : -1
  const tab = detailTabs[n]; if (!tab) return
  e.preventDefault(); pane.value = tab.id; nextTick(() => document.getElementById(`campaign-tab-${tab.id}`)?.focus())
}
async function load() { loading.value = true; error.value = ''; try { stats.value = await api.request('/api/admin/surveys/stats') } catch (e) { error.value = e instanceof Error ? e.message : 'Не удалось загрузить опросы' } finally { loading.value = false } }
async function toggle(c: Campaign) {
  busy.value = true; actionError.value = ''
  try { const r = await api.request<{enabled: boolean; global_enabled: boolean}>(`/api/admin/surveys/campaigns/${c.campaign_code}`, 'PATCH', {enabled: !c.enabled}); c.enabled = r.enabled; if (stats.value) stats.value.enabled = r.global_enabled }
  catch (e) { actionError.value = e instanceof Error ? e.message : 'Не удалось изменить статус' } finally { busy.value = false }
}
async function preview(code: string) {
  const request = ++previewRequest; busy.value = true; actionError.value = ''
  try { const result = await api.request<Invitation>(`/api/admin/surveys/preview/${code}`); if (request === previewRequest && selectedCode.value === code) previewData.value = result }
  catch (e) { if (request === previewRequest) actionError.value = e instanceof Error ? e.message : 'Не удалось открыть предпросмотр' }
  finally { busy.value = false }
}
watch([selectedCode,pane], () => { commentRequest++; comments.value = []; page.value = 1; total.value = 0; confirmDelete.value = null; deletedMessage.value = false; if (selectedCode.value && pane.value === 'comments') loadComments() })
watch(pane, () => nextTick(() => { if (paneBody.value) paneBody.value.scrollTop = 0 }))
async function loadComments() {
  const code = selectedCode.value; if (!code) return
  const request = ++commentRequest; commentsLoading.value = true; commentsError.value = ''
  try { const r = await api.request<{items: Comment[]; total: number}>(`/api/admin/surveys/responses?page=${page.value}&campaign_code=${encodeURIComponent(code)}`); if (request === commentRequest) { comments.value = r.items; total.value = r.total } }
  catch (e) { if (request === commentRequest) commentsError.value = e instanceof Error ? e.message : 'Не удалось загрузить комментарии' }
  finally { if (request === commentRequest) commentsLoading.value = false }
}
function changePage(delta: number) { page.value += delta; loadComments() }
async function remove(id: number) {
  const code = selectedCode.value; busy.value = true; commentsError.value = ''
  try { await api.request(`/api/admin/surveys/responses/${id}/comment`, 'DELETE'); if (selectedCode.value !== code) return; confirmDelete.value = null; deletedMessage.value = true; if (comments.value.length === 1 && page.value > 1) page.value--; await loadComments() }
  catch (e) { if (selectedCode.value === code) commentsError.value = e instanceof Error ? e.message : 'Не удалось удалить комментарий' } finally { busy.value = false }
}
onMounted(load)
onUnmounted(() => { releaseScroll?.(); commentRequest++; previewRequest++ })
</script>

<style scoped src="./SurveyAdmin.css"></style>
