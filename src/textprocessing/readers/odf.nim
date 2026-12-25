## TextProcessing: ODT, ODS, ODP.

import unicode, algorithm
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree, xmlparser, parsexml, zippy/ziparchives
import common
import ../cleaning, ../types

# --- ODT ----------------------------------------------------------------------------------
proc collectOdt(node: XmlNode; buf: var string; inPara: bool = false) =
  ## Служебная: собирает текст поддерева ODT в buf: абзацы и заголовки — строками,
  ## text:s — пробелами (text:c штук), text:tab → TAB, text:line-break → перенос,
  ## строки таблиц — TSV; комментарии рецензентов и объекты пропускаются.
  ##
  ## ПРИМЕРЫ
  ##   (var b = ""; collectOdt(parseXml("<text:p>Слово<text:s text:c=\"3\"/>после<text:tab/>таба</text:p>"), b); b) → "Слово   после\tтаба\n"
  ##   (var b = ""; collectOdt(parseXml("<table:table-row><table:table-cell><text:p>А</text:p></table:table-cell><table:table-cell><text:p>Б</text:p></table:table-cell></table:table-row>"), b); b) → "А\x1FБ\n"
  ##   (var b = ""; collectOdt(parseXml("<text:p>a<office:annotation>скрыто</office:annotation>b</text:p>"), b); b) → "ab\n"
  if node == nil: return
  case kind(node)
  of xnText:
    if inPara: add(buf, text(node))      # вне абзацев — только отступы XML
  of xnElement:
    let name = tag(node)
    if name == "office:annotation" or startsWith(name, "draw:image") or
        startsWith(name, "draw:object"): return
    case name
    of "text:p", "text:h":
      var inner = newStringOfCap(128)
      for ch in items(node): collectOdt(ch, inner, true)
      if len(strip(inner)) > 0:
        add(buf, inner)
        add(buf, '\n')
    of "text:s":
      let cnt = try: parseInt(attr(node, "text:c")) except ValueError: 1
      add(buf, repeat(' ', max(1, cnt)))
    of "text:tab": add(buf, '\t')
    of "text:line-break": add(buf, '\n')
    of "table:table-row":
      var cells: seq[string] = @[]
      for cell in items(node):
        if kind(cell) != xnElement or
            tag(cell) notin ["table:table-cell", "table:covered-table-cell"]: continue
        var cb = newStringOfCap(64)
        for ch in items(cell): collectOdt(ch, cb)
        let
          value = strip(multiReplace(cb, ("\n", " "), ("\t", " "), ($CellMark, " ")))
          n = try: parseInt(attr(cell, "table:number-columns-repeated")) except ValueError: 1
        for _ in 1 .. clamp(n, 1, 64): add(cells, value)
      if len(cells) > 0: add(buf, join(cells, $CellMark) & "\n")
    else:
      for ch in items(node): collectOdt(ch, buf, inPara)
  else: discard

proc odfCheckEncryption(reader: ZipArchiveReader; paths: seq[string]; FN: string) =
  let manifest = zipFind(reader, paths, "META-INF/manifest.xml")
  if len(manifest) > 0 and find(zipEntry(reader, manifest), "encryption-data") >= 0:
    raise newException(UnsupportedFormatError, "файл зашифрован: «" & FN & "»")

proc odfHeaders(node: XmlNode; buf: var string) =
  if kind(node) != xnElement: return
  if (startsWith(tag(node), "style:header") or startsWith(tag(node), "style:footer")) and
      not endsWith(tag(node), "-style"):
    collectOdt(node, buf)
  else:
    for ch in items(node): odfHeaders(ch, buf)

proc odtExtras(reader: ZipArchiveReader; paths: seq[string]; root: XmlNode;
               extras: DocExtras; buf: var string) =
  try:
    if exComments in extras:
      var notes: seq[XmlNode] = @[]
      findByLocal(root, "annotation", notes)
      for note in notes:
        add(buf, "\n")
        for ch in items(note): collectOdt(ch, buf)
    let styles = zipFind(reader, paths, "styles.xml")
    if exHeaders in extras and len(styles) > 0:
      var headers = ""
      odfHeaders(parseXml(zipEntry(reader, styles), {reportWhitespace}), headers)
      add(buf, "\n" & uniqueLines(headers))
    if exCharts in extras:
      for path in sorted(paths):
        if startsWith(path, "Object") and endsWith(path, "/content.xml"):
          let data = zipEntry(reader, path)
          if find(data, "<office:chart") >= 0:
            add(buf, "\n")
            collectOdt(parseXml(data, {reportWhitespace}), buf)
  except XmlError:
    discard                       # повреждённая дополнительная часть не мешает тексту

