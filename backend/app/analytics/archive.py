import csv
import io
import json
import os
import re
import tempfile
import uuid
import zipfile
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path

HEADERS = {
    'daily.csv': 'day_utc registrations confirmations confirmation_coverage meaningful_active_users_proxy payers successful_payments gross_confirmed_kopecks gross_unverified_kopecks currency incomplete_day'.split(),
    'campaigns.csv': 'cohort_week_utc utm_source utm_medium utm_campaign utm_content registrations verified_now activation_mature activation_pending activation_unavailable first_value_d7 first_value_d7_ratio payment_mature payment_pending first_paid_d30 first_paid_d30_ratio'.split(),
    'traffic.csv': 'day_utc utm_source utm_medium utm_campaign utm_content tagged_sessions registration_started_sessions linked_sessions claimed_registration_accounts unlinked_claimed_accounts linkage_loss_ratio'.split(),
    'payments.csv': 'day_utc plan status verification_category currency amount_origin payment_count unique_payment_count accounts payers recorded_amount_kopecks gross_confirmed_kopecks'.split(),
    'quality.csv': 'check period_from to_exclusive scope affected_records impact available_fix'.split(),
}
ARCHIVE = re.compile(r'^analytics-[a-f0-9]{32}\.zip$')


def csv_text(headers, data):
    stream = io.StringIO(newline='')
    writer = csv.DictWriter(stream, fieldnames=headers, lineterminator='\n')
    writer.writeheader()
    for row in data:
        safe = {}
        for key in headers:
            value = row.get(key)
            if isinstance(value, str) and value.lstrip().startswith(('=', '+', '-', '@', '\t', '\r')):
                value = "'" + value
            safe[key] = '' if value is None else value
        writer.writerow(safe)
    return stream.getvalue()


def summary(report):
    t, prev = report['totals'], report['previous_totals']
    rows = ['# Закрытая аналитическая выгрузка AI Running Coach', '',
        f"Схема {report['schema_version']}. Снимок: {report['as_of']}. Все даты UTC.",
        f"Период [{report['period']['from']}, {report['period']['to_exclusive']}); "
        f"наблюдался до {report['period']['observed_to']}.",
        f"Неполный период: {report['period']['incomplete']}. "
        f"Исключения включены: {report['filters']['include_excluded']}; "
        f"аккаунтов с исключающим признаком на снимке: {report['filters']['excluded_accounts']}.", '',
        '## Итоги и предыдущий равный наблюдаемый период', '',
        f"Предыдущий: [{report['previous_period']['from']}, {report['previous_period']['observed_to']}). "
        'Для периода до начала сохранённых данных сравнение недоступно; отсутствие фактов не доказывает нулевую аудиторию.', '',
        '| Показатель | Период | Предыдущий |', '|---|---:|---:|']
    names = {'registrations': 'Новые аккаунты', 'meaningful_active_users': 'Содержательно активные, прокси',
        'payers': 'Плательщики по succeeded, без известных тестовых', 'successful_payments': 'Успешные платежи без известных тестовых',
        'gross_confirmed_kopecks': 'Подтверждённая валовая сумма RUB, копейки',
        'gross_unverified_kopecks': 'Отдельно неподтверждённая сумма RUB, копейки',
        'activity_saved': 'Сохранённые активности', 'plan_applied': 'Применения плана по новому журналу',
        'coach_message_sent': 'Настоящие сообщения пользователя'}
    for key, label in names.items():
        rows.append(f"| {label} | {t[key] if t[key] is not None else 'unavailable'} | {prev[key] if prev[key] is not None else 'unavailable'} |")
    rows += ['', '## Когортные знаменатели', '']
    for metric, numerator, denominator, pending in (
        ('Первая ценность за 168 часов', 'first_value_d7', 'activation_mature', 'activation_pending'),
        ('Первая известная оплата за 720 часов', 'first_paid_d30', 'payment_mature', 'payment_pending')):
        data = report['tables']['campaigns.csv']
        def total(key):
            values = [r.get(key) for r in data]
            return sum(values) if all(v is not None for v in values) else None
        n, d, p = total(numerator), total(denominator), total(pending)
        rows.append(f'- {metric}: {n}/{d}; ожидают наблюдения: {p}. '
                    'Доля отсутствует при нулевом или недоступном знаменателе.')
    rows += ['', '## Доступность и ограничения', '',
        '- Регистрации считаются по users.created_at, оплаты по paid_at обработки; уникальные за период считаются отдельно, не суммой дней.',
        '- Подтверждённые сейчас и подтверждения в этот день — разные показатели. Даты пробежки/плана не заменяют время действия.',
        '- Начало надёжного сбора каждого нового события указано в manifest. До него событие unavailable. Потери телеметрии — quality.csv.',
        '- Размеченные сессии — только браузеры с разрешённым хранением; не вся аудитория сайта. Аккаунты/сессии не строгая конверсия.',
        '- Legacy деньги и неизвестный test-флаг не объявляются подтверждённой выручкой. Известные тестовые оплаты исключены из реальных поступлений.',
        '- Расходы ИИ и ledger доступа относятся к P1/P2 и в P0 недоступны; Premium не равен оплаченной подписке.',
        '- Малые группы в share-режиме укрупняются до периода/всех кампаний; числовые ячейки малых групп скрываются. Архив всё равно закрытый.',
        '', '## Три вопроса для проверки', '',
        '1. Есть ли qa_001 только при включении явно исключённых аккаунтов и сохранён ли content после Google?',
        '2. Чем объясняются неподтверждённые платежи: неизвестное время, test-статус или недостающая проверка суммы?',
        '3. Достаточно ли зрелых и наблюдаемых регистраций для сравнения каналов, или окно ещё не закончилось?', '']
    return '\n'.join(rows)


