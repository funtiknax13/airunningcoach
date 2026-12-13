# Нативный Google-вход

Android использует Google Sign-In SDK → ID-токен → `POST /api/auth/google/mobile`.
Сервер проверяет подпись, срок, issuer, audience и подтверждение email через
официальный `google-auth`, затем выдаёт обычный JWT приложения. Планы и история
принадлежат прежнему user ID. Секрет Google в APK не передаётся.
Веб-вход через `/api/auth/google` продолжает работать по прежнему сценарию.

## Android: обязательная настройка Google Cloud

1. Откройте [Google Cloud Console](https://console.cloud.google.com/auth/clients)
   и выберите **тот же проект**, где создан OAuth Web-клиент сайта, указанный
   на сервере в `GOOGLE_CLIENT_ID`. Не заменяйте существующий Web-клиент.
2. Создайте дополнительный OAuth client с типом **Android**:
   - Package name: `com.airunningcoach.airunningcoach_mobile`
   - SHA-1 текущего APK:
     `4F:39:D1:96:60:8A:EE:F5:8F:E2:C7:C6:31:A9:F5:98:19:38:BF:5B`
3. Сохраните. Если consent screen находится в режиме Testing, добавьте нужные
   Google-аккаунты в Test users (Audience). Дайте настройкам время примениться.
4. Разверните обновлённый backend с зависимостями из `backend/requirements.txt`
   и установите новый APK. На сервере должны сохраниться существующие
   `GOOGLE_CLIENT_ID` и `GOOGLE_CLIENT_SECRET` для веб-входа.
5. Проверьте вход Google, совпадение аккаунта и плана с сайтом, выход,
   повторный вход и отмену выбора аккаунта.

Android client ID вводить в Dart не требуется: сервер отдаёт публичный
**Web client ID** через `GET /api/auth/google/mobile/config` как `serverClientId`.
Firebase и `google-services.json` для этого сценария не нужны.

Указанный SHA-1 проверен по подписи APK, собранного на текущем компьютере.
Сейчас release-конфигурация использует debug-ключ. Для другого компьютера,
production keystore или Google Play App Signing зарегистрируйте соответствующий
package + SHA-1 отдельно в том же Google Cloud проекте. Одна лишь смена имени
файла APK подпись не меняет. Не заменяйте ключ установленного приложения без
плана миграции: Android не обновит приложение с другой подписью поверх старого.

## iOS / macOS

Нужен отдельный OAuth-клиент типа iOS для bundle ID сборки
(`com.airunningcoach.airunningcoachMobile` для iOS в текущем runner).
Выполните из `mobile/`, подставив **публичный** iOS client ID:

```shell
python scripts/configure_google_ios.py YOUR_IOS_CLIENT_ID.apps.googleusercontent.com
```

Скрипт добавляет URL scheme и `GIDClientID` в Apple Info.plist и публичный
client ID в Dart. Не передавайте client secret. При необходимости сервер может
принимать этот дополнительный audience через `GOOGLE_IOS_CLIENT_ID`; основной
`GOOGLE_CLIENT_ID` остаётся Web-клиентом для `serverClientId`.
Сборка и проверка Apple-платформ требуют Mac/Xcode и устройства.

## Привязка и ошибки

- Уже связанный Google sub открывает прежний аккаунт, независимо от изменения
  email в Google. Новая пробная подписка при повторном входе не выдаётся.
- Gmail и подтверждённый Google Workspace могут привязаться к существующему
  аккаунту с тем же email. Для стороннего email сначала нужен вход по паролю,
  затем «Профиль → Google-аккаунт → Привязать Google».
- Привязка требует действующей сессии, совпадения email и отсутствия другой
  привязки. Чужой Google-аккаунт не может заменить существующий.
- Неверный Google-токен при привязке возвращает 400 и сохраняет действующую
  сессию приложения. Неверный токен входа возвращает 401.
- Старый backend без новых маршрутов показывает понятное сообщение об обновлении.
- На Windows/Linux и в Flutter Web нативная кнопка скрыта; сайт использует свой
  существующий OAuth. На Android неверные SHA/package/project иногда выглядят
  как отмена выбора аккаунта — сначала проверьте настройки в Cloud.

Автотесты не обращаются к Google и не создают пользователей в production.
Backend проверяется в том числе реальными временными RSA-подписями.
Живой вход требует настройки Cloud и проверки на устройстве.

Документация: [проверка ID-токенов на сервере](https://developers.google.com/identity/sign-in/android/backend-auth),
[Android SDK для Flutter](https://pub.dev/packages/google_sign_in_android),
[iOS SDK для Flutter](https://pub.dev/packages/google_sign_in_ios).
