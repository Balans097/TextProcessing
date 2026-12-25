## TextProcessing: Слова, предложения, абзацы, фрагменты.

import unicode
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import runes, types

func countWords*(text: string): int =
  ## Число слов = число серий непробельных символов (ASCII-пробелы). Быстрее tokenize
  ## и не зависит от Unicode: «слово,другое» — одно слово. Для «настоящих» слов
  ## (буквы и цифры) используйте countTokens.
  ##
  ## ПРИМЕРЫ
  ##   countWords("слово,другое  третье") → 2
  ##   countWords("a\tb\nc") → 3
  ##   countWords("   ") → 0
  ##   countWords("") → 0
  var inWord = false
  for c in text:
    if c in Whitespace: inWord = false
    elif not inWord:
      inc(result)
      inWord = true

func peekIsWordRune(s: string; i: int): bool =
  ## Служебная: в позиции i строки стоит буква или цифра (за концом — false).
  ##
  ## ПРИМЕРЫ
  ##   peekIsWordRune("a-b", 0) → true
  ##   peekIsWordRune("a-b", 1) → false
  ##   peekIsWordRune("a", 5) → false
  i < len(s) and isWordRune(peekRune(s, i))

iterator wordSpans*(text: string; keepConnectors: bool = true): tuple[a, b: int] =
  ## Лениво выдаёт байтовые границы [a, b) слов (буквы и цифры любых алфавитов).
  ## Внутри слова допускаются дефис, апостроф и невидимые символы/ударения
  ## («что-то», «don't», «уда́рение»), если keepConnectors = true; на краях слова
  ## они не входят в него. Битые байты UTF-8 разделяют слова. Ничего не выделяет в
  ## памяти — основа всех подсчётов ниже.
  ##
  ## ПРИМЕРЫ
  ##   toSeq(wordSpans("ab cd")) → @[(a: 0, b: 2), (a: 3, b: 5)]
  ##   toSeq(wordSpans("don't")) → @[(a: 0, b: 5)]
  ##   toSeq(wordSpans("don't", false)) → @[(a: 0, b: 3), (a: 4, b: 5)]
  ##   toSeq(wordSpans("-ab-")) → @[(a: 1, b: 3)]
  ##   toSeq(wordSpans("a1, б2")) → @[(a: 0, b: 2), (a: 4, b: 7)]
  ##   len(toSeq(wordSpans(""))) → 0
  let n = len(text)
  var
    i = 0
    start = -1
    last = 0
    r: Rune
  while i < n:
    let p = i
    if int(text[i]) < 0x80:
      r = Rune(int(text[i]))
      inc(i)
    else:
      r = nextRune(text, i)
    let c = int(r)
    if isWordRune(r):
      if start < 0: start = p
      last = i
    elif start >= 0 and isIgnorableRune(c):
      if c in 0x300 .. 0x36F: last = i    # знак над буквой — часть слова
    elif start >= 0 and keepConnectors and c in [0x27, 0x2019, 0x2D] and
        peekIsWordRune(text, i):
      discard
    elif start >= 0:
      yield (start, last)
      start = -1
  if start >= 0: yield (start, last)

iterator words*(text: string; lower: bool = false): string =
  ## Слова текста по одному; при lower — в канонической форме normalizeForSearch
  ## (нижний регистр, ё→е, без ударений).
  ##
  ## ПРИМЕРЫ
  ##   toSeq(words("Мама мыла Ёлку")) → @["Мама", "мыла", "Ёлку"]
  ##   toSeq(words("Мама мыла Ёлку", true)) → @["мама", "мыла", "елку"]
  ##   toSeq(words("а-б, в")) → @["а-б", "в"]
  ##   len(toSeq(words(""))) → 0
  for (a, b) in wordSpans(text):
    let w = substr(text, a, b - 1)
    yield (if lower: normalizeForSearch(w) else: w)

