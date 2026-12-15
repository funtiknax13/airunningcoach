<template>
  <section v-if="invitation && visible && !autoOpen" class="card survey-card" data-testid="survey-card">
    <i class="fas fa-gift" aria-hidden="true"></i>
    <div><h3>Получите {{ invitation.reward_days }} дня Premium</h3>
      <p>Помогите сделать AI Running Coach удобнее. Всего {{ invitation.questions.length }} {{ invitation.questions.length === 1 ? 'вопрос' : 'вопроса' }} и около 30 секунд.</p>
      <p v-if="preview" class="hint">Предпросмотр: ответы и награды не сохраняются.</p>
      <button class="btn btn-primary" :disabled="busy" @click="open">Ответить и получить Premium</button>
      <div class="survey-actions"><button class="btn btn-secondary" :disabled="busy" @click="act('snooze')">Позже</button>
        <button class="btn btn-secondary" :disabled="busy" @click="act('dismiss')">Не интересно</button></div>
      <p v-if="error" role="alert">{{ error }}</p>
    </div>
  </section>
  <Teleport to="body">
    <div v-if="opened && invitation" class="survey-overlay ym-hide-content" @click.self="close" @keydown.esc="close">
      <section ref="dialog" role="dialog" aria-modal="true" aria-labelledby="survey-title" class="survey-dialog" tabindex="-1" @keydown.tab="trapFocus">
        <button class="survey-close" aria-label="Закрыть анкету" :disabled="busy" @click="close">×</button>
        <template v-if="success">
          <h3 id="survey-title">Спасибо за помощь!</h3>
          <p v-if="preview">Предпросмотр завершён. Premium не начислен.</p>
          <template v-else><p>Мы добавили {{ success.reward_days }} дня Premium.</p>
            <p v-if="success.premium_until">Теперь расширенные возможности доступны до {{ new Date(success.premium_until).toLocaleString('ru-RU') }}.</p>
            <p v-else>Ваш бессрочный доступ сохранён.</p></template>
          <button class="btn btn-primary" @click="finish">Отлично</button>
        </template>
        <template v-else-if="question">
          <p>Вопрос {{ step + 1 }} из {{ invitation.questions.length }}</p>
          <h3 id="survey-title">{{ question.title }}</h3>
          <div class="survey-choices" role="radiogroup" :aria-label="question.title">
            <label v-for="choice in question.choices" :key="choice.code" :class="{ selected: answers[question.code] === choice.code }">
              <input v-model="answers[question.code]" class="ym-disable-keys" type="radio" :name="question.code" :value="choice.code" :disabled="busy">{{ choice.label }}
            </label>
          </div>
          <label v-if="step === invitation.questions.length - 1" class="survey-comment">Хочешь что-нибудь добавить?
            <textarea v-model="comment" class="ym-disable-keys" maxlength="500" rows="3" :disabled="busy" placeholder="Например, что хотелось бы изменить в приложении" />
            <small>Пожалуйста, не указывай личные данные. {{ comment.length }}/500</small>
          </label>
          <p v-if="error" role="alert">{{ error }}</p>
          <div class="survey-actions">
            <button v-if="step" class="btn btn-secondary" :disabled="busy" @click="step--">Назад</button>
            <button v-if="step < invitation.questions.length - 1" class="btn btn-primary" :disabled="!answers[question.code] || busy" @click="step++">Далее</button>
            <button v-else class="btn btn-primary" :disabled="!complete || busy" @click="submit">{{ busy ? 'Сохраняем…' : `Получить ${invitation.reward_days} дня Premium` }}</button>
          </div>
        </template>
      </section>
    </div>
  </Teleport>
</template>

