## TextProcessing: Статистика, язык, частоты слов.

import unicode, tables, sets, algorithm
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import charsets, runes, segmentation, types

# --- Статистика -------------------------------------------------------------------------
func textStats*(text: string): TextStats =
  ## Один проход: размеры, классы символов, строки, слова, мусор. Основа для
  ## фильтрации плохих книг (OCR-шум, неверная кодировка). Поле lines = число '\n' + 1
  ## (пустой текст — 0). Битый байт UTF-8 считается в invalid и не входит в runes.
  ##
  ## ПРИМЕРЫ
  ##   textStats("Привет, Мир 123!\nabc").words → 4
  ##   textStats("Привет, Мир 123!\nabc").letters → 12
  ##   textStats("Привет, Мир 123!\nabc").upper → 2
  ##   textStats("Привет, Мир 123!\nabc").cyrillic → 9
  ##   textStats("Привет, Мир 123!\nabc").latin → 3
  ##   textStats("Привет, Мир 123!\nabc").digits → 3
  ##   textStats("Привет, Мир 123!\nabc").lines → 2
  ##   textStats("a\xD0b").invalid → 1
  ##   textStats("Ёё").upper → 1
  ##   textStats("").lines → 0
  result.bytes = len(text)
  var
    i = 0
    r: Rune
    inWord = false
  let n = len(text)
  if n > 0: result.lines = 1
  while i < n:
    let b = text[i]
    var cp: int
    if int(b) < 0x80:
      cp = int(b)
      inc(i)
    else:
      let k = utf8SeqLen(text, i)
      if k == 0:
        inc(result.invalid)
        inc(i)
        inWord = false
        continue
      fastRuneAt(text, i, r, true)
      cp = int(r)
    inc(result.runes)
    let rr = Rune(cp)
    var isW = false
    if cp == 0xFFFD: inc(result.replacement)
    if cp == 10: inc(result.lines)
    if cp < 0x20 and cp notin [9, 10, 13] or cp in 0x7F .. 0x9F:
      inc(result.control)
    elif isSpaceRune(rr): inc(result.spaces)
    elif isDigitRune(rr):
      inc(result.digits)
      isW = true
    elif isLetterRune(rr):
      inc(result.letters)
      isW = true
      if isUpperRune(rr): inc(result.upper)
      if cp in 0x400 .. 0x4FF: inc(result.cyrillic)
      elif cp < 0x250: inc(result.latin)
    elif isPunctRune(rr): inc(result.punct)
    if isW and not inWord: inc(result.words)
    inWord = isW

func garbageRatio*(st: TextStats): float =
  ## Доля «мусора» (битые байты, U+FFFD, управляющие) среди символов, 0..1.
  ##
  ## ПРИМЕРЫ
  ##   garbageRatio(textStats("ab\xFFcd")) → 0.2
  ##   garbageRatio(textStats("abc")) → 0.0
  ##   garbageRatio(textStats("")) → 0.0
  let total = st.runes + st.invalid
  if total == 0: return 0.0
  result = float(st.invalid + st.replacement + st.control) / float(total)

func looksLikeText*(text: string; maxGarbage: float = 0.02;
                    minLetterRatio: float = 0.3): bool =
  ## Быстрая проверка «это человекочитаемый текст»: мало мусора (≤ maxGarbage),
  ## достаточно букв (≥ minLetterRatio от всех символов), нет «кракозябр».
  ## Проверяйте на фрагменте (например, из середины книги).
  ##
  ## ПРИМЕРЫ
  ##   looksLikeText("Привет мир, как дела?") → true
  ##   looksLikeText("") → false
  ##   looksLikeText("12 34 56 78 90 12") → false
  ##   looksLikeText("a\x01\x02\x03\x04\x05\x06\x07") → false
  ##   looksLikeText("Ð¿Ñ€Ð¸Ð²ÐµÑ‚ Ð¼Ð¸Ñ€ Ð¿Ñ€Ð¸Ð²ÐµÑ‚") → false
  if len(text) == 0: return false
  let st = textStats(text)
  if st.runes == 0: return false
  result = garbageRatio(st) <= maxGarbage and
           float(st.letters) / float(st.runes) >= minLetterRatio and
           not looksMojibake(text)

# --- Язык ------------------------------------------------------------------------------------

