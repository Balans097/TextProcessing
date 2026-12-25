## TextProcessing: Определение и преобразование кодировок.

import unicode, encodings
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import runes, types

const
  Cp1251High: array[64, int] = [
    # 0x80..0xBF; 0 — символ без представления (→ пробел)
    0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021,
    0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F,
    0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0,      0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F,
    0x0020, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7,
    0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407,
    0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7,
    0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457]

  Koi8Lower = "юабцдефгхийклмнопярстужвьызшэщчъ"
    ## Буквы KOI8-R в порядке кодов 0xC0..0xDF (строчные); 0xE0..0xFF — прописные.

  Koi8LowerRunes = toRunes(Koi8Lower)
    # const, а не let: глобальная seq сделала бы декодеры не GC-safe (потоки)

func cp1251ToUtf8*(raw: string): string =
  ## windows-1251 → UTF-8 без iconv. Байт 0x98 (в cp1251 не определён) → пробел.
  ##
  ## ПРИМЕРЫ
  ##   cp1251ToUtf8("\xCF\xF0\xE8\xE2\xE5\xF2") → "Привет"
  ##   cp1251ToUtf8("\xB8\xA8") → "ёЁ"
  ##   cp1251ToUtf8("abc 123") → "abc 123"
  ##   cp1251ToUtf8("\x98") → " "
  ##   cp1251ToUtf8("") → ""
  result = newStringOfCap(len(raw) * 2)
  for ch in raw:
    let b = ord(ch)
    if b < 0x80: add(result, ch)
    elif b >= 0xC0: putRune(result, 0x410 + b - 0xC0)
    else: putRune(result, (if Cp1251High[b - 0x80] == 0: 0x20 else: Cp1251High[b - 0x80]))

func cp866ToUtf8*(raw: string): string =
  ## CP866 (DOS) → UTF-8. Символы псевдографики заменяются пробелом.
  ##
  ## ПРИМЕРЫ
  ##   cp866ToUtf8("\x8F\xE0\xA8\xA2\xA5\xE2") → "Привет"
  ##   cp866ToUtf8("\xF0\xF1") → "Ёё"
  ##   cp866ToUtf8("\xB0") → " "
  ##   cp866ToUtf8("abc") → "abc"
  result = newStringOfCap(len(raw) * 2)
  for ch in raw:
    let b = ord(ch)
    if b < 0x80: add(result, ch)
    elif b in 0x80 .. 0xAF: putRune(result, 0x410 + b - 0x80)
    elif b in 0xE0 .. 0xEF: putRune(result, 0x440 + b - 0xE0)
    elif b == 0xF0: putRune(result, 0x401)
    elif b == 0xF1: putRune(result, 0x451)
    else: add(result, ' ')

func koi8rToUtf8*(raw: string): string =
  ## KOI8-R → UTF-8. Символы псевдографики заменяются пробелом.
  ##
  ## ПРИМЕРЫ
  ##   koi8rToUtf8("\xF0\xD2\xC9\xD7\xC5\xD4") → "Привет"
  ##   koi8rToUtf8("\xB3\xA3") → "Ёё"
  ##   koi8rToUtf8("\xB0") → " "
  ##   koi8rToUtf8("abc") → "abc"
  result = newStringOfCap(len(raw) * 2)
  for ch in raw:
    let b = ord(ch)
    if b < 0x80: add(result, ch)
    elif b in 0xC0 .. 0xDF: putRune(result, int(Koi8LowerRunes[b - 0xC0]))
    elif b in 0xE0 .. 0xFF: putRune(result, int(toUpper(Koi8LowerRunes[b - 0xE0])))
    elif b == 0xA3: putRune(result, 0x451)
    elif b == 0xB3: putRune(result, 0x401)
    else: add(result, ' ')

func utf16Unit(raw: string; i: int; be: bool): int =
  ## Служебная: 16-битная единица UTF-16 из двух байт raw[i], raw[i + 1];
  ## be — порядок байт «старший первым».
  ##
  ## ПРИМЕРЫ
  ##   utf16Unit("\x3F\x04", 0, false) → 0x043F
  ##   utf16Unit("\x04\x3F", 0, true) → 0x043F
  if be: (ord(raw[i]) shl 8) or ord(raw[i + 1])
  else: (ord(raw[i + 1]) shl 8) or ord(raw[i])

