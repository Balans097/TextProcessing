## TextProcessing: Исключения, общие константы и типы.

import tables

type
  TextError* = object of IOError
    ## Ошибка чтения/разбора текстового документа.

  UnsupportedFormatError* = object of TextError
    ## Формат распознан, но извлечение текста для него недоступно.

const
  CoreDocs*: seq[string] = @["pdf", "djv", "djvu", "fb2"]
    ## Основные форматы хранения книг.

  ExtendedDocs*: seq[string] = CoreDocs & @["odt", "docx", "doc", "epub",
    "xlsx", "xlsm", "xls", "ods", "pptx", "pptm", "ppsx", "ppt", "odp"]
    ## CoreDocs плюс офисные и контейнерные форматы.

  BookExts*: seq[string] = ExtendedDocs & @["txt", "zip", "gz", "html", "htm", "rtf"]
    ## Расширения, которые разумно пробовать при обходе библиотеки книг.

  SentencePunct* = {'.', ',', ';', ':', '?', '!'}
    ## Знаки, перед которыми пробел не ставится, а после — ставится.

  OpenBrackets* = {'(', '[', '{'}

  CloseBrackets* = {')', ']', '}'}

  CellMark* = '\x1F'
    ## Разделитель ячеек таблицы внутри читателей; normalizeParagraphs превращает
    ## каждый такой знак ровно в один TAB, поэтому пустые ячейки не пропадают.

  MaxXapianTermBytes* = 240
    ## Безопасная длина терма Xapian (жёсткий предел библиотеки — 245 байт).

type
  WsFlags* = enum
    ## Флаги trimWhitespaces.
    fRmBorderWs   ## удалить граничные пробелы (иначе — сжать до одного)
    fSetWs        ## заменить любые пробельные символы на ' '

  WsPref* = set[WsFlags]

  StrProcFlags* = enum
    ## Флаги prettyString; каждый включает ровно одно правило.
    fRemoveWsBefore            ## нет пробела перед . , ; : ? ! ) ] } »
    fAddWsAfter                ## есть пробел после . , ; : ? !  (кроме 1.5, т.е., ...)
    fRemoveWsAfter             ## нет пробела после ( [ { «
    fSetFrenchQuotes           ## " → «ёлочки» (вложенные — „лапки“), пробелы вокруг них
    fReplaceHyphensWithDashes1 ## « - » → « – » (короткое тире U+2013)
    fReplaceHyphensWithDashes2 ## « - » → « — » (длинное тире U+2014); приоритетнее Dashes1

  FmtPref* = set[StrProcFlags]

  CleanFlags* = enum
    ## Флаги cleanText (мусор убирается всегда; флаги — дополнительные правила).
    cfDehyphenate  ## склеить слова, перенесённые через дефис в конце строки
    cfUnwrap       ## склеить «жёстко» разбитые строки внутри абзаца
    cfCollapse     ## сжать серии пробелов и пустых строк

  CleanPref* = set[CleanFlags]

  TextStats* = object
    ## Результат textStats: единый проход по тексту.
    bytes*, runes*, letters*, digits*, spaces*, punct*, upper*: int
    cyrillic*, latin*, lines*, words*: int
    replacement*, control*, invalid*: int  ## U+FFFD, управляющие, битый UTF-8

  BookMeta* = object
    ## Библиографические данные книги.
    title*, lang*, date*, series*, annotation*: string
    authors*, genres*: seq[string]

  WordFreq* = CountTable[string]

  BookInfo* = object
    ## Результат loadBook: всё, что нужно индексатору об одной книге.
    path*, fileType*, lang*, text*: string
    meta*: BookMeta
    stats*: TextStats
    contentHash*, simHash*: uint64

const
  BestFormat*: FmtPref = {fRemoveWsBefore, fAddWsAfter, fRemoveWsAfter,
                          fSetFrenchQuotes, fReplaceHyphensWithDashes1}
    ## Профиль для русскоязычных текстов. Для художественных —
    ## замените Dashes1 на Dashes2.

  BestClean*: CleanPref = {cfDehyphenate, cfCollapse}

type
  DocExtra* = enum
    exHeaders     ## верхние и нижние колонтитулы: DOC, DOCX, ODT, RTF
    exComments    ## комментарии: DOC, DOCX, ODT, RTF, XLSX, PPTX
    exCharts      ## подписи и значения диаграмм: DOCX, ODT, XLSX, PPTX

  DocExtras* = set[DocExtra]
    ## Что читать помимо основного текста. По умолчанию — ничего: колонтитулы
    ## повторяются на каждой странице и засоряют индекс.
