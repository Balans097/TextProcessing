# TextProcessing

[![CI](https://github.com/Balans097/TextProcessing/actions/workflows/ci.yml/badge.svg)](https://github.com/Balans097/TextProcessing/actions/workflows/ci.yml)

Библиотека на Nim для извлечения и обработки текста из больших коллекций книг и документов (русский и другие языки).

*A Nim library for extracting and processing text from books and office documents, with a focus on English, Belarusian, and Russian documentation and books.*

## Возможности

- **Чтение:** FB2, EPUB, DOC, DOCX, RTF, XLS, XLSX, PPT, PPTX, ODT, ODS, ODP, TXT, HTML, ZIP, GZIP — собственным разбором; PDF и DjVu — внешними утилитами.
- **Определение формата** по содержимому и кодировки (UTF-8/16, windows-1251, KOI8-R, CP866 и другие).
- **Очистка и типографика:** переносы, жёсткие строки, пробелы, кавычки, тире.
- **Анализ:** слова, предложения, абзацы, фрагменты, язык, частоты.
- **Поиск:** разбор запроса, подсветка, сниппеты.
- **Дубликаты:** точный отпечаток и SimHash.

## Установка

Требуется Nim 2.0 или новее.

```bash
nimble install https://github.com/Balans097/TextProcessing
```

Для PDF и DjVu (по желанию):

```bash
sudo dnf install poppler-utils djvulibre        # Fedora
sudo apt install poppler-utils djvulibre-bin    # Debian, Ubuntu
```

## Быстрый старт

```nim
import std/os
import TextProcessing

var
  book: BookInfo
  err: string

if loadBook(paramStr(1), book, err):
  echo book.meta.title, " [", book.fileType, ", ", book.lang, "]"
  echo "Слов: ", book.stats.words
  echo makeSnippet(book.text, ["война"])
else:
  echo err
```

Только текст:

```nim
let text = readText("отчёт.docx", extras = {exHeaders, exComments})
```

## Документация

- [Руководство с примерами и частыми вопросами](docs/HELP.md)
- [Полное описание API](docs/REFERENCE.md)
- [История изменений](CHANGELOG.md)

## Структура

```
src/TextProcessing.nim        фасад: весь публичный API
src/textprocessing/           реализация
src/textprocessing/readers/   разбор форматов
tests/                        регрессионные тесты и проверка примеров
```

## Тесты

```bash
nimble test
```

Проверяются регрессии и примеры из `##`-комментариев (часть примеров пропускается).

## Лицензия

[MIT](LICENSE)
