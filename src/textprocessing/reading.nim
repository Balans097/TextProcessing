## TextProcessing: Единая точка чтения файла любого формата.

import os, unicode
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree, zippy, zippy/ziparchives
import analysis, charsets, cleaning, files, filetype, hashing, runes, types, readers/common, readers/doc, readers/docx, readers/epub, readers/external, readers/fb2, readers/html, readers/odf, readers/ooxml, readers/ppt, readers/rtf, readers/xls

proc readTextFromBytes*(data: string; clean: CleanPref = {}; depth: int = 0): string =
  ## Текст из содержимого, находящегося в памяти: FB2, RTF, HTML/XML, обычный текст в
  ## любой кодировке, GZIP (рекурсивно, не глубже 3 уровней; распаковка > MaxUnpackedBytes
  ## отвергается). Для бинарных данных — UnsupportedFormatError. clean применяется к
  ## обычному тексту (см. cleanText).
  ##
  ## ПРИМЕРЫ
  ##   readTextFromBytes("Привет") → "Привет"
  ##   readTextFromBytes("\xCF\xF0\xE8\xE2\xE5\xF2, \xEC\xE8\xF0! \xDD\xF2\xEE \xF2\xE5\xF1\xF2") → "Привет, мир! Это тест"
  ##   readTextFromBytes("<html><body><p>Раз</p><p>Два</p></body></html>") → "Раз\n\nДва"
  ##   readTextFromBytes("<FictionBook><body><p>Текст</p></body></FictionBook>") → "Текст"
  ##   readTextFromBytes(compress("Сжатый текст", dataFormat = dfGzip)) → "Сжатый текст"
  ##   readTextFromBytes("a  b\n\n\n\nc", {cfCollapse}) → "a b\n\nc"
  ##   ⇒ readTextFromBytes("\x00\x01\x02")    бросает UnsupportedFormatError
  if startsWith(data, "\x1F\x8B"):
    if depth > 2: raise newException(TextError, "readTextFromBytes: слишком глубокая вложенность gzip")
    if gzipDeclaredSize(data) > MaxUnpackedBytes:
      raise newException(TextError, "readTextFromBytes: gzip распаковывается в > 1 ГиБ")
    try:
      return readTextFromBytes(uncompress(data), clean, depth + 1)
    except ZippyError:
      raise newException(TextError, "readTextFromBytes: повреждённый gzip: " & getCurrentExceptionMsg())
  if startsWith(data, "{\\rtf"): return readRtfBytes(data)
  case sniffTextKind(data[0 ..< min(len(data), 4096)])
  of "fb2": result = readFb2Bytes(data)
  of "html", "xml": result = htmlToText(data)
  of "txt": result = cleanText(decodeToUtf8(data), clean)
  else: raise newException(UnsupportedFormatError, "readTextFromBytes: бинарные данные")

proc readZipText(FN: string; clean: CleanPref): string =
  ## Служебная: обычный ZIP (в т.ч. «книга.fb2.zip»): читается лучший текстовый файл
  ## внутри — по приоритету расширений fb2, txt, html, htm, xhtml, xml. Нет такого —
  ## UnsupportedFormatError. Размер записи до распаковки не проверяется (библиотека
  ## zippy его не отдаёт) — для недоверенных архивов ограничивайте размер файла
  ## через tryReadText(maxFileBytes).
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readZipText("книга.fb2.zip", {})     текст FB2 внутри архива
  ##   ⇒ readZipText("картинки.zip", {})      бросает UnsupportedFormatError: «нет читаемого текста»
  let reader = openZip(FN, "readText")
  defer: close(reader)
  var
    best = ""
    bestRank = high(int)
  for p in zipPaths(reader):
    let rank = find(["fb2", "txt", "html", "htm", "xhtml", "xml"], getFileExtension(p))
    if rank >= 0 and rank < bestRank:
      best = p
      bestRank = rank
  if len(best) == 0:
    raise newException(UnsupportedFormatError, "readText: в «" & FN & "» нет читаемого текста")
  result = readTextFromBytes(zipEntry(reader, best), clean)

