## TextProcessing: XLSX и PPTX.

import unicode, tables, times
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import zippy/ziparchives
import common
import ../cleaning, ../runes, ../types

func isDateFormat*(id: int; code: string): bool =
  ## Служебная: числовой формат ячейки XLSX означает дату или время.
  if id in 14 .. 22 or id in 45 .. 47: return true
  var
    quoted = false
    bracket = false
  for c in code:
    case c
    of '"': quoted = not quoted
    of '[': bracket = true
    of ']': bracket = false
    of 'y', 'Y', 'd', 'D', 'h', 'H':
      if not quoted and not bracket: return true
    else: discard

proc dateStyles(data: string): seq[bool] =
  ## Служебная: для каждого стиля ячейки (cellXfs) — дата это или нет.
  var
    codes = initTable[int, string]()
    inXfs = false
  for ev in xmlEvents(data):
    let name = localName(ev.name)
    if ev.part == xpOpen:
      if name == "numFmt":
        let id = try: parseInt(attrValueOf(ev.attrs, "numFmtId")) except ValueError: -1
        codes[id] = attrValueOf(ev.attrs, "formatCode")
      elif name == "cellXfs": inXfs = true
      elif name == "xf" and inXfs:
        let id = try: parseInt(attrValueOf(ev.attrs, "numFmtId")) except ValueError: 0
        add(result, isDateFormat(id, getOrDefault(codes, id)))
    elif ev.part == xpClose and name == "cellXfs": inXfs = false

proc serialDate*(raw: string; date1904: bool): string =
  ## Служебная: порядковый номер даты Excel → «гггг-мм-дд» (или «чч:мм» для
  ## времени без даты). Не число — возвращается как есть.
  var v: float
  try:
    v = parseFloat(raw)
  except ValueError:
    return raw
  if not (v >= 0 and v <= 2_958_465): return raw     # так отсекается и NaN
  let minutes = int(v * 1440 + 0.5)
  if minutes < 1440:
    return intToStr(minutes div 60, 2) & ":" & intToStr(minutes mod 60, 2)
  let
    shift = if date1904: 1462 else: 0
    moment = dateTime(1899, mDec, 30, zone = utc()) +
             initDuration(days = minutes div 1440 + shift)
  result = format(moment, "yyyy-MM-dd")

func decodeOoxmlEscapes(s: string): string =
  ## Служебная: OOXML записывает управляющие символы как _xHHHH_ (например,
  ## _x000D_ — возврат каретки).
  ##
  ## ПРИМЕРЫ
  ##   decodeOoxmlEscapes("a_x000D_b") → "a\rb"
  ##   decodeOoxmlEscapes("_x005F_x0041_") → "_x0041_"
  ##   decodeOoxmlEscapes("имя_x1") → "имя_x1"
  result = newStringOfCap(len(s))
  var i = 0
  while i < len(s):
    if s[i] == '_' and i + 6 < len(s) and s[i + 1] == 'x' and s[i + 6] == '_' and
        allCharsInSet(substr(s, i + 2, i + 5), HexDigits):
      putRune(result, parseHexInt(substr(s, i + 2, i + 5)))
      inc(i, 7)
    else:
      add(result, s[i])
      inc(i)

proc sharedStrings(data: string): seq[string] =
  ## Служебная: общие строки XLSX (фонетические подсказки rPh пропускаются).
  var
    cur = ""
    inText = false
    skip = 0
  for ev in xmlEvents(data):
    case ev.part
    of xpOpen:
      case localName(ev.name)
      of "si": cur = ""
      of "rPh": inc(skip)
      of "t": inText = true
      else: discard
    of xpClose:
      case localName(ev.name)
      of "si": add(result, cur)
      of "rPh": dec(skip)
      of "t": inText = false
      else: discard
    of xpText:
      if inText and skip == 0: add(cur, ev.name)

func xlsxColumn(address: string): int =
  ## Номер столбца (с нуля) из адреса вида "C5"; -1 — адреса нет.
  var n = 0
  for c in address:
    if c notin {'A' .. 'Z'} or n > 16384: break
    n = n * 26 + ord(c) - ord('A') + 1
  result = min(n, 16384) - 1

