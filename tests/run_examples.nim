## Проверяет примеры «выражение → результат» из документации всех модулей.
## Запуск из корня пакета:  nim r tests/run_examples.nim   (nim должен быть в PATH).
## Дополнительные аргументы передаются компилятору (например, --path:…).

import os, osproc, strutils, sequtils, algorithm, std/[sets, tempfiles]

const
  Root = parentDir(parentDir(currentSourcePath()))
  Source = Root / "src"
  Modules = Source / "textprocessing"
  Arrow = "→"
  TestImports = "import std/[os, unicode, sequtils, tables, sets, algorithm, bitops, " &
                "times, critbits, xmltree, xmlparser, strutils]"

type
  Example = object
    line: int                 ## номер строки в модуле
    expr, want: string

  Totals = object
    ok, bad, skipped: int

func findArrow(text: string): int =
  ## Позиция последней стрелки, отделённой пробелами; -1 — такой нет.
  result = rfind(text, Arrow)
  while result > 0:
    let after = result + len(Arrow)
    if text[result - 1] in Whitespace and after < len(text) and text[after] in Whitespace:
      return
    result = rfind(text, Arrow, last = result - 1)
  result = -1

proc readExamples(module: string): seq[Example] =
  var number = 0
  for line in lines(module):
    inc(number)
    let comment = strip(line)
    if len(comment) < 3 or not startsWith(comment, "##") or comment[2] notin Whitespace:
      continue
    let
      body = strip(substr(comment, 2))
      at = findArrow(body)
    if at < 0: continue
    let
      expr = strip(substr(body, 0, at - 1))
      want = strip(substr(body, at + len(Arrow)))
    if startsWith(expr, "Если") or startsWith(expr, "•"): continue
    add(result, Example(line: number, expr: expr, want: want))

proc moduleName(path: string): string =
  ## Имя для import относительно каталога src.
  result = replace(changeFileExt(relativePath(path, Source), ""), '\\', '/')

proc generate(module: string; others: seq[string]; examples: seq[Example];
              skip: HashSet[int]): seq[string] =
  ## Строки тестовой программы: по одной процедуре на пример.
  ## Модуль подключается через include, чтобы были видны служебные имена.
  result = @["include " & splitFile(module).name]
  for other in others: add(result, "import \"" & other & "\"")
  add(result, [TestImports, "var ok, bad = 0"])
  for i, example in examples:
    if i in skip: continue
    add(result, [
      "proc ex" & $i & "() =",
      "  try:",
      "    let r = (" & example.expr & ")",
      "    if r == (" & example.want & "): inc(ok)",
      "    else:",
      "      inc(bad)",
      "      echo \"  НЕ СОВПАЛО, строка " & $example.line & ": \", r",
      "  except CatchableError, Defect:",
      "    inc(bad)",
      "    echo \"  ИСКЛЮЧЕНИЕ, строка " & $example.line & ": \", getCurrentExceptionMsg()",
      "ex" & $i & "()"])
  add(result, "echo ok, \" \", bad")

func errorLine(output, fileName: string): int =
  ## Номер строки первой ошибки компилятора в тестовом файле; 0 — не найдена.
  let marker = fileName & "("
  for line in splitLines(output):
    let at = find(line, marker)
    if at < 0 or find(line, ") Error") < 0: continue
    var p = at + len(marker)
    while p < len(line) and line[p] in Digits:
      result = result * 10 + ord(line[p]) - ord('0')
      inc(p)
    return

func exampleAt(code: seq[string]; line: int): int =
  ## Номер примера, к процедуре которого относится строка; -1 — ни к какому.
  for i in countdown(min(line, len(code)) - 1, 0):
    if startsWith(code[i], "proc ex"):
      return parseInt(substr(code[i], len("proc ex"), find(code[i], '(') - 1))
  result = -1

proc checkModule(module: string; others: seq[string]; examples: seq[Example];
                 tmp: string; totals: var Totals) =
  let
    test = parentDir(module) / ("zz_examples_" & splitFile(module).name & ".nim")
    binary = tmp / addFileExt("t", ExeExt)
    command = quoteShellCommand(@["nim", "c", "--hints:off", "--warnings:off",
      "--path:" & Source, "--nimcache:" & (tmp / "c"), "-o:" & binary] &
      commandLineParams() & @[test])
  var
    skip = initHashSet[int]()
    output = ""
    code = 0
  try:
    # не компилирующиеся примеры исключаются по одному
    while true:
      let program = generate(module, others, examples, skip)
      writeFile(test, join(program, "\n") & "\n")
      (output, code) = execCmdEx(command, workingDir = tmp)
      if code == 0: break
      let failed = exampleAt(program, errorLine(output, extractFilename(test)))
      if failed < 0 or containsOrIncl(skip, failed): break
  finally:
    removeFile(test)
  let name = relativePath(module, Modules)
  if code != 0:
    quit(name & ": ошибка сборки\n" & substr(output, max(0, len(output) - 2000)))
  (output, code) = execCmdEx(quoteShell(binary), workingDir = tmp)
  if code != 0:
    quit(name & ": тестовая программа завершилась с ошибкой\n" & output)
  let
    log = splitLines(strip(output, leading = false))
    counts = splitWhitespace(log[^1])
    ok = parseInt(counts[0])
    bad = parseInt(counts[1])
  inc(totals.ok, ok)
  inc(totals.bad, bad)
  inc(totals.skipped, len(skip))
  echo name, ": ", ok, " ok, ", bad, " ошибок, ", len(skip), " пропущено"
  for i in 0 ..< len(log) - 1: echo log[i]

proc main() =
  let
    modules = sorted(filterIt(toSeq(walkDirRec(Modules)),
      endsWith(it, ".nim") and not startsWith(extractFilename(it), "zz_")))
    tmp = createTempDir("tp_examples_", "")
  var totals: Totals
  try:
    for module in modules:
      let examples = readExamples(module)
      if len(examples) == 0: continue
      var others: seq[string] = @[]
      for other in modules:
        if other != module: add(others, moduleName(other))
      checkModule(module, others, examples, tmp, totals)
  finally:
    removeDir(tmp)
  echo "ИТОГО: ", totals.ok, " ok, ", totals.bad, " ошибок, ", totals.skipped, " пропущено"
  if totals.bad > 0: quit(1)

main()
