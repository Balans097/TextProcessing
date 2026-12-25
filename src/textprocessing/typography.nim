## TextProcessing: Пробелы и типографика.

import unicode
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import runes, types

func trimWhitespaces*(str: string; flag: WsPref = {fRmBorderWs, fSetWs}): string =
  ## Сжимает серии пробельных символов (' ' \t \v \r \n \f) до одного символа.
  ## Остаётся ПОСЛЕДНИЙ символ серии, либо ' ', если задан fSetWs.
  ##   fRmBorderWs — граничные серии удаляются (иначе сжимаются до одного);
  ##   fSetWs      — одиночные \t \n и т.п. тоже заменяются на ' '.
  ##
  ## ПРИМЕРЫ
  ##   trimWhitespaces("  Тише,  \t Танечка,   не плачь!  ") → "Тише, Танечка, не плачь!"
  ##   trimWhitespaces(" a  b ", {}) → " a b "
  ##   trimWhitespaces("a \tb", {fRmBorderWs}) → "a\tb"
  ##   trimWhitespaces("a\n\nb") → "a b"
  ##   trimWhitespaces("   ") → ""
  ##   trimWhitespaces("   ", {}) → " "
  ##   trimWhitespaces("") → ""
  let n = len(str)
  result = newStringOfCap(n)
  var i = 0
  while i < n:
    if str[i] in Whitespace:
      var j = i
      while j < n and str[j] in Whitespace: inc(j)
      let atBorder = i == 0 or j == n
      if not (fRmBorderWs in flag and atBorder):
        add(result, (if fSetWs in flag: ' ' else: str[j - 1]))
      i = j
    else:
      add(result, str[i])
      inc(i)

func manageWs*(str, ss: string; fLeft, fRight: int): string =
  ## Управляет пробелами вокруг каждого вхождения подстроки ss в str.
  ## fLeft / fRight: -1 — удалить пробелы с этой стороны, 0 — не трогать,
  ## 1 — обеспечить ровно один пробел. Трогает только обычный пробел ' '.
  ## В начале строки пробел слева, а в конце — справа не добавляется.
  ## Подряд идущие вхождения ss («...», «««») пробелом не разделяются.
  ##
  ## ПРИМЕРЫ
  ##   manageWs("Тише ,Танечка,не плачь!", ",", -1, 1) → "Тише, Танечка, не плачь!"
  ##   manageWs("абВ гдВ", "В", 1, -1) → "аб Вгд В"
  ##   manageWs("а...б", "...", 1, 1) → "а ... б"
  ##   manageWs("a , b", ",", -1, -1) → "a,b"
  ##   manageWs("a,,b", ",", 1, 1) → "a ,, b"
  ##   manageWs("abc", "", 1, 1) → "abc"
  ##   manageWs("", ",", 1, 1) → ""
  if len(ss) == 0 or len(str) == 0: return str
  let n = len(str)
  result = newStringOfCap(n + 8)
  var i = 0
  while i < n:
    if not isAt(str, ss, i):
      add(result, str[i])
      inc(i)
      continue
    case fLeft
    of -1:
      while len(result) > 0 and result[^1] == ' ': setLen(result, len(result) - 1)
    of 1:
      if len(result) > 0 and result[^1] notin Whitespace and not endsWith(result, ss):
        add(result, ' ')
    else: discard
    add(result, ss)
    inc(i, len(ss))
    if fRight != 0:
      while i < n and str[i] == ' ': inc(i)
      if fRight == 1 and i < n and not isAt(str, ss, i): add(result, ' ')

func isOpeningQuoteBytes(s: string; i: int): bool =
  ## Служебная: в позиции i начинается открывающая кавычка «, „ или “.
  ##
  ## ПРИМЕРЫ
  ##   isOpeningQuoteBytes("«a", 0) → true
  ##   isOpeningQuoteBytes("a„", 1) → true
  ##   isOpeningQuoteBytes("»", 0) → false
  ##   isOpeningQuoteBytes("a", 0) → false
  isAt(s, "«", i) or isAt(s, "„", i) or isAt(s, "“", i)

