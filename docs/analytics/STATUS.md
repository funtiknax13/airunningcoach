# P0 — реализовано и проверено локально

Состояние: P0 выполнен на локальной тестовой среде. Production, реальные платежи
и деплой не использовались. Готовность production не утверждается до операторской
проверки после обновления. P1/P2 не реализованы.

## Реализованные пункты

- [x] Сверка старых карточек, SQL/ORM, периодов, исключений и расхождений — BASELINE.md.
- [x] Четыре UTM, включая новый content; первый размеченный переход 30 дней,
  прямой/внутренний повтор не перезаписывает источник. Явное согласие, случайная
  сессия 30 минут, no_consent/storage_unavailable/native_unknown вместо direct.
- [x] Настоящие static RU/EN landing, калькуляторы/блог и Vue; общий сборщик
  до редиректов, дополнительный no-cache в обеих конфигурациях nginx.
- [x] Google web: обязательный одноразовый state, browser cookie, серверный
  контекст UTM; существующий аккаунт не переатрибутируется. До P0 state не проверялся.
- [x] Native: app_links/custom scheme, отдельное разрешение, first touch,
  те же поля при email/Google; без доказанного переноса — unknown.
- [x] Серверные registered, отдельные email/google verified, onboarding_completed,
  activity_saved, настоящий coach_message_sent и оба пути plan_applied;
  уникальные бизнес-ключи, rollback вместе с доменным действием, savepoint для потерь.
- [x] Метрика: две цели через безопасную обёртку без аккаунтных идентификаторов;
  блокировка счётчика не нарушает вход и локальный учёт.
- [x] Явное analytics_excluded, admin-only изменение; default исключения в старых
  карточках и новом отчёте. Неизвестные тесты не угадываются.
- [x] Отдельные поля provider amount/currency/test/category/origin; тарифы и
  существующие условия/сроки Premium не меняются. Legacy/unknown отдельно,
  test не в реальной выручке, pending не называется выручкой.
- [x] Общий snapshot-reader UI/CLI: PostgreSQL READ ONLY + REPEATABLE READ,
  один as_of, UTC [from,to_exclusive), зрелые знаменатели и unavailable.
- [x] Все восемь файлов ZIP: manifest, русская summary, daily/campaigns/traffic/
  payments/quality CSV, dictionary. Нет сырых идентификаторов/переписок/треков.
- [x] Кнопка существующей админки скачивает тот же snapshot, что показан на странице;
  серверный is_admin, no-store, запрет произвольного пути HTTP.
- [x] CLI без браузера, all-time или даты; weekly — 7 завершённых дней и 35 дней
  одним снимком; file lock, атомарность, старые успешные файлы не перезаписываются,
  cleanup собственных архивов по умолчанию через 30 дней. Пример cron без отправок.
- [x] Малые группы: отдельный share-режим с укрупнением и подавлением чисел,
  пересчёт distinct; всё равно закрытый архив.
- [x] Миграция 0021 и проверенный upgrade/downgrade/re-upgrade; добавляющие поля
  не меняют существующие бизнес-данные. Alembic корректно экранирует `%` в URL.
- [x] Генератор и локальный ZIP только на синтетике, словарь, эксплуатация и CI.

## Проверки и фактические результаты

Все команды выполнялись локально. Python запускался из backend, без боевого .env.
Публичные внешние сервисы в приёмке подменялись/блокировались.

| Проверка | Результат |
|---|---|
| Полный pytest с включёнными local PostgreSQL и browser QA | **270 passed**, 0 failed |
| Внутри полного прогона: новые проверки P0 | 24 сценария/параметризованных случая |
| Внутри полного прогона: PostgreSQL | 2 интеграционных теста |
| Внутри полного прогона: браузер Edge/Playwright | 1 полный сквозной сценарий |
| node --test scripts/test-analytics-p0.mjs | **6 passed** |
| npm run build | Успех, TypeScript/Vue собраны |
| flutter analyze | **No issues found** |
| flutter test | **21 passed** |
| flutter build apk --release --target-platform android-arm64 --no-pub | Успех, APK около 24.2 MB |
| analytics.sql | **19** SELECT разобраны, колонки сверены; выполнены на изолированном PostgreSQL в READ ONLY |
| git diff --check по изменённым группам | Без ошибок |
| Синтетический ZIP | 8 файлов, проверка отсутствия исходных email/имён/хешей/текстов/ID; traffic не пустой |

