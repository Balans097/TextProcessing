# Руководство

## Какую функцию выбрать

| Задача | Функция | При ошибке |
|---|---|---|
| Получить текст | `readText` | бросает `TextError` |
| Получить текст без исключений | `tryReadText` | `false` и сообщение |
| Всё для индексатора | `loadBook` | `false` и сообщение |
| Только название и авторы | `readBookMeta` | название из имени файла |
| Только формат | `getFileType` | `"unknown"` |

## Обход каталога

```nim
import std/os
import TextProcessing

var
  book: BookInfo
  err: string
  index = newSimHashIndex(3)
  paths: seq[string]

for path in walkBookFiles(paramStr(1)):
  if not loadBook(path, book, err, maxFileBytes = 200 * 1024 * 1024):
    echo "пропуск: ", path, ": ", err
    continue
  for id in findNear(index, book.simHash):
    echo "похоже: ", path, " ~ ", paths[id]
  addHash(index, len(paths), book.simHash)
  add(paths, path)
```

## Потоки

Чтение и анализ можно вызывать из потоков (`--threads:on`). Общий изменяемый объект
(`SimHashIndex`, `WordFreq`) защищайте сами.

## Большие текстовые файлы

```nim
var freq: WordFreq
for blk in fileBlocks("corpus.txt"):
  countWordFreqs(freq, blk)
```

`fileBlocks` отдаёт байты как есть: файл должен быть уже в UTF-8 (см. `convertToUtf8`).

## Частые вопросы

**PDF не читается, `UnsupportedFormatError`.** Не найдена `pdftotext` (пакет `poppler-utils`).

**PDF-скан даёт пустой текст.** Распознавания (OCR) в библиотеке нет.

**«Не похоже на текст».** `loadBook` отсеивает мусор и неверную кодировку. Проверьте файл
через `readText`; для обычного текста можно перекодировать: `convertToUtf8(path, "koi8-r")`.

**PDF с мусором перед заголовком.** Распознаётся только при расширении `.pdf`.

**HTML читается как обычный текст.** Разметка должна начинаться с `<`.

**Колонтитулов и комментариев нет в тексте.** Они читаются по запросу: параметр `extras`.

**Зашифрованный документ.** Не поддерживается.

## Ограничения

- Word 2, PowerPoint 4, Excel 4 и старше не читаются.
- Диаграммы в DOC, XLS, PPT не извлекаются.
- Номера списков в ODT не восстанавливаются.
- Объединённые ячейки в DOC и RTF считаются одной колонкой.
- Ячейки таблиц в DOCX и ODT разделяются TAB, а в HTML, EPUB и FB2 — переводом строки.
- Единого ограничения на распакованный размер записей ZIP нет: недоверенные архивы
  обрабатывайте с лимитом памяти.
- `prettyString` рассчитана на обычный текст, не на код и разметку.
