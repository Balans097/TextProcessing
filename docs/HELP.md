# Guide

## Which function to choose

| Task | Function | On error |
|---|---|---|
| Get the text | `readText` | raises `TextError` |
| Get the text without exceptions | `tryReadText` | `false` and a message |
| Everything for an indexer | `loadBook` | `false` and a message |
| Title and authors only | `readBookMeta` | title from the file name |
| Format only | `getFileType` | `"unknown"` |

## Traversing a directory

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

Reading and analysis can be called from threads (`--threads:on`). Protect a shared mutable object
(`SimHashIndex`, `WordFreq`) yourself.

## Large text files

```nim
var freq: WordFreq
for blk in fileBlocks("corpus.txt"):
  countWordFreqs(freq, blk)
```

`fileBlocks` returns the bytes as they are: the file must already be in UTF-8 (see `convertToUtf8`).

## Frequently asked questions

**A PDF cannot be read, `UnsupportedFormatError`.** `pdftotext` was not found (package `poppler-utils`).

**A scanned PDF gives empty text.** The library has no text recognition (OCR).

**“Does not look like text”.** `loadBook` filters out junk and wrong encodings. Check the file
with `readText`; plain text can be re-encoded: `convertToUtf8(path, "koi8-r")`.

**A PDF with junk before the header.** It is recognized only with the `.pdf` extension.

**HTML is read as plain text.** The markup must start with `<`.

**Headers, footers and comments are missing from the text.** They are read on request: the `extras` parameter.

**An encrypted document.** Not supported.

## Limitations

- Word 2, PowerPoint 4, Excel 4 and older are not read.
- Charts in DOC, XLS, PPT are not extracted.
- List numbers in ODT are not restored.
- Merged cells in DOC and RTF are counted as a single column.
- Table cells in DOCX and ODT are separated by TAB, while in HTML, EPUB and FB2 — by a line break.
- There is no single limit on the unpacked size of ZIP entries: process untrusted archives
  with a memory limit.
- `prettyString` is designed for ordinary text, not for code and markup.
