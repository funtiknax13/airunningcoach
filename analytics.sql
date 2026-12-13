-- PRODUCT_AUDIT.md: методика, ограничения и соответствие номерам запросов.
-- Только читающие SELECT / WITH ... SELECT, PostgreSQL.
-- Проверено SELECT на изолированном локальном PostgreSQL QA, не на production.
-- Исторические прокси из PRODUCT_AUDIT; новые P0-отчёты: app.analytics.report.
-- Схема по коду и Alembic head 0021_analytics_p0; search_path должен указывать
-- на схему приложения. Даты отчётности: UTC, недели с понедельника.
-- Каждый запрос независим; CURRENT_TIMESTAMP = момент своего снимка.
-- Для согласованного отчёта запускайте на одном согласованном снимке средствами
-- читающего клиента. Исторический as_of не восстанавливает прошлые состояния!
-- Exclude is_admin=true and explicitly marked analytics_excluded=true by default.
-- P0: analytics_excluded=false исключает явно отмеченные тестовые/собственные аккаунты.
-- Старые неизвестные тесты не угадываются. Для проверенной суммы см. Q16.
-- Без email, имён, идентификаторов пользователей в результатах, текстов чата,
-- GPS, хешей паролей, реквизитов и секретов. Только агрегаты.
-- Все проценты 0..100; NULL при нулевом знаменателе = нет данных, не ноль.

-- Q00. Контроль доступности времён и классификации; не исправляет данные.
WITH eligible AS (
    SELECT id, created_at, last_active_at FROM users WHERE is_admin = false AND analytics_excluded = false
)
SELECT
    (SELECT count(*) FROM users WHERE is_admin = true) AS excluded_admin_accounts,
    (SELECT count(*) FROM eligible) AS eligible_accounts,
    (SELECT count(*) FROM eligible WHERE created_at IS NULL) AS missing_signup_time,
    (SELECT count(*) FROM eligible WHERE last_active_at IS NULL) AS missing_last_request_time,
    (SELECT min(created_at) FROM eligible) AS earliest_remaining_signup,
    (SELECT count(*) FROM payments p JOIN eligible u ON u.id = p.user_id
     WHERE (p.status = 'succeeded' AND p.provider_test IS NOT TRUE) AND p.paid_at IS NULL) AS succeeded_missing_paid_time,
    (SELECT count(*) FROM payments p JOIN eligible u ON u.id = p.user_id
     WHERE (p.status = 'succeeded' AND p.provider_test IS NOT TRUE) AND p.paid_at < u.created_at) AS paid_before_signup,
    (SELECT count(*) FROM activities a JOIN eligible u ON u.id = a.user_id
     WHERE a.created_at IS NULL) AS activities_missing_save_time,
    (SELECT count(*) FROM activities a JOIN eligible u ON u.id = a.user_id
     WHERE a.created_at < u.created_at) AS activities_saved_before_signup,
    (SELECT count(*) FROM chat_messages m JOIN eligible u ON u.id = m.user_id
     WHERE m.created_at IS NULL) AS messages_missing_save_time;

-- Q01. Регистрации по календарным неделям UTC; последний столбец предупреждает
-- о неполной текущей неделе. Удалённые аккаунты не восстанавливаются.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT u.* FROM users u, params p
    WHERE u.is_admin = false AND u.analytics_excluded = false AND u.created_at < p.as_of
)
SELECT date_trunc('week', u.created_at AT TIME ZONE 'UTC')::date AS signup_week_utc,
       count(*) AS registrations,
       count(*) FILTER (WHERE u.is_verified = true) AS currently_verified,
       count(*) FILTER (WHERE u.onboarding_completed = true) AS currently_onboarded,
       date_trunc('week', u.created_at AT TIME ZONE 'UTC') + interval '168 hours'
           <= (p.as_of AT TIME ZONE 'UTC') AS full_week_elapsed
FROM eligible u CROSS JOIN params p
GROUP BY 1, 5 ORDER BY 1;

-- Q02. Подтверждённые регистрации: текущее состояние, не события подтверждения.
WITH eligible AS (SELECT id, is_verified FROM users WHERE is_admin = false AND analytics_excluded = false)
SELECT count(*) AS registrations,
       count(*) FILTER (WHERE is_verified = true) AS verified_accounts,
       round(100.0 * count(*) FILTER (WHERE is_verified = true)
             / nullif(count(*), 0), 2) AS verified_pct
