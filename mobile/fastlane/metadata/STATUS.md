# Store metadata status — NOT part of any uploadable description body

These files are a **sidecar for the owner**, not store copy. The `.txt`
description bodies under `android/en-US/` and `ios/en-US/` now contain only the
product description; all draft/governance prose was moved here (23-REVIEW IN-03
and 23-UI-REVIEW Pillar 1). Current lanes skip metadata upload; flipping
`skip_upload_metadata` still requires owner sign-off. No submission, approval,
locale or field-length verification is claimed here.

## `android/en-US/full_description.txt`

DRAFT — CHERNOVIK, requires owner/store sign-off. BLOCKED.
Полное описание для Play Internal. Текст на русском по зафиксированному RU-only голосу продукта; папка en-US — соглашение fastlane по именам локалей, финальную локаль и длину поля проверяет владелец перед отправкой. Это черновик исходного метаданного: никаких скриншотов, рейтингов, чисел загрузок, дат релиза, ссылок на готовую страницу магазина или подтверждений модерации здесь нет.

## `android/en-US/short_description.txt`

DRAFT — CHERNOVIK, requires owner/store sign-off. BLOCKED.
Короткое описание для Play Internal; текст на русском по зафиксированному RU-only голосу продукта. Папка en-US — соглашение fastlane по именам локалей, финальную локаль подтверждает владелец перед отправкой. Никаких скриншотов, оценок, чисел загрузок и одобрений здесь нет.

## `ios/en-US/description.txt`

DRAFT — CHERNOVIK, requires owner/store sign-off. BLOCKED.
Описание для App Store Connect. Текст на русском по зафиксированному RU-only голосу продукта; папка en-US — соглашение fastlane по именам локалей, финальную локаль и длину поля проверяет владелец перед отправкой. Это черновик исходного метаданного: никаких скриншотов, оценок, чисел загрузок, дат релиза или подтверждений модерации здесь нет. Выпуск iOS-сборки дополнительно заблокирован до одобрения Apple entitlement packet-tunnel-provider (Phase 20 D-07).

## Owner gate (still BLOCKED)

- Confirm final locale/folder naming and the RU-only voice before any upload.
- Confirm Play short-description (≤80 chars) and full-description (≤4000 chars)
  limits, and App Store description limits, before any upload.
- No store submission, metadata upload, entitlement approval or moderation
  result is asserted by this repository.
