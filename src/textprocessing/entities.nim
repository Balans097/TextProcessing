## TextProcessing: HTML/XML-сущности.

import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import runes

# --- HTML-сущности -----------------------------------------------------------------------
func htmlEntityCode(name: string): int =
  ## Служебная: код символа по имени HTML-сущности (без & и ;); -1 — имя неизвестно.
  ##
  ## ПРИМЕРЫ
  ##   htmlEntityCode("mdash") → 0x2014
  ##   htmlEntityCode("amp") → 38
  ##   htmlEntityCode("zzz") → -1
  ##   htmlEntityCode("") → -1
  case name
  of "amp": 0x26
  of "lt": 0x3C
  of "gt": 0x3E
  of "quot": 0x22
  of "apos": 0x27
  of "nbsp": 0x20
  of "shy": 0xAD
  of "ndash": 0x2013
  of "mdash": 0x2014
  of "hellip": 0x2026
  of "laquo": 0xAB
  of "raquo": 0xBB
  of "lsquo": 0x2018
  of "rsquo": 0x2019
  of "ldquo": 0x201C
  of "rdquo": 0x201D
  of "bdquo": 0x201E
  of "copy": 0xA9
  of "reg": 0xAE
  of "deg": 0xB0
  of "plusmn": 0xB1
  of "middot": 0xB7
  of "bull": 0x2022
  of "euro": 0x20AC
  else: -1

func escapeHtml*(text: string): string =
  ## Экранирует & < > " для вставки текста в HTML/XML.
  ##
  ## ПРИМЕРЫ
  ##   escapeHtml("a<b & \"c\">") → "a&lt;b &amp; &quot;c&quot;&gt;"
  ##   escapeHtml("Привет") → "Привет"
  ##   escapeHtml("") → ""
  result = newStringOfCap(len(text) + len(text) div 8)
  for ch in text:
    case ch
    of '&': add(result, "&amp;")
    of '<': add(result, "&lt;")
    of '>': add(result, "&gt;")
    of '"': add(result, "&quot;")
    else: add(result, ch)

func unescapeHtml*(text: string): string =
  ## Декодирует HTML-сущности: именованные (&amp; &lt; &gt; &quot; &apos; &nbsp; &mdash;
  ## &ndash; &hellip; &laquo; &raquo; и др.; &nbsp; → обычный пробел) и числовые
  ## (&#1078; &#x436;). Неизвестные, неоконченные и недопустимые (&#0;, суррогаты,
  ## > U+10FFFF) остаются как есть.
  ##
  ## ПРИМЕРЫ
  ##   unescapeHtml("&lt;p&gt; &amp;amp;") → "<p> &amp;"
  ##   unescapeHtml("&#1078;&#x436; &mdash;") → "жж —"
  ##   unescapeHtml("a&nbsp;b") → "a b"
  ##   unescapeHtml("&bogus; &#0; &#xD800; & ;") → "&bogus; &#0; &#xD800; & ;"
  ##   unescapeHtml("AT&T") → "AT&T"
  ##   unescapeHtml("") → ""
  result = newStringOfCap(len(text))
  var i = 0
  while i < len(text):
    if text[i] == '&':
      let semi = find(text, ';', i + 1, min(len(text) - 1, i + 10))
      if semi > i + 1:
        let ent = substr(text, i + 1, semi - 1)
        var cp = -1
        if ent[0] == '#' and len(ent) > 1:
          try:
            cp = (if ent[1] in {'x', 'X'}: parseHexInt(substr(ent, 2)) else: parseInt(substr(ent, 1)))
          except ValueError:
            cp = -1
        else:
          cp = htmlEntityCode(ent)
        if cp > 0 and cp <= 0x10FFFF and cp notin 0xD800 .. 0xDFFF:
          putRune(result, cp)
          i = semi + 1
          continue
    add(result, text[i])
    inc(i)

func xmlEntityText*(name: string): string =
  ## Служебная: замена сущности в потоковом разборе XML для имён, не определённых
  ## в XML (nbsp, mdash, ndash, hellip, laquo, raquo, shy). Неизвестные — "".
  ##
  ## ПРИМЕРЫ
  ##   xmlEntityText("nbsp") → " "
  ##   xmlEntityText("mdash") → "—"
  ##   xmlEntityText("shy") → ""
  ##   xmlEntityText("zzz") → ""
  case name
  of "nbsp": result = " "
  of "shy": result = ""
  else:
    let cp = htmlEntityCode(name)
    if cp > 0: putRune(result, cp)
