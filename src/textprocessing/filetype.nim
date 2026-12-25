## TextProcessing: Определение типа файла по содержимому.

import unicode, sets
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import zippy/ziparchives
import charsets, files, ole, types

proc zipIsSane(FN: string): bool =
  ## Служебная: все смещения оглавления ZIP лежат внутри файла. zippy этого не
  ## проверяет и на повреждённом архиве читает за границей отображённой памяти:
  ## такое падение перехватить нельзя. ZIP64 не проверяется (пропускается).
  var f: File
  if not open(f, FN): return false
  defer: close(f)
  let size = getFileSize(f)
  if size < 22: return false
  proc read(at: int64; n: int): string =
    if at < 0 or n <= 0 or at + n > size: return ""
    result = newString(n)
    setFilePos(f, at)
    if readBuffer(f, addr result[0], n) != n: result = ""
  proc num(s: string; at, n: int): int64 =
    for k in countdown(n - 1, 0):
      result = (result shl 8) or ord(s[at + k])
  # zippy ищет последнюю подпись конца оглавления, начиная с конца файла.
  let
    tailLen = int(min(size, 65536 + 22))
    tail = read(size - tailLen, tailLen)
  var at = len(tail) - 22
  while at >= 0 and substr(tail, at, at + 3) != "PK\x05\x06": dec(at)
  if at < 0: return false
  let eocd = size - tailLen + at
  if read(eocd - 20, 4) == "PK\x06\x07": return true
  let
    entries = int(num(tail, at + 10, 2))
    cdSize = num(tail, at + 12, 4)
    start = eocd - cdSize
    shift = start - num(tail, at + 16, 4)   # данные перед архивом
  if entries == 0: return cdSize == 0
  if start < 0 or shift < 0 or cdSize > 64 shl 20: return false
  let dir = read(start, int(cdSize))
  if len(dir) == 0 or count(dir, "PK\x01\x02") != entries: return false
  var p = 0
  for _ in 1 .. entries:
    if p + 46 > len(dir) or substr(dir, p, p + 3) != "PK\x01\x02": return false
    let
      packed = num(dir, p + 20, 4)
      offset = num(dir, p + 42, 4) + shift
      local = read(offset, 30)
    if len(local) == 0 or substr(local, 0, 3) != "PK\x03\x04": return false
    if offset + 30 + num(local, 26, 2) + num(local, 28, 2) + packed > size:
      return false
    inc(p, 46 + int(num(dir, p + 28, 2) + num(dir, p + 30, 2) + num(dir, p + 32, 2)))
  result = p == len(dir)

proc openCheckedZip*(FN: string): ZipArchiveReader =
  ## Служебная: openZipArchive с предварительной проверкой структуры.
  if not zipIsSane(FN):
    raise newException(TextError, "повреждённый ZIP-архив: «" & FN & "»")
  result = openZipArchive(FN)

proc classifyZip(FN: string): string =
  ## Служебная: уточняет тип ZIP-контейнера по именам записей: "docx" (word/document.xml),
  ## "epub" (META-INF/container.xml), "odt" (content.xml + mimetype
  ## opendocument.text), иначе "zip". Нечитаемый архив — тоже "zip".
  ##
  ## ПРИМЕРЫ
  ##   ⇒ classifyZip("отчёт.docx")        "docx"
  ##   ⇒ classifyZip("книга.epub")        "epub"
  ##   ⇒ classifyZip("книга.fb2.zip")     "zip"
  var reader: ZipArchiveReader
  try:
    reader = openCheckedZip(FN)
  except CatchableError:
    return "zip"
  defer: close(reader)
  var
    names = initHashSet[string]()
    count = 0
  for p in walkFiles(reader):
    incl(names, toLowerAscii(p))
    inc(count)
    if count > 5000: break
  if "word/document.xml" in names: return "docx"
  if "xl/workbook.xml" in names: return "xlsx"
  if "ppt/presentation.xml" in names: return "pptx"
  if "meta-inf/container.xml" in names: return "epub"
  if "content.xml" in names and "mimetype" in names:
    try:
      let mime = extractFile(reader, "mimetype")
      if "opendocument.text" in mime: return "odt"
      if "opendocument.spreadsheet" in mime: return "ods"
      if "opendocument.presentation" in mime: return "odp"
    except CatchableError:
      discard
  result = "zip"

proc classifyOle(FN: string): string =
  ## Служебная: уточняет тип контейнера OLE2 по потокам ВЕРХНЕГО уровня: "doc",
  ## "ppt" или "xls"; неизвестное или повреждённое содержимое — "doc", как и прежде.
  ##
  ## ПРИМЕРЫ
  ##   classifyOle("/нет/такого.doc") → "doc"
  var o: OleFile
  try:
    o = openOle(FN)
  except CatchableError:
    return "doc"
  defer: close(o)
  if oleFind(o, "WordDocument") >= 0: return "doc"
  if oleFind(o, "PowerPoint Document") >= 0: return "ppt"
  if oleFind(o, "Workbook") >= 0 or oleFind(o, "Book") >= 0: return "xls"
  result = "doc"