const
  RuStopList = ["и", "в", "во", "не", "что", "он", "на", "я", "с", "со", "как", "а",
    "то", "все", "она", "так", "его", "но", "да", "ты", "к", "у", "же", "вы", "за",
    "бы", "по", "только", "ее", "мне", "было", "вот", "от", "меня", "еще", "нет",
    "о", "из", "ему", "теперь", "когда", "даже", "ну", "вдруг", "ли", "если", "уже",
    "или", "ни", "быть", "был", "него", "до", "вас", "нибудь", "опять", "уж", "вам",
    "ведь", "там", "потом", "себя", "ничего", "ей", "может", "они", "тут", "где",
    "есть", "надо", "ней", "для", "мы", "тебя", "их", "чем", "была", "сам", "чтоб",
    "без", "будто", "чего", "раз", "тоже", "себе", "под", "будет", "ж", "тогда",
    "кто", "этот", "того", "потому", "этого", "какой", "совсем", "ним", "здесь",
    "этом", "один", "почти", "мой", "тем", "чтобы", "нее", "сейчас", "были", "куда",
    "зачем", "всех", "никогда", "можно", "при", "наконец", "два", "об", "другой",
    "хоть", "после", "над", "больше", "тот", "через", "эти", "нас", "про", "всего",
    "них", "какая", "много", "разве", "три", "эту", "моя", "впрочем", "хорошо",
    "свою", "этой", "перед", "иногда", "лучше", "чуть", "том", "нельзя", "такой",
    "им", "более", "всегда", "конечно", "всю", "между"]
    ## Русские стоп-слова (в форме normalizeForSearch: без «ё»).

  EnStopList = ["a", "about", "after", "all", "also", "an", "and", "any", "are", "as",
    "at", "be", "because", "been", "but", "by", "can", "could", "did", "do", "does",
    "for", "from", "had", "has", "have", "he", "her", "him", "his", "how", "i", "if",
    "in", "into", "is", "it", "its", "just", "me", "more", "my", "no", "not", "of",
    "on", "one", "only", "or", "other", "our", "out", "over", "she", "so", "some",
    "such", "than", "that", "the", "their", "them", "then", "there", "these", "they",
    "this", "to", "up", "was", "we", "were", "what", "when", "which", "who", "will",
    "with", "would", "you", "your"]

  LatinLangWords = [
    ("en", ["the", "of", "and", "to", "in", "is", "that", "was", "for", "with", "his", "he", "it", "as", "on", "had", "you", "not", "be", "at"]),
    ("de", ["der", "die", "das", "und", "ist", "nicht", "ein", "eine", "zu", "den", "mit", "von", "sich", "auf", "auch", "dem", "es", "er", "sie", "ich"]),
    ("fr", ["le", "la", "les", "de", "des", "du", "et", "est", "un", "une", "que", "qui", "pas", "pour", "dans", "ne", "se", "ce", "il", "elle"]),
    ("es", ["el", "los", "las", "del", "y", "es", "en", "un", "una", "que", "por", "con", "no", "se", "su", "para", "lo", "al", "como", "pero"]),
    ("it", ["il", "lo", "gli", "di", "del", "della", "e", "è", "un", "una", "che", "non", "per", "con", "si", "da", "al", "come", "più", "ma"]),
    ("pt", ["os", "as", "do", "da", "dos", "das", "é", "um", "uma", "que", "não", "para", "com", "se", "em", "por", "mais", "são", "está", "ao"])]

  # Константы, чтобы isStopWord можно было вызывать из потоков
  RuStopWords*: HashSet[string] = toHashSet(RuStopList)

  EnStopWords*: HashSet[string] = toHashSet(EnStopList)

proc isStopWord*(word: string; lang: string = "ru"): bool =
  ## Стоп-слово ли word. Слово должно быть в канонической форме (normalizeForSearch).
  ## lang: "ru" | "en"; для других языков всегда false.
  ##
  ## ПРИМЕРЫ
  ##   isStopWord("и") → true
  ##   isStopWord("книга") → false
  ##   isStopWord(normalizeForSearch("Всё")) → true
  ##   isStopWord("the", "en") → true
  ##   isStopWord("и", "en") → false
  ##   isStopWord("the", "de") → false
  case lang
  of "ru": result = word in RuStopWords
  of "en": result = word in EnStopWords
  else: result = false

proc sampleMiddle*(text: string; sampleBytes: int): string =
  ## Служебная: фрагмент не более sampleBytes байт из СЕРЕДИНЫ текста (в начале и в
  ## конце книг — служебные страницы), без разрезания символа UTF-8.
  ##
  ## ПРИМЕРЫ
  ##   sampleMiddle("abc", 10) → "abc"
  ##   sampleMiddle("0123456789", 4) → "3456"
  ##   sampleMiddle("абвгд", 4) → "бв"
  if len(text) <= sampleBytes: return text
  let a = alignToRuneStart(text, (len(text) - sampleBytes) div 2)
  result = truncateUtf8(substr(text, a), sampleBytes)

