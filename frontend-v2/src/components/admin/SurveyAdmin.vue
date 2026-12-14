<template>
  <section class="card survey-admin">
    <h3>Опросы</h3>
    <p>Общий запуск: <strong>{{ stats?.enabled ? 'включён' : 'выключен' }}</strong>. Переключатели кампаний не обходят SURVEYS_ENABLED.</p>
    <p v-if="error" role="alert">{{ error }}</p>
    <article v-for="campaign in stats?.campaigns" :key="campaign.campaign_code" class="survey-campaign">
      <h4>{{ campaign.name }} · {{ campaign.reward_days }} дня Premium</h4>
      <label><input type="checkbox" :checked="campaign.enabled" :disabled="busy" @change="toggle(campaign)"> Кампания включена</label>
      <button class="btn btn-secondary" @click="preview(campaign.campaign_code)">Предпросмотр</button>
      <p v-if="metric(campaign.campaign_code)">Приглашены: {{ metric(campaign.campaign_code)?.invited_users }};
        увидели: {{ metric(campaign.campaign_code)?.shown_users }}; отложили: {{ metric(campaign.campaign_code)?.snoozed_users }};
        отказались: {{ metric(campaign.campaign_code)?.dismissed_users }}; заполнили: {{ metric(campaign.campaign_code)?.completed_users }};
        конверсия: {{ pct(metric(campaign.campaign_code)?.completion_ratio) }};
        начислено дней: {{ metric(campaign.campaign_code)?.premium_days_granted }}.</p>
      <div v-for="question in campaign.questions" :key="question.code">
        <p><strong>{{ question.title }}</strong></p>
        <div v-for="answer in distribution(campaign.campaign_code, question.code)" :key="answer.answer_code" class="survey-bar-row">
          <span>{{ answer.answer_label }}</span><div class="survey-track"><div :style="{ width: ((answer.response_ratio || 0) * 100) + '%' }" /></div>
          <span>{{ answer.response_count }} ({{ pct(answer.response_ratio) }})</span>
        </div>
      </div>
    </article>
    <h4>Комментарии</h4>
    <p>Только для администратора. Хранятся до 90 дней; не попадают в ZIP.</p>
    <article v-for="item in comments" :key="item.id" class="survey-comment-row ym-hide-content">
      <small>{{ item.campaign_code }} · {{ new Date(item.created_at).toLocaleDateString('ru-RU') }}</small>
      <p class="plain-comment">{{ item.comment }}</p>
      <button class="btn btn-secondary" :disabled="busy" @click="remove(item.id)">Удалить комментарий</button>
    </article>
    <p v-if="!comments.length">Комментариев нет.</p>
    <button class="btn btn-secondary" :disabled="page === 1 || busy" @click="page--; loadComments()">Назад</button>
    <span> {{ page }} </span><button class="btn btn-secondary" :disabled="page * 25 >= total || busy" @click="page++; loadComments()">Далее</button>
    <SurveyCard v-if="previewData" :key="previewData.campaign_code" :preview="previewData" />
  </section>
</template>
<script setup lang="ts">
import { ref, onMounted } from 'vue'
import { api } from '@/api/client'
import SurveyCard, { type Invitation } from '@/components/SurveyCard.vue'
type Metric = { campaign_code: string; invited_users: number; shown_users: number; snoozed_users: number; dismissed_users: number; completed_users: number; completion_ratio: number | null; premium_days_granted: number }
type Answer = { campaign_code: string; question_code: string; answer_code: string; answer_label: string; response_count: number; response_ratio: number | null }
type Campaign = Invitation & { enabled: boolean; name: string }
const stats = ref<{enabled: boolean; campaigns: Campaign[]; 'surveys.csv': Metric[]; 'survey_answers.csv': Answer[]} | null>(null)
const comments = ref<{id: number; campaign_code: string; created_at: string; comment: string}[]>([])
const previewData = ref<Invitation | null>(null), page = ref(1), total = ref(0), busy = ref(false), error = ref('')
function pct(value: number | null | undefined) { return value == null ? 'нет данных' : (value * 100).toLocaleString('ru-RU', {maximumFractionDigits: 1}) + '%' }
function metric(code: string) { return stats.value?.['surveys.csv'].find(r => r.campaign_code === code) }
function distribution(code: string, question: string) { return stats.value?.['survey_answers.csv'].filter(r => r.campaign_code === code && r.question_code === question) || [] }
async function loadComments() { const r = await api.request<{items: typeof comments.value; total: number}>(`/api/admin/surveys/responses?page=${page.value}`); comments.value = r.items; total.value = r.total }
async function load() { busy.value = true; error.value = ''; try { stats.value = await api.request('/api/admin/surveys/stats'); await loadComments() } catch (e) { error.value = String(e) } finally { busy.value = false } }
async function toggle(c: Campaign) { busy.value = true; try { await api.request(`/api/admin/surveys/campaigns/${c.campaign_code}`, 'PATCH', {enabled: !c.enabled}); await load() } catch (e) { error.value = String(e) } finally { busy.value = false } }
async function preview(code: string) { try { previewData.value = await api.request(`/api/admin/surveys/preview/${code}`) } catch (e) { error.value = String(e) } }
async function remove(id: number) { busy.value = true; try { await api.request(`/api/admin/surveys/responses/${id}/comment`, 'DELETE'); await loadComments() } catch (e) { error.value = String(e) } finally { busy.value = false } }
onMounted(load)
</script>
<style scoped>
.survey-admin { padding:20px; margin:16px 0; }.survey-campaign { border-top:1px solid var(--border); padding:16px 0; }.survey-campaign > button { margin:8px; }
.survey-bar-row { display:grid; grid-template-columns:minmax(0,2fr) minmax(30px,1fr) auto; gap:10px; align-items:center; margin:10px 0; font-size:.85rem; }
.survey-track { background:var(--border); height:8px; border-radius:4px; }.survey-track > div { background:var(--brand); height:8px; border-radius:4px; }
.plain-comment { white-space:pre-wrap; overflow-wrap:anywhere; }.survey-comment-row { border-top:1px solid var(--border); padding:12px 0; }
@media(max-width:600px) { .survey-admin { padding:14px; }.survey-bar-row { grid-template-columns:minmax(0,1fr) auto; }.survey-track { grid-row:2; grid-column:1 / -1; } }
</style>
