## TextProcessing: Пакетная обработка больших коллекций.

import os
import files, runes, segmentation, types

iterator walkBookFiles*(root: string; exts: seq[string] = BookExts;
                        followSymlinks: bool = false): string =
  ## Лениво обходит каталог (хоть с миллионом файлов) и выдаёт пути файлов с
  ## расширениями из exts (по умолчанию BookExts). «.fb2.zip» считается «zip».
  ## Символические ссылки по умолчанию не разворачиваются (нет циклов).
  ##
  ## ПРИМЕРЫ
  ##   (let d = getTempDir() / "tp_doc_walk"; createDir(d / "sub"); writeFile(d / "a.fb2", "x"); writeFile(d / "sub" / "b.TXT", "x"); writeFile(d / "c.exe", "x"); let n = len(toSeq(walkBookFiles(d))); removeDir(d); n) → 2
  ##   (let d = getTempDir() / "tp_doc_walk2"; createDir(d); writeFile(d / "a.fb2", "x"); writeFile(d / "c.exe", "x"); let n = len(toSeq(walkBookFiles(d, @["exe"]))); removeDir(d); n) → 1
  let
    follow = (if followSymlinks: {pcDir, pcLinkToDir} else: {pcDir})
    yields = (if followSymlinks: {pcFile, pcLinkToFile} else: {pcFile})
  for path in walkDirRec(root, yieldFilter = yields, followFilter = follow):
    if getFileExtension(path) in exts: yield path

iterator fileBlocks*(FN: string; blockBytes: int = 1 shl 22): string =
  ## Читает огромный текстовый файл (UTF-8) блоками примерно blockBytes байт (не
  ## меньше 1024), разрезая по границе абзаца/предложения/слова и никогда — посреди
  ## символа UTF-8. Память: O(blockBytes), независимо от размера файла. Склейка блоков
  ## даёт исходный файл без потерь. Не-UTF-8 файл предварительно перекодируйте
  ## (convertToUtf8).
  ##
  ## ПРИМЕРЫ
  ##   (let fn = getTempDir() / "tp_doc_17.txt"; let text = repeat("слово ", 1000); writeFile(fn, text); let blocks = toSeq(fileBlocks(fn, 1025)); removeFile(fn); (join(blocks, "") == text, len(blocks) > 1, allIt(blocks, isValidUtf8(it)))) → (true, true, true)
  ##   (let fn = getTempDir() / "tp_doc_18.txt"; let text = repeat("я", 5000); writeFile(fn, text); let blocks = toSeq(fileBlocks(fn, 1025)); removeFile(fn); (join(blocks, "") == text, allIt(blocks, isValidUtf8(it)))) → (true, true)
  ##   (let fn = getTempDir() / "tp_doc_19.txt"; writeFile(fn, ""); let n = len(toSeq(fileBlocks(fn))); removeFile(fn); n) → 0
  let F = open(FN, fmRead)
  defer: close(F)
  var
    raw = newString(max(1024, blockBytes))
    carry = ""
  while true:
    let got = readBuffer(F, addr raw[0], len(raw))
    if got <= 0: break
    var chunk = carry & substr(raw, 0, got - 1)
    if got < len(raw):
      carry = ""
      yield chunk
      break
    var cut = findCut(chunk, len(chunk) * 3 div 4, len(chunk), 1)
    if cut <= 0: cut = completeUtf8Prefix(chunk, len(chunk))
    if cut <= 0: cut = len(chunk)
    carry = substr(chunk, cut)
    setLen(chunk, cut)
    yield chunk
  if len(carry) > 0: yield carry