PostgreSQL 16 работал в отдельном локальном Docker-контейнере, port 55439,
БД analytics_qa. Интеграционные тесты создавали случайные отдельные QA-базы
и удаляли только их. Проверены: чистая установка всей цепочки, 0021→0020→0021,
сохранность старых Premium/created_at, отсутствие ложного backfill, повторяемость
снимка при конкурентной вставке и CLI без браузера. Повторный weekly сохранил
четыре разных ZIP, по два за 7 и 35 дней.

Браузерная приёмка использовала настоящий собранный frontend, локальный FastAPI,
SQLite в памяти и эмуляцию nginx static landing/OAuth rewrite. Проверены
калькулятор → refresh → статическая форма email, Google с fake provider,
сохранение Activity, применение плана, default/QA фильтры, скачивание ZIP и точное
совпадение as_of/totals со страницей. Метрика/CDN/внешние запросы заблокированы.

Дополнительно тестами проверены повторы, expired/чужой/replayed OAuth context,
unknown/плохие UTM, отсутствие согласия/storage, подмена user/payment/client event,
UTC и граница зрелости, synthetic prompts, rollback, потеря telemetry без потери
регистрации, webhook/verify/reconciliation с подменённой ЮКассой, валютная
классификация, нулевой знаменатель, CSV headers/formulas, share, lock, ошибочная
запись ZIP и отсутствие перезаписи предыдущего успеха, HTTP 401/403/404/422.

Существующие предупреждения сборки Vue: noscript в head и крупные chunks.
Android SDK/native-access предупреждения не помешали успешной release-сборке.
CI workflow добавлен, но в GitHub не запускался. Физическое устройство/iOS не проверялись.

## Основные изменённые компоненты

- `backend/alembic/versions/0021_analytics_p0.py`, модели и config;
- `backend/app/analytics/{events,oauth,payments,report,legacy,archive,export,synthetic}.py`;
- auth/schemas/google_mobile_auth, оба писателя плана, наблюдение существующих
  платёжных ответов, main и административные маршруты/SQLAdmin;
- `frontend-v2/public/analytics-p0.js`, static landing/en/tools/blog, Vue auth/callback,
  UTM adapter, новая небольшая AnalyticsExport в существующей странице;
- native attribution/auth/main и Android/iOS scheme, pubspec;
- nginx, private exports volume/ignore/config example, read-only analytics.sql;
- backend/browser/PostgreSQL/JS/Flutter тесты, workflow analytics.yml и docs/analytics.

Предшествующие пользовательские изменения, включая мобильное приложение и
Google-вход, сохранены; git reset/clean не применялись. Коммит/пуш/деплой не выполнялись.

## Передача оператору и оставшиеся задачи

Инструкции обновления, безопасного отката, CLI/cron и QA — README.md; поля —
FIELDS.md; разбор старых чисел — BASELINE.md. Пример воспроизводится командой
`python -m app.analytics.synthetic --out ../private_exports/synthetic` из backend.
Реальные приватные выгрузки не добавляются в Git.

Оператору после согласованного обновления: применить 0021 до запуска нового кода,
обновить frontend/nginx, создать цели Метрики, явно отметить свои QA-аккаунты,
проверить qa_001 в настоящем браузере/Google и native на устройстве, настроить cron
по UTC и версию приложения в manifest. Только после этого публиковать post_001.

Известные ограничения: неизвестные legacy деньги/test, отсутствующие исторические
подтверждения/plan_applied, неполное наблюдение без согласия/между устройствами,
best-effort потери телеметрии, сохранение старых raw-связок до отдельной политики
retention, отсутствие физической native/iOS проверки. Архив owner-only, share
не объявляется гарантированно анонимным публичным датасетом.

Следующая очередь (не реализована): P1 request ledger/AI-costs, полный ledger
доступа и согласованная идемпотентность разных обработчиков начисления, дополнительные
события и воронки/retention. Затем P2-опрос/бонус, выключенный по умолчанию.