FROM eligible;

-- Q03. Два разных определения активности за скользящие 1/7/30 суток:
-- (1) последний авторизованный запрос, точность ~5 минут, возможен polling;
-- (2) сохранённое содержательное действие-прокси (не все действия продукта).
-- Технические role=user из автоанализа и workout_check НЕ считаются диалогом.
-- Синтетический plan_generated здесь = серверное подтверждение применения draft.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id, created_at, last_active_at FROM users WHERE is_admin = false AND analytics_excluded = false
), events AS (
    SELECT user_id, created_at AS event_at FROM activities
    UNION ALL SELECT user_id, created_at FROM chat_messages
        WHERE role = 'user' AND coalesce(context_type, '') NOT IN ('auto_analysis', 'workout_check')
    UNION ALL SELECT user_id, created_at FROM goals
    UNION ALL SELECT user_id, created_at FROM chat_messages
        WHERE role = 'ai' AND context_type = 'plan_generated'
), windows AS (SELECT days FROM (VALUES (1), (7), (30)) AS v(days))
SELECT w.days AS rolling_days,
       count(*) FILTER (WHERE u.last_active_at >= p.as_of - w.days * interval '24 hours'
                         AND u.last_active_at < p.as_of) AS request_active_users,
       count(*) FILTER (WHERE EXISTS (
           SELECT 1 FROM events e WHERE e.user_id = u.id
             AND e.event_at >= u.created_at
             AND e.event_at >= p.as_of - w.days * interval '24 hours'
             AND e.event_at < p.as_of
       )) AS meaningful_active_users_proxy
FROM windows w CROSS JOIN params p LEFT JOIN eligible u ON true
GROUP BY w.days ORDER BY w.days;

-- Q04. Пользователи, создавшие план: отдельные свидетельства, без сложения.
-- workouts не имеет created_at/plan_id. Нельзя посчитать планы как count(workouts).
WITH eligible AS (SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false), flags AS (
    SELECT u.id,
       EXISTS (SELECT 1 FROM workouts w WHERE w.user_id = u.id) AS has_calendar_rows,
       EXISTS (SELECT 1 FROM chat_messages m WHERE m.user_id = u.id
           AND m.context_type = 'plan_proposal_confirmed' AND m.plan_draft IS NOT NULL) AS has_confirmed_draft,
       EXISTS (SELECT 1 FROM plan_jobs j WHERE j.user_id = u.id AND j.status = 'done') AS has_done_job
    FROM eligible u
)
SELECT count(*) FILTER (WHERE has_calendar_rows) AS users_with_remaining_calendar,
       count(*) FILTER (WHERE has_confirmed_draft) AS users_with_confirmed_chat_draft,
       count(*) FILTER (WHERE has_done_job) AS users_with_completed_long_plan_job,
       count(*) FILTER (WHERE has_calendar_rows OR has_confirmed_draft OR has_done_job)
           AS users_with_any_plan_evidence
FROM flags;

-- Q05. Число сохранённых фактических тренировок по источнику, включая ручные.
-- gpx/fit = помеченные импорты; source не доказывает отдельный HTTP upload.
-- ALL = итог; NULL-source показан отдельно. Один и тот же бег может быть дублем.
WITH eligible AS (SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false)
SELECT CASE WHEN grouping(a.source) = 1 THEN 'ALL'
            ELSE coalesce(a.source, '(unknown)') END AS activity_source,
       count(*) AS saved_activities, count(DISTINCT a.user_id) AS users,
       count(*) FILTER (WHERE a.activity_type = 'run') AS running_activities
FROM activities a JOIN eligible u ON u.id = a.user_id
GROUP BY GROUPING SETS ((a.source), ()) ORDER BY grouping(a.source) DESC, 1;

-- Q06. Загрузки/ручные записи по неделям СОХРАНЕНИЯ, не дате пробежки.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false
)
SELECT date_trunc('week', a.created_at AT TIME ZONE 'UTC')::date AS save_week_utc,
       count(*) AS saved_activities,
       count(*) FILTER (WHERE a.source IN ('gpx', 'fit')) AS marked_file_imports,
       count(DISTINCT a.user_id) AS saving_users
FROM activities a JOIN eligible u ON u.id = a.user_id CROSS JOIN params p
WHERE a.created_at < p.as_of
GROUP BY 1 ORDER BY 1;

