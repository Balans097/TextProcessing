## TextProcessing: Файловые операции и CritBit-деревья.

import os, osproc, streams, unicode, sequtils, tables, sets, algorithm, times, std/[critbits]
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import xmltree
import analysis, types, typography

proc writeFileAtomic*(FN, data: string) =
  ## Записывает файл через временный файл (с номерами процесса и потока в имени) и
  ## переименование: при сбое оригинал остаётся целым, читатели никогда не видят
  ## наполовину записанный файл. Бросает IOError.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_a.txt"; writeFileAtomic(fn, "данные"); let s = readFile(fn); removeFile(fn); s) → "данные"
  ##   (let fn = getTempDir() / "tp_doc_b.txt"; writeFile(fn, "старое"); writeFileAtomic(fn, ""); let s = readFile(fn); removeFile(fn); s) → ""
  ##   ⇒ writeFileAtomic("/нет/каталога/x.txt", "a")   бросает IOError
  var id = $getCurrentProcessId()
  when compileOption("threads"):
    id = id & "." & $getThreadId()      # потоки не делят временный файл
  let tmp = FN & "." & id & ".tmp"
  try:
    writeFile(tmp, data)
    if fileExists(FN): setFilePermissions(tmp, getFilePermissions(FN))
    moveFile(tmp, FN)
  except CatchableError:
    discard tryRemoveFile(tmp)
    raise newException(IOError,
      "writeFileAtomic: не удалось записать «" & FN & "»: " & getCurrentExceptionMsg())

proc write2File*(FN: string; flag: int; VARS: varargs[string, `$`]) =
  ## Записывает значения VARS (любых типов) в файл FN, каждое — отдельной строкой.
  ## flag = 0 — файл перезаписывается, flag = 1 — дозапись в конец. Иное значение
  ## flag — ValueError.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_c.txt"; write2File(fn, 0, "a", 1, 2.5); write2File(fn, 1, "b"); let s = readFile(fn); removeFile(fn); s) → "a\n1\n2.5\nb\n"
  ##   (let fn = getTempDir() / "tp_doc_d.txt"; write2File(fn, 0, "x"); write2File(fn, 0, "y"); let s = readFile(fn); removeFile(fn); s) → "y\n"
  ##   ⇒ write2File("r.txt", 2, "x")   бросает ValueError
  var mode: FileMode
  case flag
  of 0: mode = fmWrite
  of 1: mode = fmAppend
  else: raise newException(ValueError, "write2File: flag должен быть 0 или 1")
  let F = open(FN, mode)
  defer: close(F)
  for v in VARS: writeLine(F, v)

func getFileExtension*(FN: string): string =
  ## Расширение в нижнем регистре без точки; для составных имён — последнее.
  ## Скрытые файлы («.bashrc») и имена без точки расширения не имеют.
  ##
  ## ПРИМЕРЫ
  ##   getFileExtension("A.TXT") → "txt"
  ##   getFileExtension("a.tar.gz") → "gz"
  ##   getFileExtension("книга.fb2.zip") → "zip"
  ##   getFileExtension("README") → ""
  ##   getFileExtension(".bashrc") → ""
  ##   getFileExtension("a.") → ""
  let ext = splitFile(FN).ext
  result = (if len(ext) > 1: toLowerAscii(ext[1 .. ^1]) else: "")

func isDocument*(FN: string; exts: seq[string] = CoreDocs): bool =
  ## true, если РАСШИРЕНИЕ имени файла входит в exts (по умолчанию CoreDocs: pdf, djv,
  ## djvu, fb2). Содержимое не читается; для надёжного определения — getFileType.
  ##
  ## ПРИМЕРЫ
  ##   isDocument("a.PDF") → true
  ##   isDocument("a.txt") → false
  ##   isDocument("a.txt", @["txt"]) → true
  ##   isDocument("README") → false
  getFileExtension(FN) in exts

func isBookFile*(FN: string): bool =
  ## Файл похож на книгу: расширение из BookExts (включая «.fb2.zip» — по «zip»).
  ##
  ## ПРИМЕРЫ
  ##   isBookFile("x.FB2") → true
  ##   isBookFile("книга.fb2.zip") → true
  ##   isBookFile("x.exe") → false
  ##   isBookFile("README") → false
  getFileExtension(FN) in BookExts

func titleFromFileName*(FN: string): string =
  ## Название книги по имени файла: без каталога, без расширений-форматов (в т.ч.
  ## двойных «.fb2.zip»), «_» → пробел, пробелы сжаты. Точки внутри названия
  ## («Л.Н.») сохраняются.
  ##
  ## ПРИМЕРЫ
  ##   titleFromFileName("/lib/Толстой_Л.Н._-_Война_и_мир.FB2.zip") → "Толстой Л.Н. - Война и мир"
  ##   titleFromFileName("book.fb2.zip") → "book"
  ##   titleFromFileName("a.b.txt") → "a.b"
  ##   titleFromFileName("a__b.pdf") → "a b"
  ##   titleFromFileName("") → ""
  var name = extractFilename(FN)
  while true:
    let (_, base, ext) = splitFile(name)
    if len(ext) > 1 and (toLowerAscii(substr(ext, 1)) in BookExts): name = base
    else: break
  result = trimWhitespaces(replace(name, '_', ' '))
  if len(result) == 0: result = extractFilename(FN)