func utf16ToUtf8*(raw: string; bigEndian: bool): string =
  ## UTF-16 (без BOM; сам BOM U+FEFF отбрасывается) → UTF-8, включая суррогатные
  ## пары. Одиночный суррогат → U+FFFD; непарный последний байт отбрасывается.
  ##
  ## ПРИМЕРЫ
  ##   utf16ToUtf8("\x3F\x04\x40\x04", false) → "пр"
  ##   utf16ToUtf8("\x04\x3F\x04\x40", true) → "пр"
  ##   utf16ToUtf8("\x3D\xD8\x00\xDE", false) → "😀"
  ##   utf16ToUtf8("\xFF\xFEa\x00", false) → "a"
  ##   utf16ToUtf8("\x00\xD8a\x00", false) → "\xEF\xBF\xBDa"
  ##   utf16ToUtf8("a\x00b", false) → "a"
  ##   utf16ToUtf8("", true) → ""
  result = newStringOfCap(len(raw))
  var i = 0
  while i + 1 < len(raw):
    var cp = utf16Unit(raw, i, bigEndian)
    inc(i, 2)
    if cp in 0xD800 .. 0xDBFF and i + 1 < len(raw):
      let lo = utf16Unit(raw, i, bigEndian)
      if lo in 0xDC00 .. 0xDFFF:
        cp = 0x10000 + ((cp - 0xD800) shl 10) + (lo - 0xDC00)
        inc(i, 2)
    if cp != 0xFEFF: putRune(result, cp)

func normEncodingName*(name: string): string =
  ## Служебная: имя кодировки без регистра, «-», «_» и пробелов.
  ##
  ## ПРИМЕРЫ
  ##   normEncodingName("Windows-1251") → "windows1251"
  ##   normEncodingName("UTF_8") → "utf8"
  ##   normEncodingName("koi8 r") → "koi8r"
  ##   normEncodingName("") → ""
  replace(replace(replace(toLowerAscii(name), "-", ""), "_", ""), " ", "")

func isValidUtf8*(s: string): bool =
  ## true, если вся строка — корректный UTF-8 (пустая тоже).
  ##
  ## ПРИМЕРЫ
  ##   isValidUtf8("Привет") → true
  ##   isValidUtf8("") → true
  ##   isValidUtf8("a\xFF") → false
  ##   isValidUtf8("\xD0") → false
  result = validateUtf8(s) < 0

func isTruncatedTail(s: string; i: int): bool =
  ## Служебная: s[i ..] — начало корректного символа UTF-8, оборванное концом данных
  ## (типичный случай — файл, обрезанный на середине буквы).
  ##
  ## ПРИМЕРЫ
  ##   isTruncatedTail("a\xD0", 1) → true
  ##   isTruncatedTail("a\xE2\x80", 1) → true
  ##   isTruncatedTail("a\xD0b", 1) → false
  ##   isTruncatedTail("\xFF", 0) → false
  ##   isTruncatedTail("\xE2\x80\x94", 0) → false
  let
    b = ord(s[i])
    need = (if b in 0xC2 .. 0xDF: 1 elif b in 0xE0 .. 0xEF: 2 elif b in 0xF0 .. 0xF4: 3 else: 0)
    rest = len(s) - i - 1
  if need == 0 or rest >= need: return false
  for k in 1 .. rest:
    if not isContByte(s, i + k): return false
  result = true