proc readText*(FN: string; clean: CleanPref = {}; extras: DocExtras = {}): string =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Универсальное чтение текста из файла. Формат определяется по СОДЕРЖИМОМУ, а не
  ## расширению: fb2, epub, doc, docx, rtf, xls, xlsx, ppt, pptx, odt, ods, odp,
  ## html/xml, txt (любая кодировка, в т.ч. UTF-16),
  ## gzip, zip (в т.ч. fb2.zip), pdf (pdftotext), djvu (djvutxt). clean — правила
  ## cleanText для обычного текста (например {cfUnwrap}). Бросает TextError;
  ## UnsupportedFormatError — для зашифрованных файлов, бинарных данных и при
  ## отсутствии внешней утилиты.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_1.txt"; writeFile(fn, "\xCF\xF0\xE8\xE2\xE5\xF2, \xEC\xE8\xF0! \xDD\xF2\xEE \xF2\xE5\xF1\xF2"); let s = readText(fn); removeFile(fn); s) → "Привет, мир! Это тест"
  ##   (let fn = getTempDir() / "tp_doc_2.dat"; writeFile(fn, "<FictionBook><body><section><p>Раз</p></section></body></FictionBook>"); let s = readText(fn); removeFile(fn); s) → "Раз"
  ##   (let fn = getTempDir() / "tp_doc_3.txt"; writeFile(fn, "строка один\nстрока два"); let s = readText(fn, {cfCollapse}); removeFile(fn); s) → "строка один\nстрока два"
  ##   ⇒ readText("пустой.txt")       бросает TextError: «пустой файл»
  ##   ⇒ readText("нет.txt")          бросает TextError: «файл не найден»
  ##   (let fn = getTempDir() / "tp_doc_20.doc"; writeFile(fn, "{\\rtf1\\ansi\\ansicpg1251 \\'cf\\'f0}"); let s = readText(fn); removeFile(fn); s) → "Пр"
  case getFileType(FN)
  of "fb2": result = readFb2(FN)
  of "epub": result = readEpub(FN)
  of "docx": result = readDocx(FN, extras = extras)
  of "odt": result = readOdt(FN, extras)
  of "xlsx": result = readXlsx(FN, extras)
  of "pptx": result = readPptx(FN, extras)
  of "ppt": result = readPpt(FN)
  of "ods": result = readOds(FN)
  of "odp": result = readOdp(FN)
  of "zip": result = readZipText(FN, clean)
  of "pdf": result = readPdf(FN)
  of "djvu": result = readDjvu(FN)
  of "doc": result = readDoc(FN, extras = extras)
  of "xls": result = readXls(FN)
  of "rtf": result = readRtf(FN, extras = extras)
  of "gzip", "html", "xml", "txt":
    var data: string
    try:
      data = readFile(FN)
    except CatchableError:
      raise newException(TextError,
        "readText: не удалось прочитать «" & FN & "»: " & getCurrentExceptionMsg())
    result = readTextFromBytes(data, clean)
  else:
    if not fileExists(FN):
      raise newException(TextError, "readText: файл не найден: «" & FN & "»")
    if getFileSize(FN) == 0:
      raise newException(TextError, "readText: пустой файл: «" & FN & "»")
    let magic = readHead(FN, 2)
    if magic in ["\xDB\xA5", "\x09\x00", "\x09\x02", "\x09\x04"]:
      raise newException(UnsupportedFormatError,
        "readText: Word 2 и Excel 4 и старше не поддерживаются: «" & FN & "»")
    raise newException(UnsupportedFormatError, "readText: неизвестный формат: «" & FN & "»")

proc readBookMeta*(FN: string): BookMeta =
  ## Метаданные книги: FB2 и FB2.ZIP — из <description>, EPUB — из OPF; для прочих
  ## форматов — только название по имени файла (titleFromFileName). Пустое название
  ## всегда заменяется именем файла; ошибки чтения не бросаются.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_Автор_-_Книга.txt"; writeFile(fn, "текст"); let t = readBookMeta(fn).title; removeFile(fn); t) → "tp doc Автор - Книга"
  ##   (let fn = getTempDir() / "tp_doc_4.fb2"; writeFile(fn, "<FictionBook><description><title-info><book-title>Ёлки</book-title><lang>ru</lang></title-info></description><body><p>x</p></body></FictionBook>"); let m = readBookMeta(fn); removeFile(fn); (m.title, m.lang)) → ("Ёлки", "ru")
  ##   readBookMeta("/нет/такой/книги.fb2.zip").title → "книги"
  try:
    case getFileType(FN)
    of "fb2": result = readFb2MetaBytes(readHead(FN, 512 * 1024))
    of "epub": result = readEpubMeta(FN)
    of "zip":
      let reader = openZip(FN, "readBookMeta")
      defer: close(reader)
      for p in zipPaths(reader):
        if getFileExtension(p) == "fb2":
          let data = zipEntry(reader, p)
          result = readFb2MetaBytes(truncateUtf8(data, 512 * 1024))
          break
    else: discard
  except CatchableError:
    discard
  if len(result.title) == 0: result.title = titleFromFileName(FN)

