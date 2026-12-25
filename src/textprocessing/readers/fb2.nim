## TextProcessing: FB2.

import streams, unicode, sequtils
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import parsexml
import ../charsets, ../cleaning, ../entities, ../types

# --- FB2 (потоковый разбор: память не зависит от размера книги) ---------------------------

const
  Fb2LineTags = ["p", "v", "subtitle", "text-author", "th", "td"]
    ## Элементы, содержимое которых — одна строка текста.

  Fb2BlockTags = ["title", "section", "poem", "stanza", "epigraph", "cite", "table"]
    ## Структурные элементы: отделяются пустой строкой.

  Fb2SkipTags = ["description", "binary", "stylesheet", "image"]

proc fb2Text(data: string; includeNotes: bool): string =
  ## Служебная: текст FB2 из UTF-8 данных потоковым (событийным) разбором: память не
  ## зависит от размера книги. Первый <body> — текст книги, остальные — сноски
  ## (по includeNotes). Строка — p, v, subtitle, text-author («— автор»), ячейки таблиц;
  ## section, poem, stanza, epigraph, cite и т.п. отделяются пустой строкой.
  ## Описание, обложка и бинарные вложения пропускаются. Битый XML не фатален, если
  ## хоть что-то прочитано.
  ##
  ## ПРИМЕРЫ
  ##   fb2Text("<FictionBook><body><section><p>Раз</p><p>Два</p></section></body><body name=\"notes\"><section><p>Сноска</p></section></body></FictionBook>", false) → "Раз\n\nДва"
  ##   fb2Text("<FictionBook><body><section><p>Раз</p></section></body><body name=\"notes\"><section><p>Сноска</p></section></body></FictionBook>", true) → "Раз\n\nСноска"
  ##   fb2Text("<FictionBook><description><book-title>X</book-title></description><body><p>a<emphasis>б</emphasis>в</p></body></FictionBook>", false) → "aбв"
  ##   fb2Text("<FictionBook><body><epigraph><p>Текст</p><text-author>Автор</text-author></epigraph></body></FictionBook>", false) → "Текст\n\n— Автор"
  var
    x: XmlParser
    st = newStringStream(data)
    buf = newStringOfCap(len(data) div 2)
    cur = ""
    stack: seq[string] = @[]
    skipAt = -1
    bodies = 0
    inLine = false
    failed = ""
  open(x, st, "fb2", {reportWhitespace})
  defer: close(x)
  while true:
    next(x)
    case kind(x)
    of xmlEof: break
    of xmlError:
      failed = errorMsg(x)
      break
    of xmlElementStart, xmlElementOpen:
      let name = toLowerAscii(elementName(x))
      add(stack, name)
      if skipAt >= 0: continue
      if name in Fb2SkipTags: skipAt = len(stack)
      elif name == "body":
        inc(bodies)
        if bodies > 1 and not includeNotes: skipAt = len(stack)
        elif bodies > 1: add(buf, "\n\n")
      elif name in Fb2LineTags:
        cur = (if name == "text-author": "— " else: "")
        inLine = true
      elif name in Fb2BlockTags or name == "empty-line": add(buf, "\n")
    of xmlElementEnd:
      let name = toLowerAscii(elementName(x))
      if skipAt >= 0:
        if len(stack) <= skipAt: skipAt = -1
      elif name in Fb2LineTags:
        let line = strip(cur)
        if len(line) > 0:
          add(buf, line)
          add(buf, '\n')
        cur = ""
        inLine = false
      elif name in Fb2BlockTags: add(buf, "\n")
      if len(stack) > 0: setLen(stack, len(stack) - 1)
    of xmlCharData, xmlCData:
      if skipAt < 0 and inLine: add(cur, charData(x))
    of xmlWhitespace:
      if skipAt < 0 and inLine and len(cur) > 0: add(cur, ' ')
    of xmlEntity:
      if skipAt < 0 and inLine: add(cur, xmlEntityText(entityName(x)))
    else: discard
  if len(failed) > 0 and len(buf) == 0:
    raise newException(TextError, "readFb2: ошибка XML: " & failed)
  result = normalizeParagraphs(buf)

proc readFb2Bytes*(data: string; includeNotes: bool = true): string =
  ## Текст FB2 из памяти. Кодировка берётся из XML-декларации (windows-1251, koi8-r
  ## и т.д.) либо определяется автоматически. Обрыв файла не фатален: возвращается
  ## прочитанная часть (последний незавершённый абзац отбрасывается). includeNotes — добавить сноски.
  ##
  ## ПРИМЕРЫ
  ##   readFb2Bytes("<?xml version=\"1.0\" encoding=\"windows-1251\"?><FictionBook><body><section><p>\xCF\xF0\xE8\xE2\xE5\xF2</p></section></body></FictionBook>") → "Привет"
  ##   readFb2Bytes("<FictionBook><body><section><p>Раз</p><p>Дв") → "Раз"
  ##   readFb2Bytes("<FictionBook><body><p>a</p></body><body name=\"notes\"><p>n</p></body></FictionBook>", false) → "a"
  result = fb2Text(decodeXmlBytes(data), includeNotes)

