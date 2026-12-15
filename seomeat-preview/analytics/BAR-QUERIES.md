# БАР: запросы и анализы

Сводка всех BAR-анализов по проекту 3set.tech. Отчёт БАР — единственное SEO-ТЗ
(editorial intent `bar-only-seo-source`): дельты трактуются как знаковые
ориентиры, а не квоты точных вхождений.

## Запросы

| # | Запрос | Дата анализа | Леммы | N-граммы | Документы | Страница | Run Pack |
|---|---|---|---|---|---|---|---|
| 1 | купить впн | 2026-12-11 | 153 | 217 | 3 | лендинг 3set.tech | `pilot-bar-optimize/.../bar-optimize-3set` |
| 2 | впн для ютуба | 2026-12-11 | 123 | 3 | 7 | «VPN для YouTube» | `pilot-youtube-article/.../youtube-article` |
| 3 | впн не работает | 2026-12-13 | 246 | 113 | 15 | «VPN не работает: диагностика» | `pilot-diagnostics-article/.../diagnostics-article` |
| 4 | впн на айфон | 2026-12-13 | 268 | 46 | 11 | «VPN на iPhone» | `pilot-iphone-article/.../iphone-article` |
| 5 | впн на андроид | 2026-12-13 | 243 | 97 | 10 | «VPN на Android» | `pilot-android-article/.../android-article` |

Все пять Run Pack завершены как `publication_ready_with_limits`.

## Файлы анализов

BAR-анализы лежат в `~/Documents/vpn-semantics/`:

| Запрос | BAR JSON | Task-report XLSX | Поиск конкурентов |
|---|---|---|---|
| купить впн | `bar-kupit-vpn.json` | `task-report-kupit-vpn.xlsx` | — |
| впн для ютуба | `bar-vpn-dlya-youtube.json` | `task-report-vpn-dlya-youtube.xlsx` | — |
| впн не работает | `bar-vpn-ne-rabotaet.json` | `task-report-vpn-ne-rabotaet.xlsx` | `search-vpn-ne-rabotaet.json` |
| впн на айфон | `bar-vpn-na-iphone.json` | `task-report-vpn-na-iphone.xlsx` | `search-vpn-na-iphone.json` |
| впн на андроид | `bar-vpn-na-android.json` | `task-report-vpn-na-android.xlsx` | `search-vpn-na-android.json` |

Копии task-report XLSX и базовой таблицы запросов `queries-with-intent.xlsx`
лежат рядом с этим файлом в `seomeat-preview/analytics/`. Крупные BAR JSON
(до 9 МБ) остаются только в `~/Documents/vpn-semantics/` и не коммитятся.

## Готовые страницы

- `seomeat-preview/3set-tech-landing.html` — лендинг.
- `seomeat-preview/3set-tech-youtube-article.html` — статья «VPN для YouTube».
- `seomeat-preview/3set-tech-vpn-not-working-article.html` — диагностика «VPN не работает».
- `seomeat-preview/3set-tech-iphone-article.html` — «VPN на iPhone».
- `seomeat-preview/3set-tech-android-article.html` — «VPN на Android».
