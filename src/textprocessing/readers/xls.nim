## TextProcessing: XLS (BIFF5/BIFF8).

import unicode, tables, sets, algorithm, times, std/[critbits]
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree
import common, ooxml
import ../charsets, ../ole, ../runes, ../types

# --- XLS (Excel 5/95 и 97–2003, формат BIFF) -----------------------------------------
#
# Поток Workbook (Book) — цепочка записей «код (2 байта), длина (2), данные».
# Сначала идут общие сведения книги (кодировка, форматы, список листов, таблица
# общих строк SST), затем листы, каждый между BOF и EOF. Запись длиннее 8224 байт
# продолжается записями CONTINUE.

type
  BiffData = object
    ## Данные записи вместе с продолжениями CONTINUE и позиция чтения в них.
    parts: seq[string]
    part, at: int

  XlsCell = tuple[row, col: int, value: string]

  XlsBook = object
    ## Общие сведения книги, нужные для разбора ячеек.
    biff8: bool                    ## BIFF8 (Excel 97+) или BIFF5 (Excel 5/95)
    cp: int                        ## кодовая страница строк BIFF5
    date1904: bool                 ## даты отсчитываются от 1904 года
    formats: Table[int, string]    ## номер формата → строка формата
    xf: seq[int]                   ## стиль ячейки → номер формата
    dates: seq[bool]               ## стиль ячейки → это дата?
    shared: seq[string]            ## общие строки (SST)

proc biffByte(d: var BiffData): int =
  ## Служебная: очередной байт, с переходом в следующую часть; конец — 0.
  while d.part < len(d.parts) and d.at >= len(d.parts[d.part]):
    inc(d.part)
    d.at = 0
  if d.part >= len(d.parts): return 0
  result = ord(d.parts[d.part][d.at])
  inc(d.at)

proc biffNum(d: var BiffData; n: int): int =
  ## Служебная: целое little-endian из n байтов.
  for k in 0 ..< n: result = result or (biffByte(d) shl (8 * k))

proc biffString(d: var BiffData; lenBytes: int; book: XlsBook): string =
  ## Служебная: строка BIFF. BIFF8: длина, флаги, символы (по байту или UTF-16LE);
  ## если символы переходят в CONTINUE, там им предшествует новый байт флагов.
  ## BIFF5: длина и байты в кодовой странице книги.
  let count = biffNum(d, lenBytes)
  if not book.biff8:
    var raw = ""
    for _ in 1 .. count: add(raw, chr(biffByte(d)))
    return decodeCodepage(raw, book.cp)
  let flags = biffByte(d)
  var
    wide = (flags and 1) != 0
    runs = 0
    ext = 0
    lead = 0
  if (flags and 8) != 0: runs = biffNum(d, 2)     # участки форматирования
  if (flags and 4) != 0: ext = biffNum(d, 4)      # фонетика и пр.
  for _ in 1 .. count:
    if d.part >= len(d.parts): break
    if d.at >= len(d.parts[d.part]):
      inc(d.part)
      d.at = 0
      wide = (biffByte(d) and 1) != 0
    var code = biffNum(d, if wide: 2 else: 1)
    if code in 0xD800 .. 0xDBFF:
      lead = code
      continue
    if code in 0xDC00 .. 0xDFFF and lead != 0:
      code = 0x10000 + ((lead - 0xD800) shl 10) + (code - 0xDC00)
    lead = 0
    putRune(result, code)
  for _ in 1 .. min(runs * 4 + ext, 1 shl 20): discard biffByte(d)

proc biffRecord(data: string; at: var int; d: var BiffData): int =
  ## Служебная: читает запись с позиции at (вместе с CONTINUE), сдвигает at и
  ## возвращает код записи; -1 — поток кончился.
  if at + 4 > len(data): return -1
  result = le(data, at, 2)
  var length = le(data, at + 2, 2)
  d = BiffData(parts: @[substr(data, at + 4, at + 3 + length)])
  inc(at, 4 + length)
  while at + 4 <= len(data) and le(data, at, 2) == 0x003C:
    length = le(data, at + 2, 2)
    add(d.parts, substr(data, at + 4, at + 3 + length))
    inc(at, 4 + length)

