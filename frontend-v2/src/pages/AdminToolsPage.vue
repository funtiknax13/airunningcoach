<template>
  <AppLayout :title="t('nav.adminTools')">
    <template #header-actions>
      <button v-if="selected" class="btn btn-secondary btn-sm back-button" :aria-label="t('admin.support.backList')" :title="t('admin.support.backList')" @click="closeThread">
        <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="m12 5-7 7 7 7M5 12h14" /></svg>
        <span>{{ t('admin.support.backList') }}</span>
      </button>
    </template>

    <!-- ── Список тикетов ── -->
    <template v-if="!selected">
      <nav class="admin-sections" :aria-label="t('nav.adminTools')">
        <RouterLink to="/admin/analytics" class="admin-section">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><path d="M4 3v17h17M8 16v-5m5 5V7m5 9V4" /></svg>
          <span>{{ t('admin.analytics.navLabel') }}</span><span aria-hidden="true">↗</span>
        </RouterLink>
        <a href="/sqladmin/" class="admin-section">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><ellipse cx="12" cy="5" rx="8" ry="3"/><path d="M4 5v14c0 4 16 4 16 0V5M4 12c0 4 16 4 16 0" /></svg>
          <span>{{ t('admin.support.sqlAdmin') }}</span><span aria-hidden="true">↗</span>
        </a>
      </nav>
      <h1 class="support-heading">{{ t('support.title') }}</h1>
      <div class="ticket-filters" :aria-label="t('support.title')">
        <button v-for="f in filters" :key="f.key" class="btn btn-sm"
          :class="statusFilter === f.key ? 'btn-primary' : 'btn-secondary'"
          :aria-pressed="statusFilter === f.key"
          @click="setFilter(f.key)">{{ f.label }}</button>
      </div>

      <div class="card ticket-list" :aria-busy="loading">
        <div v-if="loading" class="empty-state"><p>{{ t('common.loading') }}</p></div>
        <div v-else-if="!rows.length" class="empty-state">
          <i class="fas fa-inbox"></i><p>{{ t('admin.support.empty') }}</p>
        </div>
        <button v-else v-for="r in rows" :key="r.id" class="ticket-row" @click="openTicket(r.id)">
          <span class="ticket-status">
            <span class="badge" :class="r.status === 'open' ? 'badge-active' : 'badge-abandoned'">
              {{ r.status === 'open' ? t('support.open') : t('support.closed') }}
            </span>
            <span v-if="r.unread" class="pill pill-new">{{ t('admin.support.new') }}</span>
            <span v-else-if="r.awaiting_reply" class="pill pill-await">{{ t('admin.support.awaiting') }}</span>
          </span>
          <span class="ticket-who">{{ r.user_name || t('admin.support.deletedUser') }}</span>
          <span class="ticket-preview">{{ r.preview }}</span>
          <time class="ticket-date" :datetime="r.last_at || undefined">{{ r.last_at ? fmtDate(r.last_at) : '' }}</time>
        </button>
      </div>

      <div v-if="totalPages > 1" class="pager">
        <button class="btn btn-secondary btn-sm" :aria-label="t('admin.support.prevPage')" :disabled="page <= 1" @click="go(page - 1)">‹</button>
        <span>{{ page }} / {{ totalPages }}</span>
        <button class="btn btn-secondary btn-sm" :aria-label="t('admin.support.nextPage')" :disabled="page >= totalPages" @click="go(page + 1)">›</button>
      </div>
    </template>

    <!-- ── Тред ── -->
    <template v-else>
      <div class="card thread-header">
        <span class="badge" :class="selected.status === 'open' ? 'badge-active' : 'badge-abandoned'">
          {{ selected.status === 'open' ? t('support.open') : t('support.closed') }}
        </span>
        <span class="thread-sub">{{ threadUser }}</span>
        <button class="btn btn-sm thread-status-button" :class="selected.status === 'open' ? 'btn-secondary' : 'btn-primary'"
          :disabled="toggling" @click="toggle">
          {{ selected.status === 'open' ? t('admin.support.close') : t('admin.support.reopen') }}
        </button>
      </div>

      <div class="card thread-messages">
        <div v-for="m in selected.messages" :key="m.id" class="msg" :class="m.is_staff ? 'staff' : 'user'">
          <div class="msg-meta">
            <span class="msg-author">{{ m.is_staff ? t('admin.support.staffYou') : threadUser }}</span>
            <time>{{ fmtTime(m.created_at) }}</time>
          </div>
          <p class="msg-body">{{ m.body }}</p>
        </div>
      </div>

      <div v-if="selected.status === 'open'" class="card reply-card">
        <textarea v-model="reply" class="modal-input" rows="4" maxlength="5000" :aria-label="t('admin.support.replyPlaceholder')"
                  :placeholder="t('admin.support.replyPlaceholder')" />
        <div v-if="error" class="auth-error">{{ error }}</div>
        <div style="margin-top:10px">
          <button class="btn btn-primary" :disabled="sending || reply.trim().length === 0" @click="send">
            {{ sending ? t('support.sending') : t('admin.support.sendReply') }}
          </button>
        </div>
      </div>
      <div v-else class="card closed-note">{{ t('admin.support.closedNote') }}</div>
    </template>
  </AppLayout>