func utf8Plausible*(s: string): bool =
  ## Данные — UTF-8 с допустимым числом дефектов: оборванный на середине символа
  ## хвост (при ≥ 4 нормальных не-ASCII символах) или единичные битые байты
  ## (≤ 1 + 2% при ≥ 20 не-ASCII символах) не должны превращать весь текст
  ## в «кракозябры» при автоопределении кодировки. Короткий текст с битым байтом
  ## в середине — НЕ UTF-8 (скорее всего однобайтовая кодировка).
  ##
  ## ПРИМЕРЫ
  ##   utf8Plausible("Привет, мир") → true
  ##   utf8Plausible("Привет, мир\xD0") → true
  ##   utf8Plausible("abc") → true
  ##   utf8Plausible("") → true
  ##   utf8Plausible("\xCF\xF0\xE8\xE2\xE5\xF2") → false
  ##   utf8Plausible("a\xE9b") → false
  var
    i = 0
    good = 0
    bad = 0
    tailCut = false
  while i < len(s):
    if int(s[i]) < 0x80:
      inc(i)
      continue
    let k = utf8SeqLen(s, i)
    if k > 0:
      inc(good)
      inc(i, k)
    elif isTruncatedTail(s, i):
      tailCut = true
      break
    else:
      inc(bad)
      inc(i)
  if bad == 0: return not tailCut or good >= 4
  result = good + bad >= 20 and bad <= 1 + (good + bad) div 50

func sanitizeUtf8*(s: string; replacement: string = "\xEF\xBF\xBD"): string =
  ## Заменяет каждый байт битой последовательности UTF-8 на replacement (по умолчанию
  ## U+FFFD). Корректная строка возвращается без копирования.
  ##
  ## ПРИМЕРЫ
  ##   sanitizeUtf8("a\xFFb") → "a\xEF\xBF\xBDb"
  ##   sanitizeUtf8("a\xFFb", "?") → "a?b"
  ##   sanitizeUtf8("\xE2\x80", "?") → "??"
  ##   sanitizeUtf8("Привет") → "Привет"
  ##   sanitizeUtf8("") → ""
  if isValidUtf8(s): return s
  result = newStringOfCap(len(s) + 16)
  var i = 0
  while i < len(s):
    let k = utf8SeqLen(s, i)
    if k == 0:
      add(result, replacement)
      inc(i)
    else:
      add(result, substr(s, i, i + k - 1))
      inc(i, k)

func cyrillicScore(utf8: string): int =
  ## Служебная: правдоподобие русского текста. Строчные кириллические буквы дают +1,
  ## прописные и «чужие» символы вне ASCII/кириллицы/пунктуации — −3.
  ## Нужна для выбора между cp1251, koi8-r и cp866.
  ##
  ## ПРИМЕРЫ
  ##   cyrillicScore("привет") → 6
  ##   cyrillicScore("Привет") → 2
  ##   cyrillicScore("hello, world") → 0
  ##   cyrillicScore("é") → -3
  ##   cyrillicScore("") → 0
  var
    i = 0
    r: Rune
  while i < len(utf8):
    if int(utf8[i]) < 0x80:
      inc(i)
      continue
    r = nextRune(utf8, i)
    let c = int(r)
    if c in 0x430 .. 0x44F or c == 0x451: inc(result)
    elif c in 0x410 .. 0x42F or c == 0x401: dec(result, 3)
    elif c in 0x2010 .. 0x2026 or c in [0xAB, 0xBB, 0xA0, 0x2116]: discard
    else: dec(result, 3)

func decodeCyrillic(raw, enc: string): string =
  ## Служебная: декодирует raw из «cp1251», «koi8r» или «cp866»; прочие имена —
  ## данные возвращаются как есть.
  ##
  ## ПРИМЕРЫ
  ##   decodeCyrillic("\xCF\xF0\xE8", "cp1251") → "При"
  ##   decodeCyrillic("\xD0\xD2\xC9", "koi8r") → "при"
  ##   decodeCyrillic("\xAF\xE0\xA8", "cp866") → "при"
  ##   decodeCyrillic("abc", "utf8") → "abc"
  case enc
  of "cp1251": cp1251ToUtf8(raw)
  of "koi8r": koi8rToUtf8(raw)
  of "cp866": cp866ToUtf8(raw)
  else: raw

