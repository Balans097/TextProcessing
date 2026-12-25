## TextProcessing: Общая часть читателей: ZIP и XML.

import streams, unicode, tables, sets, algorithm
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree, parsexml, zippy, zippy/ziparchives
import ../entities, ../filetype, ../types

# Общие правила читателей:
#   • результат — UTF-8, абзацы разделены пустой строкой (normalizeParagraphs);
#   • картинки, скрипты, стили, колонтитулы и метаданные в текст не попадают;
#   • ошибки — TextError / UnsupportedFormatError.
func localName*(tagName: string): string =
  ## Служебная: имя тега без префикса пространства имён.
  ##
  ## ПРИМЕРЫ
  ##   localName("dc:title") → "title"
  ##   localName("p") → "p"
  ##   localName("a:b:c") → "c"
  ##   localName("") → ""
  let k = rfind(tagName, ':')
  result = (if k >= 0: tagName[k + 1 .. ^1] else: tagName)

proc findByLocal*(node: XmlNode; name: string; acc: var seq[XmlNode]) =
  ## Служебная: рекурсивный поиск элементов по локальному имени (префикс не важен);
  ## найденные дописываются в acc. nil-узел допустим.
  ##
  ## ПРИМЕРЫ
  ##   (var acc: seq[XmlNode] = @[]; findByLocal(parseXml("<a><dc:title>X</dc:title><b><title>Y</title></b></a>"), "title", acc); len(acc)) → 2
  ##   (var acc: seq[XmlNode] = @[]; findByLocal(XmlNode(nil), "title", acc); len(acc)) → 0
  if node == nil: return
  for ch in items(node):
    if kind(ch) != xnElement: continue
    if localName(tag(ch)) == name: add(acc, ch)
    findByLocal(ch, name, acc)

func directChildren*(node: XmlNode; tagName: string): seq[XmlNode] =
  ## Служебная: прямые потомки-элементы node с тегом tagName (без рекурсии).
  ##
  ## ПРИМЕРЫ
  ##   len(directChildren(parseXml("<a><b/><b/><c><b/></c></a>"), "b")) → 2
  ##   len(directChildren(XmlNode(nil), "b")) → 0
  if node == nil: return
  for ch in items(node):
    if kind(ch) == xnElement and tag(ch) == tagName: add(result, ch)

func attrOf*(node: XmlNode; name: string): string =
  ## Служебная: значение атрибута, безопасное для nil-узла и отсутствующего атрибута ("").
  ##
  ## ПРИМЕРЫ
  ##   attrOf(parseXml("<a x=\"1\"/>"), "x") → "1"
  ##   attrOf(parseXml("<a x=\"1\"/>"), "y") → ""
  ##   attrOf(XmlNode(nil), "x") → ""
  if node == nil: return ""
  result = attr(node, name)

func firstChild*(node: XmlNode; tagName: string): XmlNode =
  ## Служебная: первый прямой потомок-элемент с тегом tagName либо nil.
  ##
  ## ПРИМЕРЫ
  ##   innerText(firstChild(parseXml("<a><b>1</b><b>2</b></a>"), "b")) → "1"
  ##   firstChild(parseXml("<a/>"), "b") == nil → true
  ##   firstChild(XmlNode(nil), "b") == nil → true
  if node == nil: return nil
  for ch in items(node):
    if kind(ch) == xnElement and tag(ch) == tagName: return ch
  result = nil

func uniqueLines*(text: string): string =
  ## Непустые строки без повторов: колонтитулы разделов обычно одинаковы.
  var seen = initHashSet[string]()
  for line in splitLines(text):
    if len(strip(line)) > 0 and not containsOrIncl(seen, strip(line)):
      add(result, line & "\n")

proc openZip*(FN, who: string): ZipArchiveReader =
  ## Служебная: открывает ZIP; любая ошибка превращается в TextError с именем
  ## вызывающей функции (who) и файла.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ openZip("книга.epub", "readEpub")    ZipArchiveReader
  ##   ⇒ openZip("не_архив.txt", "readEpub")  бросает TextError: «readEpub: не удалось открыть…»
  try:
    result = openCheckedZip(FN)
  except CatchableError:
    raise newException(TextError,
      who & ": не удалось открыть «" & FN & "»: " & getCurrentExceptionMsg())