func bytesToString*(buf: openArray[byte]): string =
  ## Копия байтов буфера в виде строки.
  ##
  ## ПРИМЕРЫ
  ##   bytesToString([byte(72), 105]) → "Hi"
  ##   bytesToString(newSeq[byte]()) → ""
  result = newString(len(buf))
  for i, el in buf: result[i] = char(el)

func isThisInArray*(str: string; A: openArray[byte]): bool =
  ## true, если str встречается как последовательность байт в A. Пустая str входит
  ## в любой массив. Без копирования массива.
  ##
  ## ПРИМЕРЫ
  ##   isThisInArray("bc", [byte(97), 98, 99]) → true
  ##   isThisInArray("abc", [byte(97), 98]) → false
  ##   isThisInArray("", [byte(1)]) → true
  ##   isThisInArray("a", newSeq[byte]()) → false
  if len(str) == 0: return true
  for i in 0 .. len(A) - len(str):
    var same = true
    for k in 0 ..< len(str):
      if A[i + k] != byte(ord(str[k])):
        same = false
        break
    if same: return true

proc readHead*(FN: string; maxBytes: int): string =
  ## Первые не более maxBytes байт файла (может оборвать символ UTF-8). Бросает
  ## IOError, если файл не открылся. maxBytes ≤ 0 → "".
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_e.txt"; writeFile(fn, "абвгд"); let h = readHead(fn, 5); removeFile(fn); len(h)) → 5
  ##   (let fn = getTempDir() / "tp_doc_f.txt"; writeFile(fn, "abc"); let h = readHead(fn, 100); removeFile(fn); h) → "abc"
  ##   (let fn = getTempDir() / "tp_doc_g.txt"; writeFile(fn, "abc"); let h = readHead(fn, 0); removeFile(fn); h) → ""
  let F = open(FN, fmRead)
  defer: close(F)
  if maxBytes <= 0: return ""
  result = newString(maxBytes)
  let got = readBuffer(F, addr result[0], maxBytes)
  setLen(result, got)

# --- CritBit-деревья -------------------------------------------------------------------
func flatField(s: string): string =
  ## Служебная: заменяет TAB, CR и LF на пробел — иначе строка файла «ключ TAB значение» ломается.
  ##
  ## ПРИМЕРЫ
  ##   flatField("a\tb\nc\r") → "a b c "
  ##   flatField("без изменений") → "без изменений"
  ##   flatField("") → ""
  result = s
  for ch in mitems(result):
    if ch in {'\t', '\r', '\n'}: ch = ' '

proc saveCBTtoFile*[T](dict: CritBitTree[T]; FN: string) =
  ## Сохраняет CritBit-дерево в текстовый файл: строка = «ключ TAB значение» (ключи по
  ## возрастанию). Значения: string, числа (через $), seq (через ", "). TAB и переводы
  ## строк внутри ключей и значений заменяются пробелом. Пустое дерево даёт пустой
  ## файл. Запись атомарная. Чтение — loadCBTfromFile.
  ##
  ## ПРИМЕРЫ
  ##   (var t: CritBitTree[int]; t["б"] = 2; t["а"] = 1; let fn = getTempDir() / "tp_doc_o.tsv"; saveCBTtoFile(t, fn); let s = readFile(fn); removeFile(fn); s) → "а\t1\nб\t2\n"
  ##   (var t: CritBitTree[seq[int]]; t["k"] = @[1, 2]; let fn = getTempDir() / "tp_doc_p.tsv"; saveCBTtoFile(t, fn); let s = readFile(fn); removeFile(fn); s) → "k\t1, 2\n"
  ##   (var t: CritBitTree[string]; t["a\tb"] = "x\ny"; let fn = getTempDir() / "tp_doc_q.tsv"; saveCBTtoFile(t, fn); let s = readFile(fn); removeFile(fn); s) → "a b\tx y\n"
  ##   (var t: CritBitTree[int]; let fn = getTempDir() / "tp_doc_r.tsv"; saveCBTtoFile(t, fn); let s = readFile(fn); removeFile(fn); s) → ""
  var buf = newStringOfCap(len(dict) * 24)
  for key, val in pairs(dict):
    add(buf, flatField(key))
    add(buf, '\t')
    when T is seq:
      add(buf, flatField(join(mapIt(val, $it), ", ")))
    else:
      add(buf, flatField($val))
    add(buf, '\n')
  writeFileAtomic(FN, buf)

