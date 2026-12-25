## TextProcessing: Термы запроса, подсветка, сниппеты.

import unicode, algorithm
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import runes, segmentation, typography

# --- Запросы, сниппеты, подсветка ------------------------------------------------------

const
  QueryOperators = ["AND", "OR", "NOT", "XOR", "NEAR", "ADJ"]
    ## Операторы синтаксиса Xapian QueryParser: распознаются только ЗАГЛАВНЫМИ.

func queryTerms*(raw: string; skipFields: openArray[string] = []): seq[string] =
  ## Слова пользовательского запроса в канонической форме (normalizeForSearch):
  ## без операторов AND OR NOT XOR NEAR ADJ (только заглавные — как в Xapian), без
  ## «+», «-», скобок, кавычек и символа-маски, без префиксов полей («title:»).
  ## Поля из skipFields («ext», «lang»…) отбрасываются вместе со значением.
  ## Нужна для подсветки и выбора фрагмента сниппета.
  ##
  ## ПРИМЕРЫ
  ##   queryTerms("Кошка") → @["кошка"]
  ##   queryTerms("title:\"Кошки, собаки\" AND (+ёлка -мышь) OR ext:txt not 12:30") → @["кошки", "собаки", "елка", "мышь", "txt", "not", "12", "30"]
  ##   queryTerms("кошки ext:txt lang:ru", ["ext", "lang"]) → @["кошки"]
  ##   len(queryTerms("   AND  ")) → 0
  ##   len(queryTerms("")) → 0
  for tok in splitWhitespace(raw):
    let t = strip(tok, chars = {'+', '-', '(', ')', '"', '\''})
    if t in QueryOperators: continue
    var body = t
    let colon = find(t, ':')
    if colon > 0 and colon < len(t) - 1 and allCharsInSet(substr(t, 0, colon - 1), Letters):
      if toLowerAscii(substr(t, 0, colon - 1)) in skipFields: continue
      body = substr(t, colon + 1)
    for w in words(body, true): add(result, w)

func wordMatchSpans*(text: string; terms: openArray[string];
                     prefix: bool = true): seq[tuple[a, b: int]] =
  ## Байтовые границы [a, b) слов text, совпадающих с одним из terms без учёта
  ## регистра, ё/е и ударений. prefix = true — достаточно, чтобы слово НАЧИНАЛОСЬ
  ## с терма (основа «кошк» находит «кошками»; основы русских слов — префиксы форм).
  ##
  ## ПРИМЕРЫ
  ##   wordMatchSpans("The Cats sat", ["cat"]) → @[(a: 4, b: 8)]
  ##   wordMatchSpans("The Cats sat", ["cats"], false) → @[(a: 4, b: 8)]
  ##   len(wordMatchSpans("The Cats sat", ["cat"], false)) → 0
  ##   wordMatchSpans("Ёлка", ["елка"]) → @[(a: 0, b: 8)]
  ##   len(wordMatchSpans("abc", newSeq[string]())) → 0
  var wanted: seq[string] = @[]
  for t in terms:
    for w in words(t, true): add(wanted, w)
  if len(wanted) == 0: return
  for (a, b) in wordSpans(text):
    let w = normalizeForSearch(substr(text, a, b - 1))
    for t in wanted:
      if w == t or (prefix and startsWith(w, t)):
        add(result, (a, b))
        break

func highlightSpans*(text: string; spans: openArray[tuple[a, b: int]];
                     openMark, closeMark: string): string =
  ## Оборачивает участки text в openMark … closeMark за один проход; пересекающиеся
  ## и соприкасающиеся участки сливаются в один; границы за пределами текста
  ## обрезаются. Вставленные метки (ANSI-коды, HTML-теги) повторно не искажаются.
  ##
  ## ПРИМЕРЫ
  ##   highlightSpans("abcdef", [(0, 3), (2, 5)], "[", "]") → "[abcde]f"
  ##   highlightSpans("abcdef", [(0, 2), (2, 4)], "[", "]") → "[abcd]ef"
  ##   highlightSpans("abc", [(1, 99)], "[", "]") → "a[bc]"
  ##   highlightSpans("abc", newSeq[tuple[a, b: int]](), "[", "]") → "abc"
  var sorted = @spans
  sort(sorted, proc(x, y: tuple[a, b: int]): int = cmp(x.a, y.a))
  var
    last = 0
    i = 0
  while i < len(sorted):
    var (a, b) = sorted[i]
    inc(i)
    while i < len(sorted) and sorted[i].a <= b:
      b = max(b, sorted[i].b)
      inc(i)
    a = clamp(a, last, len(text))
    b = clamp(b, a, len(text))
    if b == a: continue
    add(result, substr(text, last, a - 1))
    add(result, openMark)
    add(result, substr(text, a, b - 1))
    add(result, closeMark)
    last = b
  add(result, substr(text, last))