-- Q07. Активация: не менее N СОХРАНЁННЫХ тренировок, все виды спорта.
-- Дополнительно ровно N; пороги >=N пересекаются, их нельзя складывать.
WITH eligible AS (SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false), counts AS (
    SELECT u.id, count(a.id) AS n
    FROM eligible u LEFT JOIN activities a ON a.user_id = u.id GROUP BY u.id
), thresholds AS (SELECT n FROM (VALUES (1), (3), (5), (10)) AS v(n))
SELECT t.n AS activity_threshold,
       count(c.id) FILTER (WHERE c.n >= t.n) AS users_at_least_n,
       count(c.id) FILTER (WHERE c.n = t.n) AS users_exactly_n,
       round(100.0 * count(c.id) FILTER (WHERE c.n >= t.n)
             / nullif(count(c.id), 0), 2) AS registered_to_threshold_pct
FROM thresholds t LEFT JOIN counts c ON true GROUP BY t.n ORDER BY t.n;

-- Q08. Exact-day D1/D7/D14/D30: возврат в календарный день UTC signup_day+N.
-- Когорты по неделе регистрации. Знаменатель содержит только пользователей,
-- у которых ПОЛНОСТЬЮ закончился день N; незрелые ячейки дают NULL, а не 0%.
-- Это содержательное удержание-прокси, не логины и не rolling retention.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id, created_at, (created_at AT TIME ZONE 'UTC')::date AS signup_day
    FROM users WHERE is_admin = false AND analytics_excluded = false AND created_at IS NOT NULL
), events AS (
    SELECT user_id, created_at AS event_at FROM activities
    UNION ALL SELECT user_id, created_at FROM chat_messages
        WHERE role = 'user' AND coalesce(context_type, '') NOT IN ('auto_analysis', 'workout_check')
    UNION ALL SELECT user_id, created_at FROM goals
    UNION ALL SELECT user_id, created_at FROM chat_messages
        WHERE role = 'ai' AND context_type = 'plan_generated'
), checkpoints AS (SELECT n FROM (VALUES (1), (7), (14), (30)) AS v(n)), observations AS (
    SELECT date_trunc('week', u.signup_day::timestamp)::date AS cohort_week_utc, d.n,
       ((u.signup_day + d.n + 1)::timestamp AT TIME ZONE 'UTC') <= p.as_of AS mature,
       EXISTS (
           SELECT 1 FROM events e WHERE e.user_id = u.id AND e.event_at >= u.created_at
             AND e.event_at >= ((u.signup_day + d.n)::timestamp AT TIME ZONE 'UTC')
             AND e.event_at < ((u.signup_day + d.n + 1)::timestamp AT TIME ZONE 'UTC')
             AND e.event_at < p.as_of
       ) AS returned
    FROM eligible u CROSS JOIN checkpoints d CROSS JOIN params p
    WHERE u.created_at < p.as_of
)
SELECT cohort_week_utc, n AS day_number, count(*) AS cohort_size,
       count(*) FILTER (WHERE mature) AS mature_users,
       count(*) FILTER (WHERE mature AND returned) AS retained_users,
       round(100.0 * count(*) FILTER (WHERE mature AND returned)
             / nullif(count(*) FILTER (WHERE mature), 0), 2) AS exact_day_retention_pct
FROM observations GROUP BY cohort_week_utc, n ORDER BY cohort_week_utc, n;

