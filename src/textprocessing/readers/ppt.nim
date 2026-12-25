## TextProcessing: PPT (PowerPoint 97–2003).

import unicode
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import common
import ../charsets, ../cleaning, ../ole, ../runes, ../types

# --- PPT (PowerPoint 97–2003): записи слайдов в контейнере OLE2 --------------------------
proc readPpt*(FN: string): string =
  ## Текст презентации PowerPoint 95–2003 (.ppt, .pps) без внешних программ: слайды
  ## и заметки; образцы слайдов пропускаются. Зашифрованные файлы не читаются.
  ## Бросает TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readPpt("старый.ppt")    "Заголовок\nПункт"
  var doc, user, plain: string
  block:
    var o = openOle(FN)
    defer: close(o)
    # Файл «двойного формата» (95 + 97): полная копия в Unicode — во вложенном
    # хранилище. У чистого PowerPoint 95 текст лежит в потоке Text_Content.
    doc = oleSubStream(o, "PP97_DUALSTORAGE", "PowerPoint Document")
    if len(doc) == 0: doc = oleStream(o, "PowerPoint Document")
    user = oleStream(o, "Current User")
    plain = oleStream(o, "Text_Content")
  if len(doc) == 0:
    raise newException(TextError, "readPpt: нет потока PowerPoint Document в «" & FN & "»")
  # headerToken атома CurrentUserAtom: такой признак имеют зашифрованные файлы.
  if le(user, 12, 4) == 0xF3D1C4DF:
    raise newException(UnsupportedFormatError, "readPpt: файл зашифрован: «" & FN & "»")
  var
    at = 0
    buf = newStringOfCap(64 * 1024)
  while at + 8 <= len(doc) and len(buf) < MaxOfficeTextBytes:
    let
      version = le(doc, at, 2) and 0xF
      recType = le(doc, at + 2, 2)
      length = le(doc, at + 4, 4)
    inc(at, 8)
    # 0x03F8 — образец слайдов, 0x0FC9 — образец выдач.
    if version == 0xF and recType notin [0x03F8, 0x0FC9]:
      continue                # контейнер: его записи идут следом
    if recType in [0x0FA0, 0x0FA8]:
      let
        step = if recType == 0x0FA0: 2 else: 1
        last = min(at + length, len(doc))
      var
        i = at
        line = ""
      while i + step <= last:
        var code = le(doc, i, step)
        inc(i, step)
        if code in 0xD800 .. 0xDBFF and step == 2 and i + 2 <= last:
          code = 0x10000 + (code - 0xD800) * 0x400 + (le(doc, i, 2) - 0xDC00)
          inc(i, 2)
        if code in [0x0B, 0x0D]: add(line, '\n')
        elif code >= 0x20 or code == 0x09: putRune(line, code)   # одиночный суррогат → U+FFFD
      # «*» — пустые поля номера слайда и даты.
      if len(strip(line)) > 0 and strip(line) != "*":
        add(buf, line & "\n")
    inc(at, length)
  if len(buf) == 0 and len(plain) > 0:
    let page = if looksCp1251Bytes(plain): 1251 else: 1252
    buf = replace(replace(decodeCodepage(plain, page), "\r", "\n"), "\0", "")
  result = normalizeParagraphs(buf)