<script setup lang="ts">
import { ref, computed, watch, onUnmounted, nextTick } from 'vue'
import { clearCache } from '@/utils/cache'
import { lockModalScroll } from '@/utils/modalScroll'
import { api } from '@/api/client'
import { useAuthStore } from '@/stores/auth'
import { surveyVisitReady } from '@/utils/surveyVisits'
export interface Invitation { id: number; campaign_code: string; reward_days: number; questions: { code: string; title: string; choices: { code: string; label: string }[] }[] }
const props = defineProps<{ ready?: boolean; preview?: Invitation | null; autoOpen?: boolean }>()
const emit = defineEmits<{ 'preview-close': [] }>()
const auth = useAuthStore()
const invitation = ref<Invitation | null>(null), visible = ref(false), opened = ref(false), busy = ref(false), error = ref('')
const step = ref(0), answers = ref<Record<string, string>>({}), comment = ref('')
const success = ref<{reward_days: number; premium_until: string | null} | null>(null)
const dialog = ref<HTMLElement>(), question = computed(() => invitation.value?.questions[step.value])
const complete = computed(() => invitation.value?.questions.every(q => answers.value[q.code]))
let timer: ReturnType<typeof setTimeout> | undefined, observer: IntersectionObserver | undefined, stopped = false, fetching = false
let focusBefore: HTMLElement | null = null
let releaseScroll: (() => void) | undefined
watch(opened, value => {
  if (value) releaseScroll = lockModalScroll()
  else { releaseScroll?.(); releaseScroll = undefined }
})
function trapFocus(event: KeyboardEvent) {
  const controls = dialog.value?.querySelectorAll<HTMLElement>('button:not(:disabled), input:not(:disabled), textarea:not(:disabled)')
  if (!controls?.length) return
  const first = controls[0], last = controls[controls.length - 1]
  if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last?.focus() }
  else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first?.focus() }
}
function blocked() { return document.visibilityState !== 'visible' || !!document.querySelector('[role="dialog"], .modal-overlay, .modal-backdrop, .sheet-overlay') }
async function show() {
  if (stopped || props.preview || fetching) return
  if (blocked()) { timer = setTimeout(show, 2000); return }
  fetching = true
  try {
    await surveyVisitReady()
    const data = await api.request<Invitation | null>('/api/surveys/available')
    if (stopped || !data) return
    invitation.value = data; visible.value = true
    await nextTick()
    const el = document.querySelector('[data-testid="survey-card"]')
    observer = new IntersectionObserver(entries => {
      if (entries.some(e => e.isIntersecting) && !blocked()) {
        api.request(`/api/surveys/${data.id}/shown`, 'POST').catch(() => { visible.value = false })
        observer?.disconnect()
      }
    }, { threshold: .5 })
    if (el) observer.observe(el)
  } catch { /* Optional surveys never interrupt the dashboard. */ }
  finally { fetching = false }
}
watch(() => props.ready, ready => { if (ready && !props.preview) timer = setTimeout(show, 5000) }, { immediate: true })
watch(() => props.preview, value => {
  if (value) {
    invitation.value = value; visible.value = true; answers.value = {}; comment.value = ''; step.value = 0; success.value = null
    if (props.autoOpen) nextTick(open)
  }
}, { immediate: true })
async function open() {
  if (!invitation.value || (!(props.preview && props.autoOpen) && blocked())) return
  error.value = ''; busy.value = true
  try {
    if (!props.preview) {
      await api.request(`/api/surveys/${invitation.value.id}/shown`, 'POST')
      await api.request(`/api/surveys/${invitation.value.id}/opened`, 'POST')
    }
    focusBefore = document.activeElement as HTMLElement; opened.value = true
    await nextTick(); dialog.value?.focus()
  } catch (e) { error.value = e instanceof Error ? e.message : 'Не удалось открыть анкету' }
  finally { busy.value = false }
}
function close() { if (!busy.value) { opened.value = false; focusBefore?.focus(); if (props.preview) emit('preview-close') } }
function finish() { opened.value = false; visible.value = false; focusBefore?.focus(); if (props.preview) emit('preview-close') }
async function act(kind: string) {
  if (!invitation.value) return
  if (props.preview) { visible.value = false; return }
  busy.value = true; error.value = ''
  try { await api.request(`/api/surveys/${invitation.value.id}/${kind}`, 'POST'); visible.value = false }
  catch (e) { error.value = e instanceof Error ? e.message : 'Не удалось сохранить' }
  finally { busy.value = false }
}
async function submit() {
  if (!invitation.value || !complete.value || busy.value) return
  busy.value = true; error.value = ''
  try {
    success.value = props.preview ? {reward_days: invitation.value.reward_days, premium_until: null} :
      await api.request(`/api/surveys/${invitation.value.id}/submit`, 'POST', { answers: answers.value, comment: comment.value })
    if (!props.preview) { clearCache(); await auth.loadMe(); window.dispatchEvent(new Event('premium-updated')) }
  } catch (e) { error.value = e instanceof Error ? e.message : 'Не удалось отправить. Ответы сохранены на экране, попробуйте ещё раз.' }
  finally { busy.value = false }
}
onUnmounted(() => { stopped = true; clearTimeout(timer); observer?.disconnect(); releaseScroll?.() })
</script>

<style scoped>
.survey-card { display:flex; gap:16px; padding:20px; margin:16px 0; border:1px solid var(--brand); }
.survey-card > i { color:var(--brand); font-size:24px; padding-top:4px; }
.survey-card h3 { margin:0 0 8px; }.survey-card p { color:var(--text-2); }
.survey-actions { display:flex; flex-wrap:wrap; gap:10px; margin-top:16px; }
.survey-overlay { position:fixed; inset:0; z-index:10020; background:#0008; display:flex; align-items:center; justify-content:center; padding:16px; }
.survey-dialog { position:relative; background:var(--surface); color:var(--text); border-radius:20px; padding:24px; width:100%; max-width:520px; max-height:90dvh; overflow-y:auto; box-sizing:border-box; }
.survey-close { position:absolute; top:8px; right:12px; background:none; border:0; color:inherit; font-size:28px; cursor:pointer; }
.survey-choices { display:grid; gap:8px; }.survey-choices label { display:flex; gap:10px; padding:12px; border:1px solid var(--border); border-radius:12px; cursor:pointer; min-height:44px; align-items:center; }
.survey-choices label.selected { border-color:var(--brand); background:color-mix(in srgb,var(--brand) 12%,transparent); }
.survey-comment { display:grid; gap:6px; margin-top:18px; }.survey-comment textarea { width:100%; box-sizing:border-box; resize:vertical; background:var(--surface-2); color:var(--text); border:1px solid var(--border); border-radius:12px; padding:12px; font:inherit; }.survey-comment small { color:var(--text-2); }
.survey-choices input { accent-color:var(--brand); }
@media(max-width:600px) { .survey-overlay { align-items:flex-end; padding:0; }.survey-dialog { border-radius:20px 20px 0 0; padding:24px 18px max(24px,env(safe-area-inset-bottom)); max-height:92dvh; }.survey-card { padding:16px; gap:10px; }.survey-card .btn { white-space:normal; } }
</style>