-- Q09. Конверсия регистрации в первую успешную оплату по когортам.
-- Lifetime: любое succeeded в текущем снимке (в т.ч. без paid_at).
-- D7/D30: в течение 7/30*24 часов после регистрации, только зрелые пользователи.
-- Успех без времени не приписывается временным окнам; paid_at = время обработки.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id, created_at FROM users WHERE is_admin = false AND analytics_excluded = false AND created_at IS NOT NULL
), first_payment AS (
    SELECT p.user_id, count(*) AS successes,
           min(p.paid_at) FILTER (WHERE p.paid_at < t.as_of) AS first_paid_at,
           count(*) FILTER (WHERE p.paid_at IS NULL) AS unknown_time_payments
    FROM payments p CROSS JOIN params t WHERE (p.status = 'succeeded' AND p.provider_test IS NOT TRUE)
    GROUP BY p.user_id
), cohort AS (
    SELECT date_trunc('week', u.created_at AT TIME ZONE 'UTC')::date AS cohort_week_utc,
       u.created_at, f.first_paid_at, coalesce(f.successes, 0) > 0 AS has_payment,
       coalesce(f.unknown_time_payments, 0) > 0 AS has_unknown_time_payment, t.as_of
    FROM eligible u LEFT JOIN first_payment f ON f.user_id = u.id CROSS JOIN params t
    WHERE u.created_at < t.as_of
)
SELECT cohort_week_utc, count(*) AS registrations,
       count(*) FILTER (WHERE has_payment) AS payers_current_snapshot,
       round(100.0 * count(*) FILTER (WHERE has_payment) / nullif(count(*), 0), 2) AS lifetime_paid_pct,
       count(*) FILTER (WHERE has_unknown_time_payment) AS payers_with_unknown_payment_time,
       count(*) FILTER (WHERE created_at + interval '168 hours' <= as_of) AS mature_d7,
       count(*) FILTER (WHERE created_at + interval '168 hours' <= as_of
           AND first_paid_at >= created_at AND first_paid_at < created_at + interval '168 hours') AS paid_d7,
       round(100.0 * count(*) FILTER (WHERE created_at + interval '168 hours' <= as_of
           AND first_paid_at >= created_at AND first_paid_at < created_at + interval '168 hours')
           / nullif(count(*) FILTER (WHERE created_at + interval '168 hours' <= as_of), 0), 2) AS paid_d7_pct,
       count(*) FILTER (WHERE created_at + interval '720 hours' <= as_of) AS mature_d30,
       count(*) FILTER (WHERE created_at + interval '720 hours' <= as_of
           AND first_paid_at >= created_at AND first_paid_at < created_at + interval '720 hours') AS paid_d30,
       round(100.0 * count(*) FILTER (WHERE created_at + interval '720 hours' <= as_of
           AND first_paid_at >= created_at AND first_paid_at < created_at + interval '720 hours')
           / nullif(count(*) FILTER (WHERE created_at + interval '720 hours' <= as_of), 0), 2) AS paid_d30_pct
FROM cohort GROUP BY cohort_week_utc ORDER BY cohort_week_utc;

-- Q10. Повторные платежи: второй и последующие succeeded, не автопродление.
WITH eligible AS (SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false), counts AS (
    SELECT p.user_id, count(*) AS n, sum(p.amount) AS amount_rub
    FROM payments p JOIN eligible u ON u.id = p.user_id
    WHERE (p.status = 'succeeded' AND p.provider_test IS NOT TRUE) GROUP BY p.user_id
)
SELECT count(*) AS payers, count(*) FILTER (WHERE n >= 2) AS repeat_payers,
       coalesce(sum(n), 0) AS successful_payments,
       coalesce(sum(n - 1), 0) AS repeat_payment_count,
       round(100.0 * count(*) FILTER (WHERE n >= 2) / nullif(count(*), 0), 2) AS repeat_payer_pct
FROM counts;

-- Q11. Активный Premium и оплаченные подписки-ПРОКСИ, снимок сейчас.
-- Точный источник текущего entitlement не хранится: оплаченный период нельзя
-- строго отделить от ручного продления/подарка. Не называйте всех Premium платящими.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT u.id, u.is_premium, u.premium_until,
       EXISTS (SELECT 1 FROM payments p WHERE p.user_id = u.id AND (p.status = 'succeeded' AND p.provider_test IS NOT TRUE)) AS ever_paid
    FROM users u WHERE u.is_admin = false AND u.analytics_excluded = false
), active AS (
    SELECT u.* FROM eligible u CROSS JOIN params p
    WHERE u.is_premium = true AND (u.premium_until IS NULL OR u.premium_until > p.as_of)
)
SELECT count(*) AS active_premium_access_users,
       count(*) FILTER (WHERE ever_paid) AS active_access_with_paid_history_proxy,
       count(*) FILTER (WHERE NOT ever_paid) AS active_access_without_paid_history,
       count(*) FILTER (WHERE premium_until IS NULL) AS indefinite_access_users,
       count(*) FILTER (WHERE ever_paid AND premium_until IS NOT NULL) AS finite_access_with_paid_history_proxy
FROM active;

