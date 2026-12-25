## Проверки ранее найденных дефектов:  nim c -r tests/regression_test.nim
import std/[unittest, os, strutils]
import zippy/ziparchives
import ../src/TextProcessing

proc archive(name: string; files: openArray[(string, string)]): string =
  var entries = initOrderedTable[string, string]()
  for (path, data) in files: entries[path] = data
  result = getTempDir() / name
  writeFile(result, createZipArchive(entries))

suite "TextProcessing":
  test "пустые ячейки не пропадают":
    check normalizeParagraphs("A\x1F\x1FC\x1F\n\x1F\x1FZ\x1F\n") == "A\t\tC\n\n\t\tZ"
    check readRtfBytes("{\\rtf1 A\\cell\\cell C\\cell\\row}") == "A\t\tC"

  test "DOCX: пробелы между фрагментами и пустая ячейка":
    let fn = archive("tp_reg.docx", {"word/document.xml":
      "<w:document xmlns:w=\"x\"><w:body><w:p><w:r><w:t>один</w:t></w:r>" &
      "<w:r><w:t xml:space=\"preserve\"> </w:t></w:r><w:r><w:t>два</w:t></w:r></w:p>" &
      "<w:tbl><w:tr><w:tc><w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc><w:tc><w:p/></w:tc>" &
      "<w:tc><w:p><w:r><w:t>C</w:t></w:r></w:p></w:tc></w:tr></w:tbl></w:body></w:document>"})
    check readDocx(fn) == "один два\n\nA\t\tC"
    removeFile(fn)

  test "колонтитулы и комментарии RTF — только по запросу":
    let rtf = "{\\rtf1{\\header H}{\\*\\annotation K}Body}"
    check readRtfBytes(rtf) == "Body"
    check readRtfBytes(rtf, extras = {exHeaders, exComments}) == "Body\n\nH\n\nK"

  test "prettyString с точкой в начале":
    check prettyString(".net") == ".net"

  test "convertToUtf8 не перекодирует UTF-8":
    let fn = getTempDir() / "tp_reg.txt"
    writeFile(fn, "Привет")
    convertToUtf8(fn)
    check readFile(fn) == "Привет"
    removeFile(fn)

  test "SimHashIndex находит всё в пределах расстояния":
    for distance in 0 .. 15:
      var index = newSimHashIndex(distance)
      addHash(index, 1, 0'u64)
      var hash = 0'u64
      for k in 0 ..< distance: hash = hash or (1'u64 shl (k * 64 div distance))
      check len(findNear(index, hash)) == 1

  test "кодировки и разложенные буквы":
    check decodeToUtf8("Un caf\xE9 tr\xE8s chaud") == "Un café très chaud"
    check normalizeForSearch("\u0438\u0306од") == "йод"

  test "1.5.1: жёсткие переносы в русском тексте":
    var lines: seq[string]
    for _ in 1 .. 40:
      add(lines, "Это строка обычной русской книги с переносом по ширине страницы в семьдесят знаков")
    check looksHardWrapped(join(lines, "\n"))

  test "1.5.1: непарная кавычка и адреса":
    check prettyString("5\" диск") == "5\" диск"
    check prettyString("см. https://a.ru/p?q=1 тут") == "см. https://a.ru/p?q=1 тут"

  test "1.5.1: упоминание PDF и HTML не меняет тип текста":
    let fn = getTempDir() / "tp_kind.txt"
    for s in ["Заголовок файла: %PDF-1.7", "Тег <html> открывает документ."]:
      writeFile(fn, s)
      check getFileType(fn) == "txt"
      check readText(fn) == s
    removeFile(fn)

  test "1.5.1: чтение из потоков":
    proc check1() {.gcsafe.} =
      doAssert htmlToText("<p>a</p>") == "a"
      doAssert isStopWord("и")
      var text, err: string
      discard tryReadText("нет такого файла", text, err)
    check1()
