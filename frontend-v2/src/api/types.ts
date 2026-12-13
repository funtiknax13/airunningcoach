// ── Auth ──────────────────────────────────────────────────────────────────
export interface UserCreate {
  email: string
  password: string
  confirm_password: string
  name: string
  age?: number | null
  weight?: number | null
  height?: number | null
  lang?: string
  timezone?: string
  altcha?: string
  utm_source?: string
  utm_medium?: string
  utm_campaign?: string
}

export interface UserLogin {
  email: string
  password: string
  altcha?: string
}

export interface Token {
  access_token: string
  token_type: string
}

export interface UserResponse {
  id: number
  email: string
  name: string
  age: number | null
  weight: number | null
  height: number | null
  gender: string | null
  is_verified: boolean
  google_linked?: boolean
  is_admin: boolean
  is_premium: boolean
  premium_until: string | null
  fitness_level: string | null
  running_goal: string | null
  weekly_km: number | null
  training_days: number | null
  max_hr: number | null
  rest_hr: number | null
  easy_pace_min_km: number | null
  race_distance_km: number | null
  race_time_min: number | null
  timezone: string | null
  onboarding_completed: boolean
  created_at: string
}

export interface UsageStat {
  used: number
  limit: number
  window: 'hour' | 'day'
  tier: 'basic' | 'premium'
}

export interface RateLimitStatus {
  is_premium: boolean
  premium_until: string | null
  chat: UsageStat
  plan: UsageStat
}

export interface UserUpdate {
  name?: string
  age?: number | null
  weight?: number | null
  height?: number | null
  gender?: string | null
  fitness_level?: string | null
  running_goal?: string | null
  weekly_km?: number | null
  training_days?: number | null
  max_hr?: number | null
  rest_hr?: number | null
  easy_pace_min_km?: number | null
  race_distance_km?: number | null
  race_time_min?: number | null
  timezone?: string | null
  onboarding_completed?: boolean
}

export interface PasswordChange {
  current_password: string
  new_password: string
  confirm_password: string
}

// ── Activities ────────────────────────────────────────────────────────────
export interface ActivityCreate {
  date: string
  distance_km: number
  duration_min: number
  avg_heart_rate?: number | null
  calories?: number | null
  notes?: string | null
  activity_type?: string
  source?: string
  effort?: 'easy' | 'hard' | null
}

export interface ActivityUpdate {
  date?: string
  distance_km?: number
  duration_min?: number
  avg_heart_rate?: number | null
  notes?: string | null
  activity_type?: string
  effort?: 'easy' | 'hard' | null
}

export interface ActivityLap {
  num: number
  dist_km: number
  dur_min: number | null
  pace: number | null
  avg_hr: number | null
  max_hr: number | null
}

export interface ActivitySplit {
  km: number
  pace: number | null
  avg_hr: number | null
}

export interface ActivityTrackPoint {
  t: number | null
  lat: number
  lon: number
  dist: number
  ele?: number
  hr?: number
  cad?: number
}

export interface Activity {
  id: number
  user_id: number
  date: string
  distance_km: number
  duration_min: number
  pace_min_per_km: number
  avg_heart_rate: number | null
  max_heart_rate: number | null
  avg_cadence: number | null
  elevation_gain: number | null
  calories: number | null
  notes: string | null
  activity_type: string
  source: string
  effort?: 'easy' | 'hard' | null
  laps: ActivityLap[] | null
  splits: ActivitySplit[] | null
  created_at: string
}

// ── Разбор тренировки (интервалы, тип, сплит) — activity_analysis.compute_analysis ──
export interface ActivityTypeInfo {
  type: 'run' | 'walk'
  source: 'file' | 'cadence' | 'pace' | 'unknown'
}

export interface IntervalSegment {
  cls: 'fast' | 'slow'
  from_m: number
  to_m: number
  dist_m: number
  dur_sec: number
  pace_min_km: number | null
  avg_hr: number | null
  inner_cv: number
}

export interface IntervalSet {
  segments: IntervalSegment[]
  reps: IntervalSegment[]
  extra_reps: IntervalSegment[]
  recoveries: IntervalSegment[]
  warmup: IntervalSegment | null
  cooldown: IntervalSegment | null
  kind: 'intervals' | 'fartlek'
}

export interface NegativeSplit {
  first_avg: number
  second_avg: number
  diff_pct: number
}