def zip_bytes(report, app_version='unknown', synthetic=False):
    manifest = {k: v for k, v in report.items() if k != 'tables'}
    manifest.update(generated_at=datetime.now(timezone.utc).isoformat(), app_version=app_version,
        synthetic=synthetic, row_counts={k: len(v) for k, v in report['tables'].items()})
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, 'w', compression=zipfile.ZIP_DEFLATED) as z:
        z.writestr('manifest.json', json.dumps(manifest, ensure_ascii=False, indent=2))
        z.writestr('summary.md', summary(report))
        for name, headers in HEADERS.items():
            z.writestr(name, csv_text(headers, report['tables'][name]))
        z.writestr('dictionary.md', DICTIONARY)
    return stream.getvalue()


def directory(path):
    out = Path(path).expanduser().resolve()
    if any(part in {'public', 'frontend', 'frontend-v2-dist', 'www', 'html', 'web', 'static', 'webroot'} for part in out.parts):
        raise ValueError('Export directory must be outside webroot')
    out.mkdir(parents=True, exist_ok=True, mode=0o700)
    out.chmod(0o700)
    return out


@contextmanager
def lock(out):
    handle = (out / '.analytics.lock').open('a+b')
    try:
        if os.name == 'nt':
            import msvcrt
            if handle.tell() == 0:
                handle.write(b'0'); handle.flush()
            handle.seek(0)
            msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield
    finally:
        handle.close()


def write(report, path, retention_days=30, app_version='unknown', synthetic=False, locked=False):
    out = directory(path)
    if not 1 <= retention_days <= 3650:
        raise ValueError('Retention days must be 1..3650')
    def save():
        data = zip_bytes(report, app_version, synthetic)
        name = f'analytics-{uuid.uuid4().hex}.zip'
        fd, temporary = tempfile.mkstemp(prefix='.analytics-', dir=out)
        try:
            with os.fdopen(fd, 'wb') as stream:
                stream.write(data); stream.flush(); os.fsync(stream.fileno())
            target = out / name
            os.replace(temporary, target)
            target.chmod(0o600)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
        cutoff = datetime.now(timezone.utc).timestamp() - retention_days * 86400
        for old in out.iterdir():
            if ARCHIVE.fullmatch(old.name) and not old.is_symlink() and old.stat().st_mtime < cutoff:
                old.unlink()
        return target
    if locked:
        return save()
    with lock(out):
        return save()


DICTIONARY = '''# Словарь P0, схема 1.0.0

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
'''
