## TextProcessing: DOC (Word 6–2003).

import unicode, tables, sets, algorithm
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import common
import ../charsets, ../cleaning, ../ole, ../runes, ../types

# --- DOC (Word 6/95 и Word 97–2003) --------------------------------------------------
#
# Поток WordDocument начинается с FIB — «оглавления» файла. Символы документа
# пронумерованы подряд (CP): основной текст, затем сноски, колонтитулы,
# комментарии, концевые сноски и надписи. Где лежит каждый отрезок CP, говорит
# таблица кусков (piece table): в Word 97+ она в потоке 0Table или 1Table, в
# Word 6/95 — в самом WordDocument (а без «быстрого сохранения» её нет: текст идёт
# одним куском). Кусок записан однобайтово либо в UTF-16LE.

type
  DocPiece = object
    ## Кусок текста: символы [first, last) лежат в WordDocument с байта at.
    first, last, at: int
    wide: bool            ## true — UTF-16LE, false — по байту на символ

  DocText = object
    ## Накопитель текста: результат и стек вложенных полей (оглавление,
    ## гиперссылки, номера страниц). У поля есть команда (не выводится) и результат.
    buf: string
    fields: seq[bool]     ## true — сейчас внутри команды этого поля
    commands: int         ## сколько элементов fields равны true
    lead: int             ## первая половина суррогатной пары
    cellMark: bool        ## предыдущим символом был конец ячейки таблицы

func docCodepage(lid: int): int =
  ## Служебная: язык документа (LCID) → кодовая страница для Word 6/95.
  ##
  ## ПРИМЕРЫ
  ##   docCodepage(0x0419) → 1251
  ##   docCodepage(0x040C) → 1252
  case lid and 0x3FF
  of 0x19, 0x22, 0x23, 0x02, 0x2F: 1251
  of 0x05, 0x0E, 0x15, 0x18, 0x1A, 0x1B, 0x24: 1250
  of 0x08: 1253
  of 0x1F: 1254
  of 0x0D: 1255
  of 0x01: 1256
  of 0x25, 0x26, 0x27: 1257
  of 0x11: 932
  of 0x12: 949
  else: 1252

proc docSymbol(t: var DocText; code: int; rowEnd: bool) =
  ## Служебная: один символ DOC → текст. Коды меньше 0x20 у Word служебные.
  ## rowEnd — по разметке абзацев известно, что это конец строки таблицы.
  case code
  of 0x13:                               # начало поля
    add(t.fields, true)
    inc(t.commands)
  of 0x14:                               # дальше — результат поля
    if len(t.fields) > 0 and t.fields[^1]:
      t.fields[^1] = false
      dec(t.commands)
  of 0x15:                               # конец поля
    if len(t.fields) > 0 and pop(t.fields): dec(t.commands)
  elif t.commands == 0:
    t.cellMark = false
    case code
    of 0x07:
      # Ячейка — TAB; метка конца строки (или вторая подряд) — новая строка.
      if rowEnd: add(t.buf, '\n')
      else:
        add(t.buf, CellMark)
        t.cellMark = true
    of 0x0D, 0x0B, 0x0E, 0x0A: add(t.buf, '\n')
    of 0x0C: add(t.buf, "\n\n")
    of 0x09: add(t.buf, '\t')
    of 0x1E: add(t.buf, '-')             # неразрывный дефис
    of 0x00 .. 0x06, 0x08, 0x0F .. 0x1D, 0x1F: discard
    else:
      if code in 0xD800 .. 0xDBFF:
        t.lead = code
      elif code in 0xDC00 .. 0xDFFF and t.lead != 0:
        putRune(t.buf, 0x10000 + ((t.lead - 0xD800) shl 10) + (code - 0xDC00))
        t.lead = 0
      else:
        putRune(t.buf, code)

func sprmLength(data: string; at, code: int): int =
  ## Служебная: длина операнда sprm (поле spra кода задаёт его тип).
  case code shr 13
  of 0, 1: 1
  of 2, 4, 5: 2
  of 3: 4
  of 7: 3
  else:
    if code == 0xD608: le(data, at, 2) + 1        # определение таблицы
    else: le(data, at, 1) + 1

