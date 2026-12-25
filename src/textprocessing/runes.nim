## TextProcessing: Символы UTF-8: классификация, свёртка регистра, усечение.

import unicode
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode

func putRune*(s: var string; c: int) =
  ## Дописывает в s кодовую точку c в UTF-8 (быстрее toUTF8: без выделения строки).
  ## Недопустимые значения (отрицательные, > 0x10FFFF, суррогаты D800–DFFF) пишутся
  ## как U+FFFD, поэтому результат всегда корректный UTF-8.
  ##
  ## ПРИМЕРЫ
  ##   (var s = ""; putRune(s, 0x44F); s) → "я"
  ##   (var s = ""; putRune(s, 0x41); s) → "A"
  ##   (var s = ""; putRune(s, 0x1F600); len(s)) → 4
  ##   (var s = ""; putRune(s, 0xD800); s) → "\xEF\xBF\xBD"
  ##   (var s = ""; putRune(s, -1); s) → "\xEF\xBF\xBD"
  if c in 0 .. 0x7F:
    add(s, char(c))
  elif c in 0x80 .. 0x7FF:
    add(s, char(0xC0 or (c shr 6)))
    add(s, char(0x80 or (c and 0x3F)))
  elif c in 0x800 .. 0xFFFF and c notin 0xD800 .. 0xDFFF:
    add(s, char(0xE0 or (c shr 12)))
    add(s, char(0x80 or ((c shr 6) and 0x3F)))
    add(s, char(0x80 or (c and 0x3F)))
  elif c in 0x10000 .. 0x10FFFF:
    add(s, char(0xF0 or (c shr 18)))
    add(s, char(0x80 or ((c shr 12) and 0x3F)))
    add(s, char(0x80 or ((c shr 6) and 0x3F)))
    add(s, char(0x80 or (c and 0x3F)))
  else:
    add(s, "\xEF\xBF\xBD")   # U+FFFD: суррогат, отрицательное или > 0x10FFFF

func isAt*(s, sub: string; i: int): bool =
  ## true, если подстрока sub стоит в s ровно с позиции i (байтовой).
  ##
  ## ПРИМЕРЫ
  ##   isAt("привет", "ив", 4) → true
  ##   isAt("abc", "c", 2) → true
  ##   isAt("abc", "bcd", 1) → false
  ##   isAt("abc", "a", -1) → false
  ##   isAt("abc", "", 3) → true
  ##   isAt("abc", "", 4) → false
  if i < 0 or i + len(sub) > len(s): return false
  for k in 0 ..< len(sub):
    if s[i + k] != sub[k]: return false
  result = true

func isContByte*(s: string; j: int): bool =
  ## Служебная: байт s[j] — продолжение многобайтового символа UTF-8 (10xxxxxx).
  ## Выход за границы строки даёт false.
  ##
  ## ПРИМЕРЫ
  ##   isContByte("я", 1) → true
  ##   isContByte("я", 0) → false
  ##   isContByte("a", 5) → false
  j < len(s) and (ord(s[j]) and 0xC0) == 0x80

func utf8SeqLen*(s: string; i: int): int =
  ## Служебная: длина корректной последовательности UTF-8, начинающейся в s[i],
  ## либо 0, если она битая (обрыв, «overlong»-форма, суррогат, код > U+10FFFF).
  ##
  ## ПРИМЕРЫ
  ##   utf8SeqLen("a", 0) → 1
  ##   utf8SeqLen("яa", 0) → 2
  ##   utf8SeqLen("😀", 0) → 4
  ##   utf8SeqLen("\xD1", 0) → 0
  ##   utf8SeqLen("\xC0\x80", 0) → 0
  ##   utf8SeqLen("\xED\xA0\x80", 0) → 0
  let b = ord(s[i])
  if b < 0x80: return 1
  if b in 0xC2 .. 0xDF:
    return (if isContByte(s, i + 1): 2 else: 0)
  if b in 0xE0 .. 0xEF:
    if not (isContByte(s, i + 1) and isContByte(s, i + 2)): return 0
    let b2 = ord(s[i + 1])
    if (b == 0xE0 and b2 < 0xA0) or (b == 0xED and b2 >= 0xA0): return 0
    return 3
  if b in 0xF0 .. 0xF4:
    if not (isContByte(s, i + 1) and isContByte(s, i + 2) and isContByte(s, i + 3)): return 0
    let b2 = ord(s[i + 1])
    if (b == 0xF0 and b2 < 0x90) or (b == 0xF4 and b2 >= 0x90): return 0
    return 4
  result = 0