func tokenize*(text: string; lower: bool = true; minLen: int = 1;
               maxBytes: int = MaxXapianTermBytes): seq[string] =
  ## Список слов. Слова короче minLen РУН и длиннее maxBytes БАЙТ отбрасываются
  ## (последнее защищает Xapian от термов длиннее 245 байт). maxBytes ≤ 0 — без предела.
  ##
  ## ПРИМЕРЫ
  ##   tokenize("Что-то don't 3.14") → @["что-то", "don't", "3", "14"]
  ##   tokenize("Ёж", lower = false) → @["Ёж"]
  ##   tokenize("а бв где", minLen = 2) → @["бв", "где"]
  ##   tokenize("abcdef gh", maxBytes = 4) → @["gh"]
  ##   tokenize("ab\xD0cd ef") → @["ab", "cd", "ef"]
  ##   len(tokenize("")) → 0
  for w in words(text, lower):
    if maxBytes > 0 and len(w) > maxBytes: continue
    if minLen > 1 and runeLen(w) < minLen: continue
    add(result, w)

func countTokens*(text: string): int =
  ## Число слов в смысле wordSpans (без выделения памяти).
  ##
  ## ПРИМЕРЫ
  ##   countTokens("слово,другое  третье") → 3
  ##   countTokens("что-то там") → 2
  ##   countTokens("... !!!") → 0
  ##   countTokens("") → 0
  for _ in wordSpans(text): inc(result)

# --- Предложения и абзацы -----------------------------------------------------

const
  TitleAbbrevs = ["г", "ул", "им", "св", "проф", "акад", "тов", "пр", "пер",
                  "mr", "mrs", "ms", "dr", "prof", "st", "sr", "jr"]
    ## После них точка не заканчивает предложение, даже перед заглавной буквой.

  PlainAbbrevs = ["т.е", "т.д", "т.п", "т.к", "т.н", "и т.д", "и т.п", "др",
                  "см", "рис", "табл", "стр", "напр", "руб", "коп", "тыс", "млн",
                  "млрд", "гг", "etc", "vs", "e.g", "i.e", "fig", "no", "p", "pp",
                  "с", "о", "ср", "англ", "лат", "нем", "франц", "ок"]
    ## После них точка не заканчивает предложение, если дальше — строчная буква/цифра.

func terminatorLen(s: string; i: int): int =
  ## Служебная: длина терминатора предложения в байтовой позиции i: «.», «!», «?» — 1,
  ## «…» — 3, иначе 0.
  ##
  ## ПРИМЕРЫ
  ##   terminatorLen("а.", 2) → 1
  ##   terminatorLen("а?", 2) → 1
  ##   terminatorLen("а…", 2) → 3
  ##   terminatorLen("а,", 2) → 0
  if s[i] in {'.', '!', '?'}: return 1
  if isAt(s, "…", i): return 3
  result = 0

func closerLen(s: string; i: int): int =
  ## Служебная: длина закрывающей кавычки или скобки в позиции i (" ' ) ] } » ” ’ “), иначе 0.
  ##
  ## ПРИМЕРЫ
  ##   closerLen(")", 0) → 1
  ##   closerLen("»", 0) → 2
  ##   closerLen("a", 0) → 0
  if s[i] in {'"', '\'', ')', ']', '}'}: return 1
  for q in ["»", "”", "’", "“"]:
    if isAt(s, q, i): return len(q)
  result = 0

func prevWordLower(s: string; endPos: int): string =
  ## Служебная: слово (с внутренними точками, до 24 байт), оканчивающееся перед
  ## endPos, в нижнем регистре. Слово ограничено пробелом, «(», кавычкой, «,», «;», «:».
  ##
  ## ПРИМЕРЫ
  ##   prevWordLower("Hello. World", 5) → "hello"
  ##   prevWordLower("Hello. World", 6) → "hello."
  ##   prevWordLower("(см", 5) → "см"
  ##   prevWordLower("т.е. да", 5) → "т.е"
  ##   prevWordLower("", 0) → ""
  var a = endPos
  while a > 0 and endPos - a < 24 and s[a - 1] notin Whitespace and
      s[a - 1] notin {'(', '"', '\'', ',', ';', ':'}: dec(a)
  a = alignToRuneStart(s, a)
  result = toLower(substr(s, a, endPos - 1))

