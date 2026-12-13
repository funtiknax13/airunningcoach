# Словарь P0, схема 1.0.0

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
  app_version unknown, пока оператор явно не задаст версию. collection_started_at — установка миграции,
  а не гарантия отсутствия потерь. row_counts не включает заголовки. Предыдущий период сопоставим
  по наблюдаемой длительности; при отсутствии старых данных не интерпретировать нули как факт.

Внешний share-режим укрупняет кампании и даты, повторно считает distinct по исходным множествам,
скрывает числовые ячейки с населением менее 5. Он не делает архив публичным/анонимным автоматически.
