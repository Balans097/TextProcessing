## TextProcessing: DOCX.

import unicode, tables, algorithm
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree, xmlparser, parsexml, zippy/ziparchives
import common
import ../cleaning, ../types

# --- DOCX ---------------------------------------------------------------------------------

const
  HeadingStyles = ["Heading1", "Heading2", "Heading3", "Heading4", "Heading5",
                   "Heading6", "Heading7", "Heading8", "Heading9",
                   "1", "2", "3", "4", "5", "6", "7", "8", "9"]

type
  ListLevel = object
    numFmt, lvlText: string

  AbstractNumTable = Table[string, seq[ListLevel]]

  NumIdTable = Table[string, string]

proc parseNumbering(xml: string): tuple[abstract: AbstractNumTable, numIds: NumIdTable] =
  ## Служебная: word/numbering.xml → шаблоны списков (abstract: abstractNumId → уровни
  ## с numFmt и lvlText) и связь numIds: numId → abstractNumId. Битый XML — пустые таблицы.
  ##
  ## ПРИМЕРЫ
  ##   parseNumbering("<w:numbering><w:abstractNum w:abstractNumId=\"0\"><w:lvl w:ilvl=\"0\"><w:numFmt w:val=\"decimal\"/><w:lvlText w:val=\"%1.\"/></w:lvl></w:abstractNum><w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num></w:numbering>").numIds["1"] → "0"
  ##   parseNumbering("<w:numbering><w:abstractNum w:abstractNumId=\"0\"><w:lvl w:ilvl=\"0\"><w:numFmt w:val=\"decimal\"/></w:lvl></w:abstractNum></w:numbering>").abstract["0"][0].numFmt → "decimal"
  ##   len(parseNumbering("мусор").numIds) → 0
  result.abstract = initTable[string, seq[ListLevel]]()
  result.numIds = initTable[string, string]()
  var root: XmlNode
  try:
    root = parseXml(xml)
  except CatchableError:
    return
  for an in directChildren(root, "w:abstractNum"):
    var levels = newSeq[ListLevel](9)
    for lvl in directChildren(an, "w:lvl"):
      let ilvl = try: parseInt(attr(lvl, "w:ilvl")) except ValueError: -1
      if ilvl notin 0 .. 8: continue
      levels[ilvl].numFmt = attrOf(firstChild(lvl, "w:numFmt"), "w:val")
      levels[ilvl].lvlText = attrOf(firstChild(lvl, "w:lvlText"), "w:val")
    result.abstract[attr(an, "w:abstractNumId")] = levels
  for num in directChildren(root, "w:num"):
    let ref0 = firstChild(num, "w:abstractNumId")
    if ref0 != nil: result.numIds[attr(num, "w:numId")] = attr(ref0, "w:val")

proc listMarker(numId, ilvlStr: string; abstract: AbstractNumTable;
                numIds: NumIdTable; counters: var Table[string, int]): string =
  ## Служебная: маркер элемента списка: «• », «1. », «a. », «iv. »; вложенность — отступом
  ## в два пробела на уровень. Счётчики хранятся в counters (по паре numId:уровень),
  ## счётчики более глубоких уровней сбрасываются.
  ##
  ## ПРИМЕРЫ
  ##   (var c = initTable[string, int](); listMarker("5", "0", initTable[string, seq[ListLevel]](), initTable[string, string](), c)) → "• "
  ##   (var c = initTable[string, int](); listMarker("5", "2", initTable[string, seq[ListLevel]](), initTable[string, string](), c)) → "    • "
  ##   (var c = initTable[string, int](); let (a, n) = parseNumbering("<w:numbering><w:abstractNum w:abstractNumId=\"0\"><w:lvl w:ilvl=\"0\"><w:numFmt w:val=\"decimal\"/></w:lvl></w:abstractNum><w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num></w:numbering>"); (listMarker("1", "0", a, n, c), listMarker("1", "0", a, n, c))) → ("1. ", "2. ")
  let
    ilvl = try: parseInt(ilvlStr) except ValueError: 0
    aId = getOrDefault(numIds, numId, "")
    levels = getOrDefault(abstract, aId, @[])
    indent = repeat("  ", clamp(ilvl, 0, 8))
  if ilvl notin 0 ..< len(levels): return indent & "• "
  let ll = levels[ilvl]
  if ll.numFmt in ["bullet", "none", ""]: return indent & "• "
  let key = numId & ":" & $ilvl
  counters[key] = getOrDefault(counters, key, 0) + 1
  for deeper in ilvl + 1 .. 8: del(counters, numId & ":" & $deeper)
  let n = counters[key]
  case ll.numFmt
  of "decimal": result = indent & $n & ". "
  of "lowerLetter": result = indent & toLetters(n) & ". "
  of "upperLetter": result = indent & toUpperAscii(toLetters(n)) & ". "
  of "lowerRoman": result = indent & toLowerAscii(toRoman(n)) & ". "
  of "upperRoman": result = indent & toRoman(n) & ". "
  else: result = indent & "• "