-- Q12. Валовые записи успешных платежей по месяцу paid_at UTC, RUB.
-- Это не MRR, не признанная выручка по периоду услуги и не net revenue.
-- Нет возвратов/комиссий. Известный test исключён; старый неизвестный test не угадан.
-- Нет paid_at -> Q00, не дата создания. Проверенные суммы отдельно в Q16.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false
)
SELECT date_trunc('month', p.paid_at AT TIME ZONE 'UTC')::date AS paid_month_utc,
       count(*) AS succeeded_payments, count(DISTINCT p.user_id) AS payers,
       sum(p.amount) AS gross_recorded_rub,
       count(*) FILTER (WHERE p.plan = 'month') AS month_plan_payments,
       count(*) FILTER (WHERE p.plan = 'quarter') AS quarter_plan_payments,
       count(*) FILTER (WHERE p.plan = 'year') AS year_plan_payments
FROM payments p JOIN eligible u ON u.id = p.user_id CROSS JOIN params t
WHERE (p.status = 'succeeded' AND p.provider_test IS NOT TRUE) AND p.paid_at < t.as_of
GROUP BY 1 ORDER BY 1;

-- Q13a. ИИ: сохранённые списания квоты chat/plan по дням, НЕ число LLM-вызовов.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false
)
SELECT (a.created_at AT TIME ZONE 'UTC')::date AS day_utc, a.action,
       count(*) AS remaining_quota_entries, count(DISTINCT a.user_id) AS users
FROM api_usage a JOIN eligible u ON u.id = a.user_id CROSS JOIN params p
WHERE a.created_at < p.as_of GROUP BY 1, a.action ORDER BY 1, a.action;

-- Q13b. Записи чата: отдельно настоящий пользовательский ввод, синтетические
-- запросы, ответы/уведомления/служебные подтверждения. Не читает content/draft.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false
)
SELECT (m.created_at AT TIME ZONE 'UTC')::date AS day_utc, m.role,
       coalesce(m.context_type, '(none)') AS context_type,
       count(*) AS stored_messages, count(DISTINCT m.user_id) AS users
FROM chat_messages m JOIN eligible u ON u.id = m.user_id CROSS JOIN params p
WHERE m.created_at < p.as_of GROUP BY 1, m.role, m.context_type ORDER BY 1, 2, 3;

-- Q13c. Черновики и их ТЕКУЩИЕ статусы. confirmed не даёт времени подтверждения:
-- created_at предложения не меняется. plan_generated хранит время отдельной реплики.
WITH eligible AS (SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false)
SELECT m.context_type, count(*) AS stored_drafts, count(DISTINCT m.user_id) AS users
FROM chat_messages m JOIN eligible u ON u.id = m.user_id
WHERE m.plan_draft IS NOT NULL GROUP BY m.context_type ORDER BY m.context_type;

-- Q14. Содержательная активность за 7 дней до/после ПЕРВОЙ оплаты.
-- Только плательщики с полностью наблюдаемыми 7 днями после оплаты.
-- До оплаты окно обрезано регистрацией. Поэтому показываются exposure_days
-- и действия на 100 наблюдаемых пользователь-дней, а не сравниваются сырые суммы.
-- Это наблюдательное сравнение одних плательщиков, причинный эффект не доказан.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id, created_at FROM users WHERE is_admin = false AND analytics_excluded = false AND created_at IS NOT NULL
), first_payment AS (
    SELECT p.user_id, min(p.paid_at) AS paid_at
    FROM payments p JOIN eligible u ON u.id = p.user_id CROSS JOIN params t
    WHERE (p.status = 'succeeded' AND p.provider_test IS NOT TRUE) AND p.paid_at < t.as_of GROUP BY p.user_id
), payers AS (
    SELECT u.id, u.created_at, f.paid_at FROM eligible u
    JOIN first_payment f ON f.user_id = u.id CROSS JOIN params t
    WHERE f.paid_at >= u.created_at AND f.paid_at + interval '168 hours' <= t.as_of
), windows AS (
    SELECT id, 'before'::text AS side,
       greatest(created_at, paid_at - interval '168 hours') AS start_at, paid_at AS end_at
    FROM payers
    UNION ALL SELECT id, 'after', paid_at, paid_at + interval '168 hours' FROM payers
), events AS (
    SELECT user_id, created_at AS event_at FROM activities
    UNION ALL SELECT user_id, created_at FROM chat_messages
        WHERE role = 'user' AND coalesce(context_type, '') NOT IN ('auto_analysis', 'workout_check')
    UNION ALL SELECT user_id, created_at FROM goals
    UNION ALL SELECT user_id, created_at FROM chat_messages
        WHERE role = 'ai' AND context_type = 'plan_generated'
), observations AS (
    SELECT w.id, w.side,
       extract(epoch FROM (w.end_at - w.start_at)) / 86400.0 AS exposure_days,
       (SELECT count(*) FROM events e WHERE e.user_id = w.id
          AND e.event_at >= w.start_at AND e.event_at < w.end_at) AS actions
    FROM windows w
)
SELECT side, count(*) AS observed_payers,
       count(*) FILTER (WHERE exposure_days >= 7) AS full_seven_day_windows,
       count(*) FILTER (WHERE actions > 0) AS payers_with_meaningful_activity,
       sum(actions) AS meaningful_actions_proxy,
       round(sum(exposure_days), 2) AS observed_user_days,
       round(100.0 * sum(actions) / nullif(sum(exposure_days), 0), 2) AS actions_per_100_observed_user_days