type
  DocLevel = object
    start, nfc: int
    text: seq[int]                ## шаблон номера; значения 0..8 — номер уровня

  DocList = object
    lsid: int
    levels: array[9, DocLevel]
    restart: array[9, bool]       ## уровень начинает счёт заново

  DocNum = tuple[ilfo, ilvl: int]  ## -1 — свойство не задано

  DocParas = object
    rowEnds: HashSet[int]          ## смещения концов строк таблиц
    nums: Table[int, DocNum]       ## смещение конца абзаца → его список

proc docLevel(table: string; p: var int): DocLevel =
  result = DocLevel(start: le(table, p, 4), nfc: le(table, p + 4, 1))
  inc(p, 28 + le(table, p + 25, 1) + le(table, p + 24, 1))
  let count = le(table, p, 2)
  inc(p, 2)
  for k in 0 ..< min(count, 64): add(result.text, le(table, p + 2 * k, 2))
  inc(p, 2 * count)

proc docLists(main, table: string; fc: int): seq[DocList] =
  ## Списки документа в порядке ссылок абзацев на них (PlfLfo поверх PlfLst).
  let
    lst = le(main, fc + 73 * 8, 4)
    lfo = le(main, fc + 74 * 8, 4)
    lfoSize = le(main, fc + 74 * 8 + 4, 4)
  if le(main, fc + 73 * 8 + 4, 4) < 2 or lfoSize < 4: return
  let count = min(le(table, lst, 2), 2047)
  var
    bases = initTable[int, DocList]()
    p = lst + 2 + count * 28
  for k in 0 ..< count:
    if p >= len(table): break
    let at = lst + 2 + k * 28
    var list = DocList(lsid: le(table, at, 4))
    for i in 0 ..< (if (le(table, at + 26, 1) and 1) != 0: 1 else: 9):
      list.levels[i] = docLevel(table, p)
    bases[list.lsid] = list
  let lfoCount = min(le(table, lfo, 4), 2047)
  p = lfo + 4 + lfoCount * 16
  for k in 0 ..< lfoCount:
    let at = lfo + 4 + k * 16
    var list = getOrDefault(bases, le(table, at, 4))
    inc(p, 4)
    for _ in 1 .. min(le(table, at + 12, 1), 9):
      let
        start = le(table, p, 4)
        bits = le(table, p + 4, 4)
        ilvl = min(bits and 0xF, 8)
      inc(p, 8)
      if (bits and 0x10) != 0: list.restart[ilvl] = true
      if (bits and 0x20) != 0: list.levels[ilvl] = docLevel(table, p)
      elif (bits and 0x10) != 0: list.levels[ilvl].start = start
    add(result, list)

proc docNumSprms(data: string; first, stop: int; num: var DocNum; rowEnd: var bool) =
  var p = first
  while p + 2 < stop:
    let code = le(data, p, 2)
    inc(p, 2)
    if code == 0x2417 and le(data, p, 1) == 1: rowEnd = true
    elif code == 0x460B: num.ilfo = le(data, p, 2)
    elif code == 0x260A: num.ilvl = le(data, p, 1)
    inc(p, sprmLength(data, p, code))

proc docStyleNums(main, table: string; fc: int): seq[DocNum] =
  ## Списки, назначенные стилями абзацев, с учётом наследования стилей.
  let
    at = le(main, fc + 8, 4)
    size = le(main, fc + 12, 4)
  if size < 6 or at + size > len(table): return
  let
    count = min(le(table, at + 2, 2), 4096)
    baseSize = le(table, at + 4, 2)
  var
    parents: seq[int] = @[]
    p = at + 2 + le(table, at, 2)
  for _ in 0 ..< count:
    let size = le(table, p, 2)
    inc(p, 2)
    var
      num: DocNum = (-1, -1)
      parent = 0xFFF
      rowEnd = false
    if size > 0:
      let info = le(table, p + 2, 2)
      parent = info shr 4
      if (info and 0xF) == 1:                      # стиль абзаца
        let q = p + baseSize + 4 + le(table, p + baseSize, 2) * 2
        docNumSprms(table, q + 4, min(q + 2 + le(table, q, 2), p + size), num, rowEnd)
    add(result, num)
    add(parents, parent)
    inc(p, size + (size and 1))
  for i in 0 ..< len(result):
    var
      j = parents[i]
      depth = 0
    while j >= 0 and j < len(result) and depth < 12:
      if result[i].ilfo < 0: result[i].ilfo = result[j].ilfo
      if result[i].ilvl < 0: result[i].ilvl = result[j].ilvl
      j = parents[j]
      inc(depth)

