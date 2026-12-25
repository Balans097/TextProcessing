## TextProcessing: Контейнер OLE2 (основа DOC, XLS, PPT).

import sets
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import types

# --- Контейнер OLE2 (основа DOC, XLS, PPT) -------------------------------------------
#
# OLE2 (Compound File Binary) — «файловая система в файле»:
#   • файл поделён на секторы (512 или 4096 байт); сектор n лежит по смещению
#     (n + 1) * размер_сектора;
#   • FAT — массив «следующий сектор»: fat[n] продолжает цепочку после сектора n;
#   • каталог — цепочка секторов из записей по 128 байт: хранилища (папки) и потоки
#     (файлы); соседи по папке связаны в двоичное дерево (left / right);
#   • короткие потоки (меньше cutoff байт) лежат в «мини-потоке» корня секторами
#     по 64 байта со своей таблицей miniFAT.
# Сектора читаются с диска по требованию: определение типа не грузит файл целиком.

type
  OleEntry = object
    ## Запись каталога OLE2.
    name: string               ## имя (из UTF-16LE берутся только ASCII-символы)
    kind: int                  ## 1 — хранилище, 2 — поток, 5 — корень
    left, right, child: int    ## номера записей: соседи в дереве и первый потомок
    start, size: int           ## первый сектор и длина потока в байтах

  OleFile* = object
    ## Открытый контейнер OLE2. Закрывается close.
    f: File
    size: int                  ## размер файла
    sector: int                ## размер сектора
    cutoff: int                ## потоки короче лежат в мини-потоке
    fat, miniFat: seq[int]     ## таблицы цепочек секторов
    entries: seq[OleEntry]     ## весь каталог; entries[0] — корень
    top: seq[int]              ## записи верхнего уровня (не вложенные объекты)

proc le*(s: string; at, n: int): int =
  ## Служебная: целое little-endian из n байтов; выход за границу — 0.
  ##
  ## ПРИМЕРЫ
  ##   le("\x01\x02\x03", 0, 2) → 513
  ##   le("\x01\x02\x03", 2, 2) → 0
  if at < 0 or at + n > len(s): return 0
  for k in countdown(n - 1, 0):
    result = (result shl 8) or ord(s[at + k])

proc close*(o: var OleFile) =
  ## Служебная: закрывает файл контейнера.
  if o.f != nil:
    close(o.f)
    o.f = nil

proc oleSector(o: OleFile; n: int): string =
  ## Служебная: содержимое сектора n ("" — за пределами файла).
  if n < 0 or n >= o.size div o.sector: return ""
  let at = (n + 1) * o.sector
  if at >= o.size: return ""
  result = newString(min(o.sector, o.size - at))
  setFilePos(o.f, at)
  if readBuffer(o.f, addr result[0], len(result)) != len(result): result = ""

proc oleChain(o: OleFile; start: int; limit: int = high(int)): string =
  ## Служебная: склеивает цепочку секторов, начиная с start, не длиннее примерно
  ## limit байт. Число шагов ограничено — зацикленная FAT не вешает разбор.
  let total = o.size div o.sector + 1
  var
    n = start
    steps = 0
  while n >= 0 and n < len(o.fat) and steps <= total and len(result) < limit:
    add(result, oleSector(o, n))
    n = o.fat[n]
    inc(steps)

func oleChildren(o: OleFile; parent: int): seq[int] =
  ## Служебная: записи, лежащие прямо в хранилище parent (обход дерева соседей;
  ## повторные посещения отсекаются — зацикленный каталог безопасен).
  var
    stack = @[o.entries[parent].child]
    seen = initHashSet[int]()
  while len(stack) > 0:
    let id = pop(stack)
    if id <= 0 or id >= len(o.entries) or id in seen: continue
    incl(seen, id)
    add(result, id)
    add(stack, o.entries[id].left)
    add(stack, o.entries[id].right)

