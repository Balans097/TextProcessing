## TextProcessing: RTF.

import os, unicode, tables, sets, times, std/[critbits]
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree
import common
import ../charsets, ../cleaning, ../runes, ../types

# --- RTF -----------------------------------------------------------------------------
#
# RTF — это текст из групп {…} и управляющих слов \имяЧИСЛО. Состояние (шрифт,
# скрытость, «пропускать группу») наследуется вложенными группами и
# восстанавливается по «}», поэтому хранится в стеке. Буквы вне ASCII записаны либо
# байтами \'hh в кодовой странице шрифта, либо как \uN с «запасными» символами.

const
  RtfSkipGroups = ["fonttbl", "colortbl", "stylesheet", "info", "pict", "objdata",
    "header", "headerl", "headerr", "headerf", "footer", "footerl", "footerr",
    "footerf", "listtable", "listoverridetable", "rsidtbl", "generator", "filetbl",
    "revtbl", "xmlnstbl", "themedata", "datastore", "fldinst", "sn", "sv", "xe", "tc",
    "ftnsep", "ftnsepc", "aftnsep", "aftnsepc", "atnid", "atnauthor", "annotation"]
    ## Группы, содержимое которых не является текстом документа.

  RtfKeepStarred = ["shpinst", "shptxt", "fldrslt", "footnote"]
    ## Группы с пометкой \* (необязательные), в которых всё же есть текст.

type
  RtfDest = enum
    rtfBody, rtfNote, rtfHeader, rtfComment

  RtfState = object
    ## Состояние одной группы RTF.
    skip: bool        ## группа не выводится
    deleted: bool     ## \deleted — удалено в режиме правки
    dest: RtfDest     ## куда идёт текст группы
    fontDef: bool     ## внутри \fonttbl: \fN объявляет шрифт
    cp: int           ## кодовая страница текущего шрифта
    uc: int           ## сколько запасных символов следует за \uN

func rtfCharsetPage(charset, fallback: int): int =
  ## Служебная: \fcharsetN → кодовая страница Windows.
  ##
  ## ПРИМЕРЫ
  ##   rtfCharsetPage(204, 1252) → 1251
  ##   rtfCharsetPage(1, 1251) → 1251
  case charset
  of 0: 1252
  of 128: 932
  of 129: 949
  of 134: 936
  of 136: 950
  of 161: 1253
  of 162: 1254
  of 163: 1258
  of 177: 1255
  of 178: 1256
  of 186: 1257
  of 204: 1251
  of 222: 874
  of 238: 1250
  else: fallback

