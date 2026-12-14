# P2 MVP: статус реализации

Реализован локально по уточнённому заданию владельца. Флаги по умолчанию false.
Production, реальные пользователи/платежи/бонусы не использовались; деплой и push
не выполнялись. Полный P1 не реализован. Описание, API, включение и откат:
[P2_MVP.md](P2_MVP.md).

## Выполнено

- [x] Три фиксированные версионированные кампании, приоритет C → A → B.
- [x] Серверные условия, происхождение возвращения, надёжность истории B,
  исключения admin/test, Premium, checkout и генерация.
- [x] Минимальные самостоятельные открытия, текущий/предыдущий визит;
  polling/reload/SPA не создают новую сессию; исторический proxy с нейтральным вопросом.
- [x] Приглашение 7 дней, одно новое за 21 день, snooze на 3 дня и один повтор;
  повторное откладывание/отказ закрывают кампанию; обновление не множит показы.
- [x] Опрос mobile-first, 5 секунд после данных, видимость карточки отдельно,
  один вопрос за шаг, возврат, комментарий, повтор после сетевой ошибки.
- [x] История наград, уникальность и одна транзакция с ответом, блокировка User,
  платежи и подарок складываются, lifetime не сокращается.
- [x] Webhook/verify/reconciliation общий settle; ленивое окончание, sweep и
  ручная административная форма проверены на совместимость с продлением.
- [x] Trial остаётся 48 ч, явный trial_ends_at для новых регистраций; подарки
  не запускают trial заново, не создают Payment и не становятся выручкой.
- [x] Встроенная админка: переключатели, количества, доли, распределения,
  комментарии с удалением, общий UI-предпросмотр без сохранений/наград.
- [x] 8 событий survey_* с уникальными ключами; из содержательной активности исключены.
- [x] ZIP 1.2.0: 14 файлов, три новых агрегатных CSV, зрелые исходы D7/D14,
  словарь/manifest/summary; комментарии не загружаются в экспорт вообще.
- [x] Удаление текста администратором, невидимость после 90 дней, ежедневная
  очистка существующим scheduler, plain text и защита Вебвизора.
- [x] Миграция 0022, локальная установка/откат/повторная установка без изменения
  старого Premium. История старых trial не выдумывается.
- [x] Синтетический генератор с тремя завершёнными опросами и закрытым ZIP.

## Фактические проверки

Все проверки локальные; PostgreSQL 16 — отдельный Docker-контейнер только на
127.0.0.1:55439/analytics_qa, интеграционные тесты создают и удаляют собственные
случайные QA-базы. Браузерные тесты используют отдельные SQLite в tmp_path,
сессии на HTTP-запрос, подмену внешних провайдеров и запрет внешней сети.

| Проверка | Результат |
|---|---|
| Итоговый полный pytest, PG и два browser-сценария включены | **370 passed**, 0 failed, 10 warnings |
| Новые проверки P2 внутри полного прогона | 39 сценариев/параметризованных случаев + 7 PostgreSQL + 1 browser |
| PostgreSQL-конкурентность | Два ответа, оплата + ответ, два платёжных обработчика, два приглашения, lazy expiry + ответ, sweep + ответ |
| Миграции | Upgrade 0021 → 0022, downgrade, повторная установка; действующий Premium сохраняется |
| Browser | 360/390/430/1280 px; ответ, назад, потеря ответа после commit и повтор, одно начисление; admin preview трёх кампаний; XSS не исполняется |
| Node scripts/test-analytics-*.mjs | 15 passed |
| npm run build | Успех TypeScript/Vue; прежние предупреждения noscript в head и большие chunks |
| Python 3.11 syntax | 73 app-модуля разобраны в Python 3.11 |
| Синтетический ZIP | 14 файлов; surveys 3, survey_answers 33, survey_outcomes 12 строк; privacy scan PASS |
| git diff --check | Без ошибок |

Для полного прогона из backend, с установленным Playwright:

```powershell
$env:ANALYTICS_BROWSER = '1'
$env:ANALYTICS_TEST_DATABASE_URL = 'postgresql://qa:qa_local_only@127.0.0.1:55439/analytics_qa'
python -m pytest -q --disable-warnings --tb=short
```

В локальной среде Playwright подключён через отдельный временный PYTHONPATH;
в существующем workflow установлен штатно. CI обнаруживает новые backend-тесты
и test-analytics-survey-visits.mjs автоматически, дополнительный workflow не нужен.
Сам запуск GitHub Actions не выполнялся. Пример ZIP локален в
`private_exports/synthetic-p2`, исключён из Git; в репозитории сохраняется генератор.

## Изменённые и новые файлы

| Группа | Файлы |
|---|---|
| Схема | backend/app/models.py; backend/alembic/versions/0022_surveys_mvp.py |
| Настройки/роутеры | backend/app/core/config.py; backend/app/main.py; backend/app/routers/surveys.py |
| Кампании и расчёты | backend/app/surveys/__init__.py, campaigns.py, service.py, reporting.py |
| Доступ и платежи | backend/app/services/premium.py; backend/app/routers/payments.py; backend/app/services/rate_limit.py; backend/app/services/trial_emails.py; backend/app/admin.py |
| Регистрация | backend/app/routers/auth.py; backend/app/services/google_mobile_auth.py |
| Экспорт | backend/app/analytics/report.py, archive.py, summary.py, synthetic.py |
| Пользовательский UI | frontend-v2/src/components/SurveyCard.vue; frontend-v2/src/utils/surveyVisits.ts; frontend-v2/src/App.vue; frontend-v2/src/pages/DashboardPage.vue |
| Административный UI | frontend-v2/src/components/admin/SurveyAdmin.vue; frontend-v2/src/pages/AdminAnalyticsPage.vue |
| Backend-тесты | backend/tests/test_surveys.py, test_surveys_postgres.py, test_surveys_browser.py; обновлены test_analytics_p01.py и test_analytics_postgres.py под новую схему |
| Frontend-тесты | frontend-v2/scripts/test-analytics-survey-visits.mjs |
| Документация | ANALYTICS_PLAN.md; docs/analytics/FIELDS.md, README.md, STATUS.md, P2_MVP.md, P2_STATUS.md |

## Известные ограничения и непроверенное

- Production OAuth/платежи/конфигурация и реальное начисление не проверялись.
- UI проверен в headless Edge на заданных ширинах; реальные Android/iPhone,
  Safari и Flutter-приложение не проверялись и не изменялись.
- Полная история визитов до этой версии отсутствует; proxy не доказывает отсутствие посещений.
- Удалённая до P0 активность и неизвестные даты оплаты не восстанавливаются.
- Опросы достигают только вернувшихся; сравнение покупок после подарка не причинное.
- На большой истории расчёты не профилировались; нет нагрузочного теста.
- Комментарии не анализируются LLM/модерацией; скрываются после 90 дней,
  физическая очистка зависит от работающего scheduler, backup — политика оператора.
- История survey_reward реализована отдельно; общего полного ledger всех старых
  доступов/исторических trial и остального P1 нет.
- Выключение не отменяет действительные приглашения; при откате нужно учесть обещания
  до 7 дней. Downgrade удаляет историю опросов, не отнимает уже выданный Premium.
