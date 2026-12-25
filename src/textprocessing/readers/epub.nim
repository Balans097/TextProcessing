## TextProcessing: EPUB.

import unicode, sequtils, tables, sets, algorithm
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree, xmlparser, zippy/ziparchives
import common, html
import ../cleaning, ../types

# --- EPUB ---------------------------------------------------------------------------------

type
  ArchiveIndex = object
    ## Поиск файла архива по href из манифеста: точно → без регистра →
    ## по имени файла → по имени без регистра (EPUB часто нестандартны).
    exact: HashSet[string]
    lower, tail, tailLower: Table[string, string]

func percentDecode(s: string): string =
  ## Служебная: раскодирует %XX (UTF-8 байты); некорректные последовательности
  ## остаются как есть.
  ##
  ## ПРИМЕРЫ
  ##   percentDecode("ch%202.xhtml") → "ch 2.xhtml"
  ##   percentDecode("%D0%B0") → "а"
  ##   percentDecode("100%") → "100%"
  ##   percentDecode("%zz") → "%zz"
  result = newStringOfCap(len(s))
  var i = 0
  while i < len(s):
    if s[i] == '%' and i + 2 < len(s) and s[i + 1] in HexDigits and s[i + 2] in HexDigits:
      add(result, chr(parseHexInt(s[i + 1 .. i + 2])))
      inc(i, 3)
    else:
      add(result, s[i])
      inc(i)

func resolveHref(base, href: string): string =
  ## Служебная: относительный href из OPF → полный путь внутри ZIP: без #фрагмента,
  ## с нормализацией «.» и «..» (выше корня не выходит) и раскодированием %XX.
  ## Начальный «/» означает корень архива.
  ##
  ## ПРИМЕРЫ
  ##   resolveHref("OEBPS/", "text/ch1.xhtml#p1") → "OEBPS/text/ch1.xhtml"
  ##   resolveHref("OEBPS/text/", "../img/a.png") → "OEBPS/img/a.png"
  ##   resolveHref("OEBPS/", "/abs/x.html") → "abs/x.html"
  ##   resolveHref("", "a%20b.html") → "a b.html"
  ##   resolveHref("a/", "../../x") → "x"
  let
    frag = find(href, '#')
    clean = (if frag >= 0: href[0 ..< frag] else: href)
    raw = (if startsWith(clean, "/"): clean[1 .. ^1] else: base & clean)
  var parts: seq[string] = @[]
  for part in split(raw, '/'):
    case part
    of "", ".": discard
    of "..":
      if len(parts) > 0: setLen(parts, len(parts) - 1)
    else: add(parts, part)
  result = percentDecode(join(parts, "/"))

func tailOf(path: string): string =
  ## Служебная: последний компонент пути («/» — разделитель).
  ##
  ## ПРИМЕРЫ
  ##   tailOf("a/b/c.txt") → "c.txt"
  ##   tailOf("c.txt") → "c.txt"
  ##   tailOf("a/") → ""
  result = split(path, '/')[^1]

func buildIndex(paths: seq[string]): ArchiveIndex =
  ## Служебная: индекс путей архива для lookup — точное имя, имя без учёта регистра,
  ## имя файла без каталога, оно же без учёта регистра (при совпадениях побеждает
  ## первая запись).
  ##
  ## ПРИМЕРЫ
  ##   len(buildIndex(@["a/B.xhtml", "c/d.xhtml"]).exact) → 2
  ##   len(buildIndex(newSeq[string]()).exact) → 0
  for zp in paths:
    incl(result.exact, zp)
    discard hasKeyOrPut(result.lower, toLowerAscii(zp), zp)
    discard hasKeyOrPut(result.tail, tailOf(zp), zp)
    discard hasKeyOrPut(result.tailLower, toLowerAscii(tailOf(zp)), zp)