proc docParagraphs(main, table: string; fc: int): DocParas =
  ## Свойства абзацев из PAPX: концы строк таблиц и принадлежность спискам.
  let
    at = le(main, 0x102, 4)                       # fcPlcfBtePapx
    size = le(main, 0x106, 4)                     # lcbPlcfBtePapx
  if size < 12 or at + size > len(table): return
  let
    count = (size - 4) div 8
    styles = docStyleNums(main, table, fc)
  for k in 0 ..< count:
    let page = (le(table, at + (count + 1) * 4 + k * 4, 4) and 0x3FFFFF) * 512
    if page + 512 > len(main): continue
    let runs = le(main, page + 511, 1)
    if (runs + 1) * 4 + runs * 13 > 511: continue
    for r in 0 ..< runs:
      let offset = le(main, page + (runs + 1) * 4 + r * 13, 1) * 2
      if offset == 0: continue
      var
        p = page + offset
        length = le(main, p, 1) * 2 - 1
      if length < 0:                              # длинная запись: cb = 0
        inc(p)
        length = le(main, p, 1) * 2
      inc(p)
      let
        stop = min(p + length, page + 512)
        istd = le(main, p, 2)                     # номер стиля
        finish = le(main, page + (r + 1) * 4, 4)
      var
        num: DocNum = (-1, -1)
        rowEnd = false
      docNumSprms(main, p + 2, stop, num, rowEnd)
      if rowEnd: incl(result.rowEnds, finish)
      if istd < len(styles):
        if num.ilfo < 0: num.ilfo = styles[istd].ilfo
        if num.ilvl < 0: num.ilvl = styles[istd].ilvl
      if num.ilfo > 0: result.nums[finish] = (num.ilfo, clamp(num.ilvl, 0, 8))

func docNumber(n, nfc: int): string =
  const Russian = "абвгдежзиклмнопрстуфхцчшщэюя"
  case nfc
  of 1: result = toRoman(n)
  of 2: result = toLowerAscii(toRoman(n))
  of 3: result = toUpperAscii(toLetters(n))
  of 4: result = toLetters(n)
  of 22: result = intToStr(n, 2)
  of 58, 59:
    let letters = toRunes(Russian)
    if n > 0:
      let r = letters[(n - 1) mod len(letters)]
      result = $(if nfc == 59: toUpper(r) else: r)
  else: result = $n

proc docMarker(lists: seq[DocList]; num: DocNum;
               counters: var Table[int, array[9, int]];
               started: var HashSet[int]): string =
  ## Номер или маркер очередного абзаца списка.
  if num.ilfo > len(lists): return
  let
    list = lists[num.ilfo - 1]
    level = list.levels[num.ilvl]
  var c = getOrDefault(counters, list.lsid)        # 0 — уровень ещё не начат
  let restart = list.restart[num.ilvl] and
                not containsOrIncl(started, num.ilfo * 16 + num.ilvl)
  c[num.ilvl] = (if c[num.ilvl] == 0 or restart: level.start + 1 else: c[num.ilvl] + 1)
  for deeper in num.ilvl + 1 .. 8: c[deeper] = 0
  counters[list.lsid] = c
  if level.nfc == 23: return "• "
  if level.nfc == 255: return
  for code in level.text:
    if code <= 8:
      let value = (if c[code] == 0: list.levels[code].start else: c[code] - 1)
      add(result, docNumber(value, list.levels[code].nfc))
    elif code in 0xF000 .. 0xF0FF: add(result, "•")
    else: putRune(result, code)
  if len(result) > 0: add(result, ' ')