# --- Кодировки файлов и XML-узлы ------------------------------------------------------
proc getCpFromFb2Header*(FN: string): string =
  ## Кодировка из XML-декларации файла (FB2 и любой XML) в нижнем регистре; "utf-8"
  ## при отсутствии декларации. Бросает IOError, если файл не открылся.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_5.fb2"; writeFile(fn, "<?xml version=\"1.0\" encoding=\"Windows-1251\"?><a/>"); let c = getCpFromFb2Header(fn); removeFile(fn); c) → "windows-1251"
  ##   (let fn = getTempDir() / "tp_doc_6.fb2"; writeFile(fn, "<a/>"); let c = getCpFromFb2Header(fn); removeFile(fn); c) → "utf-8"
  result = xmlDeclaredEncoding(readHead(FN, 512))

proc convertToUtf8*(FN: string; CP: string = "windows-1251") =
  ## Перекодирует файл FN из CP в UTF-8 на месте (атомарно, без BOM). CP = "" или
  ## "auto" — кодировка определяется автоматически. Для XML заменяет encoding="…" в
  ## декларации на "UTF-8". Если файл уже UTF-8 (или CP — UTF-8) — не изменяется.
  ## Бросает IOError.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_7.txt"; writeFile(fn, "\xCF\xF0\xE8\xE2\xE5\xF2"); convertToUtf8(fn); let s = readFile(fn); removeFile(fn); s) → "Привет"
  ##   (let fn = getTempDir() / "tp_doc_8.txt"; writeFile(fn, "\xD0\xD2\xC9\xD7\xC5\xD4"); convertToUtf8(fn, "koi8-r"); let s = readFile(fn); removeFile(fn); s) → "привет"
  ##   (let fn = getTempDir() / "tp_doc_9.txt"; writeFile(fn, "Привет"); convertToUtf8(fn, "auto"); let s = readFile(fn); removeFile(fn); s) → "Привет"
  ##   (let fn = getTempDir() / "tp_doc_11.txt"; writeFile(fn, "Привет"); convertToUtf8(fn); let s = readFile(fn); removeFile(fn); s) → "Привет"
  ##   (let fn = getTempDir() / "tp_doc_10.xml"; writeFile(fn, "<?xml version=\"1.0\" encoding=\"windows-1251\"?><a>\xCF\xF0</a>"); convertToUtf8(fn); let s = readFile(fn); removeFile(fn); s) → "<?xml version=\"1.0\" encoding=\"UTF-8\"?><a>Пр</a>"
  var raw: string
  try:
    raw = readFile(FN)
  except CatchableError:
    raise newException(IOError,
      "convertToUtf8: не удалось прочитать «" & FN & "»: " & getCurrentExceptionMsg())
  let auto = normEncodingName(CP) in ["", "auto"]
  if not auto and normEncodingName(CP) in ["utf8", "utf8bom"]: return
  # готовый UTF-8 нельзя перекодировать повторно: текст был бы испорчен
  let ready = isValidUtf8(raw) and find(raw, '\0') < 0
  var converted: string
  try:
    converted = (if ready: raw elif auto: decodeToUtf8(raw) else: decodeFrom(raw, CP))
  except CatchableError:
    raise newException(IOError,
      "convertToUtf8: не удалось перекодировать «" & FN & "»: " & getCurrentExceptionMsg())
  converted = forceXmlUtf8Decl(converted)
  if converted != raw: writeFileAtomic(FN, converted)

proc extractText*(node: XmlNode; RES: var string) =
  ## Дописывает в RES весь текст узла XML и его потомков; между текстовыми узлами
  ## ставится пробел (innerText из xmltree склеил бы «Слово»+«другое»).
  ##
  ## ПРИМЕРЫ
  ##   (var s = ""; extractText(parseXml("<a><b>Слово</b><c>другое</c></a>"), s); s) → "Слово другое "
  ##   (var s = "x"; extractText(parseXml("<a/>"), s); s) → "x"
  case kind(node)
  of xnText, xnCData:
    add(RES, text(node))
    add(RES, ' ')
  of xnElement:
    for sub in items(node): extractText(sub, RES)
  else: discard