func nextRune*(s: string; i: var int): Rune {.inline.} =
  ## Служебная: читает руну в позиции i и сдвигает i за неё. Безопасна для битого
  ## UTF-8: недопустимый байт даёт U+FFFD и сдвиг на 1 байт (никогда не выходит
  ## за границы строки, в отличие от fastRuneAt).
  ##
  ## ПРИМЕРЫ
  ##   (var i = 0; let r = nextRune("яb", i); (int(r), i)) → (1103, 2)
  ##   (var i = 0; let r = nextRune("\xFFb", i); (int(r), i)) → (0xFFFD, 1)
  ##   (var i = 0; let r = nextRune("\xD1", i); (int(r), i)) → (0xFFFD, 1)
  let b = ord(s[i])
  if b < 0x80:
    inc(i)
    return Rune(b)
  if b in 0xC2 .. 0xDF and i + 1 < len(s) and (ord(s[i + 1]) and 0xC0) == 0x80:
    result = Rune(((b and 0x1F) shl 6) or (ord(s[i + 1]) and 0x3F))
    inc(i, 2)
    return
  let k = utf8SeqLen(s, i)
  if k == 0:
    inc(i)
    return Rune(0xFFFD)
  fastRuneAt(s, i, result, true)

func completeUtf8Prefix*(s: string; n: int): int =
  ## Наибольшее k ≤ n, при котором s[0 ..< k] не обрывается посреди символа UTF-8.
  ## Байты s[n ..] не учитываются (в буфере чтения за n могут быть ещё не
  ## прочитанные данные) — нужна при блочном чтении файлов.
  ##
  ## ПРИМЕРЫ
  ##   completeUtf8Prefix("привет", 3) → 2
  ##   completeUtf8Prefix("привет", 4) → 4
  ##   completeUtf8Prefix("😀", 3) → 0
  ##   completeUtf8Prefix("abc", 10) → 3
  ##   completeUtf8Prefix("", 5) → 0
  let e = clamp(n, 0, len(s))
  var j = e
  while j > 0 and e - j < 3 and isContByte(s, j - 1): dec(j)
  if j == 0: return e
  let
    b = ord(s[j - 1])
    need = (if b >= 0xF0: 4 elif b >= 0xE0: 3 elif b >= 0xC0: 2 else: 1)
  result = (if e - (j - 1) < need: j - 1 else: e)

func isLetterRune*(r: Rune): bool =
  ## Буква любого алфавита (ASCII и кириллица проверяются без обращения к таблицам Unicode).
  ##
  ## ПРИМЕРЫ
  ##   isLetterRune(Rune('q')) → true
  ##   isLetterRune(Rune(0x451)) → true
  ##   isLetterRune(Rune(0x4E2D)) → true
  ##   isLetterRune(Rune('5')) → false
  ##   isLetterRune(Rune('_')) → false
  let c = int(r)
  if c < 0x80: return c in 65 .. 90 or c in 97 .. 122
  if c in 0x410 .. 0x44F or c == 0x401 or c == 0x451: return true
  result = isAlpha(r)

func isDigitRune*(r: Rune): bool =
  ## Цифра ASCII 0–9. Цифры других письменностей (арабо-индийские и т.п.) — false.
  ##
  ## ПРИМЕРЫ
  ##   isDigitRune(Rune('7')) → true
  ##   isDigitRune(Rune('a')) → false
  ##   isDigitRune(Rune(0x663)) → false
  result = int(r) in 48 .. 57

func isWordRune*(r: Rune): bool =
  ## Символ, из которого состоят слова: буква или цифра ASCII.
  ##
  ## ПРИМЕРЫ
  ##   isWordRune(Rune(0x44F)) → true
  ##   isWordRune(Rune('9')) → true
  ##   isWordRune(Rune('-')) → false
  ##   isWordRune(Rune(' ')) → false
  result = isLetterRune(r) or isDigitRune(r)

