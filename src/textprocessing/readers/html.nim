## TextProcessing: HTML.

import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree, xmlparser, parsexml, pkg/htmlparser
import ../charsets, ../cleaning, ../entities, ../runes, ../types

# --- HTML / XHTML ------------------------------------------------------------------------

const
  BlockTags = ["address", "article", "aside", "blockquote", "caption", "dd", "details",
               "div", "dl", "dt", "figcaption", "figure", "footer", "h1", "h2", "h3",
               "h4", "h5", "h6", "header", "li", "main", "ol", "p", "pre", "section",
               "summary", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "ul"]
    ## Блочные теги: текст до и после них начинается с новой строки.

  HtmlSkipTags = ["img", "image", "svg", "video", "audio", "canvas", "picture",
                  "source", "script", "style", "head", "meta", "link", "noscript"]

func collapseHtmlWs(s: string): string =
  ## Служебная: как браузер — любая серия пробельных символов (включая переводы строк
  ## внутри исходного кода страницы) → один пробел.
  ##
  ## ПРИМЕРЫ
  ##   collapseHtmlWs("a \n\t b") → "a b"
  ##   collapseHtmlWs("  a") → " a"
  ##   collapseHtmlWs("") → ""
  result = newStringOfCap(len(s))
  var prevWs = false
  for c in s:
    if c in Whitespace:
      if not prevWs: add(result, ' ')
      prevWs = true
    else:
      add(result, c)
      prevWs = false

proc collectHtmlText(node: XmlNode; buf: var string; inPre: bool = false) =
  ## Служебная: собирает текст поддерева в buf: блочные теги — с новой строки (в начале буфера
  ## переноса нет),
  ## <br> → перенос, <hr> → пустая строка, <pre> сохраняет пробелы, картинки,
  ## скрипты и стили пропускаются.
  ##
  ## ПРИМЕРЫ
  ##   (var b = ""; collectHtmlText(parseXml("<p>A  B<br/>C</p>"), b); b) → "A B\nC\n"
  ##   (var b = ""; collectHtmlText(parseXml("<p>x<script>y()</script>z</p>"), b); b) → "xz\n"
  ##   (var b = ""; collectHtmlText(parseXml("<pre>a\n  b</pre>"), b); b) → "a\n  b\n"
  if node == nil: return
  case kind(node)
  of xnText:
    add(buf, (if inPre: text(node) else: collapseHtmlWs(text(node))))
  of xnElement:
    let name = toLowerAscii(tag(node))
    if name == "br":
      add(buf, '\n')
      return
    if name == "hr":
      add(buf, "\n\n")
      return
    if name in HtmlSkipTags: return
    let isBlock = name in BlockTags
    if isBlock and len(buf) > 0 and buf[^1] != '\n': add(buf, '\n')
    for ch in items(node): collectHtmlText(ch, buf, inPre or name == "pre")
    if isBlock: add(buf, '\n')
  of xnCData:
    add(buf, text(node))
  else:
    # xnComment, xnEntity и пр.: потомков нет, а items() на них — AssertionDefect.
    discard

func htmlCharset(html: string): string =
  ## Кодировка из <meta charset=…>; "" — не объявлена.
  let head = toLowerAscii(substr(html, 0, min(len(html), 4096) - 1))
  var q = find(head, "charset=")
  if q < 0: return
  inc(q, len("charset="))
  while q < len(head) and head[q] in {'"', '\'', ' '}: inc(q)
  while q < len(head) and head[q] in Letters + Digits + {'-', '_'}:
    add(result, head[q])
    inc(q)

proc decodeHtmlBytes(html: string): string =
  ## HTML в UTF-8. Объявления latin1/cp1252 часто ложны — их заменяет эвристика.
  let cs = htmlCharset(html)
  if len(cs) > 0 and find(substr(html, 0, 255), "<?xml") < 0 and
      cs notin ["iso-8859-1", "windows-1252"]:
    try:
      return decodeToUtf8(html, cs)
    except TextError:
      discard                     # неизвестное имя кодировки
  result = decodeXmlBytes(html)