proc docxRunText(run: XmlNode; includeDeleted: bool): string =
  ## Служебная: текст одного run'а (w:r): w:t, табуляция → пробел, w:br → перенос
  ## (разрыв страницы → пустая строка); удалённый текст w:delText — только при includeDeleted.
  ##
  ## ПРИМЕРЫ
  ##   docxRunText(parseXml("<w:r><w:t>a</w:t><w:tab/><w:t>b</w:t><w:br/></w:r>"), false) → "a b\n"
  ##   docxRunText(parseXml("<w:r><w:delText>x</w:delText></w:r>"), false) → ""
  ##   docxRunText(parseXml("<w:r><w:delText>x</w:delText></w:r>"), true) → "x"
  for ch in items(run):
    if kind(ch) != xnElement: continue
    case tag(ch)
    of "w:t": add(result, innerText(ch))
    of "w:delText":
      if includeDeleted: add(result, innerText(ch))
    of "w:tab": add(result, ' ')
    of "w:noBreakHyphen": add(result, '-')
    of "w:br": add(result, (if attr(ch, "w:type") == "page": "\n\n" else: "\n"))
    else: discard

proc docxInlineText(node: XmlNode; includeDeleted: bool): string =
  ## Служебная: текст run'ов абзаца с учётом гиперссылок, вставок (w:ins), удалений
  ## (w:del — только при includeDeleted), смарт-тегов и content controls.
  ##
  ## ПРИМЕРЫ
  ##   docxInlineText(parseXml("<w:p><w:r><w:t>A</w:t></w:r><w:del><w:r><w:delText>B</w:delText></w:r></w:del><w:ins><w:r><w:t>C</w:t></w:r></w:ins></w:p>"), false) → "AC"
  ##   docxInlineText(parseXml("<w:p><w:r><w:t>A</w:t></w:r><w:del><w:r><w:delText>B</w:delText></w:r></w:del><w:ins><w:r><w:t>C</w:t></w:r></w:ins></w:p>"), true) → "ABC"
  ##   docxInlineText(parseXml("<w:p><w:hyperlink><w:r><w:t>ссылка</w:t></w:r></w:hyperlink></w:p>"), false) → "ссылка"
  for ch in items(node):
    if kind(ch) != xnElement: continue
    case tag(ch)
    of "w:r": add(result, docxRunText(ch, includeDeleted))
    of "w:hyperlink", "w:ins", "w:smartTag", "w:fldSimple", "w:moveTo", "w:customXml":
      add(result, docxInlineText(ch, includeDeleted))
    of "w:del":
      if includeDeleted: add(result, docxInlineText(ch, includeDeleted))
    of "w:sdt":
      let content = firstChild(ch, "w:sdtContent")
      if content != nil: add(result, docxInlineText(content, includeDeleted))
    else: discard

proc docxBlocks(node: XmlNode; abstract: AbstractNumTable; numIds: NumIdTable;
                counters: var Table[string, int]; includeDeleted: bool): string {.gcsafe.}