func detectCyrillicEncoding*(raw: string; sampleBytes: int = 32768): string =
  ## Выбирает среди "cp1251", "koi8r", "cp866" наиболее правдоподобную кодировку
  ## 8-битного русского текста по частоте строчных букв (cyrillicScore). Анализируются
  ## начало и середина данных (по sampleBytes). Для пустого/ASCII-текста — "cp1251".
  ##
  ## ПРИМЕРЫ
  ##   detectCyrillicEncoding("\xEF\xF0\xE8\xE2\xE5\xF2\x20\xEC\xE8\xF0\x2C\x20\xEA\xE0\xEA\x20\xE4\xE5\xEB\xE0\x20\xF3\x20\xF2\xE5\xE1\xFF\x20\xF1\xE5\xE3\xEE\xE4\xED\xFF") → "cp1251"
  ##   detectCyrillicEncoding("\xD0\xD2\xC9\xD7\xC5\xD4\x20\xCD\xC9\xD2\x2C\x20\xCB\xC1\xCB\x20\xC4\xC5\xCC\xC1\x20\xD5\x20\xD4\xC5\xC2\xD1\x20\xD3\xC5\xC7\xCF\xC4\xCE\xD1") → "koi8r"
  ##   detectCyrillicEncoding("\xAF\xE0\xA8\xA2\xA5\xE2\x20\xAC\xA8\xE0\x2C\x20\xAA\xA0\xAA\x20\xA4\xA5\xAB\xA0\x20\xE3\x20\xE2\xA5\xA1\xEF\x20\xE1\xA5\xA3\xAE\xA4\xAD\xEF") → "cp866"
  ##   detectCyrillicEncoding("") → "cp1251"
  var sample = newStringOfCap(sampleBytes)
  for part in [0, max(0, len(raw) div 2 - sampleBytes div 2)]:
    for k in part ..< min(len(raw), part + sampleBytes div 2): add(sample, raw[k])
  var
    best = "cp1251"
    bestScore = low(int)
  for enc in ["cp1251", "koi8r", "cp866"]:
    let sc = cyrillicScore(decodeCyrillic(sample, enc))
    if sc > bestScore:
      bestScore = sc
      best = enc
  result = best

proc decodeFrom*(raw, enc: string): string =
  ## Декодирует raw из кодировки enc (имя в любом регистре, «-» и «_» не важны).
  ## utf-8, windows-1251, koi8-r, cp866, utf-16 (LE/BE) — встроенные реализации,
  ## остальные — через iconv (std/encodings). Бросает TextError, если кодировка
  ## неизвестна или данные не перекодируются.
  ##
  ## ПРИМЕРЫ
  ##   decodeFrom("\xCF\xF0", "windows-1251") → "Пр"
  ##   decodeFrom("\xD0\xD2", "KOI8-R") → "пр"
  ##   decodeFrom("\x3F\x04", "UTF-16LE") → "п"
  ##   decodeFrom("\x04\x3F", "utf-16be") → "п"
  ##   decodeFrom("abc", "utf-8") → "abc"
  ##   decodeFrom("\xCF", "iso-8859-5") → "Я"
  let e = normEncodingName(enc)
  case e
  of "utf8", "":
    result = raw
  of "windows1251", "cp1251", "1251":
    result = cp1251ToUtf8(raw)
  of "koi8r", "koi8":
    result = koi8rToUtf8(raw)
  of "cp866", "ibm866", "866":
    result = cp866ToUtf8(raw)
  of "utf16", "utf16le":
    result = utf16ToUtf8(raw, false)
  of "utf16be":
    result = utf16ToUtf8(raw, true)
  else:
    try:
      result = convert(raw, "UTF-8", enc)
    except CatchableError:
      raise newException(TextError,
        "decodeFrom: не удалось перекодировать из «" & enc & "»: " & getCurrentExceptionMsg())

func looksLikeUtf16*(raw: string): int =
  ## Служебная: 0 — не UTF-16, 1 — UTF-16LE, 2 — UTF-16BE; решает по доле нулевых
  ## байтов в чётных/нечётных позициях первых 2 КБ (латиница и цифры в UTF-16
  ## дают нули в одной из позиций). Для кириллицы без латиницы может дать 0 —
  ## тогда нужен BOM.
  ##
  ## ПРИМЕРЫ
  ##   looksLikeUtf16("a\x00b\x00c\x00d\x00") → 1
  ##   looksLikeUtf16("\x00a\x00b\x00c\x00d") → 2
  ##   looksLikeUtf16("abcd") → 0
  ##   looksLikeUtf16("ab") → 0
  let n = min(len(raw), 2048) div 2 * 2
  if n < 4: return 0
  var
    even = 0
    odd = 0
  for k in 0 ..< n:
    if raw[k] == '\0':
      if k mod 2 == 0: inc(even) else: inc(odd)
  if odd * 4 > n div 2 and even == 0: return 1
  if even * 4 > n div 2 and odd == 0: return 2
  result = 0