proc readOdt*(FN: string; extras: DocExtras = {}): string =
  ## extras — дополнительные части (DocExtras), по умолчанию не читаются.
  ## Текст ODT из content.xml: абзацы, заголовки, списки, таблицы (TSV), фреймы.
  ## Метаданные, стили, рисунки и комментарии рецензентов не извлекаются. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readOdt("письмо.odt")    "Заголовок ODT\n\nСлово после\tтаба\n\nстрока\n\nА\tБ"
  let reader = openZip(FN, "readOdt")
  defer: close(reader)
  let
    paths = zipPaths(reader)
    cp = zipFind(reader, paths, "content.xml")
  if len(cp) == 0:
    raise newException(TextError, "readOdt: нет content.xml в «" & FN & "»")
  odfCheckEncryption(reader, paths, FN)
  var root: XmlNode
  try:
    root = parseXml(zipEntry(reader, cp), {reportWhitespace})
  except CatchableError:
    raise newException(TextError,
      "readOdt: не удалось разобрать content.xml в «" & FN & "»: " & getCurrentExceptionMsg())
  var
    body: seq[XmlNode] = @[]
    buf = newStringOfCap(128 * 1024)
  findByLocal(root, "text", body)
  collectOdt((if len(body) > 0: body[0] else: root), buf)
  odtExtras(reader, paths, root, extras, buf)
  result = normalizeParagraphs(buf)

# --- ODS и ODP ---------------------------------------------------------------------------
proc readOdfTables(FN, who: string): string =
  ## Служебная: общий разбор content.xml для ODS и ODP.
  let reader = openZip(FN, who)
  defer: close(reader)
  let paths = zipPaths(reader)
  odfCheckEncryption(reader, paths, FN)
  let data = zipText(reader, paths, "content.xml")
  if len(data) == 0:
    raise newException(TextError, who & ": нет content.xml в «" & FN & "»")
  var
    buf = newStringOfCap(128 * 1024)
    line = ""
    cells: seq[string] = @[]
    body = false
    skip = 0
    para = 0
    cell = 0
    repeats = 1
    table = false
  for ev in xmlEvents(data):
    case ev.part
    of xpOpen:
      case ev.name
      of "office:body": body = true
      of "office:annotation", "text:page-number", "text:date", "text:time": inc(skip)
      of "table:table":
        let title = attrValueOf(ev.attrs, "table:name")
        if body and len(title) > 0: add(buf, title & "\n")
      of "table:table-cell", "table:covered-table-cell":
        inc(cell)
        let n = try: parseInt(attrValueOf(ev.attrs, "table:number-columns-repeated"))
                except ValueError: 1
        repeats = clamp(n, 1, 64)
        table = true
      of "text:p", "text:h": inc(para)
      of "text:s":
        let n = try: parseInt(attrValueOf(ev.attrs, "text:c")) except ValueError: 1
        if skip == 0: add(line, repeat(' ', clamp(n, 1, 64)))
      of "text:tab":
        if skip == 0 and para > 0: add(line, '\t')
      of "text:line-break":
        if skip == 0: add(line, ' ')
      else: discard
    of xpText:
      if body and para > 0 and skip == 0: add(line, ev.name)
    of xpClose:
      case ev.name
      of "office:annotation", "text:page-number", "text:date", "text:time": dec(skip)
      of "text:p", "text:h":
        dec(para)
        if cell > 0:
          add(line, ' ')
        elif para == 0:
          if len(strip(line)) > 0: add(buf, line & "\n")
          line = ""
      of "table:table-cell", "table:covered-table-cell":
        dec(cell)
        for _ in 1 .. repeats: add(cells, strip(line))
        line = ""
      of "table:table-row":
        while len(cells) > 0 and len(cells[^1]) == 0: setLen(cells, len(cells) - 1)
        if len(cells) > 0: add(buf, join(cells, $CellMark) & "\n")
        cells = @[]
        if len(buf) >= MaxOfficeTextBytes: break
      of "table:table", "draw:page": add(buf, '\n')
      else: discard
  # Таблицы ODS остаются построчными; абзацы презентации разделяются, как в ODT.
  result = if who == "readOds" and table: replace(strip(buf), CellMark, '\t')
           else: normalizeParagraphs(buf)

proc readOds*(FN: string): string =
  ## Текст ODS (LibreOffice Calc): названия листов и строки (TSV) в том виде, как
  ## они показаны в таблице. Повторяющиеся ячейки берутся один раз. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readOds("смета.ods")    "Лист1\nБетон\t12"
  result = readOdfTables(FN, "readOds")

proc readOdp*(FN: string): string =
  ## Текст ODP (LibreOffice Impress): слайды и заметки докладчика. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readOdp("доклад.odp")    "Заголовок\nПункт"
  result = readOdfTables(FN, "readOdp")