proc openOle*(FN: string): OleFile =
  ## Служебная: открывает контейнер и читает FAT и каталог. Бросает TextError.
  if not open(result.f, FN):
    raise newException(TextError, "не удалось открыть «" & FN & "»")
  result.size = int(getFileSize(result.f))
  var head = newString(512)
  if result.size < 512 or readBuffer(result.f, addr head[0], 512) != 512 or
      not startsWith(head, "\xD0\xCF\x11\xE0\xA1\xB1\x1A\xE1"):
    close(result)
    raise newException(TextError, "не контейнер OLE2: «" & FN & "»")
  result.sector = 1 shl clamp(le(head, 30, 2), 9, 12)
  result.cutoff = le(head, 56, 4)
  let total = result.size div result.sector + 1
  # Номера секторов самой FAT: 109 — в заголовке, остальные — в цепочке DIFAT.
  var
    fatSectors: seq[int] = @[]
    difat = le(head, 68, 4)
  for i in 0 ..< 109: add(fatSectors, le(head, 76 + i * 4, 4))
  for _ in 0 ..< min(le(head, 72, 4), total):
    let s = oleSector(result, difat)
    if len(s) < result.sector: break
    for i in 0 ..< result.sector div 4 - 1: add(fatSectors, le(s, i * 4, 4))
    difat = le(s, result.sector - 4, 4)
  for i in 0 ..< min(min(le(head, 44, 4), len(fatSectors)), total):
    let s = oleSector(result, fatSectors[i])
    for k in 0 ..< result.sector div 4: add(result.fat, le(s, k * 4, 4))
  let mf = oleChain(result, le(head, 60, 4))
  for k in 0 ..< len(mf) div 4: add(result.miniFat, le(mf, k * 4, 4))
  let dir = oleChain(result, le(head, 48, 4))
  var at = 0
  while at + 128 <= len(dir):
    var e = OleEntry(kind: le(dir, at + 66, 1), left: le(dir, at + 68, 4),
                     right: le(dir, at + 72, 4), child: le(dir, at + 76, 4),
                     start: le(dir, at + 116, 4), size: le(dir, at + 120, 4))
    for k in 0 ..< clamp(le(dir, at + 64, 2) div 2 - 1, 0, 31):
      add(e.name, dir[at + k * 2])
    add(result.entries, e)
    inc(at, 128)
  if len(result.entries) > 0: result.top = oleChildren(result, 0)

proc oleFind*(o: OleFile; name: string): int =
  ## Служебная: номер потока name или -1. Сначала ищется в корне (чтобы не принять
  ## вложенный объект за сам документ); если дерево каталога испорчено — где угодно.
  ## Регистр не важен: так сравнивает имена и сам формат OLE2.
  for id in o.top:
    if o.entries[id].kind == 2 and cmpIgnoreCase(o.entries[id].name, name) == 0: return id
  if len(o.top) == 0:
    for id in 1 ..< len(o.entries):
      if o.entries[id].kind == 2 and cmpIgnoreCase(o.entries[id].name, name) == 0: return id
  result = -1

proc oleData(o: OleFile; id: int): string =
  ## Служебная: содержимое потока по номеру записи каталога ("" при id < 0).
  if id < 0: return
  let
    e = o.entries[id]
    length = min(e.size, o.size)
  if length >= o.cutoff:
    result = oleChain(o, e.start, length)
  else:
    let mini = oleChain(o, o.entries[0].start)
    var
      n = e.start
      steps = 0
    while n >= 0 and n < len(o.miniFat) and steps <= len(mini) div 64 and
        len(result) < length:
      add(result, substr(mini, n * 64, n * 64 + 63))
      n = o.miniFat[n]
      inc(steps)
  setLen(result, min(len(result), length))

proc oleStream*(o: OleFile; name: string): string =
  ## Служебная: содержимое потока name или "", если его нет.
  oleData(o, oleFind(o, name))

proc oleSubStream*(o: OleFile; storage, name: string): string =
  ## Служебная: поток name из хранилища storage, лежащего в корне, или "".
  for id in o.top:
    if o.entries[id].kind != 1 or cmpIgnoreCase(o.entries[id].name, storage) != 0: continue
    for sub in oleChildren(o, id):
      if o.entries[sub].kind == 2 and cmpIgnoreCase(o.entries[sub].name, name) == 0:
        return oleData(o, sub)