proc docxParagraph(para: XmlNode; abstract: AbstractNumTable; numIds: NumIdTable;
                   counters: var Table[string, int]; includeDeleted: bool): string =
  ## Служебная: абзац DOCX → строка с «\n» на конце; заголовки (Heading1…9) отделяются
  ## пустой строкой сверху, элементы списков получают маркер (listMarker), пустой
  ## абзац — просто «\n».
  ##
  ## ПРИМЕРЫ
  ##   (var c = initTable[string, int](); docxParagraph(parseXml("<w:p><w:r><w:t>Текст</w:t></w:r></w:p>"), initTable[string, seq[ListLevel]](), initTable[string, string](), c, false)) → "Текст\n"
  ##   (var c = initTable[string, int](); docxParagraph(parseXml("<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr><w:r><w:t>Глава</w:t></w:r></w:p>"), initTable[string, seq[ListLevel]](), initTable[string, string](), c, false)) → "\nГлава\n"
  ##   (var c = initTable[string, int](); docxParagraph(parseXml("<w:p/>"), initTable[string, seq[ListLevel]](), initTable[string, string](), c, false)) → "\n"
  let
    pPr = firstChild(para, "w:pPr")
    style = attrOf(firstChild(pPr, "w:pStyle"), "w:val")
    numPr = firstChild(pPr, "w:numPr")
    numId = attrOf(firstChild(numPr, "w:numId"), "w:val")
    ilvl = attrOf(firstChild(numPr, "w:ilvl"), "w:val")
    body = strip(docxInlineText(para, includeDeleted))
  if len(body) == 0: return "\n"
  let marker = (if len(numId) > 0 and numId != "0":
                  listMarker(numId, (if len(ilvl) == 0: "0" else: ilvl), abstract, numIds, counters)
                else: "")
  result = (if style in HeadingStyles: "\n" else: "") & marker & body & "\n"

proc docxTable(tbl: XmlNode; abstract: AbstractNumTable; numIds: NumIdTable;
               counters: var Table[string, int]; includeDeleted: bool): string =
  ## Служебная: таблица DOCX: ячейки через CellMark (в итоге — TAB), строки через перевод строки;
  ## переводы строк внутри ячейки заменяются пробелом.
  ##
  ## ПРИМЕРЫ
  ##   (var c = initTable[string, int](); docxTable(parseXml("<w:tbl><w:tr><w:tc><w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>B</w:t></w:r></w:p></w:tc></w:tr><w:tr><w:tc><w:p><w:r><w:t>C</w:t></w:r></w:p></w:tc></w:tr></w:tbl>"), initTable[string, seq[ListLevel]](), initTable[string, string](), c, false)) → "A\x1FB\nC\n"
  var rows: seq[string] = @[]
  for tr in directChildren(tbl, "w:tr"):
    var cells: seq[string] = @[]
    for tc in directChildren(tr, "w:tc"):
      let text = docxBlocks(tc, abstract, numIds, counters, includeDeleted)
      add(cells, strip(multiReplace(text, ("\n", " "), ($CellMark, " "))))
      # объединённая по горизонтали ячейка занимает несколько колонок
      let
        span = attrOf(firstChild(firstChild(tc, "w:tcPr"), "w:gridSpan"), "w:val")
        width = try: parseInt(span) except ValueError: 1
      for _ in 2 .. min(width, 64): add(cells, "")
    add(rows, join(cells, $CellMark))
  result = join(rows, "\n") & "\n"

proc docxBlocks(node: XmlNode; abstract: AbstractNumTable; numIds: NumIdTable;
                counters: var Table[string, int]; includeDeleted: bool): string =
  ## Служебная: абзацы, таблицы и content controls — прямые потомки node (w:body,
  ## w:tc, w:footnote…), одним текстом. Взаимно рекурсивна с docxTable.
  ##
  ## ПРИМЕРЫ
  ##   (var c = initTable[string, int](); docxBlocks(parseXml("<w:body><w:p><w:r><w:t>Раз</w:t></w:r></w:p><w:p><w:r><w:t>Два</w:t></w:r></w:p></w:body>"), initTable[string, seq[ListLevel]](), initTable[string, string](), c, false)) → "Раз\nДва\n"
  ##   (var c = initTable[string, int](); docxBlocks(XmlNode(nil), initTable[string, seq[ListLevel]](), initTable[string, string](), c, false)) → ""
  if node == nil: return ""
  for ch in items(node):
    if kind(ch) != xnElement: continue
    case tag(ch)
    of "w:p": add(result, docxParagraph(ch, abstract, numIds, counters, includeDeleted))
    of "w:tbl": add(result, docxTable(ch, abstract, numIds, counters, includeDeleted))
    of "w:sdt":
      let content = firstChild(ch, "w:sdtContent")
      if content != nil: add(result, docxBlocks(content, abstract, numIds, counters, includeDeleted))
    else: discard