proc readRtfBytes*(data: string; includeDeleted: bool = false;
                   extras: DocExtras = {}): string =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Текст RTF из памяти: абзацы, списки (с номерами, записанными редактором),
  ## таблицы (ячейки через TAB), текстовые рамки, сноски (в конце). Колонтитулы,
  ## комментарии и рисунки не извлекаются. includeDeleted — включать удалённое в
  ## режиме правки. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   readRtfBytes("{\\rtf1\\ansi\\ansicpg1251 \\'cf\\'f0\\'e8\\par \\b Two\\b0}") → "При\n\nTwo"
  ##   readRtfBytes("{\\rtf1\\uc1 \\u1071?\\u-10179?\\u-8704?}") → "Я😀"
  ##   readRtfBytes("{\\rtf1{\\fonttbl{\\f0\\fcharset204 A;}}{\\info{\\title X}}\\f0 \\'ff}") → "я"
  ##   readRtfBytes("{\\rtf1 A\\cell B\\cell\\row C{\\footnote note} D{\\deleted old}{\\*\\zz no}}") → "A\tB\n\nC D\n\nnote"
  if not startsWith(data, "{\\rtf"):
    raise newException(TextError, "readRtfBytes: это не RTF")
  var
    stack: seq[RtfState] = @[]
    st = RtfState(cp: 1252, uc: 1)
    fonts = initTable[int, int]()   # номер шрифта → кодовая страница
    ansi = 1252                     # страница документа (\ansicpg)
    curFont = -1                    # объявляемый в fonttbl шрифт
    body = newStringOfCap(len(data) div 4)
    side: array[rtfNote .. rtfComment, string]  # сноски, колонтитулы, комментарии
    bytes = ""                      # ещё не раскодированные байты \'hh
    fallback = 0                    # сколько запасных символов пропустить
    lead = 0                        # первая половина суррогатной пары
    i = 0
  let n = len(data)

  template emit(s: string) =
    if not (st.skip or (st.deleted and not includeDeleted)):
      if st.dest == rtfBody: add(body, s)
      else: add(side[st.dest], s)

  template flush() =
    # Байты копятся, чтобы двухбайтовые кодировки декодировались целиком.
    if len(bytes) > 0:
      emit(decodeCodepage(bytes, st.cp))
      setLen(bytes, 0)

  while i < n and len(body) < MaxOfficeTextBytes:
    let c = data[i]
    case c
    of '{':
      flush()
      add(stack, st)
      fallback = 0
      inc(i)
    of '}':
      flush()
      fallback = 0
      if len(stack) > 0:
        let was = st.dest
        st = pop(stack)
        if was != rtfBody and was != st.dest: add(side[was], '\n')
      inc(i)
    of '\r', '\n':
      inc(i)
    of '\\':
      inc(i)
      if i >= n: break
      let d = data[i]
      if d == '\'':
        if i + 2 < n and data[i + 1] in HexDigits and data[i + 2] in HexDigits:
          if fallback > 0: dec(fallback)
          elif not st.skip:
            add(bytes, chr(parseHexInt(substr(data, i + 1, i + 2))))
        inc(i, 3)
        continue
      flush()
      if d notin Letters:
        # Управляющий символ: \\ \{ \} \~ \- \_ \* или перевод строки (= \par).
        inc(i)
        if fallback > 0:
          dec(fallback)
          continue
        case d
        of '\\', '{', '}': emit($d)
        of '~': emit(" ")
        of '_': emit("-")
        of '\r', '\n': emit("\n")
        of '*':
          # \*\слово: неизвестную «необязательную» группу полагается пропускать.
          var j = i
          while j < n and data[j] in {'\r', '\n', ' '}: inc(j)
          if j < n and data[j] == '\\':
            var k = j + 1
            while k < n and data[k] in Letters: inc(k)
            let name = substr(data, j + 1, k - 1)
            if name notin RtfKeepStarred and
                not (name == "annotation" and exComments in extras): st.skip = true
        else: discard
        continue
      var j = i
      while j < n and data[j] in Letters and j - i < 32: inc(j)
      let word = substr(data, i, j - 1)
      var
        num = 0
        hasNum = false
        neg = false
      if j + 1 < n and data[j] == '-' and data[j + 1] in Digits:
        neg = true
        inc(j)
      while j < n and data[j] in Digits:
        if num < 1_000_000_000: num = num * 10 + ord(data[j]) - ord('0')
        hasNum = true
        inc(j)
      if neg: num = -num
      if j < n and data[j] == ' ': inc(j)
      i = j
      if word == "bin":
        # Двоичные данные: их нельзя разбирать как RTF.
        inc(i, clamp(num, 0, n - i))
        continue
      if fallback > 0:
        dec(fallback)
        continue
      case word
      of "ansicpg":
        ansi = num
        st.cp = num
      of "mac": ansi = 10000; st.cp = ansi
      of "pc": ansi = 437; st.cp = ansi
      of "pca": ansi = 850; st.cp = ansi
      of "uc": st.uc = clamp(num, 0, 8)
      of "u":
        var code = if num < 0: num + 65536 else: num
        fallback = st.uc
        if code in 0xD800 .. 0xDBFF:
          lead = code
        else:
          if code in 0xDC00 .. 0xDFFF and lead != 0:
            code = 0x10000 + ((lead - 0xD800) shl 10) + (code - 0xDC00)
          lead = 0
          var s = ""
          putRune(s, code)
          emit(s)
      of "f":
        if st.fontDef: curFont = num
        else: st.cp = getOrDefault(fonts, num, ansi)
      of "fcharset":
        if st.fontDef and curFont >= 0: fonts[curFont] = rtfCharsetPage(num, ansi)
      of "par", "line", "sect", "page", "row", "nestrow", "softline": emit("\n")
      of "cell", "nestcell": emit($CellMark)
      of "tab": emit("\t")
      of "emdash": emit("—")
      of "endash": emit("–")
      of "bullet": emit("•")
      of "lquote": emit("‘")
      of "rquote": emit("’")
      of "ldblquote": emit("“")
      of "rdblquote": emit("”")
      of "emspace", "enspace", "qmspace": emit(" ")
      of "deleted": st.deleted = not (hasNum and num == 0)
      of "plain": st.deleted = false
      of "footnote":
        st.dest = rtfNote
      of "header", "headerl", "headerr", "headerf", "footer", "footerl", "footerr", "footerf":
        if exHeaders in extras: st.dest = rtfHeader
        else: st.skip = true
      of "annotation":
        if exComments in extras: st.dest = rtfComment
        else: st.skip = true
      else:
        if word in RtfSkipGroups:
          st.skip = true
          if word == "fonttbl": st.fontDef = true
    else:
      if fallback > 0: dec(fallback)
      elif not st.skip:
        # Обычный символ; байты ≥ 0x80 (вне стандарта) — в кодировке шрифта.
        if ord(c) >= 0x80: add(bytes, c)
        else:
          flush()
          if c != CellMark: emit($c)
      inc(i)
  flush()
  for text in [side[rtfNote], uniqueLines(side[rtfHeader]), side[rtfComment]]:
    if len(strip(text)) > 0: add(body, "\n\n" & text)
  result = normalizeParagraphs(replaceSymbolBullets(body))

proc readRtf*(FN: string; includeDeleted: bool = false;
              extras: DocExtras = {}): string =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Текст файла RTF без внешних программ (см. readRtfBytes). Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readRtf("письмо.rtf")    "Уважаемый…"
  var data: string
  try:
    data = readFile(FN)
  except CatchableError:
    raise newException(TextError, "readRtf: не удалось прочитать «" & FN & "»")
  result = readRtfBytes(data, includeDeleted, extras)