proc detectLanguage*(text: string; sampleBytes: int = 65536): string =
  ## Язык по фрагменту из СЕРЕДИНЫ текста: "ru" "uk" "be" "en" "de" "fr" "es" "it" "pt"
  ## "el" "ar" "he" "zh" "ja" "ko", либо "" — если букв слишком мало (< 20) или язык
  ## неопределим. Кириллица различается по буквам (ы э ъ — ru; ї є ґ — uk; ў — be),
  ## латиница — по частоте служебных слов. Родственные языки (болгарский, сербский,
  ## казахский) определяются как ru/uk по набору букв — результат приблизителен.
  ##
  ## ПРИМЕРЫ
  ##   detectLanguage("Привет, как у тебя дела сегодня? Всё хорошо, спасибо большое за вопрос") → "ru"
  ##   detectLanguage("Привіт, як у тебе справи сьогодні? Все добре, дякую за питання їжак") → "uk"
  ##   detectLanguage("Прывітанне, як ты сёння? Ўсё добра, дзякуй за пытанне, ўсё ў парадку") → "be"
  ##   detectLanguage("The quick brown fox jumps over the lazy dog and it was not that he had been") → "en"
  ##   detectLanguage("Das ist nicht der Hund und die Katze ist mit dem Mann von der Frau auf dem Tisch") → "de"
  ##   detectLanguage("Γειά σου κόσμε, πώς είσαι σήμερα φίλε μου") → "el"
  ##   detectLanguage("你好世界这是一个测试文本用于语言检测的例子") → "zh"
  ##   detectLanguage("hi") → ""
  ##   detectLanguage("") → ""
  let s = sampleMiddle(text, sampleBytes)
  var
    cyr, lat, greek, arabic, hebrew, cjk, kana, hangul = 0
    ru, uk, be = 0
    i = 0
    r: Rune
  while i < len(s):
    if int(s[i]) < 0x80:
      if s[i] in Letters: inc(lat)
      inc(i)
      continue
    r = nextRune(s, i)
    let c = int(foldRune(r, false))
    if c in 0x400 .. 0x4FF:
      inc(cyr)
      case c
      of 0x44B, 0x44D, 0x44A: inc(ru)
      of 0x457, 0x454, 0x491: inc(uk, 3)
      of 0x456:
        inc(uk)
        inc(be)
      of 0x45E: inc(be, 5)
      else: discard
    elif c in 0x370 .. 0x3FF: inc(greek)
    elif c in 0x590 .. 0x5FF: inc(hebrew)
    elif c in 0x600 .. 0x6FF: inc(arabic)
    elif c in 0x3040 .. 0x30FF: inc(kana)
    elif c in 0x4E00 .. 0x9FFF: inc(cjk)
    elif c in 0xAC00 .. 0xD7AF: inc(hangul)
    elif c in 0xC0 .. 0x24F and isLetterRune(r): inc(lat)
  let total = cyr + lat + greek + arabic + hebrew + cjk + kana + hangul
  if total < 20: return ""
  let top = max([cyr, lat, greek, arabic, hebrew, cjk + kana, hangul])
  if top == cyr:
    if ru * 3 >= uk + be: return "ru"
    return (if be > uk: "be" else: "uk")
  if top == greek: return "el"
  if top == arabic: return "ar"
  if top == hebrew: return "he"
  if top == hangul: return "ko"
  if top == cjk + kana: return (if kana > 0: "ja" else: "zh")
  var
    bestLang = ""
    bestHits = 0
    tokens = 0
    hits = initCountTable[string]()
  for w in words(s, true):
    inc(tokens)
    if tokens > 4000: break
    for (lang, list) in LatinLangWords:
      if w in list: inc(hits, lang)
  for lang, cnt in pairs(hits):
    if cnt > bestHits:
      bestHits = cnt
      bestLang = lang
  result = bestLang

func xapianStemmer*(lang: string): string =
  ## Имя стеммера Xapian по коду языка; "none" — если стеммера нет.
  ##
  ## ПРИМЕРЫ
  ##   xapianStemmer("ru") → "russian"
  ##   xapianStemmer("en") → "english"
  ##   xapianStemmer("uk") → "none"
  ##   xapianStemmer("") → "none"
  case lang
  of "ru": "russian"
  of "en": "english"
  of "de": "german"
  of "fr": "french"
  of "es": "spanish"
  of "it": "italian"
  of "pt": "portuguese"
  else: "none"