proc zipPaths*(reader: ZipArchiveReader): seq[string] =
  ## Служебная: пути всех файлов архива в порядке записи.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ zipPaths(reader)    @["mimetype", "META-INF/container.xml", "OEBPS/content.opf"]
  for p in walkFiles(reader): add(result, p)

proc zipEntry*(reader: ZipArchiveReader; path: string): string =
  ## Служебная: распакованная запись архива. Ошибки zippy (повреждённые сжатые
  ## данные) превращаются в TextError — как обещают все читатели.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ zipEntry(reader, "word/document.xml")    "<?xml …"
  try:
    result = extractFile(reader, path)
  except ZippyError:
    raise newException(TextError,
      "повреждённая запись «" & path & "» в архиве: " & getCurrentExceptionMsg())

proc zipFind*(reader: ZipArchiveReader; paths: seq[string]; name: string): string =
  ## Служебная: путь записи архива без учёта регистра либо "" (имена в EPUB/DOCX
  ## в реальных файлах нередко отличаются регистром от стандарта).
  ##
  ## ПРИМЕРЫ
  ##   ⇒ zipFind(reader, paths, "word/document.xml")    "Word/Document.xml"
  ##   ⇒ zipFind(reader, paths, "нет/такого")           ""
  let low = toLowerAscii(name)
  for p in paths:
    if toLowerAscii(p) == low: return p
  result = ""

type
  XmlPart* = enum
    xpOpen, xpClose, xpText

  XmlAttrs = seq[tuple[key, val: string]]

iterator xmlEvents*(data: string): tuple[part: XmlPart, name: string, attrs: XmlAttrs] =
  ## Служебная: XML как поток «открытие тега (с атрибутами) / текст / закрытие».
  ## Для xpText текст лежит в name.
  var
    x: XmlParser
    tagName = ""
    attrs: XmlAttrs = @[]
  open(x, newStringStream(data), "", {reportWhitespace})
  defer: close(x)
  while true:
    next(x)
    case kind(x)
    of xmlElementStart: yield (xpOpen, elementName(x), XmlAttrs(@[]))
    of xmlElementOpen:
      tagName = elementName(x)
      attrs = @[]
    of xmlAttribute: add(attrs, (attrKey(x), attrValue(x)))
    of xmlElementClose: yield (xpOpen, tagName, attrs)
    of xmlElementEnd: yield (xpClose, elementName(x), XmlAttrs(@[]))
    of xmlCharData, xmlWhitespace, xmlCData: yield (xpText, charData(x), XmlAttrs(@[]))
    of xmlEntity: yield (xpText, xmlEntityText(entityName(x)), XmlAttrs(@[]))
    of xmlEof: break
    else: discard

func attrValueOf*(attrs: XmlAttrs; key: string): string =
  for a in attrs:
    if a.key == key: return a.val

func relIdOf*(attrs: XmlAttrs): string =
  ## Служебная: атрибут связи «r:id» (не путать с простым «id»).
  for a in attrs:
    if a.key != "id" and localName(a.key) == "id": return a.val

func baseDir*(path: string): string =
  ## Служебная: каталог пути внутри ZIP вместе с завершающим «/» ("" — корень).
  ##
  ## ПРИМЕРЫ
  ##   baseDir("OEBPS/text/ch1.xhtml") → "OEBPS/text/"
  ##   baseDir("content.opf") → ""
  ##   baseDir("") → ""
  let idx = rfind(path, '/')
  result = (if idx < 0: "" else: path[0 .. idx])

proc zipText*(reader: ZipArchiveReader; paths: seq[string]; name: string): string =
  ## Служебная: содержимое записи архива или "", если её нет.
  let p = zipFind(reader, paths, name)
  if len(p) > 0: result = zipEntry(reader, p)

