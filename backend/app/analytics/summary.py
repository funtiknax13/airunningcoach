from decimal import Decimal


def rubles(value):
    if value is None: return 'Нет данных'
    return f'{Decimal(value) / 100:,.2f}'.replace(',', ' ').replace('.', ',') + ' ₽'


def summary(report):
    def shown(value):
        return 'недоступно' if value is None else str(value)
    t, prev = report['totals'], report['previous_totals']
    period = report['period']
    rows = ['# Закрытая аналитическая выгрузка AI Running Coach', '',
        f"Схема {report['schema_version']}. Снимок: {report['as_of']}. Все даты UTC.",
        f"Режим: {period['mode']}. Запрошен [{period['from']}, {period['to_exclusive']}); "
        f"наблюдался до {period['observed_to']}. Календарных дней: {period['calendar_days']}, строк daily: {period['daily_rows']}.",
        f"Неполный период: {period['incomplete']}. Включены исключённые: {report['filters']['include_excluded']}; "
        f"аккаунтов с исключающим признаком на снимке: {report['filters']['excluded_accounts']}.", '',
        '## Итоги и сравнение', '',
        f"Предыдущий равный наблюдаемый период: [{report['previous_period']['from']}, {report['previous_period']['observed_to']}).",
        'При отсутствии старых датированных данных сравнение недоступно, а не равно нулю.', '',
        '| Показатель | Период | Предыдущий |', '|---|---:|---:|']
    labels = {'registrations': 'Новые аккаунты', 'meaningful_active_users': 'Содержательно активные, наблюдаемый прокси',
        'payers': 'Плательщики по succeeded, без известных тестовых', 'successful_payments': 'Успешные платежи без известных тестовых',
        'gross_confirmed_kopecks': 'Подтверждённая валовая сумма RUB', 'gross_unverified_kopecks': 'Отдельно неподтверждённая сумма RUB',
        'activity_saved': 'Наблюдаемые сохранения активностей', 'plan_applied': 'Применения плана по новому журналу',
        'coach_message_sent': 'Настоящие сообщения пользователя'}
    for key, label in labels.items():
        def display(value):
            if value is None: return 'Нет данных / недоступно'
            return rubles(value) if key.endswith('_kopecks') else str(value)
        rows.append(f'| {label} | {display(t[key])} | {display(prev[key])} |')
    rows += ['', '## Когортные показатели и доступность', '']
    for title, metric, numerator in (
        ('Первая ценность за 168 часов', 'first_value_d7', 'first_value_d7'),
        ('Первая известная оплата за 720 часов', 'first_paid_d30', 'first_paid_d30')):
        status = report['metric_data_status'][metric]
        values = [r[numerator] for r in report['tables']['campaigns.csv']]
        n = sum(values) if all(v is not None for v in values) else None
        d, pending = status['mature_users'], status['pending_users']
        unavailable = status.get('historically_unavailable_users', status.get('unknown_payment_time_users'))
        if status['cohort_users'] is None or n is None or d is None:
            value = 'Данные скрыты или недоступны; числитель и знаменатель не раскрываются.'
        elif status['cohort_users'] == 0:
            value = 'В выбранной когорте нет регистраций. Доля не рассчитывается.'
        elif d == 0:
            value = 'Нет зрелого наблюдаемого знаменателя; доля не рассчитывается.'
        else:
            value = f'{n} из {d} зрелых наблюдаемых пользователей ({100 * n / d:.2f}%).'
            if n == 0: value += ' Ноль — наблюдаемый результат для этого знаменателя.'
        rows.append(f'- **{title}**: {value} Недостаточный срок наблюдения: {shown(pending)}; '
                    f"{'исторически недоступные события' if metric == 'first_value_d7' else 'пользователи с неизвестным временем успешной оплаты'}: {shown(unavailable)}.")
    rows += ['', '## Вовлечённость и ограничения истории', '']
    for row in report['tables']['engagement.csv']:
        if row['scope'] != 'selected_period': continue
        concentration = ('нет наблюдаемых действий, доля не рассчитывается' if row['total_action_count'] == 0
            else 'данные скрыты' if row['top_action_share'] is None
            else f"{100 * row['top_action_share']:.2f}% (действий {row['top_action_count']} из {row['total_action_count']})")
        rows.append(f"- Сегмент {row['segment']}: активны {shown(row['active_users'])} из {shown(row['users_total'])}; "
            f"среднее число активных дней {shown(row['mean_active_days'])}, медиана {shown(row['median_active_days'])}. "
            f"Недоступны точные даты активности у {shown(row['days_unavailable_users'])}, "
            f"число активностей у {shown(row['activities_unavailable_users'])}, число сообщений у {shown(row['messages_unavailable_users'])}. "
            f"Доля действий top-10%: {concentration}.")
    rows += ['',
        '- Ноль в распределении означает отсутствие наблюдаемого действия, а не доказанное отсутствие использования продукта.',
        '- Используются сохранения, настоящие сообщения и новые применения плана. Автосообщения, polling и чтение страниц не считаются активностью.',
        '- Доменный факт и запись журнала не удваиваются. Удалённая до P0 история и старые применения планов не восстанавливаются.',
        '- Интервалы в inactivity.csv — календарные дни UTC относительно as_of; этот снимок независим от выбранного периода.',
        '- ever_paid/never_paid определяются на снимок, не на дату действия. Неизвестный test в старых платежах не угадывается.',
        '- Машиночитаемые деньги остаются в копейках. Подтверждённые деньги не смешиваются с legacy, возвраты/комиссии не учтены.',
        '- Метрика активности — наблюдаемый нижний предел. Количество аккаунтов не делится на анонимные сессии как строгая конверсия.',
        '- Начало сбора и ограничения есть в manifest/quality. Потери телеметрии не всегда полностью измеримы.',
        '- P1/P2, расходы AI и ledger доступа не реализованы этим обновлением.', '',
        '## Диагностика UTM', '',
        'Агрегатные проверки пути регистрации и действий: utm_diagnostics в manifest; значения каналов — campaigns.csv и traffic.csv. '
        'Отсутствие сессии/согласия и исторически неизвестный способ регистрации не объявляются direct.', '',
        '## Три вопроса для проверки', '',
        '1. Совпадает ли явно показанный диапазон с period/row_counts и датами daily.csv?',
        '2. Сохранилась ли qa_001 через email/Google и действия; скрыта ли QA-когорта обычным фильтром?',
        '3. Не объясняются ли нулевые доли отсутствием данных, незрелой когортой или исторически недоступным событием?', '']
    rows += ['', '## Контекстные опросы', '',
        'Когорта приглашений по дате выдачи; ответы и исходы — по дате завершения. '
        'Сами опросы не считаются содержательной активностью, подарки не входят в выручку.']
    for r in report['tables'].get('surveys.csv', []):
        conversion = 'доля не рассчитывается: нет наблюдаемых показов или данные скрыты' if r['completion_ratio'] is None else f"{100*r['completion_ratio']:.2f}%"
        rows.append(f"- {r['campaign_code']}: приглашены {shown(r['invited_users'])}, увидели {shown(r['shown_users'])}, "
            f"ответили {shown(r['completed_users'])}; конверсия {conversion}; подарочных дней {shown(r['premium_days_granted'])}.")
    rows += ['Исходы D7/D14 рассчитаны только для зрелых окон; pending — недостаточный срок наблюдения. '
        'Покупка после награды не доказывает её причинное влияние. Комментарии отсутствуют в архиве.', '']
    return '\n'.join(rows)