proc decodeCodepage*(raw: string; cp: int): string {.gcsafe.}

func looksWesternBytes(s: string): bool =
  ## Латинский текст в cp1252: старшие байты стоят по одному внутри латинских слов.
  var high, inWord, paired = 0
  for i in 0 ..< len(s):
    if ord(s[i]) < 0xC0: continue
    inc(high)
    if (i > 0 and s[i - 1] in Letters) or (i + 1 < len(s) and s[i + 1] in Letters):
      inc(inWord)
    if (i > 0 and ord(s[i - 1]) >= 0xC0) or (i + 1 < len(s) and ord(s[i + 1]) >= 0xC0):
      inc(paired)
  result = inWord > 0 and inWord * 2 >= high and paired * 4 < high

proc decodeToUtf8*(raw: string; enc: string = ""): string =
  ## Приводит содержимое к UTF-8 по порядку: BOM UTF-16/UTF-8 → UTF-16 без BOM →
  ## корректный (или почти корректный, utf8Plausible) UTF-8 → кодировка enc, если
  ## задана → cp1252 (латинский
  ## текст) или автоопределение cp1251/koi8-r/cp866. Корректный UTF-8 возвращается
  ## как есть, даже если enc утверждает иное: заголовки часто лгут.
  ## Бинарные данные (NUL-байты) не обрабатываются — вызывающий проверяет сам.
  ##
  ## ПРИМЕРЫ
  ##   decodeToUtf8("\xEF\xF0\xE8\xE2\xE5\xF2\x20\xEC\xE8\xF0\x2C\x20\xEA\xE0\xEA\x20\xE4\xE5\xEB\xE0\x20\xF3\x20\xF2\xE5\xE1\xFF\x20\xF1\xE5\xE3\xEE\xE4\xED\xFF") → "привет мир, как дела у тебя сегодня"
  ##   decodeToUtf8("\xD0\xD2\xC9\xD7\xC5\xD4\x20\xCD\xC9\xD2\x2C\x20\xCB\xC1\xCB\x20\xC4\xC5\xCC\xC1\x20\xD5\x20\xD4\xC5\xC2\xD1\x20\xD3\xC5\xC7\xCF\xC4\xCE\xD1") → "привет мир, как дела у тебя сегодня"
  ##   decodeToUtf8("\xAF\xE0\xA8\xA2\xA5\xE2\x20\xAC\xA8\xE0\x2C\x20\xAA\xA0\xAA\x20\xA4\xA5\xAB\xA0\x20\xE3\x20\xE2\xA5\xA1\xEF\x20\xE1\xA5\xA3\xAE\xA4\xAD\xEF") → "привет мир, как дела у тебя сегодня"
  ##   decodeToUtf8("\xEF\xBB\xBFПривет") → "Привет"
  ##   decodeToUtf8("\xFF\xFE\x3F\x04") → "п"
  ##   decodeToUtf8("Привет", "windows-1251") → "Привет"
  ##   decodeToUtf8("\xB8", "windows-1251") → "ё"
  ##   decodeToUtf8("Un caf\xE9 tr\xE8s chaud") → "Un café très chaud"
  ##   decodeToUtf8("") → ""
  if len(raw) >= 2 and raw[0] == '\xFF' and raw[1] == '\xFE':
    return utf16ToUtf8(raw[2 .. ^1], false)
  if len(raw) >= 2 and raw[0] == '\xFE' and raw[1] == '\xFF':
    return utf16ToUtf8(raw[2 .. ^1], true)
  var data = raw
  if startsWith(data, "\xEF\xBB\xBF"): data = data[3 .. ^1]
  let u16 = looksLikeUtf16(data)
  if u16 != 0: return utf16ToUtf8(data, u16 == 2)
  if utf8Plausible(data): return sanitizeUtf8(data)
  let e = normEncodingName(enc)
  if e in ["", "utf8", "ascii", "usascii"]:
    if looksWesternBytes(data): return decodeCodepage(data, 1252)
    return decodeCyrillic(data, detectCyrillicEncoding(data))
  result = decodeFrom(data, enc)

