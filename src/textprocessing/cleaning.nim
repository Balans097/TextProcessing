## TextProcessing: Очистка извлечённого текста.

import unicode
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import runes, types

const
  CleanKeepControls = {'\t', '\n'}

func collapseBlankLines*(text: string): string =
  ## Серии ' ' и '\t' → один пробел; пробелы у краёв строк удаляются; три и более
  ## перевода строки подряд → два (одна пустая строка); края текста обрезаются.
  ##
  ## ПРИМЕРЫ
  ##   collapseBlankLines("  a   b \n\n\n\n c  ") → "a b\n\nc"
  ##   collapseBlankLines("a\t\tb") → "a b"
  ##   collapseBlankLines("x \n y") → "x\ny"
  ##   collapseBlankLines("a\n\nb") → "a\n\nb"
  ##   collapseBlankLines("  \n  ") → ""
  ##   collapseBlankLines("") → ""
  result = newStringOfCap(len(text))
  var
    i = 0
    nl = 0
  let n = len(text)
  while i < n:
    let c = text[i]
    if c == '\n':
      while len(result) > 0 and result[^1] == ' ': setLen(result, len(result) - 1)
      inc(nl)
      if nl <= 2: add(result, '\n')
      inc(i)
    elif c in {' ', '\t'}:
      var j = i
      while j < n and text[j] in {' ', '\t'}: inc(j)
      if len(result) > 0 and result[^1] notin {'\n', ' '}: add(result, ' ')
      i = j
    else:
      nl = 0
      add(result, c)
      inc(i)
  result = strip(result)

func dehyphenate*(text: string): string =
  ## Склеивает слова, перенесённые через дефис в конце строки: "пере-\nнос" → "перенос".
  ## Склеивание — только если перед дефисом буква, а следующая строка начинается
  ## со строчной буквы (иначе дефис законный: «Из-\nНик», «5-\nй»).
  ## Ограничение: настоящее дефисное слово на границе строки («кафе-\nбар») тоже склеится.
  ##
  ## ПРИМЕРЫ
  ##   dehyphenate("пере-\nнос") → "перенос"
  ##   dehyphenate("пере-  \n  нос") → "перенос"
  ##   dehyphenate("Из-\nНик") → "Из-\nНик"
  ##   dehyphenate("5-\nй") → "5-\nй"
  ##   dehyphenate("a - b") → "a - b"
  ##   dehyphenate("слово-") → "слово-"
  ##   dehyphenate("") → ""
  let n = len(text)
  result = newStringOfCap(n)
  var i = 0
  while i < n:
    if text[i] == '-' and i > 0 and i + 1 < n:
      var j = i + 1
      while j < n and text[j] in {' ', '\t'}: inc(j)
      if j < n and text[j] == '\n':
        var k = j + 1
        while k < n and text[k] in {' ', '\t'}: inc(k)
        if k < n and isLowerRune(peekRune(text, k)) and
            isLetterRune(lastRune(text, i - 1)[0]):
          i = k
          continue
    add(result, text[i])
    inc(i)

func looksHardWrapped*(text: string): bool =
  ## true, если текст набран «в столбик» (книги .txt с переносом на ~60–80 колонке):
  ## не меньше 20 строк длиной ≥ 20 байт, максимальная длина 45–140 байт, и не менее
  ## 15% строк почти равны максимальной. Анализирует первые 200 000 байт.
  ##
  ## ПРИМЕРЫ
  ##   looksHardWrapped(repeat("абвгд".repeat(12) & "\n", 25)) → true
  ##   looksHardWrapped("короткий текст") → false
  ##   looksHardWrapped("") → false
  ##   looksHardWrapped(repeat("слово ".repeat(100) & "\n", 25)) → false
  var
    lens: seq[int] = @[]
    maxLen = 0
  for line in splitLines(text[0 ..< min(len(text), 200_000)]):
    # ширина строки — в символах: кириллица в UTF-8 занимает по два байта
    let width = runeLen(line)
    if width >= 20:
      add(lens, width)
      maxLen = max(maxLen, width)
  if len(lens) < 20 or maxLen < 45 or maxLen > 140: return false
  var near = 0
  for l in lens:
    if l >= maxLen - 8: inc(near)
  result = near * 100 >= len(lens) * 15

func unwrapParagraphs*(text: string): string =
  ## Склеивает строки внутри абзаца пробелом; пустая строка остаётся границей
  ## абзацев. Строка, начинающаяся с тире (диалог), всегда начинает новый абзац.
  ##
  ## ПРИМЕРЫ
  ##   unwrapParagraphs("строка один\nстрока два\n\nабзац") → "строка один строка два\n\nабзац"
  ##   unwrapParagraphs("— реплика\n— ещё") → "— реплика\n\n— ещё"
  ##   unwrapParagraphs("a\n  b  \nc") → "a b c"
  ##   unwrapParagraphs("") → ""
  result = newStringOfCap(len(text))
  var
    pendingNl = 0
    first = true
  for line in splitLines(text):
    let t = strip(line)
    if len(t) == 0:
      inc(pendingNl)
      continue
    if not first:
      if pendingNl > 0 or startsWith(t, "—") or startsWith(t, "–") or startsWith(t, "- "):
        add(result, "\n\n")
      else:
        add(result, ' ')
    add(result, t)
    pendingNl = 0
    first = false