proc readFb2*(FN: string; includeNotes: bool = true): string =
  ## Текст FB2-файла: заголовки, абзацы, эпиграфы, стихи, цитаты, таблицы (каждая
  ## строка — отдельный абзац), вложенные разделы. Без метаданных, картинок и обложки.
  ## includeNotes — добавить сноски (<body name="notes">). Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_z.fb2"; writeFile(fn, "<FictionBook><body><title><p>Глава 1</p></title><section><p>Текст.</p></section></body></FictionBook>"); let s = readFb2(fn); removeFile(fn); s) → "Глава 1\n\nТекст."
  ##   ⇒ readFb2("/нет/такого.fb2")    бросает TextError: «readFb2: не удалось прочитать…»
  var data: string
  try:
    data = readFile(FN)
  except CatchableError:
    raise newException(TextError,
      "readFb2: не удалось прочитать «" & FN & "»: " & getCurrentExceptionMsg())
  result = readFb2Bytes(data, includeNotes)

proc readFb2MetaBytes*(data: string): BookMeta =
  ## Метаданные из <description><title-info>: название, авторы («Фамилия Имя
  ## Отчество», либо ник), язык (нижний регистр), жанры, дата, серия, аннотация (абзацы
  ## через «\n»). Разбор останавливается на </description> — достаточно начала файла.
  ##
  ## ПРИМЕРЫ
  ##   readFb2MetaBytes("<FictionBook><description><title-info><genre>sf</genre><author><first-name>Иван</first-name><last-name>Ёжиков</last-name></author><book-title>Ёлки</book-title><lang>RU</lang></title-info></description></FictionBook>").title → "Ёлки"
  ##   readFb2MetaBytes("<FictionBook><description><title-info><author><first-name>Иван</first-name><middle-name>Петрович</middle-name><last-name>Ёжиков</last-name></author></title-info></description></FictionBook>").authors → @["Ёжиков Иван Петрович"]
  ##   readFb2MetaBytes("<FictionBook><description><title-info><lang>RU</lang><genre>sf</genre><genre>prose</genre></title-info></description></FictionBook>").lang → "ru"
  ##   readFb2MetaBytes("<FictionBook><description><title-info><sequence name=\"Серия\" number=\"1\"/></title-info></description></FictionBook>").series → "Серия"
  ##   readFb2MetaBytes("<FictionBook><description><title-info><annotation><p>Раз.</p><p>Два.</p></annotation></title-info></description></FictionBook>").annotation → "Раз.\nДва."
  ##   readFb2MetaBytes("мусор").title → ""
  var
    x: XmlParser
    src = decodeXmlBytes(data)
    st = newStringStream(src)
    stack: seq[string] = @[]
    cur = ""
    openName = ""
    first, middle, last, nick = ""
  open(x, st, "fb2meta", {reportWhitespace})
  defer: close(x)
  while true:
    next(x)
    case kind(x)
    of xmlEof, xmlError: break
    of xmlElementStart, xmlElementOpen:
      let name = toLowerAscii(elementName(x))
      # внутри абзаца аннотации вложенные теги не обрывают накопленный текст
      if not ("annotation" in stack and "p" in stack): cur = ""
      add(stack, name)
      openName = (if kind(x) == xmlElementOpen: name else: "")
      if name == "author":
        first = ""
        middle = ""
        last = ""
        nick = ""
    of xmlAttribute:
      if openName == "sequence" and attrKey(x) == "name" and len(result.series) == 0 and
          "title-info" in stack:
        result.series = attrValue(x)
    of xmlElementClose:
      openName = ""
    of xmlCharData, xmlCData:
      add(cur, charData(x))
    of xmlWhitespace:
      add(cur, ' ')
    of xmlEntity:
      add(cur, xmlEntityText(entityName(x)))
    of xmlElementEnd:
      let
        name = toLowerAscii(elementName(x))
        v = strip(cur)
      if "title-info" in stack:
        case name
        of "book-title": result.title = v
        of "lang": result.lang = toLowerAscii(v)
        of "genre": (if len(v) > 0: add(result.genres, v))
        of "date": (if len(result.date) == 0: result.date = v)
        of "first-name": first = v
        of "middle-name": middle = v
        of "last-name": last = v
        of "nickname": nick = v
        of "author":
          let full = join(filterIt([last, first, middle], len(it) > 0), " ")
          add(result.authors, (if len(full) > 0: full else: nick))
        of "p":
          if "annotation" in stack and len(v) > 0:
            result.annotation &= (if len(result.annotation) > 0: "\n" else: "") & v
        else: discard
      if name == "description": break
      if len(stack) > 0: setLen(stack, len(stack) - 1)
      if not ("annotation" in stack and "p" in stack): cur = ""
    else: discard