FROM observations GROUP BY side ORDER BY side;

-- Q15. Последняя содержательная активность вычисляется для каждого пользователя
-- внутри CTE, но выдаётся ТОЛЬКО распределение давности и вида последнего действия.
-- Пустая история не означает, что пользователь не открывал продукт или план.
WITH params AS (SELECT CURRENT_TIMESTAMP AS as_of), eligible AS (
    SELECT id, created_at FROM users WHERE is_admin = false AND analytics_excluded = false
), events AS (
    SELECT user_id, created_at AS event_at, 'activity_saved'::text AS kind FROM activities
    UNION ALL SELECT user_id, created_at, 'chat_user_message' FROM chat_messages
        WHERE role = 'user' AND coalesce(context_type, '') NOT IN ('auto_analysis', 'workout_check')
    UNION ALL SELECT user_id, created_at, 'goal_created' FROM goals
    UNION ALL SELECT user_id, created_at, 'plan_confirmed_proxy' FROM chat_messages
        WHERE role = 'ai' AND context_type = 'plan_generated'
), latest AS (
    SELECT u.id, last_event.event_at, last_event.kind, p.as_of
    FROM eligible u CROSS JOIN params p
    LEFT JOIN LATERAL (
        SELECT e.event_at, e.kind FROM events e
        WHERE e.user_id = u.id AND e.event_at >= u.created_at AND e.event_at < p.as_of
        ORDER BY e.event_at DESC, e.kind LIMIT 1
    ) last_event ON true
), buckets AS (
    SELECT CASE WHEN event_at IS NULL THEN 'no_observed_meaningful_activity'
        WHEN event_at >= as_of - interval '24 hours' THEN 'under_1_day'
        WHEN event_at >= as_of - interval '168 hours' THEN '1_to_7_days'
        WHEN event_at >= as_of - interval '720 hours' THEN '7_to_30_days'
        ELSE '30_days_or_more' END AS recency,
        coalesce(kind, '(none)') AS last_action_kind
    FROM latest
)
SELECT recency, last_action_kind, count(*) AS users
FROM buckets GROUP BY recency, last_action_kind ORDER BY recency, last_action_kind;

-- Q16. Сверка P0 по тарифам/статусам/проверке и уникальности платежей.
-- COUNT DISTINCT считает идентификаторы внутри БД, но не выводит их.
WITH eligible AS (
    SELECT id FROM users WHERE is_admin = false AND analytics_excluded = false
)
SELECT CASE WHEN p.plan IN ('month','quarter','year') THEN p.plan ELSE 'unknown' END AS plan,
       CASE WHEN p.status IN ('canceled','cancelled') THEN 'canceled'
            WHEN p.status IN ('pending','succeeded') THEN p.status ELSE 'unknown' END AS status,
       coalesce(p.verification_category, 'legacy_unverified') AS verification_category,
       coalesce(p.verified_currency, 'RUB') AS currency,
       coalesce(p.amount_origin, 'legacy_local_tariff') AS amount_origin,
       p.provider_test,
       count(*) AS payment_rows, count(DISTINCT p.id) AS unique_payment_rows,
       count(DISTINCT p.yookassa_id) AS unique_provider_payment_references,
       count(DISTINCT p.user_id) AS accounts,
       sum(p.amount::bigint * 100) AS local_recorded_kopecks,
       sum(p.verified_amount_kopecks::bigint) FILTER (WHERE p.status = 'succeeded'
           AND p.provider_test = false AND p.verified_currency = 'RUB') AS confirmed_gross_rub_kopecks
FROM payments p JOIN eligible u ON u.id = p.user_id
GROUP BY 1,2,3,4,5,p.provider_test ORDER BY 1,2,3,4,5,p.provider_test;