func lookup(ix: ArchiveIndex; href: string): string =
  ## Служебная: настоящий путь в архиве по href из манифеста: точно → без регистра →
  ## по имени файла → по имени файла без регистра; "" — не найдено. EPUB нередко
  ## нарушают регистр и каталоги в ссылках.
  ##
  ## ПРИМЕРЫ
  ##   lookup(buildIndex(@["OEBPS/Text/Ch1.xhtml"]), "OEBPS/Text/Ch1.xhtml") → "OEBPS/Text/Ch1.xhtml"
  ##   lookup(buildIndex(@["OEBPS/Text/Ch1.xhtml"]), "oebps/text/ch1.xhtml") → "OEBPS/Text/Ch1.xhtml"
  ##   lookup(buildIndex(@["OEBPS/Text/Ch1.xhtml"]), "x/y/Ch1.xhtml") → "OEBPS/Text/Ch1.xhtml"
  ##   lookup(buildIndex(@["OEBPS/Text/Ch1.xhtml"]), "x/y/ch1.XHTML") → "OEBPS/Text/Ch1.xhtml"
  ##   lookup(buildIndex(@["OEBPS/Text/Ch1.xhtml"]), "нет.xhtml") → ""
  if href in ix.exact: return href
  result = getOrDefault(ix.lower, toLowerAscii(href))
  if len(result) == 0: result = getOrDefault(ix.tail, tailOf(href))
  if len(result) == 0: result = getOrDefault(ix.tailLower, toLowerAscii(tailOf(href)))

proc opfPathFromContainer(containerXml: string): string =
  ## Служебная: путь к OPF-файлу из META-INF/container.xml (предпочитается rootfile
  ## с типом application/oebps-package+xml); "" — если не найден или XML битый.
  ##
  ## ПРИМЕРЫ
  ##   opfPathFromContainer("<container><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>") → "OEBPS/content.opf"
  ##   opfPathFromContainer("<container><rootfiles><rootfile full-path=\"x.opf\"/></rootfiles></container>") → "x.opf"
  ##   opfPathFromContainer("мусор") → ""
  try:
    let root = parseXml(containerXml)
    var rootfiles: seq[XmlNode] = @[]
    findByLocal(root, "rootfile", rootfiles)
    for rf in rootfiles:
      if attr(rf, "media-type") == "application/oebps-package+xml" and len(attr(rf, "full-path")) > 0:
        return attr(rf, "full-path")
    for rf in rootfiles:
      if len(attr(rf, "full-path")) > 0: return attr(rf, "full-path")
  except CatchableError:
    discard
  result = ""

func findOpfFallback(paths: seq[string]): string =
  ## Служебная: запасной поиск OPF — самый короткий путь на «.opf» среди записей архива
  ## (сломанный container.xml у массовых EPUB — обычное дело); "" — нет.
  ##
  ## ПРИМЕРЫ
  ##   findOpfFallback(@["a/b/x.opf", "c.OPF", "d.txt"]) → "c.OPF"
  ##   findOpfFallback(@["d.txt"]) → ""
  ##   findOpfFallback(newSeq[string]()) → ""
  var cands = filterIt(paths, endsWith(toLowerAscii(it), ".opf"))
  if len(cands) == 0: return ""
  sort(cands, proc(a, b: string): int = cmp(len(a), len(b)))
  result = cands[0]

proc parseOpf(opfXml, opfBase: string): seq[string] =
  ## Служебная: страницы EPUB в порядке чтения (spine) с полными путями относительно
  ## opfBase; элементы с linear="no" и не-HTML ресурсы пропускаются; битый XML — пусто.
  ##
  ## ПРИМЕРЫ
  ##   parseOpf("<package><manifest><item id=\"a\" href=\"p1.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"b\" href=\"p2.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"b\"/><itemref idref=\"a\" linear=\"no\"/></spine></package>", "OEBPS/") → @["OEBPS/p2.xhtml"]
  ##   len(parseOpf("мусор", "")) → 0
  try:
    let root = parseXml(opfXml)
    var
      items: seq[XmlNode] = @[]
      refs: seq[XmlNode] = @[]
      idToHref = initTable[string, string]()
    findByLocal(root, "item", items)
    findByLocal(root, "itemref", refs)
    for it in items:
      let mt = toLowerAscii(attr(it, "media-type"))
      if len(attr(it, "id")) > 0 and len(attr(it, "href")) > 0 and ("html" in mt or mt == ""):
        idToHref[attr(it, "id")] = resolveHref(opfBase, attr(it, "href"))
    for ir in refs:
      if toLowerAscii(attr(ir, "linear")) == "no": continue
      let id = attr(ir, "idref")
      if id in idToHref: add(result, idToHref[id])
  except CatchableError:
    discard

