def question(code, title, choices):
    return {'code': code, 'title': title, 'choices': [{'code': k, 'label': v} for k, v in choices]}


CAMPAIGNS = {
    'returning_user_v1': {'version': 1, 'priority': 1, 'days': 3, 'name': 'Возвращение',
        'setting': 'SURVEYS_RETURNING_USER_ENABLED', 'min_gap_days': 14,
        'questions': [question('break_reason', 'Что повлияло на перерыв в использовании приложения?', [
            ('training_break','Сделал перерыв в тренировках'), ('season_end','Закончился беговой сезон'),
            ('goal_reached','Достиг цели, к которой готовился'), ('forgot','Забыл о приложении'),
            ('plan_quality','Не подошёл тренировочный план'), ('inconvenient','Стало неудобно пользоваться'),
            ('another_service','Перешёл на другой сервис'), ('price','Не подошла стоимость подписки'),
            ('no_break','Продолжаю пользоваться, просто реже'), ('other','Другое')])]},
    'active_free_v1': {'version': 1, 'priority': 2, 'days': 3, 'name': 'Активный бесплатный пользователь',
        'setting': 'SURVEYS_ACTIVE_FREE_ENABLED', 'min_age_days': 4, 'min_active_days': 4, 'recent_days': 7,
        'questions': [question('purchase_barrier', 'Что пока мешает тебе оформить Premium?', [
            ('free_enough','Мне хватает бесплатной версии'), ('unclear_value','Не совсем понимаю преимущества Premium'),
            ('too_expensive','Для меня это дорого'), ('missing_features','Не хватает нужных мне функций'),
            ('recommendation_quality','Не уверен в качестве рекомендаций'), ('still_exploring','Пока присматриваюсь'), ('other','Другое')]),
        question('missing_feature','Чего тебе больше всего не хватает в приложении?', [
            ('watch_sync','Автоматической синхронизации со спортивными часами'), ('flexible_plan','Более гибкой корректировки тренировочного плана'),
            ('progress_analytics','Более подробной аналитики прогресса'), ('personalization','Более персонализированных рекомендаций'),
            ('mobile_app','Мобильного приложения'), ('convenience','Более удобного интерфейса'),
            ('nothing','Меня всё устраивает'), ('other','Другое')])]},
    'activation_barrier_v1': {'version': 1, 'priority': 3, 'days': 2, 'name': 'Первое знакомство',
        'setting': 'SURVEYS_ACTIVATION_BARRIER_ENABLED', 'min_age_days': 1, 'max_age_days': 14,
        'questions': [question('activation_barrier','Получилось разобраться с приложением?', [
            ('exploring','Да, пока просто изучаю возможности'), ('unclear_start','Не понимаю, с чего начать'),
            ('import_problem','Не получается загрузить тренировку'), ('plan_problem','Не получается составить подходящий план'),
            ('expected_other','Ожидал другой функциональности'), ('not_training','Пока не начал тренироваться'),
            ('interface_problem','Мне неудобно пользоваться приложением'), ('other','Другое')])]}
}
INVITATION_DAYS = 7
FREQUENCY_DAYS = 21
SNOOZE_DAYS = 3
COMMENT_RETENTION_DAYS = 90
CHECKOUT_DAYS = 7  # Matches the existing reconciliation window; old pending isn't proof of active checkout.


def public(code, basis=None):
    from copy import deepcopy
    c = CAMPAIGNS[code]
    result = {'campaign_code': code, 'campaign_version': c['version'], 'name': c['name'],
        'reward_days': c['days'], 'questions': deepcopy(c['questions'])}
    if basis == 'activity_gap_proxy':
        result['questions'][0]['title'] = 'Что сейчас влияет на то, как часто ты пользуешься приложением?'
    return result


def admin_details(code):
    c=CAMPAIGNS[code]
    shared=['Подтверждённый аккаунт и завершённое знакомство с приложением.',
        'Администраторы и отмеченные тестовые аккаунты исключены.',
        f'Нет незавершённой оплаты за последние {CHECKOUT_DAYS} дней и текущей генерации плана.',
        'Пользователь не завершал и окончательно не отклонял эту кампанию.']
    if code=='active_free_v1':
        description='Узнать, чего не хватает для перехода на Premium.'
        conditions=[f'С регистрации прошло не менее {c["min_age_days"]} суток.',
            f'Есть содержательные действия в {c["min_active_days"]} разных днях и хотя бы одно за последние {c["recent_days"]} суток.',
            'Нет успешных реальных оплат в истории и действующего Premium.']
    elif code=='activation_barrier_v1':
        description='Найти трудности первых дней в приложении.'
        conditions=[f'Возраст аккаунта — от {c["min_age_days"]*24} часов до {c["max_age_days"]} дней.',
            'Пользователь самостоятельно открыл приложение после первых суток.',
            'Нет сохранённых активностей, плана и зафиксированного применения плана.',
            'История необходимых событий надёжно собирается с момента регистрации.',
            'Нет успешных реальных оплат и обычного платного Premium. Действующий подтверждённый trial допустим: бонус добавится к его окончанию.']
    else:
        description='Понять причины перерыва у вернувшихся пользователей.'
        conditions=[f'Между самостоятельными открытиями приложения прошло не менее {c["min_gap_days"]} суток.',
            'До перерыва была содержательная активность; сейчас нет действующего Premium.',
            'Бывшие покупатели и никогда не платившие могут участвовать.',
            f'Если история посещений неизвестна, допускается приближение: {c["min_gap_days"]} суток без содержательной активности. Вопрос тогда формулируется нейтрально.']
    return {'description':description,'priority':c['priority'],'conditions':conditions,'shared_conditions':shared,
        'participation_rules':[f'Приглашение действует {INVITATION_DAYS} дней; одно новое приглашение за {FREQUENCY_DAYS} день.',
            f'«Позже» откладывает показ на {SNOOZE_DAYS} дня. Повторный показ возможен один раз; второе откладывание закрывает приглашение.',
            'Награда не зависит от ответа. Комментарий необязателен, до 500 символов.',
            'Отключение кампании прекращает новые приглашения. Действительные приглашения сохраняют обещанную награду.']}