</template>

<script setup lang="ts">
import { ref, computed, onMounted } from 'vue'
import { RouterLink } from 'vue-router'
import { useI18n } from 'vue-i18n'
import AppLayout from '@/components/layout/AppLayout.vue'
import { adminSupportApi } from '@/api'
import { useSupportStore } from '@/stores/support'
import type { AdminSupportRow, SupportTicketDetail } from '@/api/types'

const { t } = useI18n()
const support = useSupportStore()

type Filter = 'all' | 'open' | 'closed'
const filters = computed(() => [
  { key: 'all' as Filter,    label: t('admin.support.filterAll') },
  { key: 'open' as Filter,   label: t('admin.support.filterOpen') },
  { key: 'closed' as Filter, label: t('admin.support.filterClosed') },
])

const rows = ref<AdminSupportRow[]>([])
const total = ref(0)
const page = ref(1)
const pageSize = ref(25)
const statusFilter = ref<Filter>('all')
const loading = ref(true)

const selected = ref<SupportTicketDetail | null>(null)
const selectedUser = ref<string>('')
const reply = ref('')
const sending = ref(false)
const toggling = ref(false)
const error = ref('')

const totalPages = computed(() => Math.max(1, Math.ceil(total.value / pageSize.value)))
const threadUser = computed(() => selectedUser.value || t('admin.support.deletedUser'))

function fmtDate(s: string) { return new Date(s).toLocaleDateString() }
function fmtTime(s: string) { return new Date(s).toLocaleString() }

async function load() {
  loading.value = true
  try {
    const res = await adminSupportApi.list(statusFilter.value, page.value)
    rows.value = res.tickets
    total.value = res.total
    pageSize.value = res.page_size
  } finally {
    loading.value = false
  }
  support.refreshStaffUnread()
}

function setFilter(f: Filter) { statusFilter.value = f; page.value = 1; load() }
function go(p: number) { page.value = p; load() }

async function openTicket(id: number) {
  const row = rows.value.find(r => r.id === id)
  selectedUser.value = row?.user_name || row?.user_email || ''
  selected.value = await adminSupportApi.ticket(id)  // помечает сообщения пользователя прочитанными
  support.refreshStaffUnread()
}

function closeThread() { selected.value = null; reply.value = ''; error.value = ''; load() }

async function send() {
  if (!selected.value || reply.value.trim().length === 0) return
  error.value = ''
  sending.value = true
  try {
    selected.value = await adminSupportApi.reply(selected.value.id, reply.value.trim())
    reply.value = ''
  } catch (e: any) {
    error.value = e?.message ?? t('support.errSend')
  } finally {
    sending.value = false
  }
}

async function toggle() {
  if (!selected.value) return
  toggling.value = true
  try {
    selected.value = await adminSupportApi.toggleStatus(selected.value.id)
  } finally {
    toggling.value = false
  }
}

onMounted(load)
</script>

