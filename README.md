# Кольца — Нагрузка · Ци · Осознанность

iPhone + Apple Watch приложение по спеке `docs/spec.md` и прототипу часов `design/prototype/Часы Кольца.dc.html`.

## Состав
| Папка | Что внутри |
|---|---|
| `Packages/RingsCore` | Формулы (нагрузка, Ци — см. `docs/qi-formula.md`, осознанность, достоверность), модели, WHOOP DTO, снапшот. `swift test` — 110 тестов |
| `Shared/RingsUI` | Дизайн-система прототипа: фосфорный экран, кольца с засечками, сегментные полосы, зоны, компликации |
| `Shared/AppShared` | HealthKit (чтение/запись), снапшот для виджетов через общую группу Keychain |
| `iOS`, `iOSWidgets` | Приложение iPhone (дашборд, детали, настройки, онбординг) и виджеты |
| `Watch`, `WatchWidgets` | 4 экрана часов + дыхательная сессия, компликации (экран 05) |
| `backend` | Vercel functions: WHOOP OAuth, токены (AES-256-GCM, Neon Postgres), сводка. `npm test` — 33 теста |

## Запуск на iPhone и Apple Watch
Одной командой (работает и с текущим Xcode 15.2 — сборка под SDK iOS 17.2/watchOS 10.2 запускается на iOS 27):
```
scripts/install-devices.sh             # собрать заново и установить
scripts/install-devices.sh --no-build  # установить готовую подписанную сборку из build/ (профиль действует до 12.11.2027)
```
Скрипт генерирует проект, подписывает ключом App Store Connect API (`~/Downloads/AuthKey_JMU83HTN5M.p8`, команда `HSY37G4FTP`) и ставит через `devicectl`.
iPhone ставится по USB-кабелю через `ideviceinstaller` (`brew install ideviceinstaller`): образ разработчика из Xcode 15.2 на iOS 27 не монтируется, а установке приложения он не нужен. Перед запуском: iPhone подключён кабелем и разблокирован; на часах включён Настройки → Конфиденциальность и безопасность → Режим разработчика.

Через Xcode (27+, когда macOS обновлена): `xcodegen generate` → `Tracker.xcodeproj` → схема **Tracker** → ваш iPhone → Run.
5. В приложении: онбординг → доступ к Здоровью → (опционально) WHOOP.
6. Для проверки дизайна: Настройки → Отладка → «Демо-данные прототипа» (только Debug-сборка) — iPhone и часы покажут ровно значения прототипа.
7. Скриншоты/симулятор (Debug): аргументы запуска `-RingsDemo` и `-RingsRoute strain|energy|mind|breath` (часы) / `strain|energy|mind|settings` (iPhone).

## Тесты

```bash
scripts/e2e.sh            # Mac: логика (RingsCore), UI часов и UI iPhone в симуляторах
scripts/e2e-device.sh     # подключённый iPhone: настоящие Здоровье, звук, фон
```

- **Логика** — `Packages/RingsCore` (`swift test`): программа, прогресс, склейка дублей, проверки записи в Здоровье.
- **UI в симуляторах** — `UITests/`, `WatchUITests/` (XCUITest). Приложение запускается с `-RingsUITest`: отдельный журнал
  и настройки, без Здоровья, WHOOP, часов и системных запросов (`Shared/AppShared/TestHooks.swift`).
- **На iPhone** — Xcode 15.2 не подключается к iOS 27, поэтому сценарии встроены в Debug-сборку
  (`iOS/E2E/E2ERunner.swift`). Скрипт кладёт конфигурацию в `Documents/e2e/run.json` по USB и забирает отчёт и
  скриншоты в `build/e2e-device`. Приложение нужно открыть на телефоне дважды; во второй раз — сразу заблокировать
  экран (проверка гонга в фоне). Тесты работают с копией журнала, а свои записи в Здоровье удаляют.
- Автотестами не покрыть: импорт записей приложением WHOOP, слышимость гонга, настоящий пульс с Apple Watch.

## Сервер
- Прод: https://rings-tracker.vercel.app (`/api/health`, `/privacy`).
- Переменные Vercel: `DATABASE_URL`, `TOKEN_ENC_KEY`, `APP_CALLBACK_URL`, `WHOOP_REDIRECT_URI`, `WHOOP_CLIENT_ID`, `WHOOP_CLIENT_SECRET` — заданы. Приложение WHOOP — «dao-tracker» в https://developer-dashboard.whoop.com (Sandbox, до 10 пользователей; redirect `https://rings-tracker.vercel.app/api/v1/whoop/callback`, privacy `https://rings-tracker.vercel.app/privacy`).
- Схема БД: `backend/db/schema.sql` (уже применена в Neon-проекте `rings-tracker`).

## Решения, отличающиеся от буквы спеки
- WHOOP Strain → кольцо: `strain × 5` (13,6 → 68, как в прототипе); в спеке ошибочно «0–10 ×10» — шкала WHOOP 0–21.
- Цикл WHOOP относится к дню, на который приходится `начало + 6 ч` (цикл стартует с засыпания).
- Параллельное обновление токена защищено коротким «лизом» в строке БД (аналог advisory lock для HTTP-драйвера Neon).
- Данные для виджетов/компликаций передаются через общую группу Keychain, а не App Group: App Group нельзя зарегистрировать через App Store Connect API, а Keychain-группа команды не требует регистрации.
- Иконки — отдельные PNG + `CFBundleIcons` (`iOS/Icons`, `Watch/Icons`, мастер `design/icon/AppIcon-1024.png`): actool из Xcode 15.2 не работает на macOS 26. С Xcode 27 можно вернуть asset catalog.
- Экран «05 Циферблат» — компликации (свои циферблаты в watchOS запрещены). Системное время в шапке часов рисует watchOS.
