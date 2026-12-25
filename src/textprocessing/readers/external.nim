## TextProcessing: PDF и DjVu через внешние программы.

import os, osproc, sequtils, strutils, times, std/[tempfiles]
import ../cleaning, ../types, pdflayout

# --- Прочие форматы и маршрутизация --------------------------------------------------

const
  ToolTimeoutMs* = 120_000
    ## Предел времени работы pdftotext/djvutxt на одну книгу (мс).

proc runTool(exe: string; args: openArray[string]; what: string;
             timeoutMs: int): string =
  ## Служебная: запускает внешнюю утилиту БЕЗ оболочки для аргументов. Текст утилита
  ## пишет во временный файл (он добавляется последним аргументом), stdout и stderr
  ## отбрасываются — так переполнение канала (взаимная блокировка) невозможно.
  ## По истечении timeoutMs процесс убивается и бросается TextError; нет утилиты в
  ## PATH — UnsupportedFormatError; код возврата ≠ 0 — TextError.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ runTool("pdftotext", ["-enc", "UTF-8", "a.pdf"], "readPdf", 120_000)   "Текст PDF…"
  ##   ⇒ runTool("нет_такой_утилиты", [], "readPdf", 1000)                      бросает UnsupportedFormatError
  let path = findExe(exe)
  if len(path) == 0:
    raise newException(UnsupportedFormatError,
      what & ": нужна утилита «" & exe & "» (не найдена в PATH)")
  let outFile = genTempPath("tp_", ".txt")
  defer: discard tryRemoveFile(outFile)
  var
    p: Process
    code = -1
  try:
    when defined(posix):
      p = startProcess("/bin/sh",
        args = concat(@["-c", "exec \"$0\" \"$@\" >/dev/null 2>&1", path], @args, @[outFile]),
        options = {})
    else:
      p = startProcess(path, args = concat(@args, @[outFile]), options = {poStdErrToStdOut})
  except CatchableError:
    raise newException(TextError, what & ": не удалось запустить «" & exe & "»")
  defer: close(p)
  let started = epochTime()
  code = waitForExit(p, timeoutMs)
  if running(p):
    kill(p)
    discard waitForExit(p)
    code = -1
  if code != 0 and (epochTime() - started) * 1000 >= float(timeoutMs) - 50:
    raise newException(TextError,
      what & ": «" & exe & "» не уложилась в " & $timeoutMs & " мс")
  if code != 0:
    raise newException(TextError, what & ": «" & exe & "» завершилась с кодом " & $code)
  try:
    result = readFile(outFile)
  except CatchableError:
    raise newException(TextError, what & ": «" & exe & "» не создала результат")

proc readPdf*(FN: string; timeoutMs: int = ToolTimeoutMs): string =
  ## Текст PDF через pdftotext (poppler-utils); нужна утилита в PATH. Перенос слов и
  ## жёсткое разбиение строк убираются; колонки читаются по очереди
  ## (pdflayout). PDF разбирается дважды: текст и координаты слов. Не более timeoutMs мс на книгу (ToolTimeoutMs).
  ## PDF без текстового слоя (скан) даёт пустую строку — OCR здесь не выполняется.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readPdf("книга.pdf")          "Текст книги без переносов…"
  ##   ⇒ readPdf("книга.pdf", 5000)    бросает TextError, если pdftotext не уложилась в 5 с
  let file = absolutePath(FN)
  # Без -nopgbrk страницы разделены \f — по нему они заменяются по одной.
  var pages = split(runTool("pdftotext", ["-enc", "UTF-8", file],
                            "readPdf", timeoutMs), '\f')
  try:
    let boxes = parseBboxPages(runTool("pdftotext",
                  ["-enc", "UTF-8", "-bbox-layout", file], "readPdf", timeoutMs))
    for i in 0 ..< min(len(pages), len(boxes)):
      let ordered = reorderColumns(boxes[i])
      if len(ordered) > 0:
        pages[i] = ordered
  except TextError, UnsupportedFormatError:
    discard   # координаты получить не удалось — остаётся обычный порядок
  result = cleanText(join(pages, ""), {cfDehyphenate, cfUnwrap, cfCollapse})

proc readDjvu*(FN: string; timeoutMs: int = ToolTimeoutMs): string =
  ## Текст DjVu через djvutxt (djvulibre); нужна утилита в PATH. Не более timeoutMs
  ## мс на книгу. DjVu без текстового слоя даёт пустую строку.
  ##
  ## ПРИМЕРЫ
  ##   ⇒ readDjvu("книга.djvu")    "Текст книги…"
  let raw = runTool("djvutxt", [absolutePath(FN)], "readDjvu", timeoutMs)
  result = cleanText(raw, {cfDehyphenate, cfUnwrap, cfCollapse})