proc relTargets*(data, baseDir: string): Table[string, tuple[path, kind: string]] =
  ## Служебная: связи из *.rels — Id → (путь внутри архива, тип).
  for ev in xmlEvents(data):
    if ev.part != xpOpen or localName(ev.name) != "Relationship": continue
    var target = attrValueOf(ev.attrs, "Target")
    if startsWith(target, "/"):
      target = substr(target, 1)
    else:
      var
        dir = baseDir
      while startsWith(target, "../"):
        target = substr(target, 3)
        dir = substr(dir, 0, rfind(dir, '/') - 1)
      if len(dir) > 0: target = dir & "/" & target
    result[attrValueOf(ev.attrs, "Id")] = (target, attrValueOf(ev.attrs, "Type"))

func toRoman*(n: int): string =
  ## Служебная: римская запись числа (для нумерации списков DOCX); 0 и меньше — "".
  ##
  ## ПРИМЕРЫ
  ##   toRoman(4) → "IV"
  ##   toRoman(1994) → "MCMXCIV"
  ##   toRoman(0) → ""
  const
    vals = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1]
    syms = ["M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I"]
  var rest = n
  for i in 0 ..< len(vals):
    while rest >= vals[i]:
      add(result, syms[i])
      dec(rest, vals[i])

func toLetters*(n: int): string =
  ## Служебная: буквенная нумерация списков: 1→a, 26→z, 27→aa; 0 и меньше — "".
  ##
  ## ПРИМЕРЫ
  ##   toLetters(1) → "a"
  ##   toLetters(26) → "z"
  ##   toLetters(27) → "aa"
  ##   toLetters(0) → ""
  var k = n
  while k > 0:
    dec(k)
    result = $char(ord('a') + k mod 26) & result
    k = k div 26

func replaceSymbolBullets*(s: string): string =
  ## Служебная: маркеры списков шрифтом Symbol/Wingdings записаны кодами из
  ## области частного использования (U+F000…U+F0FF) — заменяются на «•».
  ##
  ## ПРИМЕРЫ
  ##   replaceSymbolBullets("\xEF\x82\xB7 пункт") → "• пункт"
  ##   replaceSymbolBullets("текст") → "текст"
  if find(s, '\xEF') < 0: return s
  result = newStringOfCap(len(s))
  var i = 0
  while i < len(s):
    if i + 2 < len(s) and s[i] == '\xEF' and s[i + 1] in {'\x80' .. '\x83'}:
      add(result, "•")
      inc(i, 3)
    else:
      add(result, s[i])
      inc(i)

proc xmlLines(data: string; buf: var string; breaks: openArray[string]) =
  ## Текст элементов t, v, text; строка кончается с закрытием элемента из breaks.
  var
    line = ""
    inText = false
  for ev in xmlEvents(data):
    case ev.part
    of xpOpen:
      if localName(ev.name) in ["t", "v", "text"]: inText = true
    of xpText:
      if inText: add(line, ev.name)
    of xpClose:
      let name = localName(ev.name)
      if name in ["t", "v", "text"]: inText = false
      if name == "v": add(line, '\t')
      if name in breaks:
        if len(strip(line)) > 0: add(buf, strip(line) & "\n")
        line = ""

proc extraParts*(reader: ZipArchiveReader; paths: seq[string]; prefix: string;
                breaks: openArray[string]; buf: var string) =
  ## Дописывает в buf текст всех XML-частей архива с путём, начинающимся с prefix.
  for path in sorted(paths):
    let low = toLowerAscii(path)
    if startsWith(low, prefix) and endsWith(low, ".xml"):
      xmlLines(zipEntry(reader, path), buf, breaks)

const
  ChartBreaks* = ["p", "tx", "cat", "val", "xVal", "yVal"]

# --- Таблицы и презентации (XLSX, PPTX, ODS, ODP) ----------------------------------------
#
# Разбор потоковый (parsexml): листы таблиц бывают очень большими. Пробелы между
# «кусками» текста значимы, поэтому включён reportWhitespace.
  MaxOfficeTextBytes* = 64 shl 20
    ## Предел извлекаемого текста одной таблицы или презентации.