# --- Частоты слов -------------------------------------------------------------------------
proc countWordFreqs*(freq: var WordFreq; text: string; minLen: int = 1;
                     stop: HashSet[string] = initHashSet[string]()) =
  ## Добавляет слова text (в канонической форме) в таблицу частот. Слова короче
  ## minLen рун, длиннее MaxXapianTermBytes или из stop пропускаются.
  ##
  ## ПРИМЕРЫ
  ##   (var f: WordFreq; countWordFreqs(f, "Мама мыла раму. Мама!"); (f["мама"], f["мыла"])) → (2, 1)
  ##   (var f: WordFreq; countWordFreqs(f, "я мама", 2); len(f)) → 1
  ##   (var f: WordFreq; countWordFreqs(f, "и мама и", stop = RuStopWords); len(f)) → 1
  ##   (var f: WordFreq; countWordFreqs(f, ""); len(f)) → 0
  for w in words(text, true):
    if len(w) > MaxXapianTermBytes: continue
    if minLen > 1 and runeLen(w) < minLen: continue
    if len(stop) > 0 and w in stop: continue
    inc(freq, w)

proc mergeFreqs*(dst: var WordFreq; src: WordFreq) =
  ## dst += src: объединяет частоты из потоков или пачек книг.
  ##
  ## ПРИМЕРЫ
  ##   (var a, b: WordFreq; countWordFreqs(a, "x y x"); countWordFreqs(b, "x z"); mergeFreqs(a, b); (a["x"], a["y"], a["z"])) → (3, 1, 1)
  ##   (var a, b: WordFreq; mergeFreqs(a, b); len(a)) → 0
  for w, c in pairs(src): inc(dst, w, c)

proc pruneFreqs*(freq: var WordFreq; minCount: int): int {.discardable.} =
  ## Удаляет слова с частотой < minCount — ограничивает память при обработке сотен
  ## тысяч книг (вызывайте периодически). Возвращает число удалённых.
  ##
  ## ПРИМЕРЫ
  ##   (var f: WordFreq; countWordFreqs(f, "a a a b"); let removed = pruneFreqs(f, 2); (removed, len(f))) → (1, 1)
  ##   (var f: WordFreq; countWordFreqs(f, "a b"); pruneFreqs(f, 1)) → 0
  var kept = initCountTable[string](max(64, len(freq) div 2))
  for w, c in pairs(freq):
    if c >= minCount: inc(kept, w, c)
  result = len(freq) - len(kept)
  freq = kept

proc topWords*(freq: WordFreq; n: int): seq[tuple[word: string, count: int]] =
  ## n самых частых слов (по убыванию; при равенстве — по алфавиту). n < 0 — все.
  ##
  ## ПРИМЕРЫ
  ##   (var f: WordFreq; countWordFreqs(f, "б а б в а б"); topWords(f, 2)) → @[(word: "б", count: 3), (word: "а", count: 2)]
  ##   (var f: WordFreq; countWordFreqs(f, "б а"); topWords(f, -1)) → @[(word: "а", count: 1), (word: "б", count: 1)]
  ##   (var f: WordFreq; countWordFreqs(f, "б а"); len(topWords(f, 0))) → 0
  for w, c in pairs(freq): add(result, (w, c))
  sort(result, proc(x, y: tuple[word: string, count: int]): int =
    if x.count != y.count: cmp(y.count, x.count) else: cmp(x.word, y.word))
  if n >= 0 and len(result) > n: setLen(result, n)

proc countNgrams*(freq: var WordFreq; text: string; n: int = 2;
                  maxBytes: int = MaxXapianTermBytes) =
  ## Подсчёт словосочетаний из n слов (через пробел) в канонической форме;
  ## словосочетания длиннее maxBytes байт пропускаются. Фильтрацию редких делайте
  ## через pruneFreqs.
  ##
  ## ПРИМЕРЫ
  ##   (var f: WordFreq; countNgrams(f, "а б в а б"); (f["а б"], f["б в"], f["в а"])) → (2, 1, 1)
  ##   (var f: WordFreq; countNgrams(f, "а б в", 3); len(f)) → 1
  ##   (var f: WordFreq; countNgrams(f, "а б", 3); len(f)) → 0
  ##   (var f: WordFreq; countNgrams(f, "а б", 0); len(f)) → 0
  if n < 1: return
  var window: seq[string] = @[]
  for w in words(text, true):
    add(window, w)
    if len(window) > n: delete(window, 0)
    if len(window) == n:
      let g = join(window, " ")
      if len(g) <= maxBytes: inc(freq, g)