proc docDeletedRuns(main, table: string): seq[tuple[a, b: int]] =
  ## Служебная: отрезки смещений WordDocument [a, b) с текстом, удалённым в режиме
  ## правки (sprmCFRMarkDel). Разметка: PlcBteChpx → страницы FKP по 512 байт
  ## → свойства участков символов. Отрезки идут по возрастанию.
  let
    at = le(main, 0xFA, 4)                        # fcPlcfBteChpx
    size = le(main, 0xFE, 4)                      # lcbPlcfBteChpx
  if size < 12 or at + size > len(table): return
  let count = (size - 4) div 8
  for k in 0 ..< count:
    let page = (le(table, at + (count + 1) * 4 + k * 4, 4) and 0x3FFFFF) * 512
    if page + 512 > len(main): continue
    let runs = le(main, page + 511, 1)
    if (runs + 1) * 4 + runs > 511: continue
    for r in 0 ..< runs:
      let offset = le(main, page + (runs + 1) * 4 + r, 1) * 2
      if offset == 0: continue
      var p = page + offset + 1
      let stop = min(p + le(main, page + offset, 1), page + 512)
      while p + 2 < stop:
        let code = le(main, p, 2)
        inc(p, 2)
        if code == 0x0800 and le(main, p, 1) in [1, 0x81]:     # 0x81 — «не как в стиле»
          add(result, (le(main, page + r * 4, 4), le(main, page + (r + 1) * 4, 4)))
          break
        inc(p, sprmLength(main, p, code))
  sort(result)

func insideRuns(runs: seq[tuple[a, b: int]]; at: int): bool =
  ## Служебная: лежит ли смещение at в одном из отрезков (двоичный поиск).
  ##
  ## ПРИМЕРЫ
  ##   insideRuns(@[(2, 4), (8, 9)], 3) → true
  ##   insideRuns(@[(2, 4), (8, 9)], 4) → false
  var
    lo = 0
    hi = len(runs)
  while lo < hi:
    let mid = (lo + hi) div 2
    if runs[mid].b <= at: lo = mid + 1
    else: hi = mid
  result = lo < len(runs) and runs[lo].a <= at

proc docPieces(table: string; at, size: int; wide: bool): seq[DocPiece] =
  ## Служебная: таблица кусков из структуры Clx. wide = false (Word 6/95) — все
  ## куски однобайтовые; иначе однобайтовость помечена битом 30 смещения.
  var p = at
  let stop = min(len(table), at + size)
  while p < stop and table[p] == '\1':            # пропуск Prc (форматирование)
    inc(p, 3 + le(table, p + 1, 2))
  if p + 5 > stop or table[p] != '\2': return
  let
    length = le(table, p + 1, 4)
    count = max(0, length - 4) div 12
    cps = p + 5
    pcds = cps + (count + 1) * 4
  if pcds + count * 8 > len(table): return
  for k in 0 ..< count:
    var piece = DocPiece(first: le(table, cps + k * 4, 4),
                         last: le(table, cps + k * 4 + 4, 4),
                         at: le(table, pcds + k * 8 + 2, 4), wide: wide)
    if wide and (piece.at and 0x40000000) != 0:
      piece.at = (piece.at and 0x3FFFFFFF) div 2
      piece.wide = false
    add(result, piece)