proc tryReadText*(FN: string; text: var string; err: var string;
                  maxBytes: int = 0; clean: CleanPref = {};
                  maxFileBytes: int64 = 0; extras: DocExtras = {}): bool =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Безопасное чтение для массовых циклов: не бросает исключений. true — text
  ## заполнен (при maxBytes > 0 обрезан по границе символа); false — err содержит
  ## причину, text пуст. maxFileBytes > 0 отвергает файлы больше этого размера до
  ## чтения (защита памяти от гигантских файлов и архивов).
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_11.txt"; writeFile(fn, "Привет мир"); var t, e: string; let ok = tryReadText(fn, t, e); removeFile(fn); (ok, t, e)) → (true, "Привет мир", "")
  ##   (let fn = getTempDir() / "tp_doc_12.txt"; writeFile(fn, "абвгд"); var t, e: string; let ok = tryReadText(fn, t, e, maxBytes = 5); removeFile(fn); (ok, t)) → (true, "аб")
  ##   (let fn = getTempDir() / "tp_doc_13.txt"; writeFile(fn, "абвгд"); var t, e: string; let ok = tryReadText(fn, t, e, maxFileBytes = 5); removeFile(fn); (ok, t, len(e) > 0)) → (false, "", true)
  ##   (var t, e: string; (tryReadText("/нет/такого.txt", t, e), t, len(e) > 0)) → (false, "", true)
  try:
    if maxFileBytes > 0 and getFileSize(FN) > maxFileBytes:
      raise newException(TextError, "файл больше " & $maxFileBytes & " байт: «" & FN & "»")
    text = readText(FN, clean, extras)
    if maxBytes > 0: text = truncateUtf8(text, maxBytes)
    err = ""
    result = true
  except CatchableError:
    text = ""
    err = getCurrentExceptionMsg()
    result = false

proc loadBook*(FN: string; info: var BookInfo; err: var string; maxBytes: int = 0;
               maxFileBytes: int64 = 0; clean: CleanPref = BestClean;
               extras: DocExtras = {}): bool =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Сквозная подготовка одной книги для индексатора; не бросает исключений. Читает
  ## текст (readText + cleanText по clean), отбрасывает пустые и «нечитаемые» книги
  ## (кракозябры, OCR-мусор — проверка фрагмента из середины), собирает метаданные,
  ## язык (из метаданных либо detectLanguage), статистику и два отпечатка
  ## (contentHash — точный дубликат, simHash64 — почти-дубликат). true — info
  ## заполнен; false — err содержит причину, info.path и info.fileType всё равно
  ## заданы. Типичный цикл по 600 тысячам книг:
  ##   var info: BookInfo; var err: string
  ##   for f in walkBookFiles(root):
  ##     if loadBook(f, info, err, maxFileBytes = 500_000_000): index(info) else: log(f, err)
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_14.txt"; writeFile(fn, repeat("Мама мыла раму. ", 50)); var info: BookInfo; var e: string; let ok = loadBook(fn, info, e); removeFile(fn); (ok, info.lang, info.stats.words, info.fileType)) → (true, "ru", 150, "txt")
  ##   (let fn = getTempDir() / "tp_doc_15.txt"; writeFile(fn, "   \n"); var info: BookInfo; var e: string; let ok = loadBook(fn, info, e); removeFile(fn); (ok, info.fileType, len(e) > 0)) → (false, "txt", true)
  ##   (let fn = getTempDir() / "tp_doc_16.txt"; writeFile(fn, repeat("Ð¿Ñ€Ð¸Ð²ÐµÑ‚ Ð¼Ð¸Ñ€ ", 50)); var info: BookInfo; var e: string; let ok = loadBook(fn, info, e); removeFile(fn); ok) → false
  info = BookInfo(path: FN, fileType: getFileType(FN))
  if not tryReadText(FN, info.text, err, maxBytes, clean, maxFileBytes, extras): return false
  if len(strip(info.text)) == 0:
    err = "в книге нет текста: «" & FN & "»"
    return false
  # Таблица может состоять почти из одних чисел: доля букв для неё не показатель.
  if info.fileType notin ["xls", "xlsx", "ods"] and
      not looksLikeText(sampleMiddle(info.text, 65536)):
    err = "не похоже на текст (кодировка или мусор): «" & FN & "»"
    return false
  info.meta = readBookMeta(FN)
  info.lang = (if len(info.meta.lang) > 0: info.meta.lang else: detectLanguage(info.text))
  info.stats = textStats(info.text)
  info.contentHash = contentHash(info.text)
  info.simHash = simHash64(info.text)
  err = ""
  result = true