func xmlDeclaredEncoding*(head: string): string =
  ## Кодировка из XML-декларации в начале данных (в нижнем регистре); "utf-8", если
  ## декларации или атрибута encoding нет. Смотрит только первые 512 байт.
  ##
  ## ПРИМЕРЫ
  ##   xmlDeclaredEncoding("<?xml version=\"1.0\" encoding=\"Windows-1251\"?>") → "windows-1251"
  ##   xmlDeclaredEncoding("<?xml version='1.0' encoding='KOI8-R'?>") → "koi8-r"
  ##   xmlDeclaredEncoding("<?xml version=\"1.0\"?><a/>") → "utf-8"
  ##   xmlDeclaredEncoding("<a/>") → "utf-8"
  ##   xmlDeclaredEncoding("") → "utf-8"
  result = "utf-8"
  let
    lo = toLowerAscii(head[0 ..< min(len(head), 512)])
    decl = find(lo, "<?xml")
  if decl < 0: return
  let
    endDecl = find(lo, "?>", decl)
    pos = find(lo, "encoding", decl)
  if pos < 0 or (endDecl >= 0 and pos > endDecl): return
  var q = pos + len("encoding")
  while q < len(lo) and lo[q] in {' ', '='}: inc(q)
  if q >= len(lo) or lo[q] notin {'"', '\''}: return
  let stop = find(lo, lo[q], q + 1)
  if stop > q + 1: result = lo[q + 1 ..< stop]

func forceXmlUtf8Decl*(s: string): string =
  ## Заменяет значение encoding="…" в XML-декларации на "UTF-8" (нужно после
  ## перекодирования текста). Без декларации или без encoding — строка не меняется.
  ##
  ## ПРИМЕРЫ
  ##   forceXmlUtf8Decl("<?xml version=\"1.0\" encoding=\"windows-1251\"?><a/>") → "<?xml version=\"1.0\" encoding=\"UTF-8\"?><a/>"
  ##   forceXmlUtf8Decl("<?xml version=\"1.0\"?><a/>") → "<?xml version=\"1.0\"?><a/>"
  ##   forceXmlUtf8Decl("<a/>") → "<a/>"
  result = s
  let
    lo = toLowerAscii(s[0 ..< min(len(s), 512)])
    declEnd = find(lo, "?>")
    pos = find(lo, "encoding=")
  if pos < 0 or declEnd < 0 or pos > declEnd or find(lo, "<?xml") < 0: return
  let q = pos + len("encoding=")
  if q < len(lo) and lo[q] in {'"', '\''}:
    let stop = find(lo, lo[q], q + 1)
    if stop > q: result = s[0 ..< q] & "\"UTF-8\"" & s[stop + 1 .. ^1]

proc decodeXmlBytes*(data: string): string =
  ## Приводит XML (FB2, XHTML…) к UTF-8 по BOM, XML-декларации или содержимому;
  ## декларацию в результате заменяет на encoding="UTF-8".
  ##
  ## ПРИМЕРЫ
  ##   decodeXmlBytes("<?xml version=\"1.0\" encoding=\"windows-1251\"?><a>\xCF\xF0</a>") → "<?xml version=\"1.0\" encoding=\"UTF-8\"?><a>Пр</a>"
  ##   decodeXmlBytes("<a>Привет</a>") → "<a>Привет</a>"
  result = forceXmlUtf8Decl(decodeToUtf8(data, xmlDeclaredEncoding(data)))

