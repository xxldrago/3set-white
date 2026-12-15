# Локальные UAT-тесты Android, iOS и macOS

Скрипт `mobile/tool/run_uat_local.sh` поднимает на этой машине:

- локальный бэкенд Next.js на `http://127.0.0.1:3200`;
- мок Telegram Bot API на `127.0.0.1:3199` (`mobile/tool/telegram_stub.mjs`);
- на Android — реверс порта `3200` через `adb reverse`;
- на iOS-симуляторе и в приложении macOS — без `adb reverse`, приложение ходит на `http://localhost:3200`.

Секреты берутся из окружения или `.env.local`. Скрипт их не печатает. Для бота и Platega подставляются фиктивные значения, а все вызовы Telegram идут в мок.

## Что нужно заранее

1. Android: эмулятор запущен и виден в `adb devices` (по умолчанию `emulator-5554`). iOS: симулятор загружен (`xcrun simctl boot ...`), устройство ищется автоматически или задаётся через `DEVICE` (UDID или имя). macOS: нужен Xcode и собранный desktop-таргет (собирается при первом запуске).
2. В локальной базе из `DATABASE_URL` применены миграции: `npx prisma migrate deploy`.
3. Собран бэкенд: `npm run build` (или есть свежая `.next`).
4. В `.env.local` есть `DATABASE_URL`, `SESSION_SECRET`, `ARTEMIDA_API_KEY` и остальные обязательные переменные. Для `uat4` и `tun0` нужен рабочий `ARTEMIDA_API_KEY`.
5. Для `uat19`: `UAT_EMAIL` и `UAT_PASSWORD` от аккаунта с активным ключом в локальной базе. Вместо них можно передать `UAT_TOKEN` — тогда логин и эти переменные не нужны.
6. Для `tun0`: `UAT_EMAIL` и `UAT_PASSWORD` от аккаунта с активным ключом в локальной базе.

## Запуск

```bash
cd /Users/alekseimikhalkin/Documents/bot-artemida
UAT_EMAIL='...' UAT_PASSWORD='...' mobile/tool/run_uat_local.sh uat4 uat19 tun0
```

Все четыре теста:

```bash
UAT_EMAIL='...' UAT_PASSWORD='...' mobile/tool/run_uat_local.sh
```

Только `uat3` и `uat4` (UAT-аккаунт не нужен, но нужен активный ключ, см. ниже):

```bash
mobile/tool/run_uat_local.sh uat3 uat4
```

iOS-симулятор — отдельный скрипт `mobile/tool/uat_ios_test.sh` (тесты `uat2`, `uat2b`, `uat3`, `uat4`):

```bash
mobile/tool/uat_ios_test.sh
DEVICE='iPhone 17 Pro' mobile/tool/uat_ios_test.sh uat2 uat2b uat3 uat4
```

По умолчанию запускаются `uat2`, `uat2b`, `uat3`, `uat4`. Тесты `uat19` и `tun0` на iOS не запускаются. Скрипт вызывает `run_uat_local.sh` с `PLATFORM=ios`.

macOS — отдельный скрипт `mobile/tool/uat_macos_test.sh` (тесты `uat2`, `uat2b`, `uat3`, `uat4`):

```bash
mobile/tool/uat_macos_test.sh
mobile/tool/uat_macos_test.sh uat2 uat2b uat3 uat4
```

Скрипт вызывает `run_uat_local.sh` с `PLATFORM=macos`. Тесты `uat19` и `tun0` на macOS не запускаются: у приложения macOS нет VPN-туннеля.

Параметры Android: `DEVICE=emulator-5554`, `UAT_PORT=3200`, `STUB_PORT=3199`, `LOG_DIR=/tmp/uat-local-logs`. Параметры iOS: `DEVICE` (UDID или имя; по умолчанию первый загруженный симулятор), те же `UAT_PORT`, `STUB_PORT`, `LOG_DIR`. Параметры macOS: `UAT_PORT`, `STUB_PORT`, `LOG_DIR`.

В конце скрипт печатает `Passed` и `Failed` по каждому тесту. Логи лежат в `/tmp/uat-local-logs`, их можно удалить после проверки.

## Что требует UAT-данных

- **uat3** (`uat3_restore_local_test.dart`): сначала запускает `uat2b_login_local_test.dart` с `--no-uninstall`, чтобы токены остались в secure storage. Тест ждёт текст `Простой VPN`, а он есть только при активном ключе. Значит, у пользователя `uat18-local@example.com` в локальной базе должен быть активный ключ.
- **uat4** (`uat4_telegram_local_test.dart`): вход через Telegram идёт через локальный вебхук бота (`WEBHOOK_SECRET=uat18-local-secret`) и мок Telegram. После входа тест ждёт `Простой VPN`. Нужен активный ключ у пользователя с Telegram id `900000001`.
- **uat19** (`uat19_libbox_rtt_test.dart`): нужны `UAT_EMAIL`/`UAT_PASSWORD` (или `UAT_TOKEN`) и активный ключ. Тест вызывает `GET /api/mobile/servers` и делает реальный URLTest через `libboxshim.so`, поэтому нужен рабочий `ARTEMIDA_API_KEY` и сеть до серверов.
- **tun0** (`tun0_e2e_test.dart`): запускается через `mobile/tool/run_tun0_e2e.sh`. Нужны `UAT_EMAIL`/`UAT_PASSWORD`, активный ключ, рабочий `ARTEMIDA_API_KEY` и реальный VPN-туннель на эмуляторе. Скрипт дополнительно проверяет счётчики `tun0` через `adb`.

## Если тест упал

- Смотрите `$LOG_DIR/next.log` и `$LOG_DIR/telegram-stub.log`.
- Если нет активного ключа: тест дойдёт до главного экрана, но не найдёт `Простой VPN`. Это не ошибка сборки, а нехватка UAT-данных.
- Если упал `GET /api/mobile/servers` или вход: проверьте `DATABASE_URL`, `ARTEMIDA_API_KEY` и что аккаунт `UAT_EMAIL` существует в локальной базе.