func isSentenceBoundary(s: string; termStart, after: int; dotOnly: bool): bool =
  ## Служебная: заканчивает ли предложение терминатор в termStart (after — позиция
  ## сразу после терминаторов и закрывающих кавычек/скобок; dotOnly — терминатор
  ## состоит из одной точки). Не граница: следующее слово строчное, «3.14»,
  ## инициалы «А. С.», «ул.», «т.е.», «см.» перед строчной буквой/цифрой.
  ##
  ## ПРИМЕРЫ
  ##   isSentenceBoundary("Да. Нет.", 4, 5, true) → true
  ##   isSentenceBoundary("Да.", 4, 5, true) → true
  ##   isSentenceBoundary("Привет. мир", 12, 13, true) → false
  ##   isSentenceBoundary("т.е. да", 5, 6, true) → false
  ##   isSentenceBoundary("А. С. Пушкин", 6, 7, true) → false
  ##   isSentenceBoundary("ул. Ленина", 4, 5, true) → false
  ##   isSentenceBoundary("3.14", 1, 2, true) → false
  if after < len(s) and s[after] notin Whitespace: return false
  var nx = after
  while nx < len(s) and s[nx] in Whitespace: inc(nx)
  if nx >= len(s): return true
  let nr = peekRune(s, nx)
  if isLowerRune(nr): return false
  if not dotOnly and (isAt(s, "—", nx) or isAt(s, "–", nx)):
    var q = nx + 3
    while q < len(s) and s[q] == ' ': inc(q)
    if q < len(s) and isLowerRune(peekRune(s, q)): return false
  if dotOnly:
    let w = prevWordLower(s, termStart)
    if len(w) > 0:
      # инициалы: «А. С. Пушкин»
      let (lr, lsz) = lastRune(s, termStart - 1)
      if runeLen(w) == 1 and isUpperRune(lr) and
          (termStart - lsz == 0 or s[termStart - lsz - 1] in Whitespace + {'.'}):
        return false
      if w in TitleAbbrevs: return false
      if w in PlainAbbrevs and (isDigitRune(nr) or isLowerRune(nr)): return false
  result = true

iterator sentenceSpans*(text: string): tuple[a, b: int] =
  ## Лениво выдаёт границы предложений [a, b) без пробелов по краям. Терминаторы
  ## (. ! ? …) и закрывающие кавычки остаются в предложении. Не разрывает: «т.е.»,
  ## «ул. Ленина», «А. С. Пушкин», «3.14», «Что? — спросил он». Жёсткие границы:
  ## пустая строка и строка, начинающаяся с тире (диалог).
  ##
  ## ПРИМЕРЫ
  ##   toSeq(sentenceSpans("Hi. Go.")) → @[(a: 0, b: 3), (a: 4, b: 7)]
  ##   toSeq(sentenceSpans("No end")) → @[(a: 0, b: 6)]
  ##   toSeq(sentenceSpans("  Yes!  ")) → @[(a: 2, b: 6)]
  ##   len(toSeq(sentenceSpans("   "))) → 0
  let n = len(text)
  var
    i = 0
    start = 0
  while i < n:
    var
      cut = -1       # конец предложения (не включая); -1 — не граница
      resume = i + 1
    let c = text[i]
    if c == '\n':
      var j = i + 1
      while j < n and text[j] in {' ', '\t', '\r'}: inc(j)
      if j < n and text[j] == '\n':
        cut = i
        while j < n and text[j] in Whitespace: inc(j)
        resume = j
      elif j < n and (isAt(text, "—", j) or isAt(text, "–", j) or
                      (text[j] == '-' and j + 1 < n and text[j + 1] == ' ')):
        cut = i
        resume = j
    else:
      let tl = terminatorLen(text, i)
      if tl > 0:
        var
          j = i + tl
          dots = text[i] == '.' and tl == 1
        while j < n and (terminatorLen(text, j) > 0 or closerLen(text, j) > 0):
          if terminatorLen(text, j) > 0 and not (text[j] == '.' and tl == 1): dots = false
          j += max(terminatorLen(text, j), closerLen(text, j))
        if isSentenceBoundary(text, i, j, dots and j == i + 1):
          cut = j
          resume = j
        else:
          resume = j
    if cut >= 0:
      var
        a = start
        b = cut
      while a < b and text[a] in Whitespace: inc(a)
      while b > a and text[b - 1] in Whitespace: dec(b)
      if b > a: yield (a, b)
      while resume < n and text[resume] in Whitespace and text[resume] != '\n': inc(resume)
      start = resume
    i = max(resume, i + 1)
  var
    a = start
    b = n
  while a < b and text[a] in Whitespace: inc(a)
  while b > a and text[b - 1] in Whitespace: dec(b)
  if b > a: yield (a, b)