func isClosingQuoteBytes(s: string; i: int): bool =
  ## Служебная: в позиции i начинается закрывающая кавычка », ”, ’ или “.
  ##
  ## ПРИМЕРЫ
  ##   isClosingQuoteBytes("a»", 1) → true
  ##   isClosingQuoteBytes("”", 0) → true
  ##   isClosingQuoteBytes("«", 0) → false
  isAt(s, "»", i) or isAt(s, "”", i) or isAt(s, "’", i) or isAt(s, "“", i)

func setFrenchQuotes(s: string): string =
  ## Служебная: прямые кавычки " → «ёлочки»; вложенные — „лапки“ (русская
  ## типографика). Открывающая/закрывающая определяется по соседним символам,
  ## при неоднозначности — по глубине вложенности.
  ##
  ## ПРИМЕРЫ
  ##   setFrenchQuotes("Он сказал \"да\".") → "Он сказал «да»."
  ##   setFrenchQuotes("\"вложенные \"кавычки\" тут\"") → "«вложенные „кавычки“ тут»"
  ##   setFrenchQuotes("без кавычек") → "без кавычек"
  ##   setFrenchQuotes("") → ""
  result = newStringOfCap(len(s) + 8)
  var depth = 0
  for i in 0 ..< len(s):
    if s[i] != '"':
      add(result, s[i])
      continue
    let
      prevSep = i == 0 or s[i - 1] in {' ', '(', '[', '{', '\t'} or
                (i >= 2 and isOpeningQuoteBytes(s, i - 2))
      nextSep = i == len(s) - 1 or s[i + 1] in {' ', ')', ']', '}', '.', ',', ';', ':', '!', '?'}
    var opening = depth == 0
    if prevSep and not nextSep: opening = true
    elif nextSep and not prevSep: opening = false
    if not opening and depth == 0:
      add(result, '"')     # непарная кавычка (дюймы: 5" диск) не меняется
      continue
    if opening:
      add(result, (if depth == 0: "«" else: "„"))
      inc(depth)
    else:
      add(result, (if depth <= 1: "»" else: "“"))
      depth = max(0, depth - 1)

func isInUrl(s: string; i: int): bool =
  ## Лежит ли байт i внутри адреса: токен начинается с «www.» или содержит «://».
  var a = i
  while a > 0 and s[a - 1] != ' ': dec(a)
  let token = substr(s, a, i)
  result = find(token, "://") >= 0 or startsWith(token, "www.")