proc htmlToText*(html: string): string =
  ## Текст из HTML/XHTML-страницы (толерантный разбор с учётом кодировки страницы):
  ## блочные теги → абзацы, <br> → перенос, скрипты/стили/картинки отбрасываются,
  ## сущности декодируются. Для быстрого удаления разметки без построения дерева
  ## есть stripTags.
  ##
  ## ПРИМЕРЫ
  ##   htmlToText("<html><head><title>T</title><style>p{}</style></head><body><p>Привет<br/>мир</p><script>x()</script><p>a&nbsp;&amp;&#1078;</p></body></html>") → "Привет\n\nмир\n\na &ж"
  ##   htmlToText("просто текст") → "просто текст"
  ##   htmlToText("a&nbsp;b c") → "a b c"
  ##   htmlToText("<ul><li>один</li><li>два</li></ul>") → "один\n\nдва"
  ##   htmlToText("") → ""
  var root: XmlNode
  let src = decodeHtmlBytes(html)
  try:
    root = parseHtml(src)
  except CatchableError:
    try:
      root = parseXml(src, {reportWhitespace})
    except CatchableError:
      return ""
  let bodies = (if kind(root) == xnElement: findAll(root, "body") else: @[])
  var buf = newStringOfCap(max(len(src) div 2, 256))
  collectHtmlText((if len(bodies) > 0: bodies[0] else: root), buf)
  result = normalizeParagraphs(replace(buf, "\xC2\xA0", " "))

func stripTags*(html: string): string =
  ## Быстрое удаление разметки без построения дерева (в отличие от htmlToText):
  ## комментарии, <script>, <style>, <!DOCTYPE>, <?xml?> отбрасываются; блочные теги
  ## и <br> дают перевод строки, строчные (<b>, <i>, <a>) — ничего, поэтому
  ## «сло<b>во</b>» остаётся словом. Сущности декодируются (unescapeHtml); одиночный
  ## «<» вне тега сохраняется; «>» внутри кавычек атрибута не закрывает тег.
  ## Результат — normalizeParagraphs.
  ##
  ## ПРИМЕРЫ
  ##   stripTags("<p>Сло<b>во</b> раз</p><p>два &amp; три</p>") → "Слово раз\n\nдва & три"
  ##   stripTags("a<script>if (x<1) y();</script>b<!-- c -->d") → "abd"
  ##   stripTags("a < b<br>конец") → "a < b\n\nконец"
  ##   stripTags("<a href=\"x>y\">ссылка</a>") → "ссылка"
  ##   stripTags("<!DOCTYPE html><title>T</title>") → "T"
  ##   stripTags("") → ""
  let
    n = len(html)
    lo = toLowerAscii(html)
  var
    buf = newStringOfCap(n)
    i = 0
  while i < n:
    if html[i] != '<':
      add(buf, html[i])
      inc(i)
      continue
    if isAt(lo, "<!--", i):
      let e = find(lo, "-->", i + 4)
      i = (if e < 0: n else: e + 3)
      continue
    if i + 1 < n and html[i + 1] in {'!', '?'}:
      let e = find(html, '>', i)
      i = (if e < 0: n else: e + 1)
      continue
    var j = i + 1
    let closing = j < n and html[j] == '/'
    if closing: inc(j)
    let a = j
    while j < n and html[j] in {'a' .. 'z', 'A' .. 'Z', '0' .. '9'}: inc(j)
    if j == a:
      add(buf, '<')
      inc(i)
      continue
    let name = substr(lo, a, j - 1)
    var
      q = j
      quote = '\0'
    while q < n:
      let c = html[q]
      if quote != '\0':
        if c == quote: quote = '\0'
      elif c in {'"', '\''}: quote = c
      elif c == '>': break
      inc(q)
    i = min(n, q + 1)
    if not closing and (name == "script" or name == "style"):
      let
        e = find(lo, "</" & name, i)
        g = (if e < 0: -1 else: find(html, '>', e))
      i = (if g < 0: n else: g + 1)
    elif name == "br" or name == "hr" or name in BlockTags:
      add(buf, '\n')
  result = normalizeParagraphs(unescapeHtml(buf))