func isUpperRune*(r: Rune): bool =
  ## Заглавная буква (ASCII и кириллица — быстрым путём, остальные — через unicode.isUpper).
  ##
  ## ПРИМЕРЫ
  ##   isUpperRune(Rune('Q')) → true
  ##   isUpperRune(Rune(0x401)) → true
  ##   isUpperRune(Rune(0x391)) → true
  ##   isUpperRune(Rune('q')) → false
  ##   isUpperRune(Rune('1')) → false
  let c = int(r)
  if c < 0x80: return c in 65 .. 90
  if c in 0x410 .. 0x42F or c == 0x401: return true
  result = isUpper(r)

func isLowerRune*(r: Rune): bool =
  ## Строчная буква (ASCII и кириллица — быстрым путём, остальные — через unicode.isLower).
  ##
  ## ПРИМЕРЫ
  ##   isLowerRune(Rune('q')) → true
  ##   isLowerRune(Rune(0x451)) → true
  ##   isLowerRune(Rune(0x44F)) → true
  ##   isLowerRune(Rune('Q')) → false
  ##   isLowerRune(Rune(' ')) → false
  let c = int(r)
  if c < 0x80: return c in 97 .. 122
  if c in 0x430 .. 0x44F or c == 0x451: return true
  result = isLower(r)

func isIgnorableRune*(c: int): bool =
  ## Невидимые символы, не несущие смысла для поиска: мягкий перенос, символы
  ## нулевой ширины, BOM, управление направлением, ударения (U+0300–036F).
  ## Принимает КОДОВУЮ ТОЧКУ (int), а не Rune.
  ##
  ## ПРИМЕРЫ
  ##   isIgnorableRune(0xAD) → true
  ##   isIgnorableRune(0x301) → true
  ##   isIgnorableRune(0xFEFF) → true
  ##   isIgnorableRune(0x200B) → true
  ##   isIgnorableRune(0x41) → false
  ##   normalizeForSearch("\u0438\u0306од") → "йод"
  ##   tokenize("Толсто\u0438\u0306") → @["толстой"]
  ##   prettyString(".net") → ".net"
  result = c == 0xAD or c in 0x200B .. 0x200F or c in 0x202A .. 0x202E or
           c == 0x2060 or c == 0xFEFF or c in 0x0300 .. 0x036F

func isPunctRune*(r: Rune): bool =
  ## Знак препинания: ASCII-пунктуация и символы (PunctuationChars), « » ¡ ¿ § ¶ ·,
  ## блок «Общая пунктуация» (тире, кавычки „“”‘’, многоточие …) и CJK-пунктуация.
  ##
  ## ПРИМЕРЫ
  ##   isPunctRune(Rune('.')) → true
  ##   isPunctRune(Rune(0x2014)) → true
  ##   isPunctRune(Rune(0xAB)) → true
  ##   isPunctRune(Rune(0x2026)) → true
  ##   isPunctRune(Rune('a')) → false
  ##   isPunctRune(Rune(0x20AC)) → false
  let c = int(r)
  if c < 0x80: return char(c) in PunctuationChars
  result = c in [0xA1, 0xA7, 0xAB, 0xB6, 0xB7, 0xBB, 0xBF] or
           c in 0x2010 .. 0x2027 or c in 0x2030 .. 0x205E or
           c in 0x3001 .. 0x3003 or c in 0x3008 .. 0x3011

func isSpaceRune*(r: Rune): bool =
  ## Пробельный символ Unicode (включая неразрывный пробел U+00A0).
  ##
  ## ПРИМЕРЫ
  ##   isSpaceRune(Rune(' ')) → true
  ##   isSpaceRune(Rune(0xA0)) → true
  ##   isSpaceRune(Rune('\t')) → true
  ##   isSpaceRune(Rune('a')) → false
  result = isWhiteSpace(r)

