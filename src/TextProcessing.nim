################################################################
#     АЛГОРИТМЫ ИЗВЛЕЧЕНИЯ, ОБРАБОТКИ И СОХРАНЕНИЯ ТЕКСТОВ
#
# Версия:   1.5.1
# Дата:     2026-12-25
# Автор:    github.com/Balans097
#
# НАЗНАЧЕНИЕ
# Работа с текстами (русский и другие языки) в больших коллекциях книг:
#   1. Символы и нормализация     — классы Unicode-символов, свёртка регистра.
#   2. Пробелы и типографика      — trimWhitespaces, manageWs, prettyString.
#   3. Кодировки и очистка        — определение кодировки, UTF-8, чистка мусора.
#   4. Анализ текста              — токены, предложения, абзацы, чанки,
#                                   статистика, язык, частоты, отпечатки.
#   5. Файлы и CritBit-деревья    — тип файла по сигнатуре, сохранение данных.
#   6. Чтение документов          — FB2, EPUB, DOC, DOCX, RTF, XLS, XLSX, PPT,
#                                   PPTX, ODT, ODS, ODP, TXT, HTML, ZIP, GZ
#                                   (свой разбор); PDF/DjVu (внешние утилиты).
#   7. Пакетная обработка         — обход каталогов, безопасное чтение,
#                                   блочное чтение больших файлов.
#
# СТРУКТУРА
#   Этот файл — фасад. Реализация лежит в каталоге textprocessing/,
#   читатели форматов — в textprocessing/readers/.
#
# ЗАВИСИМОСТИ (в .nimble):
#   requires "zippy >= 0.10.0"
#   requires "htmlparser"
#
# СОГЛАШЕНИЯ
#   • Все строки — UTF-8; индексы — байтовые, если не сказано иное.
#   • Функции читателей бросают TextError (подтип IOError);
#     для неподдерживаемого формата — UnsupportedFormatError.
#   • Для массовой обработки используйте tryReadText или loadBook: они не
#     бросают исключений.
#   • Каждая процедура описана в `##`-комментарии; блок «ПРИМЕРЫ» содержит
#     проверяемые строки «выражение → результат» (проверка: tests/run_examples.nim).
#   • Вызовы пишутся в функциональной форме: startsWith(s, "а"), без точки
#     (точка — только для полей); объявления нескольких переменных — блоком.
################################################################

## Фасад: `import TextProcessing` даёт весь публичный API библиотеки.

import std/[critbits, sets, tables]
import textprocessing/[analysis, batch, charsets, cleaning, entities, files, filetype, hashing, ole, reading, runes, search, segmentation, types, typography]
import textprocessing/readers/[common, doc, docx, epub, external, fb2, html, odf, ooxml, ppt, rtf, xls]

export critbits, sets, tables    # типы из сигнатур: CritBitTree, HashSet, CountTable
export types
export runes except composeCyrillic, isContByte, nextRune, peekRune, utf8SeqLen
export typography
export entities except xmlEntityText
export charsets except byteTable, decodeCodepage, looksCp1251Bytes, looksLikeUtf16, normEncodingName
export cleaning
export segmentation except findCut
export analysis except sampleMiddle
export search
export hashing
export files
export ole except OleFile, close, le, oleFind, oleStream, oleSubStream, openOle
export filetype except gzipDeclaredSize, openCheckedZip
export common except ChartBreaks, MaxOfficeTextBytes, XmlPart, attrOf, attrValueOf, baseDir, directChildren, extraParts, findByLocal, firstChild, localName, openZip, relIdOf, relTargets, replaceSymbolBullets, toLetters, toRoman, uniqueLines, xmlEvents, zipEntry, zipFind, zipPaths, zipText
export html
export epub
export docx
export ooxml except isDateFormat, serialDate
export odf
export ppt
export rtf
export doc
export xls
export fb2
export external
export reading
export batch
