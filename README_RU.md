# TextProcessing 1.5.0

Базовые операции с текстами и извлечение текста из документов.
Подключение: `import TextProcessing`.

## Структура

```
src/TextProcessing.nim        фасад: весь публичный API
src/textprocessing/
  types                       исключения, общие константы и типы
  runes                       символы UTF-8, свёртка регистра, усечение
  typography, entities        пробелы, кавычки, HTML/XML-сущности
  charsets, cleaning          кодировки, очистка извлечённого текста
  segmentation                слова, предложения, абзацы, фрагменты
  analysis, search, hashing   статистика, подсветка, дубликаты
  files, filetype, ole        файлы, определение формата, контейнер OLE2
  reading, batch              readText/loadBook, обход каталогов
  readers/                    common, html, epub, docx, odf, ooxml,
                              doc, xls, ppt, rtf, fb2, external, pdflayout
tests/                        регрессионные тесты и проверка примеров
```

Зависимости идут в одну сторону, циклов нет. Модуль можно подключить отдельно
(`import textprocessing/runes`), но тогда видны и некоторые служебные имена,
которые фасад скрывает.

## Дополнительные части документов

```nim
let text = readText("отчёт.docx", extras = {exHeaders, exComments, exCharts})
```

| Часть       | Форматы                    |
|-------------|----------------------------|
| exHeaders   | DOC, DOCX, ODT, RTF        |
| exComments  | DOC, DOCX, ODT, RTF, XLSX, PPTX |
| exCharts    | DOCX, ODT, XLSX, PPTX      |

## Ограничения

- Зашифрованные файлы не расшифровываются: `UnsupportedFormatError`
  (PDF с паролем — `TextError`).
- Word 2, PowerPoint 4, Excel 4 и старше не читаются.
- Диаграммы в DOC, XLS, PPT не извлекаются.
- Номера списков в ODT не восстанавливаются.
- Объединённые ячейки в DOC и RTF считаются одной колонкой.
- Распакованный размер записей ZIP не ограничен.

## Тесты

```
nimble test
```