func firstRune(s: string): Rune =
  ## Служебная: первая руна строки; для пустой строки — Rune(0).
  ##
  ## ПРИМЕРЫ
  ##   int(firstRune("Ёж")) → 0x401
  ##   int(firstRune("a")) → 97
  ##   int(firstRune("")) → 0
  if len(s) == 0: return Rune(0)
  result = runeAt(s, 0)

func isTextSymbol*(tt: string): bool =
  ## true, если первый символ tt — «текстовый»: не пробельный и не знак препинания.
  ##
  ## ПРИМЕРЫ
  ##   isTextSymbol("Ў") → true
  ##   isTextSymbol("7") → true
  ##   isTextSymbol(";") → false
  ##   isTextSymbol("«") → false
  ##   isTextSymbol(" ") → false
  ##   isTextSymbol("") → false
  if len(tt) == 0: return false
  let r = firstRune(tt)
  result = not isSpaceRune(r) and not isPunctRune(r)

func isPunctMark*(tt: string; punct: set[char] = PunctuationChars): bool =
  ## true, если первый символ tt — знак препинания. Для ASCII-символа используется
  ## набор punct (его можно сузить), для остальных — isPunctRune (тире, «ёлочки»,
  ## „лапки“, многоточие).
  ##
  ## ПРИМЕРЫ
  ##   isPunctMark(".") → true
  ##   isPunctMark(".", {','}) → false
  ##   isPunctMark("a") → false
  ##   isPunctMark("«") → true
  ##   isPunctMark("—") → true
  ##   isPunctMark("") → false
  if len(tt) == 0: return false
  if int(tt[0]) < 0x80: return tt[0] in punct
  result = isPunctRune(firstRune(tt))

func foldRune*(r: Rune; foldYo: bool = true): Rune =
  ## Нижний регистр руны; при foldYo — «ё» → «е» (общепринятая свёртка для поиска).
  ##
  ## ПРИМЕРЫ
  ##   foldRune(Rune('Q')) → Rune('q')
  ##   foldRune(Rune(0x416)) → Rune(0x436)
  ##   foldRune(Rune(0x401)) → Rune(0x435)
  ##   foldRune(Rune(0x401), false) → Rune(0x451)
  ##   foldRune(Rune(0x404)) → Rune(0x454)
  ##   foldRune(Rune('5')) → Rune('5')
  let c = int(r)
  if c < 0x80:
    if c in 65 .. 90: return Rune(c + 32)
    return r
  if c in 0x410 .. 0x42F: return Rune(c + 32)
  if c == 0x401 or c == 0x451:
    return (if foldYo: Rune(0x435) else: Rune(0x451))
  if c in 0x400 .. 0x40F: return Rune(c + 80)
  result = toLower(r)

func composeCyrillic*(s: var string; mark: int): bool =
  ## Склеивает последнюю букву s со знаком mark (U+0306, U+0308) в й, ў или ё.
  if len(s) < 2 or mark notin [0x306, 0x308]: return false
  let
    base = ((ord(s[^2]) and 0x1F) shl 6) or (ord(s[^1]) and 0x3F)
    composed = (if mark == 0x306:
                  (case base
                   of 0x438: 0x439
                   of 0x418: 0x419
                   of 0x443: 0x45E
                   of 0x423: 0x40E
                   else: 0)
                else:
                  (case base
                   of 0x435: 0x451
                   of 0x415: 0x401
                   else: 0))
  if composed == 0 or (ord(s[^2]) and 0xE0) != 0xC0: return false
  setLen(s, len(s) - 2)
  putRune(s, composed)
  result = true