proc readXlsx*(FN: string; extras: DocExtras = {}): string =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Текст XLSX/XLSM: для каждого листа — его название и строки (TSV, только
  ## непустые ячейки). У формул берётся сохранённый результат, даты — «гггг-мм-дд».
  ## Примечания и диаграммы не извлекаются. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readXlsx("смета.xlsx")    "Смета\nРабота\tСрок\nБетон\t2026-12-22"
  let reader = openZip(FN, "readXlsx")
  defer: close(reader)
  let
    paths = zipPaths(reader)
    book = zipText(reader, paths, "xl/workbook.xml")
  if len(book) == 0:
    raise newException(TextError, "readXlsx: нет xl/workbook.xml в «" & FN & "»")
  let
    rels = relTargets(zipText(reader, paths, "xl/_rels/workbook.xml.rels"), "xl")
    shared = sharedStrings(zipText(reader, paths, "xl/sharedStrings.xml"))
    isDate = dateStyles(zipText(reader, paths, "xl/styles.xml"))
  var
    sheets: seq[tuple[name, id: string]] = @[]
    date1904 = false
    buf = newStringOfCap(128 * 1024)
  for ev in xmlEvents(book):
    if ev.part != xpOpen: continue
    case localName(ev.name)
    of "workbookPr": date1904 = attrValueOf(ev.attrs, "date1904") in ["1", "true"]
    of "sheet": add(sheets, (attrValueOf(ev.attrs, "name"), relIdOf(ev.attrs)))
    else: discard
  for sheet in sheets:
    if len(buf) >= MaxOfficeTextBytes: break
    let data = zipText(reader, paths, getOrDefault(rels, sheet.id).path)
    add(buf, sheet.name & "\n")
    var
      cells: seq[string] = @[]
      value = ""
      cellType = ""
      style = 0
      column = -1
      inValue = false
      phonetic = 0              # внутри rPh — фонетическая подсказка, не текст
    for ev in xmlEvents(data):
      case ev.part
      of xpOpen:
        case localName(ev.name)
        of "c":
          cellType = attrValueOf(ev.attrs, "t")
          column = xlsxColumn(attrValueOf(ev.attrs, "r"))
          style = try: parseInt(attrValueOf(ev.attrs, "s")) except ValueError: 0
          value = ""
        of "v", "t": inValue = true
        of "rPh": inc(phonetic)
        else: discard
      of xpText:
        if inValue and phonetic == 0: add(value, ev.name)
      of xpClose:
        case localName(ev.name)
        of "v", "t": inValue = false
        of "rPh": dec(phonetic)
        of "c":
          if len(value) == 0: continue
          if cellType == "s":
            let k = try: parseInt(value) except ValueError: -1
            value = if k >= 0 and k < len(shared): shared[k] else: ""
          elif cellType == "b":
            value = if value == "1": "TRUE" else: "FALSE"
          elif cellType in ["", "n"] and style >= 0 and style < len(isDate) and isDate[style]:
            value = serialDate(value, date1904)
          value = multiReplace(decodeOoxmlEscapes(value),
                               ("\r", ""), ("\n", " "), ("\t", " "))
          if len(value) > 0:
            while len(cells) < column: add(cells, "")
            add(cells, value)
        of "row":
          if len(cells) > 0:
            add(buf, join(cells, "\t") & "\n")
            cells = @[]
          if len(buf) >= MaxOfficeTextBytes: break
        else: discard
    add(buf, '\n')
  if exComments in extras: extraParts(reader, paths, "xl/comments", ["comment"], buf)
  if exCharts in extras: extraParts(reader, paths, "xl/charts/chart", ChartBreaks, buf)
  result = strip(buf)

proc drawingText(data: string; buf: var string) =
  ## Служебная: текст слайда или заметок PPTX (DrawingML). Поля (номер слайда,
  ## дата) и запасная копия mc:Fallback пропускаются.
  var
    line = ""
    skip = 0
    cell = 0
    inText = false
  for ev in xmlEvents(data):
    let name = localName(ev.name)
    case ev.part
    of xpOpen:
      case name
      of "fld", "Fallback", "tabLst": inc(skip)
      of "t": inText = true
      of "tc": inc(cell)
      of "tab":
        if skip == 0: add(line, '\t')
      of "br":
        if skip == 0: add(line, (if cell > 0: ' ' else: '\n'))
      else: discard
    of xpText:
      if inText and skip == 0: add(line, ev.name)
    of xpClose:
      case name
      of "fld", "Fallback", "tabLst": dec(skip)
      of "t": inText = false
      of "p":
        if cell > 0:
          add(line, ' ')
        else:
          if len(strip(line)) > 0: add(buf, line & "\n")
          line = ""
      of "tc":
        dec(cell)
        line = strip(line, leading = false, chars = {' '}) & CellMark
      of "tr":
        if len(strip(line)) > 0: add(buf, strip(line) & "\n")
        line = ""
      else: discard

proc readPptx*(FN: string; extras: DocExtras = {}): string =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Текст PPTX/PPTM/PPSX по слайдам в порядке показа, вместе с заметками
  ## докладчика. Таблицы — TSV. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readPptx("доклад.pptx")    "Заголовок\nПункт\n\nЗаметка докладчика"
  let reader = openZip(FN, "readPptx")
  defer: close(reader)
  let
    paths = zipPaths(reader)
    pres = zipText(reader, paths, "ppt/presentation.xml")
  if len(pres) == 0:
    raise newException(TextError, "readPptx: нет ppt/presentation.xml в «" & FN & "»")
  let rels = relTargets(zipText(reader, paths, "ppt/_rels/presentation.xml.rels"), "ppt")
  var buf = newStringOfCap(64 * 1024)
  for ev in xmlEvents(pres):
    if ev.part != xpOpen or localName(ev.name) != "sldId": continue
    if len(buf) >= MaxOfficeTextBytes: break
    let slide = getOrDefault(rels, relIdOf(ev.attrs)).path
    if len(slide) == 0: continue
    drawingText(zipText(reader, paths, slide), buf)
    let
      cut = rfind(slide, '/')
      dir = substr(slide, 0, cut - 1)
      own = zipText(reader, paths, dir & "/_rels/" & substr(slide, cut + 1) & ".rels")
    for rel in values(relTargets(own, dir)):
      if endsWith(rel.kind, "/notesSlide"):
        drawingText(zipText(reader, paths, rel.path), buf)
    add(buf, '\n')
  if exComments in extras: extraParts(reader, paths, "ppt/comments/", ["cm"], buf)
  if exCharts in extras: extraParts(reader, paths, "ppt/charts/chart", ChartBreaks, buf)
  result = normalizeParagraphs(buf)