func sniffTextKind*(head: string): string =
  ## Тип по началу данных: "fb2" "html" "xml" "txt"; "unknown" — если есть NUL-байты
  ## (бинарные данные). UTF-16 (с BOM или без) — "txt".
  ##
  ## ПРИМЕРЫ
  ##   sniffTextKind("<?xml version=\"1.0\"?><FictionBook>") → "fb2"
  ##   sniffTextKind("<!DOCTYPE html><p>") → "html"
  ##   sniffTextKind("\xEF\xBB\xBF<html>") → "html"
  ##   sniffTextKind("<?xml version=\"1.0\"?><a/>") → "xml"
  ##   sniffTextKind("Просто текст") → "txt"
  ##   sniffTextKind("\xFF\xFEa\x00") → "txt"
  ##   sniffTextKind("a\x00b\x00c\x00d\x00") → "txt"
  ##   sniffTextKind("a\x00\x01") → "unknown"
  ##   sniffTextKind("") → "txt"
  var text = head
  if startsWith(text, "\xFF\xFE") or startsWith(text, "\xFE\xFF"): return "txt"
  if startsWith(text, "\xEF\xBB\xBF"): text = text[3 .. ^1]
  if looksLikeUtf16(text) != 0: return "txt"
  if find(text, '\0') >= 0: return "unknown"
  let lo = toLowerAscii(text)
  # Разметка начинается с «<». Упоминание тега посреди обычного текста
  # не делает его разметкой (иначе часть текста пропала бы при разборе).
  if not startsWith(strip(lo, trailing = false), "<"): return "txt"
  if find(lo, "<fictionbook") >= 0: return "fb2"
  if find(lo, "<html") >= 0 or find(lo, "<!doctype html") >= 0: return "html"
  if startsWith(strip(lo, trailing = false), "<?xml"): return "xml"
  result = "txt"

proc getFileType*(FN: string): string =
  ## Определяет тип файла ПО СОДЕРЖИМОМУ (расширение игнорируется). Результат: "pdf"
  ## "djvu" "doc" "docx" "odt" "xls" "xlsx" "ods" "ppt" "pptx" "odp" "epub" "zip"
  ## "gzip" "rtf" "fb2" "html" "xml" "txt"
  ## "unknown". ZIP-контейнеры уточняются по именам внутренних файлов; "txt" — текст
  ## без NUL-байтов (или UTF-16); "unknown" — бинарные данные, пустой или нечитаемый файл.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_h.bin"; writeFile(fn, "%PDF-1.4\nxx"); let t = getFileType(fn); removeFile(fn); t) → "pdf"
  ##   (let fn = getTempDir() / "tp_doc_i.bin"; writeFile(fn, "AT&TFORM\x00\x00"); let t = getFileType(fn); removeFile(fn); t) → "djvu"
  ##   (let fn = getTempDir() / "tp_doc_j.bin"; writeFile(fn, "{\\rtf1\\ansi"); let t = getFileType(fn); removeFile(fn); t) → "rtf"
  ##   (let fn = getTempDir() / "tp_doc_k.bin"; writeFile(fn, "<FictionBook>"); let t = getFileType(fn); removeFile(fn); t) → "fb2"
  ##   (let fn = getTempDir() / "tp_doc_l.fb2"; writeFile(fn, "Привет"); let t = getFileType(fn); removeFile(fn); t) → "txt"
  ##   (let fn = getTempDir() / "tp_doc_m.txt"; writeFile(fn, "\x00\x01\x02"); let t = getFileType(fn); removeFile(fn); t) → "unknown"
  ##   (let fn = getTempDir() / "tp_doc_n.txt"; writeFile(fn, ""); let t = getFileType(fn); removeFile(fn); t) → "unknown"
  ##   getFileType("/нет/такого/файла") → "unknown"
  var head: string
  try:
    head = readHead(FN, 4096)
  except CatchableError:
    return "unknown"
  if len(head) == 0: return "unknown"
  # Мусор перед заголовком PDF допустим, но только если на это намекает имя файла:
  # иначе текст, где просто упомянута строка «%PDF-», был бы принят за PDF.
  if startsWith(head, "%PDF-") or
      (getFileExtension(FN) == "pdf" and
       find(head, "%PDF-", 0, min(len(head), 1024) - 1) >= 0): return "pdf"
  if startsWith(head, "AT&TFORM"): return "djvu"
  if startsWith(head, "\xD0\xCF\x11\xE0\xA1\xB1\x1A\xE1"): return classifyOle(FN)
  if startsWith(head, "PK\x03\x04") or startsWith(head, "PK\x05\x06"): return classifyZip(FN)
  if startsWith(head, "\x1F\x8B"): return "gzip"
  if startsWith(head, "{\\rtf"): return "rtf"
  if startsWith(head, "\xFF\xFE") or startsWith(head, "\xFE\xFF"): return "txt"
  result = sniffTextKind(head)

const
  MaxUnpackedBytes* = 1 shl 30
    ## Предел размера распакованного gzip (1 ГиБ): защита от «бомб» в массовой обработке.

func gzipDeclaredSize*(data: string): int =
  ## Служебная: размер данных до сжатия из трейлера gzip (ISIZE, младшие 32 бита);
  ## 0 — слишком короткие данные. Позволяет отвергнуть «бомбу» до распаковки.
  ##
  ## ПРИМЕРЫ
  ##   gzipDeclaredSize("x".repeat(14) & "\x05\x00\x00\x00") → 5
  ##   gzipDeclaredSize("x".repeat(14) & "\x00\x00\x00\x01") → 16777216
  ##   gzipDeclaredSize("short") → 0
  if len(data) < 18: return 0
  let n = len(data)
  result = ord(data[n - 4]) or (ord(data[n - 3]) shl 8) or
           (ord(data[n - 2]) shl 16) or (ord(data[n - 1]) shl 24)