func normalizeForSearch*(text: string; foldYo: bool = true): string =
  ## Каноническая форма для сравнения, подсчёта и индексации: нижний регистр,
  ## «ё»→«е» (если foldYo), без невидимых символов и ударений, любые Unicode-пробелы
  ## и битые байты → ' ', типографские апострофы ’ ‘ → ', неразрывный дефис → '-'.
  ##
  ## ПРИМЕРЫ
  ##   normalizeForSearch("Ёж ТУТ") → "еж тут"
  ##   normalizeForSearch("Ёж", false) → "ёж"
  ##   normalizeForSearch("Ёлка\u0301") → "елка"
  ##   normalizeForSearch("пере\u00ADнос") → "перенос"
  ##   normalizeForSearch("a\u00A0b") → "a b"
  ##   normalizeForSearch("it’s") → "it's"
  ##   normalizeForSearch("a\xFFb") → "a b"
  ##   normalizeForSearch("") → ""
  result = newStringOfCap(len(text))
  var
    i = 0
    r: Rune
  while i < len(text):
    if int(text[i]) < 0x80:
      let c = int(text[i])
      add(result, (if c in 65 .. 90: char(c + 32) else: text[i]))
      inc(i)
      continue
    r = nextRune(text, i)
    let c = int(r)
    if isIgnorableRune(c):
      if composeCyrillic(result, c) and foldYo and endsWith(result, "ё"):
        setLen(result, len(result) - len("ё"))
        add(result, "е")
      continue
    if isSpaceRune(r) or c == 0xFFFD: add(result, ' ')
    elif c == 0x2019 or c == 0x2018: add(result, '\'')
    elif c == 0x2011: add(result, '-')
    else: putRune(result, int(foldRune(r, foldYo)))

func truncateUtf8*(text: string; maxBytes: int): string =
  ## Первые не более maxBytes байт text без разрезания символа UTF-8.
  ## maxBytes < 0 — без ограничения.
  ##
  ## ПРИМЕРЫ
  ##   truncateUtf8("привет", 4) → "пр"
  ##   truncateUtf8("привет", 5) → "пр"
  ##   truncateUtf8("привет", 0) → ""
  ##   truncateUtf8("abc", 10) → "abc"
  ##   truncateUtf8("abc", -1) → "abc"
  if maxBytes < 0 or len(text) <= maxBytes: return text
  var cut = maxBytes
  while cut > 0 and (ord(text[cut]) and 0xC0) == 0x80: dec(cut)
  result = text[0 ..< cut]

func alignToRuneStart*(text: string; i: int): int =
  ## Ближайшая слева (≤ i) граница символа UTF-8; i за пределами строки приводится
  ## к 0 .. len(text).
  ##
  ## ПРИМЕРЫ
  ##   alignToRuneStart("привет", 3) → 2
  ##   alignToRuneStart("привет", 4) → 4
  ##   alignToRuneStart("абв", 100) → 6
  ##   alignToRuneStart("абв", -3) → 0
  result = clamp(i, 0, len(text))
  while result > 0 and result < len(text) and (ord(text[result]) and 0xC0) == 0x80:
    dec(result)

func truncateRunes*(text: string; maxRunes: int): string =
  ## Первые maxRunes символов (рун) text; на символ приходится от 1 до 4 байт.
  ##
  ## ПРИМЕРЫ
  ##   truncateRunes("Привет, мир", 6) → "Привет"
  ##   truncateRunes("Привет", 100) → "Привет"
  ##   truncateRunes("Привет", 0) → ""
  ##   truncateRunes("", 3) → ""
  var
    i = 0
    count = 0
  while i < len(text) and count < maxRunes:
    discard nextRune(text, i)
    inc(count)
  result = substr(text, 0, i - 1)

func ellipsize*(text: string; maxRunes: int; mark: string = "…"): string =
  ## text, если в нём не больше maxRunes символов, иначе первые maxRunes символов + mark.
  ##
  ## ПРИМЕРЫ
  ##   ellipsize("Привет, мир", 6) → "Привет…"
  ##   ellipsize("Привет", 6) → "Привет"
  ##   ellipsize("Привет, мир", 6, "...") → "Привет..."
  ##   ellipsize("", 6) → ""
  if runeLen(text) <= maxRunes: return text
  result = truncateRunes(text, maxRunes) & mark

func peekRune*(s: string; i: int): Rune =
  ## Служебная: руна в позиции i без сдвига; Rune(0) за концом строки,
  ## U+FFFD на битом байте.
  ##
  ## ПРИМЕРЫ
  ##   int(peekRune("яa", 0)) → 0x44F
  ##   int(peekRune("a", 5)) → 0
  ##   int(peekRune("\xFF", 0)) → 0xFFFD
  if i >= len(s): return Rune(0)
  var j = i
  result = nextRune(s, j)
