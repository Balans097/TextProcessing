## TextProcessing: восстановление порядка чтения многоколоночных страниц PDF.
##
## pdftotext берёт порядок строк из самого файла и на части журнальных вёрсток
## чередует строки соседних колонок. Здесь порядок строится заново по
## координатам слов (вывод `pdftotext -bbox-layout`):
##
##   1. слова страницы собираются в строки по высоте;
##   2. ищется межколонник — вертикальная полоса, свободная в большинстве строк;
##   3. строки, пересекающие полосу (заголовки, колонтитулы), делят страницу на
##      пояса; в каждом поясе сначала читается левая колонка, затем правая;
##   4. каждая колонка разбирается так же ещё раз (три и четыре колонки).
##
## Страницы без межколонника не трогаются: для них вызывающий оставляет обычный
## вывод pdftotext.

import strutils, algorithm

type
  PdfWord* = object
    ## Слово и его прямоугольник на странице (пункты, ось Y направлена вниз).
    x0*, y0*, x1*, y1*: float
    text*: string

  Row = seq[PdfWord]    ## слова одной высоты, слева направо

const
  MinSideRows = 6       ## меньше строк в колонке — это не колонка
  MaxCrossShare = 0.3   ## какая доля строк может пересекать межколонник
  MinSideShare = 0.2    ## колонка не уже этой доли ширины текста (номера в оглавлении)
  MinSideWords = 2.5    ## слов в строке колонки в среднем (таблицы — не колонки)
  MaxDepth = 2


proc buildRows(words: seq[PdfWord]): seq[Row] =
  ## Строки сверху вниз: слово попадает в строку, если его середина отстоит от
  ## середины строки не более чем на половину своей высоты.
  var
    sorted = words
    mid = 0.0
  sort(sorted, proc (a, b: PdfWord): int = cmp(a.y0 + a.y1, b.y0 + b.y1))
  for w in sorted:
    let
      m = (w.y0 + w.y1) / 2
      h = w.y1 - w.y0
    if len(result) == 0 or m - mid > h / 2:
      add(result, @[w])
      mid = m
    else:
      add(result[^1], w)
  for row in mitems(result):
    sort(row, proc (a, b: PdfWord): int = cmp(a.x0, b.x0))


proc crosses(row: Row, x, gap: float): bool =
  ## true, если строка не оставляет у позиции x просвета шириной gap.
  for w in row:
    if w.x0 < x + gap / 2 and w.x1 > x - gap / 2:
      return true


proc findGutter(rows: seq[Row], gap: float): float =
  ## Позиция межколонника или -1.
  var
    left = high(float)
    right = low(float)
  for row in rows:
    left = min(left, row[0].x0)
    for w in row:
      right = max(right, w.x1)
  let width = right - left
  var
    best = high(int)
    first = -1.0
    last = -1.0
    x = left + width * MinSideShare
  # Из всех позиций берётся середина первого самого свободного промежутка.
  while x <= right - width * MinSideShare:
    var blocked = 0
    for row in rows:
      if crosses(row, x, gap):
        inc(blocked)
    if blocked < best:
      best = blocked
      first = x
      last = x
    elif blocked == best and x - last <= 1.5:
      last = x
    x += 1.0
  if first < 0 or float(best) > MaxCrossShare * float(len(rows)):
    return -1.0
  result = (first + last) / 2
  var
    leftRows, rightRows, leftWords, rightWords = 0
  for row in rows:
    if crosses(row, result, gap):
      continue
    var l, r = 0
    for w in row:
      if w.x1 <= result: inc(l)
      else: inc(r)
    if l > 0:
      inc(leftRows)
      inc(leftWords, l)
    if r > 0:
      inc(rightRows)
      inc(rightWords, r)
  if leftRows < MinSideRows or rightRows < MinSideRows or
     float(leftWords) < MinSideWords * float(leftRows) or
     float(rightWords) < MinSideWords * float(rightRows):
    result = -1.0


proc joinRows(rows: seq[Row]): string =
  ## Строки в текст; заметный вертикальный разрыв означает новый абзац.
  var prevBottom = -1.0
  for row in rows:
    let h = row[0].y1 - row[0].y0
    if prevBottom >= 0 and row[0].y0 - prevBottom > h * 0.8:
      add(result, "\n")
    for i, w in pairs(row):
      if i > 0:
        add(result, " ")
      add(result, w.text)
    add(result, "\n")
    prevBottom = row[0].y1


proc orderText(words: seq[PdfWord], depth: int, found: var bool): string =
  ## Текст области в порядке чтения; found = true, если нашлись колонки.
  let rows = buildRows(words)
  if len(rows) == 0:
    return ""
  var heights: seq[float] = @[]
  for w in words:
    add(heights, w.y1 - w.y0)
  sort(heights)
  let
    gap = max(3.5, heights[len(heights) div 2] * 0.35)
    gutter = if depth < MaxDepth: findGutter(rows, gap) else: -1.0
  if gutter < 0:
    return joinRows(rows)
  found = true
  var
    left, right: seq[PdfWord] = @[]
    output = ""

  template flush() =
    ## Конец пояса: левая колонка целиком, затем правая.
    add(output, orderText(left, depth + 1, found))
    add(output, orderText(right, depth + 1, found))
    setLen(left, 0)
    setLen(right, 0)

  for row in rows:
    if crosses(row, gutter, gap):
      flush()
      add(output, joinRows(@[row]))
    else:
      for w in row:
        if w.x1 <= gutter: add(left, w)
        else: add(right, w)
  flush()
  result = output


proc reorderColumns*(words: seq[PdfWord]): string =
  ## Текст страницы по колонкам или "", если колонок на странице нет.
  ##
  ## ПРИМЕРЫ
  ##   reorderColumns(@[])  →  ""
  var found = false
  let ordered = orderText(words, 0, found)
  if found:
    result = ordered


proc unescapeXml(s: string): string =
  multiReplace(s, ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
               ("&apos;", "'"), ("&amp;", "&"))


proc coord(line, name: string): float =
  ## Значение атрибута name="..." в строке XML.
  let key = name & "=\""
  let at = find(line, key)
  if at < 0:
    return 0.0
  let
    start = at + len(key)
    stop = find(line, '"', start)
  try:
    result = parseFloat(substr(line, start, stop - 1))
  except ValueError:
    result = 0.0


proc parseBboxPages*(xml: string): seq[seq[PdfWord]] =
  ## Слова по страницам из вывода `pdftotext -bbox-layout` (по слову в строке).
  for raw in splitLines(xml):
    let line = strip(raw)
    if startsWith(line, "<page "):
      add(result, newSeq[PdfWord]())
    elif startsWith(line, "<word ") and len(result) > 0:
      let
        open = find(line, '>')
        close = rfind(line, "</word>")
      if open >= 0 and close > open:
        add(result[^1], PdfWord(
          x0: coord(line, "xMin"), y0: coord(line, "yMin"),
          x1: coord(line, "xMax"), y1: coord(line, "yMax"),
          text: unescapeXml(substr(line, open + 1, close - 1))))