proc xlsNumber(v: float; style: int; book: XlsBook): string =
  ## Служебная: число ячейки → текст с учётом формата даты. Не-число (так
  ## выглядят повреждённые данные) → "#NUM!".
  if v != v: return "#NUM!"
  var s = $v
  if endsWith(s, ".0"): setLen(s, len(s) - 2)
  if style >= 0 and style < len(book.dates) and book.dates[style]:
    return serialDate(s, book.date1904)
  result = s

func rkValue(rk: int): float =
  ## Служебная: сжатое число RK (бит 0 — «делить на 100», бит 1 — целое).
  ##
  ## ПРИМЕРЫ
  ##   rkValue(0x0000000A) → 2.0
  ##   rkValue(0x3FF00000) → 1.0
  if (rk and 2) != 0:
    result = float(ashr(cast[int32](uint32(rk)), 2))
  else:
    result = cast[float64](uint64(rk and 0xFFFF_FFFC) shl 32)
  if (rk and 1) != 0 and result == result: result = result / 100

func xlsError(code: int): string =
  ## Служебная: код ошибки ячейки → запись Excel (как в readXlsx).
  ##
  ## ПРИМЕРЫ
  ##   xlsError(0x07) → "#DIV/0!"
  ##   xlsError(0x2A) → "#N/A"
  case code
  of 0x00: "#NULL!"
  of 0x07: "#DIV/0!"
  of 0x0F: "#VALUE!"
  of 0x17: "#REF!"
  of 0x1D: "#NAME?"
  of 0x24: "#NUM!"
  of 0x2A: "#N/A"
  else: ""

proc xlsSheet(data: string; start: int; book: XlsBook; buf: var string) =
  ## Служебная: ячейки одного листа → строки TSV (только непустые ячейки).
  var
    at = start
    d: BiffData
    depth = 0                        # вложенные BOF — диаграммы внутри листа
    cells: seq[XlsCell] = @[]
    pending: tuple[row, col: int] = (-1, -1)   # формула, ждущая запись STRING
    total = 0

  template put(r, c: int; text: string) =
    let v = text
    if len(v) > 0 and total < MaxOfficeTextBytes:
      add(cells, (r, c, multiReplace(v, ("\r", ""), ("\n", " "), ("\t", " "))))
      inc(total, len(v))

  while true:
    let code = biffRecord(data, at, d)
    if code < 0: break
    if code in [0x0809, 0x0009, 0x0209, 0x0409]:
      inc(depth)
      continue
    if code == 0x000A:
      dec(depth)
      if depth <= 0: break
      continue
    if depth != 1: continue
    case code
    of 0x00FD, 0x0203, 0x027E, 0x0204, 0x00D6, 0x0205, 0x0006:
      let
        row = biffNum(d, 2)
        col = biffNum(d, 2)
        style = biffNum(d, 2)
      case code
      of 0x00FD:                                      # LABELSST
        let k = biffNum(d, 4)
        if k >= 0 and k < len(book.shared): put(row, col, book.shared[k])
      of 0x0203:                                      # NUMBER
        let bits = uint64(biffNum(d, 4)) or (uint64(biffNum(d, 4)) shl 32)
        put(row, col, xlsNumber(cast[float64](bits), style, book))
      of 0x027E:                                      # RK
        put(row, col, xlsNumber(rkValue(biffNum(d, 4)), style, book))
      of 0x0204, 0x00D6:                              # LABEL, RSTRING
        put(row, col, biffString(d, 2, book))
      of 0x0205:                                      # BOOLERR: логическое или ошибка
        let v = biffByte(d)
        if biffByte(d) == 0: put(row, col, if v != 0: "TRUE" else: "FALSE")
        else: put(row, col, xlsError(v))
      else:                                           # FORMULA: сохранённый результат
        let
          lo = biffNum(d, 4)
          hi = biffNum(d, 4)
        if (hi shr 16) == 0xFFFF:
          case lo and 0xFF
          of 0: pending = (row, col)
          of 1: put(row, col, if ((lo shr 16) and 0xFF) != 0: "TRUE" else: "FALSE")
          of 2: put(row, col, xlsError((lo shr 16) and 0xFF))
          else: discard
        else:
          put(row, col, xlsNumber(cast[float64](uint64(lo) or (uint64(hi) shl 32)),
                                  style, book))
    of 0x00BD:                                        # MULRK: ряд чисел в строке
      let
        row = biffNum(d, 2)
        col = biffNum(d, 2)
      for k in 0 ..< max(0, len(d.parts[0]) - 6) div 6:
        let style = biffNum(d, 2)
        put(row, col + k, xlsNumber(rkValue(biffNum(d, 4)), style, book))
    of 0x0207:                                        # STRING — результат формулы
      if pending.row >= 0: put(pending.row, pending.col, biffString(d, 2, book))
      pending = (-1, -1)
    else: discard

  sort(cells, proc(x, y: XlsCell): int =
    if x.row != y.row: cmp(x.row, y.row) else: cmp(x.col, y.col))
  var col = 0
  for k in 0 ..< len(cells):
    if k > 0 and cells[k].row != cells[k - 1].row:
      add(buf, '\n')
      col = 0
    if k > 0 and cells[k].row == cells[k - 1].row and cells[k].col == col: add(buf, '\t')
    add(buf, repeat('\t', max(0, cells[k].col - col)))
    col = cells[k].col
    add(buf, cells[k].value)
  if len(cells) > 0: add(buf, '\n')