<style scoped>
.admin-sections { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; margin-bottom: 24px; }
.admin-section { display: flex; align-items: center; gap: 12px; min-width: 0; padding: 18px; border: 1px solid var(--border); border-radius: var(--r-lg); background: var(--surface); color: var(--text); text-decoration: none; font-weight: 600; }
.admin-section svg { width: 24px; height: 24px; flex-shrink: 0; color: var(--brand); }
.admin-section span:first-of-type { flex: 1; min-width: 0; overflow-wrap: anywhere; }
.admin-section span:last-child { color: var(--text-2); }
.admin-section:hover { border-color: var(--brand); background: var(--surface-2); }
.support-heading { font-size: 20px; margin-bottom: 14px; }
.ticket-filters { display: flex; gap: 6px; flex-wrap: wrap; margin-bottom: 16px; }
.ticket-filters .btn, .pager .btn, .back-button { min-height: 44px; }
.ticket-list { padding: 8px 16px; min-width: 0; }
.ticket-status { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }
.ticket-row:focus-visible, .admin-section:focus-visible { outline: 2px solid var(--brand); outline-offset: 2px; }
.ticket-row {
  display: grid; grid-template-columns: minmax(100px, auto) minmax(0, 1fr) minmax(0, 2fr) auto; align-items: center; gap: 12px; width: 100%;
  padding: 12px 8px; border: none; background: none; cursor: pointer;
  text-align: left; color: inherit; font: inherit; min-width: 0;
  border-bottom: 1px solid var(--border, #2a2a3a);
}
.ticket-row:last-child { border-bottom: none; }
.ticket-row:hover { background: var(--surface-hover, rgba(255,255,255,0.03)); }
.ticket-who { font-weight: 600; min-width: 0; overflow-wrap: anywhere; }
.ticket-preview { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text-2); }
.ticket-date { color: var(--text-2); font-size: 12px; white-space: nowrap; }
.pill { font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 999px; white-space: nowrap; }
.pill-new   { background: #ef4444; color: #fff; }
.pill-await { background: #f59e0b; color: #1a1a1a; }
.pager { display: flex; gap: 12px; align-items: center; justify-content: center; margin-top: 16px; }
.thread-header { display: flex; align-items: center; flex-wrap: wrap; gap: 12px; margin-bottom: 12px; }
.thread-sub { color: var(--text-2); font-size: 14px; min-width: 0; flex: 1; overflow-wrap: anywhere; }
.thread-status-button { margin-left: auto; min-height: 44px; }
.thread-messages { margin-bottom: 12px; display: flex; flex-direction: column; gap: 12px; }
.msg { max-width: 85%; min-width: 0; padding: 10px 14px; border-radius: 12px; }
.msg.staff { align-self: flex-end;   background: var(--accent-soft, rgba(248,92,30,0.12)); }
.msg.user  { align-self: flex-start; background: var(--surface-2); }
.msg-meta { display: flex; flex-wrap: wrap; gap: 4px 10px; align-items: baseline; margin-bottom: 6px; }
.msg-author { font-weight: 700; font-size: 13px; overflow-wrap: anywhere; min-width: 0; }
.msg-meta time { color: var(--text-2); font-size: 11px; }
.msg-body { margin: 0; white-space: pre-wrap; overflow-wrap: anywhere; }
.closed-note { color: var(--text-2); }
.reply-card textarea { width: 100%; min-width: 0; max-width: 100%; resize: vertical; font-size: 16px; }
@media (max-width: 760px) {
  .back-button { width: 36px; min-height: 36px; padding: 8px; }
  .back-button span { display: none; }
  .admin-sections { gap: 8px; margin-bottom: 20px; }
  .admin-section { padding: 14px 12px; gap: 8px; font-size: 13px; }
  .admin-section svg { width: 20px; height: 20px; }
  .ticket-filters { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); }
  .ticket-filters .btn { padding: 8px 6px; white-space: normal; }
  .ticket-list { padding: 0 12px; }
  .ticket-row { grid-template-columns: minmax(0, 1fr) auto; gap: 8px; padding: 16px 0; }
  .ticket-status { grid-column: 1; grid-row: 1; }
  .ticket-date { grid-column: 2; grid-row: 1; font-size: 11px; }
  .ticket-who { grid-column: 1 / -1; }
  .ticket-preview { grid-column: 1 / -1; white-space: normal; overflow-wrap: anywhere; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; line-height: 1.5; }
  .thread-header, .thread-messages, .reply-card { padding: 14px; }
  .thread-sub { flex-basis: calc(100% - 100px); }
  .thread-status-button { width: 100%; }
  .msg { max-width: 95%; padding: 10px 12px; }
  .reply-card .btn { width: 100%; min-height: 44px; }
}
@media (max-width: 359px) {
  .admin-sections { grid-template-columns: minmax(0, 1fr); }
  .ticket-date { grid-column: 1 / -1; grid-row: 4; }
}
</style>