export interface ActivityAnalysis {
  activity_type: ActivityTypeInfo
  intervals: IntervalSet | null
  negative_split: NegativeSplit | null
  pace_consistency: number | null
  hr_decoupling: number | null
  pauses: { count: number; total_sec: number }
}

export interface ActivityDetail extends Activity {
  track_points: ActivityTrackPoint[] | null
  analysis: ActivityAnalysis | null
}

export interface ActivityWithAnalysis extends Activity {
  ai_analysis: string | null
  ai_analysis_pending: boolean
}

// ── Goals ─────────────────────────────────────────────────────────────────
export type GoalType = 'half_marathon' | 'full_marathon' | '10k' | '5k' | 'custom'

export interface GoalCreate {
  goal_type: GoalType
  target_distance_km?: number | null
  target_time_min?: number | null
  target_date?: string | null
  description?: string | null
}

export interface GoalUpdate {
  goal_type?: GoalType
  target_distance_km?: number | null
  target_time_min?: number | null
  target_date?: string | null
  description?: string | null
}

export interface Goal {
  id: number
  user_id: number
  goal_type: GoalType
  target_distance_km: number | null
  target_time_min: number | null
  target_date: string | null
  description: string | null
  is_active: boolean
  is_achieved: boolean
  is_abandoned: boolean
  created_at: string
}

// ── Training ──────────────────────────────────────────────────────────────
export type WorkoutType = 'easy' | 'tempo' | 'interval' | 'long' | 'recovery' | 'rest'
export type CompletionStatus = 'none' | 'completed' | 'approximate' | 'unconfirmed'

export interface PlanStructureBlock {
  reps: number
  distance_m: number
  target_pace_min_km: number | null
  recovery_m: number | null
  recovery_pace_min_km: number | null
}

export interface PlanStructure {
  warmup_km: number | null
  main: PlanStructureBlock[]
  cooldown_km: number | null
}

// ── Формат отрезков (plan_structure.version === 2) ─────────────────────────
export type ZoneKey = 'recovery' | 'easy' | 'long' | 'tempo' | 'interval'
export type SegmentKind = 'run' | 'warmup' | 'cooldown' | 'steady' | 'intervals' | 'run_walk' | 'walk'
export type PlanSource = 'ai' | 'rules' | 'algo'
export type Rpe = 'easy' | 'ok' | 'hard'

export interface ResolvedSegment {
  kind: SegmentKind
  zone?: ZoneKey
  distance_km: number | null
  duration_min: number | null
  pace: [number, number] | null          // [быстрее, медленнее] мин/км
  hr: [number, number] | null
  reps?: number
  distance_m?: number
  duration_s?: number
  run_s?: number
  walk_s?: number
  recovery?: { distance_m?: number; duration_s?: number; zone: ZoneKey }
  recovery_pace?: [number, number] | null
}

export interface WorkoutResolved {
  segments: ResolvedSegment[]
  distance_km: number | null
  duration_min: number | null
  avg_pace: number | null
  pace_confidence: 'high' | 'medium' | 'low' | 'none'
  hr_confidence: 'high' | 'medium' | 'low' | 'none'
  estimated: boolean
}

export interface PlanStructureV2 {
  version: 2
  segments: unknown[]
  resolved: WorkoutResolved
  comment: string | null
}

export interface Workout {
  id: number
  day_of_week: number
  planned_date: string | null
  workout_type: WorkoutType
  description: string
  distance_km: number | null
  target_pace_min_km: number | null
  duration_min: number | null
  completed: boolean
  completion_status: CompletionStatus
  activity_id: number | null
  notes_after: string | null
  plan_structure: PlanStructure | PlanStructureV2 | null
  plan_source?: PlanSource | null
  rpe?: Rpe | null
}

export interface ZonesInfo {
  easy_pace: number | null
  pace: Record<ZoneKey, [number, number] | null>
  pace_source: 'result' | 'history_effort' | 'history' | 'profile' | 'none'
  pace_confidence: 'high' | 'medium' | 'low' | 'none'
  hr: Record<ZoneKey, [number, number] | null>
  hr_source: 'profile' | 'history' | 'age' | 'none'
  hr_confidence: 'high' | 'medium' | 'low' | 'none'
  hr_method: 'karvonen' | 'max' | 'none'
  max_hr: number | null
  rest_hr: number | null
}

export interface ZonesPayload {
  zones: ZonesInfo
  data_status: { needs_data: boolean; recent_runs: number; last_run_days_ago: number | null; pace_confidence: string }
  training_days: number | null
}