func spacingPass(s: string; flag: FmtPref): string =
  ## Служебная: расстановка пробелов вокруг знаков препинания, скобок и «ёлочек» по
  ## флагам fRemoveWsBefore, fAddWsAfter, fRemoveWsAfter, fSetFrenchQuotes.
  ## Числа 1.5, 1,5, 12:30 и сокращения «т.е.», «Ф.И.О.» не разрываются.
  ##
  ## ПРИМЕРЫ
  ##   spacingPass("а ,б", {fRemoveWsBefore, fAddWsAfter}) → "а, б"
  ##   spacingPass("1.5 и 12:30", {fAddWsAfter}) → "1.5 и 12:30"
  ##   spacingPass("( а )", {fRemoveWsBefore, fRemoveWsAfter}) → "(а)"
  ##   spacingPass("т.е. так", {fAddWsAfter}) → "т.е. так"
  ##   spacingPass("конец.Начало", {fAddWsAfter}) → "конец. Начало"
  let n = len(s)
  result = newStringOfCap(n + 16)
  var i = 0
  while i < n:
    let c = s[i]
    if c == ' ':
      var drop = false
      if fRemoveWsBefore in flag and i + 1 < n and
          (s[i + 1] in SentencePunct + CloseBrackets or isAt(s, "»", i + 1)):
        drop = true
      if fRemoveWsAfter in flag and len(result) > 0 and
          (result[^1] in OpenBrackets or endsWith(result, "«")): drop = true
      if not drop: add(result, ' ')
      inc(i)
      continue
    if fSetFrenchQuotes in flag and isAt(s, "«", i):
      if len(result) > 0 and result[^1] notin {' ', '(', '[', '{'} and
          not endsWith(result, "„") and not endsWith(result, "«"):
        add(result, ' ')
      add(result, "«")
      inc(i, 2)
      continue
    if fSetFrenchQuotes in flag and isAt(s, "»", i):
      add(result, "»")
      inc(i, 2)
      if i < n and isWordRune(peekRune(s, i)): add(result, ' ')
      continue
    add(result, c)
    inc(i)
    if fAddWsAfter in flag and c in SentencePunct and i < n:
      let nx = s[i]
      if nx == ' ' or nx in SentencePunct or nx in CloseBrackets or nx in {'"', '\''} or
          isClosingQuoteBytes(s, i):
        continue
      if c in {'.', ',', ':'} and i >= 2 and s[i - 2] in Digits and nx in Digits:
        continue   # 1.5  1,5  12:30
      if isInUrl(s, i - 1): continue    # «page?query=1» не разрывается
      let nr = peekRune(s, i)
      if c == '.' and isLetterRune(nr):
        if i < 2: continue    # точка в самом начале: «.net»
        # «т.е.», «e.g.», «Ф.И.О.» — без пробела; «конец.Начало», «ул.Ленина» — с пробелом
        let (pr, _) = lastRune(s, i - 2)
        if not (isUpperRune(nr) and isLowerRune(pr)): continue
        add(result, ' ')
      elif isWordRune(nr) or nx in OpenBrackets or isOpeningQuoteBytes(s, i) or nx == '"':
        add(result, ' ')

func prettyString*(str: string; flag: FmtPref = BestFormat): string =
  ## Типографское форматирование ОДНОЙ строки (названия, заголовки, реплики).
  ## Порядок: пробелы → кавычки → пробелы у знаков → тире. Идемпотентна.
  ## Затрагиваются только знаки из SentencePunct/OpenBrackets/CloseBrackets:
  ## дефисы, слэши, % и т.п. остаются («что-то», «1/2»).
  ##
  ## ПРИМЕРЫ
  ##   prettyString(" Тише ,  Танечка  ,\"не\tплачь \"   -  не утонет  в речке мяч ! . .  ") → "Тише, Танечка, «не плачь» – не утонет в речке мяч!.."
  ##   prettyString("конец.Начало и ул.Ленина") → "конец. Начало и ул. Ленина"
  ##   prettyString("1.5 и 12:30, Т.е. всё") → "1.5 и 12:30, Т.е. всё"
  ##   prettyString("- Привет! - сказал он.") → "– Привет! – сказал он."
  ##   prettyString("a - b", {fReplaceHyphensWithDashes2}) → "a — b"
  ##   prettyString("что-то 1/2") → "что-то 1/2"
  ##   prettyString(prettyString("Привет ,мир !Как дела?")) → "Привет, мир! Как дела?"
  ##   prettyString("") → ""
  var s = trimWhitespaces(replace(str, "\u00A0", " "))
  if len(s) == 0: return s
  if fSetFrenchQuotes in flag: s = setFrenchQuotes(s)
  s = spacingPass(s, flag)
  if fReplaceHyphensWithDashes1 in flag or fReplaceHyphensWithDashes2 in flag:
    let dash = if fReplaceHyphensWithDashes2 in flag: "—" else: "–"
    s = replace(replace(s, " -- ", " " & dash & " "), " - ", " " & dash & " ")
    if startsWith(s, "- "): s = dash & s[1 .. ^1]     # начало реплики диалога
  result = s