proc readDocx*(FN: string; includeDeleted: bool = false;
               extras: DocExtras = {}): string =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Текст DOCX: абзацы, заголовки, списки (с настоящей нумерацией), таблицы (TSV),
  ## сноски и концевые сноски. Колонтитулы, комментарии и рисунки не извлекаются.
  ## includeDeleted — включать текст, удалённый в режиме правки. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readDocx("отчёт.docx")                 "Заголовок\n\nОбычный абзац\n\n1. Пункт\n\n2. Пункт два\n\nЯч1\tЯч2\n\nТекст сноски"
  ##   ⇒ readDocx("отчёт.docx", true)           то же + текст, удалённый правками
  ##   ⇒ readDocx("не_docx.zip")                бросает TextError: «readDocx: нет word/document.xml…»
  let reader = openZip(FN, "readDocx")
  defer: close(reader)
  let
    paths = zipPaths(reader)
    docPath = zipFind(reader, paths, "word/document.xml")
  if len(docPath) == 0:
    raise newException(TextError, "readDocx: нет word/document.xml в «" & FN & "»")
  var
    abstract = initTable[string, seq[ListLevel]]()
    numIds = initTable[string, string]()
    counters = initTable[string, int]()
    buf = newStringOfCap(128 * 1024)
  let numPath = zipFind(reader, paths, "word/numbering.xml")
  if len(numPath) > 0:
    (abstract, numIds) = parseNumbering(zipEntry(reader, numPath))
  var root: XmlNode
  try:
    root = parseXml(zipEntry(reader, docPath), {reportWhitespace})
  except CatchableError:
    raise newException(TextError, "readDocx: не удалось разобрать document.xml в «" & FN & "»")
  add(buf, docxBlocks(firstChild(root, "w:body"), abstract, numIds, counters, includeDeleted))
  for (part, itemTag) in [("word/footnotes.xml", "w:footnote"), ("word/endnotes.xml", "w:endnote")]:
    let p = zipFind(reader, paths, part)
    if len(p) == 0: continue
    var notes = ""
    try:
      for note in directChildren(parseXml(zipEntry(reader, p), {reportWhitespace}), itemTag):
        if (try: parseInt(attr(note, "w:id")) except ValueError: -1) <= 0: continue  # служебные
        add(notes, docxBlocks(note, abstract, numIds, counters, includeDeleted))
    except CatchableError:
      continue
    if len(strip(notes)) > 0: add(buf, "\n\n" & notes)
  var headers = ""
  for path in sorted(paths):
    let
      low = toLowerAscii(path)
      isHeader = exHeaders in extras and endsWith(low, ".xml") and
                 (startsWith(low, "word/header") or startsWith(low, "word/footer"))
      isComment = exComments in extras and low == "word/comments.xml"
    if not (isHeader or isComment): continue
    try:
      let part = parseXml(zipEntry(reader, path), {reportWhitespace})
      if isHeader:
        add(headers, docxBlocks(part, abstract, numIds, counters, includeDeleted))
      else:
        for item in directChildren(part, "w:comment"):
          add(buf, "\n" & docxBlocks(item, abstract, numIds, counters, includeDeleted))
    except XmlError:
      continue
  add(buf, "\n" & uniqueLines(headers))
  if exCharts in extras:
    add(buf, "\n")
    extraParts(reader, paths, "word/charts/chart", ChartBreaks, buf)
  result = normalizeParagraphs(buf)