proc readDoc*(FN: string; includeDeleted: bool = false;
              extras: DocExtras = {}): string =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Текст DOC (Word 6, 95, 97–2003) без внешних программ: абзацы, таблицы (ячейки
  ## через TAB), сноски, концевые сноски и надписи. Колонтитулы, комментарии,
  ## рисунки и команды полей не извлекаются; автоматические номера списков не
  ## восстанавливаются. includeDeleted — включать текст, удалённый в режиме правки
  ## (как в readDocx; для Word 6/95 он не отделяется и остаётся). Зашифрованный файл — UnsupportedFormatError. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readDoc("старый.doc")    "Заголовок\n\nАбзац\n\nА\tБ"
  var
    main, table: string
    modern = false
  block:
    var o = openOle(FN)
    defer: close(o)
    main = oleStream(o, "WordDocument")
    if len(main) < 0x60:
      if oleFind(o, "EncryptedPackage") >= 0:
        raise newException(UnsupportedFormatError, "readDoc: файл зашифрован: «" & FN & "»")
      raise newException(UnsupportedFormatError,
        "readDoc: нет потока WordDocument в «" & FN & "»")
    modern = le(main, 2, 2) >= 0xC1               # nFib: Word 97 и новее
    if modern:
      table = oleStream(o, if (le(main, 0x0A, 2) and 0x0200) != 0: "1Table" else: "0Table")
  if le(main, 0, 2) notin [0xA5EC, 0xA5DC]:
    raise newException(UnsupportedFormatError, "readDoc: неизвестная версия Word: «" & FN & "»")
  let flags = le(main, 0x0A, 2)
  if (flags and 0x0100) != 0:
    raise newException(UnsupportedFormatError, "readDoc: файл зашифрован: «" & FN & "»")

  # Длины частей документа (в символах) и таблица кусков.
  var
    parts: array[8, int]  # основной, сноски, колонтит., макросы, коммент., конц., надписи, надписи колонт.
    pieces: seq[DocPiece] = @[]
    paras: DocParas
    lists: seq[DocList] = @[]
    deleted: seq[tuple[a, b: int]] = @[]
  if modern:
    # FIB: 32 байта, затем массивы с длинами: csw × 2 байта и cslw × 4 байта.
    let
      lw = 34 + le(main, 32, 2) * 2 + 2           # начало fibRgLw
      fc = lw + le(main, lw - 2, 2) * 4 + 2       # начало fibRgFcLcb
    for k in 0 .. 7: parts[k] = le(main, lw + (3 + k) * 4, 4)
    pieces = docPieces(table, le(main, fc + 33 * 8, 4), le(main, fc + 33 * 8 + 4, 4), true)
    paras = docParagraphs(main, table, fc)
    lists = docLists(main, table, fc)
    if not includeDeleted: deleted = docDeletedRuns(main, table)
  else:
    for k in 0 .. 7: parts[k] = le(main, 0x34 + k * 4, 4)
    if (flags and 0x0004) != 0:                   # «быстрое сохранение»
      pieces = docPieces(main, le(main, 0x160, 4), le(main, 0x164, 4), false)
    if len(pieces) == 0:
      let
        start = le(main, 0x18, 4)                 # fcMin
        stop = le(main, 0x1C, 4)                  # fcMac
      add(pieces, DocPiece(first: 0, last: max(0, stop - start), at: start))

  # Кодировка однобайтовых кусков.
  var cp = 1252
  if not modern:
    cp = docCodepage(le(main, 6, 2))
    if cp == 1252 and
        looksCp1251Bytes(substr(main, le(main, 0x18, 4), le(main, 0x1C, 4) - 1)):
      cp = 1251
  let codes = byteTable(cp)

  # Нужные части: основной текст, сноски, концевые сноски, надписи.
  var
    t = DocText(buf: newStringOfCap(64 * 1024))
    first = 0
    headers = ""
    comments = ""
    counters = initTable[int, array[9, int]]()
    started = initHashSet[int]()
  for part in 0 .. 7:
    let last = first + min(parts[part], len(main))
    let
      isHeader = part in [2, 7] and exHeaders in extras
      isComment = part == 4 and exComments in extras
      mark = len(t.buf)
    var paraStart = mark
    if part in [0, 1, 5, 6] or isHeader or isComment:
      for piece in pieces:
        let
          a = max(first, piece.first)
          b = min(last, piece.last)
          width = if piece.wide: 2 else: 1
        for k in a ..< b:
          let at = piece.at + (k - piece.first) * width
          if at + width > len(main) or len(t.buf) >= MaxOfficeTextBytes: break
          if len(deleted) > 0 and insideRuns(deleted, at): continue
          let
            code = if piece.wide: le(main, at, 2) else: codes[ord(main[at])]
            rowEnd = code == 0x07 and
                     (if len(paras.rowEnds) > 0: at + width in paras.rowEnds else: t.cellMark)
          docSymbol(t, code, rowEnd)
          if code in [0x07, 0x0C, 0x0D] and t.commands == 0:
            let finish = at + width
            if finish in paras.nums and len(strip(substr(t.buf, paraStart))) > 0:
              let marker = docMarker(lists, paras.nums[finish], counters, started)
              insert(t.buf, marker, paraStart)
            paraStart = len(t.buf)
      add(t.buf, '\n')
      t.fields = @[]
      t.commands = 0
      if isHeader or isComment:
        let segment = substr(t.buf, mark)
        setLen(t.buf, mark)
        if isHeader: add(headers, segment)
        else: add(comments, segment)
    first = last
  add(t.buf, "\n" & uniqueLines(headers) & "\n" & comments)
  result = normalizeParagraphs(replaceSymbolBullets(
    replace(t.buf, $CellMark & "\n", "\n")))
