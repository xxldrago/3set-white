# Отчёт по SEO-ТЗ

Это измерения итогового файла и суждения независимого ревьюера. Совпадение слов само по себе не доказывает смысловую реализацию.

SHA-256 текста: `6efae4ad7d78c588d96660b0b68d0974544a719b5d9c5e68eedce0f90fbfe430`.

Единицы исходника: source_item_count=0, classified_item_count=0, coverage_complete=True.
source_item_count включает семантические и контекстные элементы; context_item_count не задаёт обязанность вставлять их в текст.

coverage_complete относится к классификации исходных ID, а не к реализации всех строк в статье. Ниже измеряются только выбранные фразы и авторские реализации; исключения приведены отдельно.

| Зона | Элементов | Машинных совпадений | Остатков закрыто по смыслу | Пропущено | Не проверено |
| --- | ---: | ---: | ---: | ---: | ---: |
| BODY | 34 | 32 | 2 | 0 | 0 |

## Учёт всех исходных зон

| Исходная зона | Элементов | Принято | Исключено | Неопределённо | Не классифицировано |
| --- | ---: | ---: | ---: | ---: | ---: |
Детализация исходных решений отсутствует в этом ранее созданном брифе; агрегаты не заменяют её.

Рекомендованные частоты не превращены в обязательную плотность. Обязательные количества и их фактические значения, метод сопоставления каждой фразы и точные ID доступны в [машинной таблице](seo-coverage.json).

Потерянных защит: 0. Проверка суждений по текущему тексту: да. Ошибок формата суждений: 0.

## Остатки и решения

- c01-allowlist-definition — covered_by_meaning: Wi-Fi обычно не ограничен [BODY]. «Wi-Fi от проводного провайдера обычно работает без ограничений, хотя у небольших провайдеров, зависящих от мобильной инфраструктуры, бывают исключения»; «Wi-Fi, разданный с телефона, ограничению подвержен: трафик идёт через ту же мобильную сеть».
- c08-regional-temporal-bound — covered_by_meaning: не прогнозируем [BODY]. «Прогноза здесь нет: известных сроков просто нет».

## Метод

Visible publication units; metadata, body and UI zones are distinct. Morphological matching stays within each unit. URLs, scripts, styles and service reports do not add article coverage.
A lexical match is not proof of meaning or truth. Residual judgments are copied from the independent current-content review. Missing or ambiguous judgments remain unverified. Source deltas are advisory unless numeric_required was explicitly accepted.