proc readXls*(FN: string): string =
  ## Текст XLS (Excel 5, 95, 97–2003) без внешних программ, в том же виде, что и
  ## readXlsx: для каждого листа — название и строки (TSV, только непустые ячейки).
  ## У формул берётся сохранённый результат, даты — «гггг-мм-дд». Примечания и
  ## диаграммы не извлекаются. Зашифрованный файл — UnsupportedFormatError.
  ## Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readXls("смета.xls")    "Смета\nРабота\tСрок\nБетон\t2026-12-22"
  var data: string
  block:
    var o = openOle(FN)
    defer: close(o)
    data = oleStream(o, "Workbook")
    if len(data) == 0: data = oleStream(o, "Book")
  if len(data) < 8:
    raise newException(UnsupportedFormatError, "readXls: нет потока Workbook в «" & FN & "»")
  var
    book = XlsBook(cp: 1252, formats: initTable[int, string]())
    sheets: seq[tuple[name: string, at: int]] = @[]
    at = 0
    d: BiffData
  if biffRecord(data, at, d) != 0x0809:
    raise newException(UnsupportedFormatError, "readXls: неподдерживаемая версия BIFF: «" & FN & "»")
  book.biff8 = biffNum(d, 2) >= 0x0600
  while true:
    let code = biffRecord(data, at, d)
    if code < 0 or code == 0x000A: break              # конец общих сведений
    case code
    of 0x002F:                                        # FILEPASS
      raise newException(UnsupportedFormatError, "readXls: файл зашифрован: «" & FN & "»")
    of 0x0042:                                        # CODEPAGE
      let cp = biffNum(d, 2)
      if cp != 1200:
        book.cp = if cp == 32769: 1252 elif cp == 32768: 10000 else: cp
    of 0x0022: book.date1904 = biffNum(d, 2) == 1     # DATEMODE
    of 0x041E:                                        # FORMAT
      let id = biffNum(d, 2)
      book.formats[id] = biffString(d, (if book.biff8: 2 else: 1), book)
    of 0x00E0:                                        # XF — стиль ячейки
      discard biffNum(d, 2)
      add(book.xf, biffNum(d, 2))
    of 0x0085:                                        # BOUNDSHEET
      let
        start = biffNum(d, 4)
        kind = biffNum(d, 2) shr 8
        name = biffString(d, 1, book)
      if kind == 0: add(sheets, (name, start))        # только обычные листы
    of 0x00FC:                                        # SST
      discard biffNum(d, 4)
      let count = biffNum(d, 4)
      for _ in 1 .. count:
        if d.part >= len(d.parts) or
            (d.part == high(d.parts) and d.at >= len(d.parts[d.part])): break
        add(book.shared, biffString(d, 2, book))
    else: discard
  for id in book.xf:
    add(book.dates, isDateFormat(id, getOrDefault(book.formats, id)))
  var buf = newStringOfCap(128 * 1024)
  for sheet in sheets:
    if len(buf) >= MaxOfficeTextBytes: break
    add(buf, sheet.name & "\n")
    xlsSheet(data, sheet.at, book, buf)
    add(buf, '\n')
  result = strip(buf)