func parseNum[T: SomeNumber](s: string): T =
  ## Разбор числа типа T; значение вне диапазона — ValueError, а не RangeDefect.
  when T is SomeFloat:
    result = T(parseFloat(s))
  elif T is SomeUnsignedInt:
    let v = parseBiggestUInt(s)
    if v > BiggestUInt(high(T)): raise newException(ValueError, "число вне диапазона: " & s)
    result = T(v)
  else:
    let v = parseBiggestInt(s)
    if v < BiggestInt(low(T)) or v > BiggestInt(high(T)):
      raise newException(ValueError, "число вне диапазона: " & s)
    result = T(v)

proc loadCBTfromFile*[T: SomeNumber | string](FN: string): CritBitTree[T] =
  ## Загружает дерево из файла saveCBTtoFile (значения string или числа; seq не
  ## поддерживается). Ключ отделяется от значения первым TAB, а при его отсутствии —
  ## первым пробелом (старый формат; тогда ключ не может содержать пробелов).
  ## Пустые, битые и непреобразуемые строки пропускаются; повтор ключа — последнее значение.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_s.tsv"; writeFile(fn, "а\t1\nб\t2\nбитая\tx\n\nбез_значения\n"); let t = loadCBTfromFile[int](fn); removeFile(fn); (len(t), t["б"])) → (2, 2)
  ##   (let fn = getTempDir() / "tp_doc_t.tsv"; writeFile(fn, "старый 5\n"); let t = loadCBTfromFile[int](fn); removeFile(fn); (len(t), t["старый"])) → (1, 5)
  ##   (let fn = getTempDir() / "tp_doc_u.tsv"; writeFile(fn, "k\t1.5\n"); let t = loadCBTfromFile[float](fn); removeFile(fn); t["k"]) → 1.5
  ##   (let fn = getTempDir() / "tp_doc_v.tsv"; writeFile(fn, "k\tтекст с пробелами\n"); let t = loadCBTfromFile[string](fn); removeFile(fn); t["k"]) → "текст с пробелами"
  bind parseNum
  for line in lines(FN):
    if len(strip(line)) == 0: continue
    var sep = find(line, '\t')
    if sep < 0: sep = find(line, ' ')
    if sep <= 0: continue
    let
      key = line[0 ..< sep]
      valStr = strip(line[sep + 1 .. ^1])
    if len(valStr) == 0: continue
    try:
      when T is SomeNumber: result[key] = parseNum[T](valStr)
      else: result[key] = valStr
    except ValueError:
      discard

func getNumsAtStringEnd*[T: SomeNumber](S: string): seq[T] =
  ## Числа из хвоста строки (разделитель — пробелы); поиск идёт справа налево до
  ## первого не-числа. Тип T — целый или вещественный.
  ##
  ## ПРИМЕРЫ
  ##   getNumsAtStringEnd[int]("Book_1 42 17") → @[42, 17]
  ##   getNumsAtStringEnd[float]("item 3.14") → @[3.14]
  ##   getNumsAtStringEnd[int]("1 2 3") → @[1, 2, 3]
  ##   len(getNumsAtStringEnd[int]("nodigits")) → 0
  ##   len(getNumsAtStringEnd[int]("")) → 0
  bind parseNum
  let tokens = split(S)
  var i = high(tokens)
  while i >= 0:
    if len(tokens[i]) > 0:
      try:
        add(result, parseNum[T](tokens[i]))
      except ValueError:
        break
    dec(i)
  reverse(result)

# --- Таблицы частот на диске ---------------------------------------------------------
proc saveFreqs*(freq: WordFreq; FN: string; minCount: int = 1) =
  ## Сохраняет частоты в TSV «слово TAB число» (по убыванию частоты, при равенстве —
  ## по алфавиту); слова с частотой < minCount не пишутся. Запись атомарная.
  ##
  ## ПРИМЕРЫ
  ##   (var f: WordFreq; countWordFreqs(f, "б а б"); let fn = getTempDir() / "tp_doc_w.tsv"; saveFreqs(f, fn); let s = readFile(fn); removeFile(fn); s) → "б\t2\nа\t1\n"
  ##   (var f: WordFreq; countWordFreqs(f, "б а б"); let fn = getTempDir() / "tp_doc_x.tsv"; saveFreqs(f, fn, 2); let s = readFile(fn); removeFile(fn); s) → "б\t2\n"
  var buf = newStringOfCap(len(freq) * 16)
  for (w, c) in topWords(freq, -1):
    if c < minCount: break
    add(buf, w)
    add(buf, '\t')
    add(buf, $c)
    add(buf, '\n')
  writeFileAtomic(FN, buf)

proc loadFreqs*(FN: string): WordFreq =
  ## Читает файл saveFreqs; повторяющиеся слова суммируются, битые строки пропускаются.
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_y.tsv"; writeFile(fn, "а\t1\nа\t2\nбез табуляции\nб\tx\n"); let f = loadFreqs(fn); removeFile(fn); (len(f), f["а"])) → (1, 3)
  result = initCountTable[string]()
  for line in lines(FN):
    let sep = find(line, '\t')
    if sep <= 0: continue
    try:
      let count = parseInt(strip(line[sep + 1 .. ^1]))
      if count > 0: inc(result, line[0 ..< sep], count)
    except ValueError:
      discard