func scanFallbackPages(paths: seq[string]): seq[string] =
  ## Служебная: запасной вариант списка страниц — все .xhtml/.html/.htm по алфавиту,
  ## кроме служебных (имя начинается с nav, toc, cover, ncx, copyright, title, colophon).
  ##
  ## ПРИМЕРЫ
  ##   scanFallbackPages(@["b.xhtml", "a.html", "nav.xhtml", "toc.html", "c.txt", "Cover.xhtml"]) → @["a.html", "b.xhtml"]
  ##   len(scanFallbackPages(@["x.css"])) → 0
  const SkipPrefixes = ["nav", "toc", "cover", "ncx", "copyright", "title", "colophon"]
  for zp in paths:
    let zl = toLowerAscii(zp)
    if not (endsWith(zl, ".xhtml") or endsWith(zl, ".html") or endsWith(zl, ".htm")): continue
    let name = tailOf(zl)
    if anyIt(SkipPrefixes, startsWith(name, it)): continue
    add(result, zp)
  sort(result)

proc epubOpf(reader: ZipArchiveReader; paths: seq[string]; FN: string): string =
  ## Служебная: путь к OPF внутри EPUB — через container.xml, иначе поиском *.opf.
  ## Бросает TextError, если OPF нет (значит, это не EPUB).
  ##
  ## ПРИМЕРЫ
  ##   ⇒ epubOpf(reader, paths, "книга.epub")    "OEBPS/content.opf"
  var opf = ""
  let cp = zipFind(reader, paths, "META-INF/container.xml")
  if len(cp) > 0: opf = opfPathFromContainer(zipEntry(reader, cp))
  if len(opf) == 0: opf = findOpfFallback(paths)
  if len(opf) == 0:
    raise newException(TextError,
      "readEpub: OPF не найден в «" & FN & "» — это не EPUB")
  result = opf

proc readEpub*(FN: string): string =
  ## Полный текст EPUB 2/3 в порядке чтения (spine); при испорченном OPF —
  ## резервное сканирование страниц. Ссылки в манифесте сопоставляются с архивом
  ## терпимо к регистру и каталогам. Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readEpub("книга.epub")    "Глава 1\n\nПервая страница\n\nс переносом.\n\nВторая страница."
  ##   ⇒ readEpub("не_epub.zip")   бросает TextError: «readEpub: OPF не найден…»
  let reader = openZip(FN, "readEpub")
  defer: close(reader)
  let
    paths = zipPaths(reader)
    opf = epubOpf(reader, paths, FN)
    ix = buildIndex(paths)
  var pages = parseOpf(zipEntry(reader, opf), baseDir(opf))
  if len(pages) == 0: pages = scanFallbackPages(paths)
  if len(pages) == 0:
    raise newException(TextError, "readEpub: нет читаемых страниц в «" & FN & "»")
  var buf = newStringOfCap(512 * 1024)
  for href in pages:
    let real = lookup(ix, href)
    if len(real) == 0: continue
    let pageText = htmlToText(zipEntry(reader, real))
    if len(pageText) > 0:
      add(buf, pageText)
      add(buf, "\n\n")
  result = normalizeParagraphs(buf)

proc readEpubMeta*(FN: string): BookMeta =
  ## Название, авторы, язык (первые 2 буквы, нижний регистр), дата, темы и аннотация
  ## из OPF (теги Dublin Core, dc:title и т.п.). Бросает TextError, если файл не открылся как ZIP.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readEpubMeta("книга.epub")    (title: "Книга EPUB", authors: @["Автор Первый"], lang: "ru", date: "2001", genres: @["Тема"])
  let reader = openZip(FN, "readEpubMeta")
  defer: close(reader)
  let
    paths = zipPaths(reader)
    opfXml = zipEntry(reader, epubOpf(reader, paths, FN))
  var root: XmlNode
  try:
    root = parseXml(opfXml)
  except CatchableError:
    raise newException(TextError, "readEpubMeta: не удалось разобрать OPF в «" & FN & "»")
  var meta: seq[XmlNode] = @[]
  findByLocal(root, "metadata", meta)
  if len(meta) == 0: return
  for ch in items(meta[0]):
    if kind(ch) != xnElement: continue
    let v = strip(innerText(ch))
    if len(v) == 0: continue
    case localName(tag(ch))
    of "title": (if len(result.title) == 0: result.title = v)
    of "creator": add(result.authors, v)
    of "language": (if len(result.lang) == 0: result.lang = toLowerAscii(v[0 ..< min(len(v), 2)]))
    of "date": (if len(result.date) == 0: result.date = v)
    of "subject": add(result.genres, v)
    of "description": (if len(result.annotation) == 0: result.annotation = v)
    else: discard