func highlightWords*(text: string; terms: openArray[string];
                     openMark, closeMark: string; prefix: bool = true): string =
  ## highlightSpans для слов, найденных wordMatchSpans: подсветка слов запроса с
  ## учётом регистра, ё/е и словоформ. Метки задаёт вызывающий (ANSI, <mark> и т.п.).
  ##
  ## ПРИМЕРЫ
  ##   highlightWords("Вчера кошки и парк", ["кошки", "парк"], "<b>", "</b>") → "Вчера <b>кошки</b> и <b>парк</b>"
  ##   highlightWords("ЁЖ", ["еж"], "[", "]") → "[ЁЖ]"
  ##   highlightWords("abc", ["x"], "[", "]") → "abc"
  result = highlightSpans(text, wordMatchSpans(text, terms, prefix), openMark, closeMark)

func makeSnippet*(text: string; terms: openArray[string]; maxRunes: int = 200;
                  before: int = 50; mark: string = "…"): string =
  ## Фрагмент text не длиннее maxRunes символов вокруг ПЕРВОГО найденного слова из
  ## terms (before символов контекста слева), в одну строку, начало и конец — по
  ## границам слов. Усечённые края помечаются mark. Нет совпадений — начало текста.
  ## Позиции считаются в исходном тексте, поэтому регистр, ё/е и смена длины при
  ## приведении к нижнему регистру не сбивают границы (в отличие от поиска по toLower-копии).
  ##
  ## ПРИМЕРЫ
  ##   makeSnippet("one two three four five six seven eight nine ten", ["six"], 20, 8) → "…five six seven…"
  ##   makeSnippet("one two three four five six seven eight nine ten", ["one"], 10, 8) → "one two…"
  ##   makeSnippet("one two three four five six seven eight nine ten", ["ten"], 12, 5) → "…nine ten"
  ##   makeSnippet("one two three four five six seven eight nine ten", ["xyz"], 12) → "one two…"
  ##   makeSnippet("Вчера кошки и собаки гуляли по парку", ["кошки"], 20, 3) → "…кошки и собаки…"
  ##   makeSnippet("один\n\nдва   три четыре", ["три"], 100) → "один два три четыре"
  ##   makeSnippet("", ["а"]) → ""
  if len(text) == 0 or maxRunes <= 0: return ""
  # Нужно только ПЕРВОЕ совпадение: обход прекращается на нём, а не собирает
  # все вхождения по всей книге (как wordMatchSpans).
  var wanted: seq[string] = @[]
  for t in terms:
    for w in words(t, true): add(wanted, w)
  var
    first: tuple[a, b: int] = (-1, -1)
    startByte = 0
    firstEnd = 0
  if len(wanted) > 0:
    for (a, b) in wordSpans(text):
      let w = normalizeForSearch(substr(text, a, b - 1))
      for t in wanted:
        if startsWith(w, t):
          first = (a, b)
          break
      if first.a >= 0: break
  if first.a >= 0:
    startByte = first.a
    firstEnd = first.b
    var back = 0
    while startByte > 0 and back < before:
      dec(startByte)
      while startByte > 0 and isContByte(text, startByte): dec(startByte)
      inc(back)
    while startByte > 0 and startByte < first.a and text[startByte - 1] notin Whitespace:
      inc(startByte)
    startByte = alignToRuneStart(text, startByte)
  var
    endByte = startByte
    count = 0
  while endByte < len(text) and count < maxRunes:
    discard nextRune(text, endByte)
    inc(count)
  if endByte < len(text):
    var e = endByte
    while e > startByte and text[e - 1] notin Whitespace: dec(e)
    if e > startByte and e >= firstEnd: endByte = e
  result = trimWhitespaces(substr(text, startByte, endByte - 1))
  if startByte > 0: result = mark & result
  if endByte < len(text): result = result & mark
