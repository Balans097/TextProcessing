# TextProcessing

[![CI](https://github.com/Balans097/TextProcessing/actions/workflows/ci.yml/badge.svg)](https://github.com/Balans097/TextProcessing/actions/workflows/ci.yml)

**English** | [Русский](README_RU.md)

A Nim library for extracting and processing text from large collections of books and documents, with a focus on English, Belarusian and Russian documentation and books.

## Features

- **Reading:** FB2, EPUB, DOC, DOCX, RTF, XLS, XLSX, PPT, PPTX, ODT, ODS, ODP, TXT, HTML, ZIP and GZIP are parsed by the library itself; PDF and DjVu are read with external tools.
- **Detection** of the file format by content, and of the text encoding (UTF-8/16, windows-1251, KOI8-R, CP866 and others).
- **Cleanup and typography:** hyphenation at line breaks, hard-wrapped lines, whitespace, quotes, dashes.
- **Analysis:** words, sentences, paragraphs, chunks, language, word frequencies.
- **Search:** query parsing, highlighting, snippets.
- **Duplicates:** exact content fingerprint and SimHash.

## Installation

Nim 2.0 or later is required. Nimble installs the dependencies (`zippy`, `htmlparser`) automatically.

```bash
nimble install https://github.com/Balans097/TextProcessing
```

For PDF and DjVu support (optional):

```bash
sudo dnf install poppler-utils djvulibre        # Fedora
sudo apt install poppler-utils djvulibre-bin    # Debian, Ubuntu
```

## Quick start

```nim
import std/os
import TextProcessing

var
  book: BookInfo
  err: string

if loadBook(paramStr(1), book, err):
  echo book.meta.title, " [", book.fileType, ", ", book.lang, "]"
  echo "Words: ", book.stats.words
  echo makeSnippet(book.text, ["war"])
else:
  echo err
```

Text only:

```nim
let text = readText("report.docx", extras = {exHeaders, exComments})
```

## Choosing a function

| Task | Function | On failure |
|---|---|---|
| Get the text | `readText` | raises `TextError` |
| Get the text without exceptions | `tryReadText` | returns `false` and a message |
| Everything an indexer needs | `loadBook` | returns `false` and a message |
| Title and authors only | `readBookMeta` | title taken from the file name |
| File format only | `getFileType` | returns `"unknown"` |

`UnsupportedFormatError`, a subtype of `TextError`, is raised for encrypted documents, unrecognised binary data and missing external tools (a password-protected PDF raises `TextError`).

## Optional document parts

Headers, comments and charts are skipped by default. Request them with the `extras` parameter.

| Value | Content | Formats |
|---|---|---|
| `exHeaders` | headers and footers | DOC, DOCX, ODT, RTF |
| `exComments` | comments | DOC, DOCX, ODT, RTF, XLSX, PPTX |
| `exCharts` | chart labels and values | DOCX, ODT, XLSX, PPTX |

## Scanning a library and finding near-duplicates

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
    echo "skipped: ", path, ": ", err
    continue
  for id in findNear(index, book.simHash):
    echo "similar: ", path, " ~ ", paths[id]
  addHash(index, len(paths), book.simHash)
  add(paths, path)
```

## Threads

Reading and analysis can be called from threads (`--threads:on`). Protect shared mutable objects, such as `SimHashIndex` and `WordFreq`, yourself.

## Language support

`detectLanguage` recognises Russian, Ukrainian, Belarusian, English, German, French, Spanish, Italian, Portuguese, Greek, Arabic, Hebrew, Chinese, Japanese and Korean. Built-in stop-word lists cover Russian and English only.

## Limitations

- Encrypted files are not decrypted.
- There is no OCR: a scanned PDF without a text layer yields no text.
- Word 2, PowerPoint 4, Excel 4 and older versions are not supported.
- Charts in DOC, XLS and PPT are not extracted.
- List numbers in ODT are not restored.
- Merged cells in DOC and RTF count as a single column.
- Table cells are separated by TAB in DOCX and ODT, but by line breaks in HTML, EPUB and FB2.
- There is no general limit on the unpacked size of ZIP entries, so process untrusted archives under a memory limit.

## Documentation

- [Guide with examples and FAQ](docs/HELP.md)
- [Full API reference](docs/REFERENCE.md)
- [Changelog](CHANGELOG.md)

Source code comments are written in Russian.

## Project layout

```
src/TextProcessing.nim        facade: the whole public API
src/textprocessing/           implementation
src/textprocessing/readers/   format parsers
tests/                        regression tests and documentation example checks
```

## Tests

```bash
nimble test
```

This runs the regression tests and checks the examples in the `##` doc comments (some examples are skipped).

## License

[MIT](LICENSE)