func looksMojibake*(text: string): bool =
  ## Эвристика «кракозябр»: UTF-8, прочитанный как Latin-1 («Ð¿Ñ€…»), либо cp1251,
  ## прочитанный как Latin-1 («Ïðèâåò»). Анализирует до 20 000 букв.
  ##
  ## ПРИМЕРЫ
  ##   looksMojibake("Ð¿Ñ€Ð¸Ð²ÐµÑ‚ Ð¼Ð¸Ñ€ Ð¿Ñ€Ð¸Ð²ÐµÑ‚") → true
  ##   looksMojibake("Ïðèâåò ìèð, êàê äåëà") → true
  ##   looksMojibake("Привет, как дела") → false
  ##   looksMojibake("Hello, world") → false
  ##   looksMojibake("") → false
  var
    i = 0
    r: Rune
    letters = 0
    pairs = 0
    latin1 = 0
    prevLead = false
  while i < len(text) and letters < 20000:
    if int(text[i]) < 0x80:
      if text[i] in Letters: inc(letters)
      prevLead = false
      inc(i)
      continue
    r = nextRune(text, i)
    let c = int(r)
    if prevLead and c in 0x80 .. 0xBF: inc(pairs)
    prevLead = c == 0xD0 or c == 0xD1
    if c in 0xC0 .. 0xFF:
      inc(latin1)
      inc(letters)
    elif isLetterRune(r): inc(letters)
  result = letters > 0 and (pairs * 20 > letters or latin1 * 10 > letters * 6)

# --- Кодовые страницы старых форматов (RTF, DOC, XLS) --------------------------------

const
  Cp1252High: array[32, int] = [
    # 0x80..0x9F; остальные байты cp1252 совпадают с кодовыми точками Unicode
    0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178]

proc decodeCodepage*(raw: string; cp: int): string =
  ## Служебная: байты в кодовой странице Windows cp → UTF-8. Частые страницы
  ## декодируются своими таблицами, прочие (1250, 932…) — через std/encodings;
  ## если система такой страницы не знает, берётся cp1252.
  ##
  ## ПРИМЕРЫ
  ##   decodeCodepage("\xCF\xF0", 1251) → "Пр"
  ##   decodeCodepage("\x93a\x94 \xE9", 1252) → "“a” é"
  case cp
  of 1251: return cp1251ToUtf8(raw)
  of 866: return cp866ToUtf8(raw)
  of 20866, 21866: return koi8rToUtf8(raw)
  of 65001: return sanitizeUtf8(raw)
  of 0, 1252: discard
  else:
    try:
      return convert(raw, "UTF-8", "CP" & $cp)
    except CatchableError:
      discard
  result = newStringOfCap(len(raw))
  for ch in raw:
    let b = ord(ch)
    if b in 0x80 .. 0x9F: putRune(result, Cp1252High[b - 0x80])
    else: putRune(result, b)

proc byteTable*(cp: int): array[256, int] =
  ## Служебная: таблица «байт → кодовая точка» однобайтовой страницы.
  for b in 0 .. 255:
    let s = decodeCodepage($chr(b), cp)
    result[b] = if len(s) > 0: int(runeAt(s, 0)) else: 0x20

func looksCp1251Bytes*(s: string): bool =
  ## Служебная: однобайтовый текст на самом деле кириллический (cp1251). Русские
  ## Word 6/95 нередко пишут «английский» язык при байтах cp1251. В кириллических
  ## словах байты ≥ 0xC0 идут подряд, а акцентированные буквы западных языков
  ## стоят поодиночке среди ASCII.
  ##
  ## ПРИМЕРЫ
  ##   looksCp1251Bytes("Setup \xD3\xF1\xF2\xE0\xED\xEE\xE2\xEA\xE0 Microsoft Word") → true
  ##   looksCp1251Bytes("d\xE9j\xE0 cr\xE9\xE9, \xE9l\xE8ve fran\xE7ais") → false
  var high, paired = 0
  for i in 0 ..< len(s):
    if ord(s[i]) < 0xC0: continue
    inc(high)
    if (i > 0 and ord(s[i - 1]) >= 0xC0) or (i + 1 < len(s) and ord(s[i + 1]) >= 0xC0):
      inc(paired)
  result = paired >= 6 and paired * 2 > high
