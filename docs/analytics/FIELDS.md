# Словарь P0/P2 MVP, схема 1.2.0

Все даты UTC; интервалы [from, to_exclusive). Пустая CSV-ячейка означает NULL/unavailable.
Суммы только в копейках, не рублях. Ratio = 0..1, пусто при знаменателе 0.

- daily: registrations — новые строки пользователей; confirmations — события email_verified/google_verified,
  до даты сбора unavailable; meaningful_active_users_proxy — разные аккаунты с записью активности,
  настоящим сообщением или применением плана. Payers и successful_payments не включают известный test.
- campaigns: cohort_week_utc — понедельник недели регистрации; четыре utm_* — отдельные значения,
  unknown не считается direct. verified_now — нынешний флаг. activation_mature — полностью наблюдаемые
  регистрации с прошедшими 168 часами; first_value_d7 — применили план ИЛИ сохранили активность.
  activation_pending — окно ещё открыто, activation_unavailable — нет полного начала сбора.
  payment_mature/pending — 720 часов; first_paid_d30 — первый известный succeeded в окне.
- traffic: tagged_sessions/registration_started_sessions — разные случайные 30-минутные сессии
  с разрешённым хранением. linked_sessions — сессии с известным аккаунтом. claimed_registration_accounts
  и unlinked_claimed_accounts относятся к дню регистрации, а не дню посещения; их отношение —
  техническая потеря заявленной связки, а не конверсия посещения. Без заявленного ключа потери неизвестны.
- payments: день succeeded = paid_at обработки, иначе created_at checkout. status canceled нормализует
  canceled/cancelled только для отчёта. accounts — разные владельцы записей; payers — succeeded без test.
  recorded_amount_kopecks — сумма записей группы, включая pending, НЕ выручка. amount_origin:
  provider либо legacy_local_tariff. legacy RUB основан на коде тарифов, не проверке провайдера.
  gross_confirmed_kopecks — только succeeded с проверенными RUB/суммой и provider_test=false.
  verification_category — provider_confirmed, provider_test, provider_test_unknown, amount_mismatch,
  legacy_unverified. Уникальность — внутренние уникальные записи платежей, не идентификаторы в CSV.
- quality: часть проверок охватывает весь снимок, не только датированный период: неизвестные paid_at,
  test и даты регистрации нельзя надёжно отнести к периоду. Исправления — рекомендации, не изменения.
- manifest: as_of — один момент read-only repeatable-read снимка; generated_at — момент упаковки;
  app_version/app_version_source — версия из конфигурации, BUILD_VERSION образа или локального git;
  unknown/unavailable означает, что надёжной версии нет. collection_started_at — установка миграции,
  а не гарантия отсутствия потерь. row_counts не включает заголовки. Предыдущий период сопоставим
  по наблюдаемой длительности; при отсутствии старых данных не интерпретировать нули как факт.
- usage_distribution: scope selected_period или all_history. Популяция — все допустимые аккаунты,
  существовавшие до конца наблюдаемого периода (не только зарегистрированные в нём).
  metric saved_activities, real_user_messages, active_days. Интервалы 0, 1, 2-3, 4-10, 11-25,
  26-50, 51-100, 101+. users_ratio = users / observable_users. users_total включает unavailable_users.
  Даты NULL исключают аккаунт из соответствующего датированного знаменателя; в all_history
  недатированные сохранения/сообщения учитываются, но не превращаются в активные дни.
  ever_paid/never_paid/repeat_paid — succeeded на as_of, без известных тестовых платежей;
  неизвестный paid_at учитывается только в недатированном статусе плательщика. Repeat = 2+ записей.
  active_last_7d/30d — отдельные скользящие 168/720 часов относительно as_of, не конца диапазона.
- engagement: два scope и три segment (all, ever_paid, never_paid). active_users — разные аккаунты
  с наблюдаемым действием. Группы по числу дней не пересекаются; no_observed_activity не доказывает
  отсутствие использования. Средние/медианы включают нулевые значения наблюдаемой популяции;
  суффикс among_active — только активные. *_observable_users и *_unavailable_users — знаменатели
  и недоступность. top_users_count = ceil(active_users * 10%); top_action_share — доля сохранений,
  настоящих сообщений и применений плана, созданных этой группой, без идентификации её участников.
- inactivity: снимок всей истории на as_of, независимо от выбранного периода. Возраст последнего
  наблюдаемого действия — разность календарных дат UTC. today=0; далее 1-3, 4-7, 8-14, 15-30,
  31-60, 61-90, over_90=91+. no_observed_activity — нет датированного содержательного действия.
  users_missing_activity_time отдельно показывает неизвестные даты; это не подтверждённая неактивность.
- Новые поведенческие таблицы — исторический нижний предел: сохранения, настоящие сообщения,
  применения плана из журнала P0, с дедупликацией. auto_analysis/workout_check и ответы ассистента
  исключены. Удалённая до P0 история, посещения и старые применения планов не восстанавливаются.
- manifest.period: mode, requested_* — исходный выбор; from/to_exclusive — границы ZIP;
  calendar_days — запрошенные дни, daily_rows — фактические строки (в share одна укрупнённая).
  observed_to=min(to_exclusive, as_of); incomplete помечает неполное наблюдение.
  metric_data_status — зрелые, незрелые и исторически недоступные знаменатели;
  utm_diagnostics — только агрегатный путь когорты регистраций, не независимые конверсии шагов.
  В новых таблицах share скрывает все числовые поля таблицы при наличии малой группы (1-4),
  чтобы не восстановить её вычитанием; data_status=suppressed_small_groups. basis описывает прокси.

Внешний share-режим укрупняет кампании и даты, повторно считает distinct по исходным множествам,
скрывает числовые ячейки с населением менее 5. Он не делает архив публичным/анонимным автоматически.

P2: surveys.csv — когорта приглашённых в выбранном периоде, состояния до as_of;
completion_ratio = completed_users / shown_users, NULL при нуле показов.
survey_answers.csv — когорта завершивших в выбранном периоде, распределение по каждому вопросу;
response_ratio = response_count / ответы на данный вопрос. Свободный текст не читается и не экспортируется.
survey_outcomes.csv — та же когорта завершивших; payer_segment all/paid_before/never_paid_before/
unknown_payment_time. Окна строго после ответа, до +168/+336 часов; eligible_for_d7/d14 — только
полностью дозревшие; pending_d7/d14 и pending_observation (D14) — остальные. При нулевом зрелом
знаменателе outcomes NULL. first_paid — первая известная оплата; repeat_paid — вторая или последующие
известные оплаты. Неизвестный paid_at не подменяется датой создания и отмечается отдельным сегментом.
Подарки не платежи и не содержательная активность. Отбор кампаний смещён к вернувшимся;
последующая покупка не доказывает эффект награды. Новые таблицы в share полностью подавляются
при малых группах, включая распределение ответов. Коды/версии кампаний стабильны.