func splitIntoSentences*(text: string): seq[string] =
  ## Предложения текста (терминаторы сохраняются: разбиение без потерь).
  ##
  ## ПРИМЕРЫ
  ##   splitIntoSentences("Тише! Не плачь. Всё хорошо.") → @["Тише!", "Не плачь.", "Всё хорошо."]
  ##   splitIntoSentences("Т.е. он пришёл. А. С. Пушкин жил на ул. Ленина. Число 3.14 верно.") → @["Т.е. он пришёл.", "А. С. Пушкин жил на ул. Ленина.", "Число 3.14 верно."]
  ##   splitIntoSentences("Привет!!! Как дела?! Хорошо… Да.") → @["Привет!!!", "Как дела?!", "Хорошо…", "Да."]
  ##   splitIntoSentences("«Что?» — спросил он. Да.") → @["«Что?» — спросил он.", "Да."]
  ##   splitIntoSentences("Конец...\nНовая строка.\n\nАбзац два.\n— Диалог.\n— Ещё.") → @["Конец...", "Новая строка.", "Абзац два.", "— Диалог.", "— Ещё."]
  ##   splitIntoSentences("Без точки") → @["Без точки"]
  ##   len(splitIntoSentences("")) → 0
  for (a, b) in sentenceSpans(text): add(result, substr(text, a, b - 1))

func countSentences*(text: string): int =
  ## Число предложений (без выделения памяти).
  ##
  ## ПРИМЕРЫ
  ##   countSentences("Тише! Не плачь.") → 2
  ##   countSentences("Без точки") → 1
  ##   countSentences("") → 0
  for _ in sentenceSpans(text): inc(result)

iterator paragraphSpans*(text: string): tuple[a, b: int] =
  ## Абзацы — фрагменты, разделённые одной и более пустыми строками (строка из
  ## одних пробелов тоже пустая). Выдаёт байтовые границы [a, b) без пробелов по краям.
  ##
  ## ПРИМЕРЫ
  ##   toSeq(paragraphSpans("a\n\nb")) → @[(a: 0, b: 1), (a: 3, b: 4)]
  ##   toSeq(paragraphSpans("a\nb")) → @[(a: 0, b: 3)]
  ##   toSeq(paragraphSpans("\n\n a \n\n\n\n b \n")) → @[(a: 3, b: 4), (a: 10, b: 11)]
  ##   len(toSeq(paragraphSpans(""))) → 0
  let n = len(text)
  var
    i = 0
    start = 0
  while i < n:
    if text[i] == '\n':
      var j = i + 1
      while j < n and text[j] in {' ', '\t', '\r'}: inc(j)
      if j < n and text[j] == '\n':
        var
          a = start
          b = i
        while a < b and text[a] in Whitespace: inc(a)
        while b > a and text[b - 1] in Whitespace: dec(b)
        if b > a: yield (a, b)
        while j < n and text[j] in Whitespace: inc(j)
        start = j
        i = j
        continue
    inc(i)
  var
    a = start
    b = n
  while a < b and text[a] in Whitespace: inc(a)
  while b > a and text[b - 1] in Whitespace: dec(b)
  if b > a: yield (a, b)

func splitIntoParagraphs*(text: string): seq[string] =
  ## Абзацы текста (см. paragraphSpans).
  ##
  ## ПРИМЕРЫ
  ##   splitIntoParagraphs("a\n\nb\n \n\nc") → @["a", "b", "c"]
  ##   splitIntoParagraphs("один\nабзац") → @["один\nабзац"]
  ##   len(splitIntoParagraphs("")) → 0
  for (a, b) in paragraphSpans(text): add(result, substr(text, a, b - 1))