export interface WorkoutWithAnalysis extends Workout {
  ai_analysis: string | null
  ai_analysis_pending: boolean
}

// ── Chat ──────────────────────────────────────────────────────────────────
// Черновик плана, предложенный тренером в чате (context_type === 'plan_proposal') —
// то же самое, что сохранится, если подтвердить (POST /chat/plans/confirm): не
// превью «похожего» плана, а ровно тот результат.
export interface PlanDraftWorkout {
  workout_type: WorkoutType
  description: string
  distance_km: number | null
  duration_min: number | null
  target_pace_min_km: number | null
  plan_structure: PlanStructure | PlanStructureV2 | null
  plan_source?: PlanSource | null
}

export interface PlanDraft {
  workouts: PlanDraftWorkout[]
  start: string
  days: number
  source: PlanSource
  agent_version?: number
  revision?: number
  editable_dates?: string[]
}

export interface ChatMessage {
  id: number
  role: 'user' | 'ai' | 'system'
  content: string
  context_type: string | null
  plan_draft?: PlanDraft | null
  created_at: string
}

// ── Insights ──────────────────────────────────────────────────────────────
export interface DashboardStats {
  total_distance_km: number
  total_time_min: number
  average_pace_min_km: number
  activities_count: number
  average_weekly_distance: number
}

export interface DashboardInsights {
  user_name: string
  statistics: DashboardStats
  active_goal: { type: string; description: string } | null
  ai_insights: string[]
}

export interface MonthlyStats {
  period: string
  total_distance_km: number
  total_time_min: number
  average_pace_min_km: number
  activities_count: number
  prev_distance_km: number
  distance_delta: number
}

// ── Ачивки / разряды ЕВСК ────────────────────────────────────────────────────
export type RankKey = 'msmk' | 'ms' | 'kms' | 'r1' | 'r2' | 'r3'

export interface AchievementRecord {
  distance_key: string
  distance_label: string
  matched: boolean
  distance_km?: number
  time_sec?: number
  pace_min_km?: number
  activity_id?: number
  activity_date?: string
  achieved_rank?: RankKey | null
  achieved_rank_label?: string | null
  next_rank?: RankKey | null
  next_rank_label?: string | null
  gap_sec?: number | null
}

export interface BadgeAchievement {
  key: string
  label: string
  description: string
  icon: string
  icon_img: string
  unlocked: boolean
  earned_at?: string | null
  seen: boolean
}

export interface AchievementsResponse {
  gender_required: boolean
  personal_records: AchievementRecord[]
  badges: BadgeAchievement[]
}

// ── Support tickets ─────────────────────────────────────────────────────────
export type TicketStatus = 'open' | 'closed'

export interface SupportTicketSummary {
  id: number
  status: TicketStatus
  created_at: string
  preview: string
  has_unread: boolean
}

export interface SupportMsg {
  id: number
  is_staff: boolean
  body: string
  created_at: string
}

export interface SupportTicketDetail {
  id: number
  status: TicketStatus
  created_at: string
  messages: SupportMsg[]
}

export interface AdminSupportRow {
  id: number
  status: TicketStatus
  created_at: string
  user_name: string | null
  user_email: string | null
  preview: string
  last_at: string | null
  unread: boolean
  awaiting_reply: boolean
  can_reply: boolean
}

export interface AdminSupportList {
  tickets: AdminSupportRow[]
  total: number
  page: number
  page_size: number
}

// ── Аналитика (Admin Tools) ──────────────────────────────────────────────────
export interface AdminOverview {
  total_users: number
  verified_users: number
  premium_active: number
  signups_today: number
  signups_7d: number
  signups_30d: number
  dau: number
  wau: number
  mau: number
  revenue_30d_rub: number
  revenue_total_rub: number
}

export interface AdminRegistrations {
  series: { date: string; count: number }[]
  by_source: { utm_source: string; count: number }[]
}

export interface AdminAiUsage {
  series: { date: string; chat: number; plan: number; unique_users: number }[]
}

export interface AdminRetentionCohort {
  cohort_week: string
  size: number
  retention: (number | null)[]
}

export interface AdminRetention {
  cohorts: AdminRetentionCohort[]
}

export interface AdminFunnelStep {
  step: string
  count: number
  pct_of_registered: number
}

export interface AdminFunnel {
  steps: AdminFunnelStep[]
}