func normalizeParagraphs*(raw: string): string =
  ## Нормализация вывода читателей. Серия пробельных символов:
  ##   с '\n'          → "\n\n" (граница абзаца);
  ##   без '\n', с '\t' → один '\t' (разделитель ячеек таблиц);
  ##   иначе            → один ' '.
  ## Края текста обрезаются.
  ##
  ## ПРИМЕРЫ
  ##   normalizeParagraphs("A\x1F\x1FC\x1F\n\x1FB") → "A\t\tC\n\n\tB"
  ##   normalizeParagraphs("  a \n\n\n b\t\tc  d ") → "a\n\nb\tc d"
  ##   normalizeParagraphs("a\tb") → "a\tb"
  ##   normalizeParagraphs("a \r\n b") → "a\n\nb"
  ##   normalizeParagraphs("   ") → ""
  ##   normalizeParagraphs("") → ""
  result = newStringOfCap(len(raw))
  let n = len(raw)
  var i = 0
  while i < n:
    if raw[i] in Whitespace or raw[i] == CellMark:
      var
        hasNl = false
        hasTab = false
        cells = 0                 # ячейки после последнего перевода строки
        j = i
      while j < n and (raw[j] in Whitespace or raw[j] == CellMark):
        if raw[j] == '\n':
          hasNl = true
          cells = 0
        elif raw[j] == '\t': hasTab = true
        elif raw[j] == CellMark: inc(cells)
        inc(j)
      if j < n:
        if hasNl:
          if len(result) > 0: add(result, "\n\n")
          add(result, repeat('\t', cells))
        elif cells > 0: add(result, repeat('\t', cells))
        elif len(result) > 0: add(result, (if hasTab: "\t" else: " "))
      i = j
    else:
      add(result, raw[i])
      inc(i)

func cleanText*(text: string; flag: CleanPref = BestClean): string =
  ## Приводит «сырой» текст книги к виду, пригодному для индексации.
  ## ВСЕГДА: битый UTF-8 → U+FFFD; NUL и управляющие символы удаляются; \r\n и \r →
  ## \n; \f → пустая строка; NBSP и Unicode-пробелы → ' '; невидимые символы и ударения
  ## удаляются над кириллицей; разложенные й, ё, ў собираются; NEL/U+2028/U+2029 → \n. По флагам: cfDehyphenate, cfUnwrap (только
  ## для текстов, набранных «в столбик»), cfCollapse. Cтрока без NUL безопасна для
  ## cstring-API Xapian.
  ##
  ## ПРИМЕРЫ
  ##   cleanText("пере-\nнос  \r\n\r\n\r\n\r\nслово\x00\x01 конец") → "перенос\n\nслово конец"
  ##   cleanText("a\u00A0b\u200Bc\u00ADd") → "a bcd"
  ##   cleanText("a\xFFb") → "a\xEF\xBF\xBDb"
  ##   cleanText("a\r\nb\rc", {}) → "a\nb\nc"
  ##   cleanText("\x00\x01", {}) → ""
  ##   cleanText("a\fb", {}) → "a\n\nb"
  ##   cleanText("a   b", {}) → "a   b"
  ##   cleanText("a   b", {cfCollapse}) → "a b"
  ##   cleanText("") → ""
  ##   cleanText("и\u0306од за\u0301мок") → "йод замок"
  ##   cleanText("cafe\u0301") → "cafe\u0301"
  var
    buf = newStringOfCap(len(text))
    i = 0
  let n = len(text)
  while i < n:
    let c = text[i]
    if int(c) < 0x80:
      if c == '\r':
        add(buf, '\n')
        if i + 1 < n and text[i + 1] == '\n': inc(i)
      elif c == '\f': add(buf, "\n\n")
      elif ord(c) < 0x20 and c notin CleanKeepControls: discard
      elif ord(c) == 0x7F: discard
      else: add(buf, c)
      inc(i)
      continue
    let k = utf8SeqLen(text, i)
    if k == 0:
      add(buf, "\xEF\xBF\xBD")
      inc(i)
      continue
    let
      r = runeAt(text, i)
      cp = int(r)
    if cp in 0x300 .. 0x36F:
      if not composeCyrillic(buf, cp):
        # ударения над кириллицей убираются, прочие знаки (é, ñ) сохраняются
        let afterCyrillic = len(buf) >= 2 and (ord(buf[^2]) and 0xFC) == 0xD0
        if not (cp in [0x300, 0x301] and afterCyrillic): add(buf, substr(text, i, i + k - 1))
    elif isIgnorableRune(cp): discard
    elif cp == 0x85 or cp == 0x2028 or cp == 0x2029: add(buf, '\n')
    elif cp in 0x80 .. 0x9F: discard
    elif isSpaceRune(r): add(buf, ' ')
    else: add(buf, substr(text, i, i + k - 1))
    inc(i, k)
  result = buf
  if cfDehyphenate in flag: result = dehyphenate(result)
  if cfUnwrap in flag and looksHardWrapped(result): result = unwrapParagraphs(result)
  if cfCollapse in flag: result = collapseBlankLines(result)