# --- Разбиение на чанки -----------------------------------------------------------
func findCut*(text: string; lo, hi, floor: int): int =
  ## Служебная: лучшее место разреза в (lo, hi]: граница абзаца, затем предложения,
  ## затем пробела. Если в этом окне границ нет — ближайший пробел в (floor, lo];
  ## иначе — граница UTF-8 символа не правее hi. Возвращает позицию разреза
  ## (первый байт следующего куска).
  ##
  ## ПРИМЕРЫ
  ##   findCut("ab\n\ncd efgh", 1, 8, 1) → 4
  ##   findCut("Hi. Go on now", 2, 8, 1) → 4
  ##   findCut("aaa bbb ccc", 6, 10, 1) → 8
  ##   findCut("aa bbbbbbbbbb", 8, 12, 1) → 3
  ##   findCut("абвгдежз", 6, 7, 1) → 6
  var k = hi
  while k > lo:
    if text[k - 1] == '\n' and k >= 2 and text[k - 2] == '\n': return k
    dec(k)
  k = hi
  while k > lo + 1:
    if text[k - 1] in Whitespace and text[k - 2] in {'.', '!', '?', '"', ')'}: return k
    dec(k)
  k = hi
  while k > lo:
    if text[k - 1] in Whitespace: return k
    dec(k)
  k = lo
  while k > floor:
    if text[k - 1] in Whitespace: return k
    dec(k)
  result = completeUtf8Prefix(text, hi)

iterator chunkSpans*(text: string; maxBytes: int; overlap: int = 0): tuple[a, b: int] =
  ## Режет текст на куски не более maxBytes байт по естественным границам
  ## (абзац → предложение → слово → граница UTF-8); слово не разрезается, пока в
  ## куске есть хоть один пробел. overlap — сколько байт конца предыдущего куска
  ## повторить в начале следующего (контекст для поиска/анализа); повтор начинается
  ## с целого слова. maxBytes < 4 считается равным 4 (самый длинный символ UTF-8):
  ## так цикл всегда продвигается вперёд. Пустой текст — ни одного куска.
  ##
  ## ПРИМЕРЫ
  ##   toSeq(chunkSpans("abc def ghi", 7)) → @[(a: 0, b: 4), (a: 4, b: 11)]
  ##   toSeq(chunkSpans("abcdefghij", 4)) → @[(a: 0, b: 4), (a: 4, b: 8), (a: 8, b: 10)]
  ##   toSeq(chunkSpans("абв", 1)) → @[(a: 0, b: 4), (a: 4, b: 6)]
  ##   len(toSeq(chunkSpans("", 10))) → 0
  let
    n = len(text)
    size = max(4, maxBytes)
  var pos = 0
  while pos < n:
    var stop = min(n, pos + size)
    if stop < n:
      stop = findCut(text, pos + (size * 3) div 4, stop, pos + 1)
      if stop <= pos: stop = alignToRuneStart(text, min(n, pos + size))
      if stop <= pos: stop = min(n, pos + size)
    yield (pos, stop)
    if stop >= n: break
    var nextPos = stop
    if overlap > 0 and stop - overlap > pos:
      var k = stop - overlap
      while k < stop and text[k] notin Whitespace: inc(k)
      while k < stop and text[k] in Whitespace: inc(k)
      if k < stop: nextPos = k
    nextPos = alignToRuneStart(text, nextPos)
    pos = (if nextPos > pos: nextPos else: stop)

func splitIntoChunks*(text: string; maxBytes: int; overlap: int = 0): seq[string] =
  ## Чанки text (см. chunkSpans). Типично: maxBytes = 64 КБ для индексатора.
  ##
  ## ПРИМЕРЫ
  ##   splitIntoChunks("aa bb cc dd", 5) → @["aa ", "bb ", "cc dd"]
  ##   splitIntoChunks("aa bb cc dd ee ff", 8, 4) → @["aa bb ", "bb cc ", "cc dd ", "dd ee ff"]
  ##   splitIntoChunks("Para one.\n\nPara two is longer.", 14) → @["Para one.\n\n", "Para two is ", "longer."]
  ##   splitIntoChunks("абв", 0) → @["аб", "в"]
  ##   splitIntoChunks("😀😀", 4) → @["😀", "😀"]
  ##   len(splitIntoChunks("", 10)) → 0
  for (a, b) in chunkSpans(text, maxBytes, overlap): add(result, substr(text, a, b - 1))
