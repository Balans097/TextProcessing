# TextProcessing: full API description

Compiled from the source code of version 1.5.1. Examples for every procedure are in the `##` comments of the sources.

## Sections

- Types, constants and exceptions (`types`)
- Reading documents (`reading`)
- Batch processing (`batch`)
- Format detection (`filetype`)
- Characters and normalization (`runes`)
- Whitespace and typography (`typography`)
- HTML/XML entities (`entities`)
- Encodings (`charsets`)
- Text cleaning (`cleaning`)
- Words, sentences, paragraphs, chunks (`segmentation`)
- Statistics, language, frequencies (`analysis`)
- Queries, highlighting, snippets (`search`)
- Fingerprints and duplicates (`hashing`)
- Files (`files`)
- HTML (`html`)
- EPUB (`epub`)
- FB2 (`fb2`)
- DOCX (`docx`)
- DOC (`doc`)
- ODT, ODS, ODP (`odf`)
- XLSX, PPTX (`ooxml`)
- XLS (`xls`)
- PPT (`ppt`)
- RTF (`rtf`)
- PDF and DjVu (`external`)

## Types, constants and exceptions

Module `textprocessing/types`.

### `TextError`

```nim
TextError = object of IOError
```

Error while reading/parsing a text document.

### `UnsupportedFormatError`

```nim
UnsupportedFormatError = object of TextError
```

The format is recognized, but text extraction is not available for it.

### `CoreDocs`

```nim
CoreDocs: seq[string] = ["pdf", "djv", "djvu", "fb2"]
```

The main book storage formats.

### `ExtendedDocs`

```nim
ExtendedDocs: seq[string] = ["pdf", "djv", "djvu", "fb2", "odt", "docx", "doc",
                             "epub", "xlsx", "xlsm", "xls", "ods", "pptx",
                             "pptm", "ppsx", "ppt", "odp"]
```

CoreDocs plus office and container formats.

### `BookExts`

```nim
BookExts: seq[string] = ["pdf", "djv", "djvu", "fb2", "odt", "docx", "doc",
                         "epub", "xlsx", "xlsm", "xls", "ods", "pptx", "pptm",
                         "ppsx", "ppt", "odp", "txt", "zip", "gz", "html",
                         "htm", "rtf"]
```

Extensions that are reasonable to try when traversing a book library.

### `SentencePunct`

```nim
SentencePunct = {'.', ',', ';', ':', '?', '!'}
```

Punctuation marks that take no space before them and take a space after them.

### `OpenBrackets`

```nim
OpenBrackets = {'(', '[', '{'}
```

### `CloseBrackets`

```nim
CloseBrackets = {')', ']', '}'}
```

### `CellMark`

```nim
CellMark = '\x1F'
```

Table cell separator used inside the readers; normalizeParagraphs turns each such character into exactly one TAB, so empty cells are not lost.

### `MaxXapianTermBytes`

```nim
MaxXapianTermBytes = 240
```

Safe length of a Xapian term (the library's hard limit is 245 bytes).

### `WsFlags`

```nim
WsFlags = enum
  fRmBorderWs,              ## remove border whitespace (otherwise squeeze it to one)
  fSetWs                     ## replace any whitespace characters with ' '
```

Flags for trimWhitespaces.

### `WsPref`

```nim
WsPref = set[WsFlags]
```

### `StrProcFlags`

```nim
StrProcFlags = enum
  fRemoveWsBefore,          ## no space before . , ; : ? ! ) ] } »
  fAddWsAfter,              ## a space after . , ; : ? !  (except in 1.5, т.е., ...)
  fRemoveWsAfter,           ## no space after ( [ { «
  fSetFrenchQuotes,         ## " → «guillemets» (nested ones — „low-high quotes“), spaces around them
  fReplaceHyphensWithDashes1, ## « - » → « – » (en dash U+2013)
  fReplaceHyphensWithDashes2 ## « - » → « — » (em dash U+2014); takes priority over Dashes1
```

Flags for prettyString; each one enables exactly one rule.

### `FmtPref`

```nim
FmtPref = set[StrProcFlags]
```

### `CleanFlags`

```nim
CleanFlags = enum
  cfDehyphenate,            ## rejoin words hyphenated across a line break
  cfUnwrap,                 ## join hard-wrapped lines within a paragraph
  cfCollapse                 ## squeeze runs of spaces and empty lines
```

Flags for cleanText (junk is always removed; the flags are additional rules).

### `CleanPref`

```nim
CleanPref = set[CleanFlags]
```

### `TextStats`

```nim
TextStats = object
  bytes*, runes*, letters*, digits*, spaces*, punct*, upper*: int
  cyrillic*, latin*, lines*, words*: int
  replacement*, control*, invalid*: int ## U+FFFD, control characters, broken UTF-8
```

The result of textStats: a single pass over the text.

### `BookMeta`

```nim
BookMeta = object
  title*, lang*, date*, series*, annotation*: string
  authors*, genres*: seq[string]
```

Bibliographic data of a book.

### `WordFreq`

```nim
WordFreq = CountTable[string]
```

### `BookInfo`

```nim
BookInfo = object
  path*, fileType*, lang*, text*: string
  meta*: BookMeta
  stats*: TextStats
  contentHash*, simHash*: uint64
```

The result of loadBook: everything an indexer needs to know about one book.

### `BestFormat`

```nim
BestFormat: FmtPref = {fRemoveWsBefore, fAddWsAfter, fRemoveWsAfter,
                       fSetFrenchQuotes, fReplaceHyphensWithDashes1}
```

Profile for Russian-language texts. For fiction, replace Dashes1 with Dashes2.

### `BestClean`

```nim
BestClean: CleanPref = {cfDehyphenate, cfCollapse}
```

### `DocExtra`

```nim
DocExtra = enum
  exHeaders,                ## headers and footers: DOC, DOCX, ODT, RTF
  exComments,               ## comments: DOC, DOCX, ODT, RTF, XLSX, PPTX
  exCharts                   ## chart labels and values: DOCX, ODT, XLSX, PPTX
```

### `DocExtras`

```nim
DocExtras = set[DocExtra]
```

What to read besides the main text. Nothing by default: headers and footers repeat on every page and clutter the index.


## Reading documents

Module `textprocessing/reading`.

### `readTextFromBytes`

```nim
proc readTextFromBytes(data: string; clean: CleanPref = {}; depth: int = 0): string
```

Text from content held in memory: FB2, RTF, HTML/XML, plain text in any encoding, GZIP (recursively, no deeper than 3 levels; unpacking to more than MaxUnpackedBytes is rejected). For binary data — UnsupportedFormatError. clean is applied to plain text (see cleanText).

### `readText`

```nim
proc readText(FN: string; clean: CleanPref = {}; extras: DocExtras = {}): string
```

extras — additional parts (DocExtras), not read by default. Universal text reading from a file. The format is determined by CONTENT, not by extension: fb2, epub, doc, docx, rtf, xls, xlsx, ppt, pptx, odt, ods, odp, html/xml, txt (any encoding, including UTF-16), gzip, zip (including fb2.zip), pdf (pdftotext), djvu (djvutxt). clean — cleanText rules for plain text (for example {cfUnwrap}). Raises TextError; UnsupportedFormatError — for encrypted files, binary data and when an external utility is missing.

### `readBookMeta`

```nim
proc readBookMeta(FN: string): BookMeta
```

Book metadata: for FB2 and FB2.ZIP — from <description>, for EPUB — from the OPF; for other formats — only the title taken from the file name (titleFromFileName). An empty title is always replaced with the file name; read errors are not raised.

### `getCpFromFb2Header`

```nim
proc getCpFromFb2Header(FN: string): string
```

The encoding from the file's XML declaration (FB2 and any XML) in lower case; "utf-8" if there is no declaration. Raises IOError if the file could not be opened.

### `convertToUtf8`

```nim
proc convertToUtf8(FN: string; CP: string = "windows-1251")
```

Converts the file FN from CP to UTF-8 in place (atomically, without BOM). CP = "" or "auto" — the encoding is detected automatically. For XML, replaces encoding="…" in the declaration with "UTF-8". If the file is already UTF-8 (or CP is UTF-8), it is not changed. Raises IOError.

### `extractText`

```nim
proc extractText(node: XmlNode; RES: var string)
```

Appends to RES all the text of the XML node and its descendants; a space is inserted between text nodes (innerText from xmltree would glue «Слово»+«другое» together).

### `tryReadText`

```nim
proc tryReadText(FN: string; text: var string; err: var string;
                 maxBytes: int = 0; clean: CleanPref = {};
                 maxFileBytes: int64 = 0; extras: DocExtras = {}): bool
```

extras — additional parts (DocExtras), not read by default. Safe reading for bulk loops: raises no exceptions. true — text is filled (when maxBytes > 0, truncated on a character boundary); false — err contains the reason, text is empty. maxFileBytes > 0 rejects files larger than this size before reading (protects memory from giant files and archives).

### `loadBook`

```nim
proc loadBook(FN: string; info: var BookInfo; err: var string;
              maxBytes: int = 0; maxFileBytes: int64 = 0;
              clean: CleanPref = BestClean; extras: DocExtras = {}): bool
```

extras — additional parts (DocExtras), not read by default. End-to-end preparation of one book for an indexer; raises no exceptions. Reads the text (readText + cleanText according to clean), discards empty and "unreadable" books (mojibake, OCR junk — a fragment from the middle is checked), collects metadata, language (from metadata or detectLanguage), statistics and two fingerprints (contentHash — exact duplicate, simHash64 — near-duplicate). true — info is filled; false — err contains the reason, info.path and info.fileType are still set. A typical loop over 600 thousand books: var info: BookInfo; var err: string for f in walkBookFiles(root): if loadBook(f, info, err, maxFileBytes = 500_000_000): index(info) else: log(f, err)


## Batch processing

Module `textprocessing/batch`.

### `walkBookFiles`

```nim
iterator walkBookFiles(root: string; exts: seq[string] = BookExts;
                       followSymlinks: bool = false): string
```

Lazily traverses a directory (even one with a million files) and yields the paths of files with extensions from exts (BookExts by default). ".fb2.zip" counts as "zip". Symbolic links are not followed by default (no cycles).

### `fileBlocks`

```nim
iterator fileBlocks(FN: string; blockBytes: int = 1 shl 22): string
```

Reads a huge text file (UTF-8) in blocks of about blockBytes bytes (no less than 1024), splitting on a paragraph/sentence/word boundary and never in the middle of a UTF-8 character. Memory: O(blockBytes), regardless of file size. Concatenating the blocks yields the original file without loss. Convert a non-UTF-8 file beforehand (convertToUtf8).


## Format detection

Module `textprocessing/filetype`.

### `sniffTextKind`

```nim
func sniffTextKind(head: string): string
```

Type based on the beginning of the data: "fb2" "html" "xml" "txt"; "unknown" — if there are NUL bytes (binary data). UTF-16 (with or without BOM) — "txt".

### `getFileType`

```nim
proc getFileType(FN: string): string
```

Determines the file type BY CONTENT (the extension is ignored). Result: "pdf" "djvu" "doc" "docx" "odt" "xls" "xlsx" "ods" "ppt" "pptx" "odp" "epub" "zip" "gzip" "rtf" "fb2" "html" "xml" "txt" "unknown". ZIP containers are identified more precisely by the names of the files inside; "txt" — text without NUL bytes (or UTF-16); "unknown" — binary data, an empty or unreadable file.

### `MaxUnpackedBytes`

```nim
MaxUnpackedBytes = 1073741824
```

Size limit for unpacked gzip (1 GiB): protection against "bombs" in bulk processing.


## Characters and normalization

Module `textprocessing/runes`.

### `putRune`

```nim
func putRune(s: var string; c: int)
```

Appends code point c to s in UTF-8 (faster than toUTF8: no string allocation). Invalid values (negative, > 0x10FFFF, surrogates D800–DFFF) are written as U+FFFD, so the result is always valid UTF-8.

### `isAt`

```nim
func isAt(s, sub: string; i: int): bool
```

true if the substring sub occurs in s exactly at (byte) position i.

### `completeUtf8Prefix`

```nim
func completeUtf8Prefix(s: string; n: int): int
```

The largest k ≤ n at which s 0 ..< k does not break off in the middle of a UTF-8 character. Bytes s n .. are not taken into account (in a read buffer there may be not-yet-read data beyond n) — needed for block reading of files.

### `isLetterRune`

```nim
func isLetterRune(r: Rune): bool
```

A letter of any alphabet (ASCII and Cyrillic are checked without consulting the Unicode tables).

### `isDigitRune`

```nim
func isDigitRune(r: Rune): bool
```

An ASCII digit 0–9. Digits of other scripts (Arabic-Indic etc.) — false.

### `isWordRune`

```nim
func isWordRune(r: Rune): bool
```

A character that words consist of: a letter or an ASCII digit.

### `isUpperRune`

```nim
func isUpperRune(r: Rune): bool
```

An uppercase letter (ASCII and Cyrillic take a fast path, the rest go through unicode.isUpper).

### `isLowerRune`

```nim
func isLowerRune(r: Rune): bool
```

A lowercase letter (ASCII and Cyrillic take a fast path, the rest go through unicode.isLower).

### `isIgnorableRune`

```nim
func isIgnorableRune(c: int): bool
```

Invisible characters that carry no meaning for search: soft hyphen, zero-width characters, BOM, direction controls, stress marks (U+0300–036F). Takes a CODE POINT (int), not a Rune.

### `isPunctRune`

```nim
func isPunctRune(r: Rune): bool
```

A punctuation mark: ASCII punctuation and symbols (PunctuationChars), « » ¡ ¿ § ¶ ·, the "General Punctuation" block (dashes, quotes „“”‘’, ellipsis …) and CJK punctuation.

### `isSpaceRune`

```nim
func isSpaceRune(r: Rune): bool
```

A Unicode whitespace character (including the non-breaking space U+00A0).

### `isTextSymbol`

```nim
func isTextSymbol(tt: string): bool
```

true if the first character of tt is "textual": neither whitespace nor a punctuation mark.

### `isPunctMark`

```nim
func isPunctMark(tt: string; punct: set[char] = PunctuationChars): bool
```

true if the first character of tt is a punctuation mark. For an ASCII character the punct set is used (it can be narrowed), for the rest — isPunctRune (dashes, «guillemets», „low-high quotes“, ellipsis).

### `foldRune`

```nim
func foldRune(r: Rune; foldYo: bool = true): Rune
```

Lower case of a rune; with foldYo — «ё» → «е» (the generally accepted folding for search).

### `normalizeForSearch`

```nim
func normalizeForSearch(text: string; foldYo: bool = true): string
```

Canonical form for comparison, counting and indexing: lower case, «ё»→«е» (if foldYo), no invisible characters or stress marks, any Unicode spaces and broken bytes → ' ', typographic apostrophes ’ ‘ → ', non-breaking hyphen → '-'.

### `truncateUtf8`

```nim
func truncateUtf8(text: string; maxBytes: int): string
```

The first no more than maxBytes bytes of text without cutting a UTF-8 character. maxBytes < 0 — no limit.

### `alignToRuneStart`

```nim
func alignToRuneStart(text: string; i: int): int
```

The nearest UTF-8 character boundary to the left (≤ i); i outside the string is clamped to 0 .. len(text).

### `truncateRunes`

```nim
func truncateRunes(text: string; maxRunes: int): string
```

The first maxRunes characters (runes) of text; each character takes 1 to 4 bytes.

### `ellipsize`

```nim
func ellipsize(text: string; maxRunes: int; mark: string = "…"): string
```

text if it has no more than maxRunes characters, otherwise the first maxRunes characters + mark.


## Whitespace and typography

Module `textprocessing/typography`.

### `trimWhitespaces`

```nim
func trimWhitespaces(str: string; flag: WsPref = {fRmBorderWs, fSetWs}): string
```

Squeezes runs of whitespace characters (' ' t v r n f) to a single character. The LAST character of the run remains, or ' ' if fSetWs is set. fRmBorderWs — border runs are removed (otherwise squeezed to one); fSetWs — single t n and the like are also replaced with ' '.

### `manageWs`

```nim
func manageWs(str, ss: string; fLeft, fRight: int): string
```

Controls the spaces around each occurrence of the substring ss in str. fLeft / fRight: -1 — remove spaces on that side, 0 — leave untouched, 1 — ensure exactly one space. Touches only the ordinary space ' '. No space is added on the left at the start of the string or on the right at its end. Consecutive occurrences of ss («...», «««») are not separated by a space.

### `prettyString`

```nim
func prettyString(str: string; flag: FmtPref = BestFormat): string
```

Typographic formatting of ONE line (titles, headings, lines of dialogue). Order: spaces → quotes → spaces around punctuation → dashes. Idempotent. Only the characters from SentencePunct/OpenBrackets/CloseBrackets are affected: hyphens, slashes, % and the like stay as they are («что-то», «1/2»).


## HTML/XML entities

Module `textprocessing/entities`.

### `escapeHtml`

```nim
func escapeHtml(text: string): string
```

Escapes & < > " for inserting text into HTML/XML.

### `unescapeHtml`

```nim
func unescapeHtml(text: string): string
```

Decodes HTML entities: named (&amp; &lt; &gt; &quot; &apos; &nbsp; &mdash; &ndash; &hellip; &laquo; &raquo; etc.; &nbsp; → ordinary space) and numeric (&#1078; &#x436;). Unknown, unterminated and invalid ones (&#0;, surrogates, U+10FFFF) are left as is.


## Encodings

Module `textprocessing/charsets`.

### `cp1251ToUtf8`

```nim
func cp1251ToUtf8(raw: string): string
```

windows-1251 → UTF-8 without iconv. Byte 0x98 (undefined in cp1251) → space.

### `cp866ToUtf8`

```nim
func cp866ToUtf8(raw: string): string
```

CP866 (DOS) → UTF-8. Pseudographic characters are replaced with a space.

### `koi8rToUtf8`

```nim
func koi8rToUtf8(raw: string): string
```

KOI8-R → UTF-8. Pseudographic characters are replaced with a space.

### `utf16ToUtf8`

```nim
func utf16ToUtf8(raw: string; bigEndian: bool): string
```

UTF-16 (without BOM; the BOM U+FEFF itself is discarded) → UTF-8, including surrogate pairs. A lone surrogate → U+FFFD; an unpaired last byte is discarded.

### `isValidUtf8`

```nim
func isValidUtf8(s: string): bool
```

true if the whole string is valid UTF-8 (an empty one too).

### `utf8Plausible`

```nim
func utf8Plausible(s: string): bool
```

The data is UTF-8 with an acceptable number of defects: a tail cut off in the middle of a character (with ≥ 4 normal non-ASCII characters) or isolated broken bytes (≤ 1 + 2% with ≥ 20 non-ASCII characters) must not turn the whole text into mojibake during encoding auto-detection. A short text with a broken byte in the middle is NOT UTF-8 (most likely a single-byte encoding).

### `sanitizeUtf8`

```nim
func sanitizeUtf8(s: string; replacement: string = "�"): string
```

Replaces each byte of a broken UTF-8 sequence with replacement (U+FFFD by default). A valid string is returned without copying.

### `detectCyrillicEncoding`

```nim
func detectCyrillicEncoding(raw: string; sampleBytes: int = 32768): string
```

Chooses among "cp1251", "koi8r", "cp866" the most plausible encoding of 8-bit Russian text based on the frequency of lowercase letters (cyrillicScore). The beginning and the middle of the data are analyzed (sampleBytes each). For empty/ASCII text — "cp1251".

### `decodeFrom`

```nim
proc decodeFrom(raw, enc: string): string
```

Decodes raw from the encoding enc (name in any case, "-" and "_" do not matter). utf-8, windows-1251, koi8-r, cp866, utf-16 (LE/BE) — built-in implementations, the rest — via iconv (std/encodings). Raises TextError if the encoding is unknown or the data cannot be converted.

### `decodeToUtf8`

```nim
proc decodeToUtf8(raw: string; enc: string = ""): string
```

Brings the content to UTF-8 in this order: UTF-16/UTF-8 BOM → UTF-16 without BOM → valid (or nearly valid, utf8Plausible) UTF-8 → encoding enc, if specified → cp1252 (Latin text) or auto-detection of cp1251/koi8-r/cp866. Valid UTF-8 is returned as is, even if enc claims otherwise: headers often lie. Binary data (NUL bytes) is not handled — the caller checks for it.

### `xmlDeclaredEncoding`

```nim
func xmlDeclaredEncoding(head: string): string
```

The encoding from the XML declaration at the beginning of the data (in lower case); "utf-8" if there is no declaration or encoding attribute. Looks only at the first 512 bytes.

### `forceXmlUtf8Decl`

```nim
func forceXmlUtf8Decl(s: string): string
```

Replaces the value of encoding="…" in the XML declaration with "UTF-8" (needed after converting the text). Without a declaration or without encoding, the string is not changed.

### `decodeXmlBytes`

```nim
proc decodeXmlBytes(data: string): string
```

Brings XML (FB2, XHTML…) to UTF-8 based on the BOM, the XML declaration or the content; in the result the declaration is replaced with encoding="UTF-8".

### `looksMojibake`

```nim
func looksMojibake(text: string): bool
```

Mojibake heuristic: UTF-8 read as Latin-1 («Ð¿Ñ€…»), or cp1251 read as Latin-1 («Ïðèâåò»). Analyzes up to 20,000 letters.


## Text cleaning

Module `textprocessing/cleaning`.

### `collapseBlankLines`

```nim
func collapseBlankLines(text: string): string
```

Runs of ' ' and 't' → one space; spaces at line edges are removed; three or more consecutive line breaks → two (one empty line); the edges of the text are trimmed.

### `dehyphenate`

```nim
func dehyphenate(text: string): string
```

Rejoins words hyphenated at the end of a line: "пере-nнос" → "перенос". Joining happens only if there is a letter before the hyphen and the next line begins with a lowercase letter (otherwise the hyphen is legitimate: «Из-nНик», «5-nй»). Limitation: a genuine hyphenated word at a line boundary («кафе-nбар») will be joined too.

### `looksHardWrapped`

```nim
func looksHardWrapped(text: string): bool
```

true if the text is typeset "in a column" (.txt books wrapped at about column 60–80): at least 20 lines of length ≥ 20 bytes, a maximum length of 45–140 bytes, and at least 15% of the lines nearly equal to the maximum. Analyzes the first 200,000 bytes.

### `unwrapParagraphs`

```nim
func unwrapParagraphs(text: string): string
```

Joins the lines within a paragraph with a space; an empty line remains a paragraph boundary. A line starting with a dash (dialogue) always begins a new paragraph.

### `normalizeParagraphs`

```nim
func normalizeParagraphs(raw: string): string
```

Normalization of the readers' output. A run of whitespace characters: containing 'n' → "nn" (paragraph boundary); without 'n' but containing 't' → one 't' (table cell separator); otherwise → one ' '. The edges of the text are trimmed.

### `cleanText`

```nim
func cleanText(text: string; flag: CleanPref = BestClean): string
```

Brings the "raw" text of a book to a form suitable for indexing. ALWAYS: broken UTF-8 → U+FFFD; NUL and control characters are removed; rn and r → n; f → empty line; NBSP and Unicode spaces → ' '; invisible characters and stress marks over Cyrillic are removed; decomposed й, ё, ў are recomposed; NEL/U+2028/U+2029 → n. By flags: cfDehyphenate, cfUnwrap (only for texts typeset "in a column"), cfCollapse. A string without NUL is safe for the Xapian cstring API.


## Words, sentences, paragraphs, chunks

Module `textprocessing/segmentation`.

### `countWords`

```nim
func countWords(text: string): int
```

Number of words = number of runs of non-whitespace characters (ASCII spaces). Faster than tokenize and independent of Unicode: «слово,другое» is one word. For "real" words (letters and digits) use countTokens.

### `wordSpans`

```nim
iterator wordSpans(text: string; keepConnectors: bool = true): tuple[a, b: int]
```

Lazily yields the byte boundaries [a, b) of words (letters and digits of any alphabets). Hyphens, apostrophes and invisible characters/stress marks are allowed inside a word («что-то», «don't», «уда́рение») if keepConnectors = true; at the edges of a word they are not part of it. Broken UTF-8 bytes separate words. Allocates nothing in memory — the basis of all the counts below.

### `words`

```nim
iterator words(text: string; lower: bool = false): string
```

The words of the text one at a time; with lower — in the canonical form of normalizeForSearch (lower case, ё→е, no stress marks).

### `tokenize`

```nim
func tokenize(text: string; lower: bool = true; minLen: int = 1;
              maxBytes: int = MaxXapianTermBytes): seq[string]
```

A list of words. Words shorter than minLen RUNES and longer than maxBytes BYTES are discarded (the latter protects Xapian from terms longer than 245 bytes). maxBytes ≤ 0 — no limit.

### `countTokens`

```nim
func countTokens(text: string): int
```

The number of words in the sense of wordSpans (without memory allocation).

### `sentenceSpans`

```nim
iterator sentenceSpans(text: string): tuple[a, b: int]
```

Lazily yields sentence boundaries [a, b) without surrounding spaces. Terminators (. ! ? …) and closing quotes remain in the sentence. Does not split: «т.е.», «ул. Ленина», «А. С. Пушкин», «3.14», «Что? — спросил он». Hard boundaries: an empty line and a line starting with a dash (dialogue).

### `splitIntoSentences`

```nim
func splitIntoSentences(text: string): seq[string]
```

The sentences of the text (terminators are kept: lossless splitting).

### `countSentences`

```nim
func countSentences(text: string): int
```

The number of sentences (without memory allocation).

### `paragraphSpans`

```nim
iterator paragraphSpans(text: string): tuple[a, b: int]
```

Paragraphs are fragments separated by one or more empty lines (a line consisting only of spaces is also empty). Yields byte boundaries [a, b) without surrounding spaces.

### `splitIntoParagraphs`

```nim
func splitIntoParagraphs(text: string): seq[string]
```

The paragraphs of the text (see paragraphSpans).

### `chunkSpans`

```nim
iterator chunkSpans(text: string; maxBytes: int; overlap: int = 0): tuple[
    a, b: int]
```

Cuts the text into pieces of no more than maxBytes bytes along natural boundaries (paragraph → sentence → word → UTF-8 boundary); a word is not cut as long as the piece contains at least one space. overlap — how many bytes of the end of the previous piece to repeat at the start of the next (context for search/analysis); the repetition starts with a whole word. maxBytes < 4 is treated as 4 (the longest UTF-8 character): this way the loop always moves forward. Empty text — no pieces.

### `splitIntoChunks`

```nim
func splitIntoChunks(text: string; maxBytes: int; overlap: int = 0): seq[string]
```

Chunks of text (see chunkSpans). Typically: maxBytes = 64 KB for an indexer.


## Statistics, language, frequencies

Module `textprocessing/analysis`.

### `textStats`

```nim
func textStats(text: string): TextStats
```

A single pass: sizes, character classes, lines, words, junk. The basis for filtering out bad books (OCR noise, wrong encoding). The lines field = number of 'n' + 1 (empty text — 0). A broken UTF-8 byte is counted in invalid and is not included in runes.

### `garbageRatio`

```nim
func garbageRatio(st: TextStats): float
```

The share of "junk" (broken bytes, U+FFFD, control characters) among the characters, 0..1.

### `looksLikeText`

```nim
func looksLikeText(text: string; maxGarbage: float = 0.02;
                   minLetterRatio: float = 0.3): bool
```

A quick "is this human-readable text" check: little junk (≤ maxGarbage), enough letters (≥ minLetterRatio of all characters), no mojibake. Check it on a fragment (for example, from the middle of a book).

### `RuStopWords`

```nim
RuStopWords: HashSet[string] = (data: [(-1945249278879075331, "хорошо"),
                                       (5870093523731409153, "где"),
                                       (-9028909717439033346, "лучше"),
                                       (7957178413641941251, "потом"),
                                       (0, ""),
                                       (-6911373874175604987, "кто"),
                                       (0, ""), (0, ""),
                                       (-2569459892996990712, "если"),
                                       (5747119601756115976, "этом"),
                                       (-5343112502018259958, "на"),
                                       (-7937407169625016821, "а"),
                                       (-2945544059427960310, "у"),
                                       (811118300597091339, "без"), (0, ""),
                                       (0, ""), (437539907414907408, "еще"),
                                       (0, ""), (0, ""),
                                       (-6331580281763602157, "ни"), (0, ""),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (0, ""), (0, ""), (0, ""),
                                       (6488068472005052956, "его"),
                                       (4403193972222143517, "для"),
                                       (-9066015712046793698, "теперь"),
                                       (256926983950559519, "в"),
                                       (2385983629639495712, "они"),
                                       (-7092650809784206308, "ж"),
                                       (2923785186042761761, "мой"),
                                       (8699109514007873570, "них"),
                                       (-4308675334447919324, "так"),
                                       (2137416747314329380, "ним"),
                                       (872273518960279329, "том"),
                                       (-8878795959178810337, "нельзя"),
                                       (8841903128294404386, "им"),
                                       (-3395009158155878113, "всегда"),
                                       (0, ""),
                                       (6672046902451447339, "эти"),
                                       (-1373012380785998292, "уж"),
                                       (-7937571073046351827, "будто"),
                                       (-5770769241351580371, "какой"),
                                       (2804957070591518254, "сейчас"),
                                       (-9219285268862340563, "чуть"),
                                       (0, ""), (0, ""), (0, ""),
                                       (6864772974206511668, "про"),
                                       (-442641213863166667, "вот"),
                                       (0, ""),
                                       (1158877319437348407, "себе"),
                                       (3594798849755041335, "того"),
                                       (0, ""), (0, ""), (0, ""),
                                       (-751120217749504196, "хоть"),
                                       (7893251929533516605, "ну"), (0, ""),
                                       (0, ""), (451604214582217024, "по"),
                                       (8842586773184820033, "тоже"),
                                       (0, ""), (0, ""),
                                       (-6885180595976032444, "совсем"),
                                       (0, ""), (0, ""),
                                       (8503302026082696775, "ее"),
                                       (-7225313396246588857, "был"),
                                       (-5841203996794096568, "этого"),
                                       (5169635868186893897, "этой"),
                                       (-1435816406235662005, "какая"),
                                       (7672470533660720202, "перед"),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (1847111874037824849, "со"),
                                       (8195235036682942034, "или"),
                                       (821966260980791634, "мы"),
                                       (1558694433356691796, "с"),
                                       (-5676476349760564142, "чтобы"),
                                       (-3664831171834909354, "опять"),
                                       (-515165100087123371, "всех"),
                                       (307010436740389201, "можно"),
                                       (0, ""),
                                       (-8455996328804077222, "быть"),
                                       (0, ""), (0, ""), (0, ""),
                                       (-2435552962242330274, "но"),
                                       (72573543814777439, "даже"),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (3088828159829739364, "ней"),
                                       (0, ""),
                                       (1007444796213240166, "зачем"),
                                       (0, ""),
                                       (-9018340295289530776, "тот"),
                                       (-8779359405518231447, "надо"),
                                       (1875864926723729768, "всего"),
                                       (0, ""), (0, ""),
                                       (8970361578371745389, "за"),
                                       (7303645428824797806, "ему"),
                                       (3514254950357079919, "потому"), (
    -2652267856478359184, "впрочем"), (0, ""),
                                       (-2022261417371648142, "было"),
                                       (5888673586518293619, "ли"), (0, ""),
                                       (5208952399182949749, "под"),
                                       (8542204073273935478, "сам"),
                                       (-6569714820378356617, "то"), (0, ""),
                                       (3617924338617130361, "себя"),
                                       (8161623197277357434, "же"),
                                       (-7864277222596676742, "ведь"),
                                       (-633874546569740166, "нас"),
                                       (0, ""), (-8678571715048308098, "ей"),
                                       (735047583038382206, "есть"),
                                       (6589823861473382783, "нее"),
                                       (-7152297448852094592, "куда"),
                                       (-8308105530792772222, "я"),
                                       (7033505256567634560, "через"),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (0, ""), (0, ""), (0, ""), (
    -2877691691563774325, "конечно"), (0, ""),
                                       (-5349427181049652851, "больше"),
                                       (-8436470536447033714, "такой"),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (4031066915333851287, "тем"),
                                       (0, ""),
                                       (2812091813581668505, "моя"),
                                       (-6541930998039072614, "чего"),
                                       (-2326251835351955557, "раз"),
                                       (0, ""), (2893584436650904733,
    "никогда"), (-3786281765528338530, "что"),
                                       (-3844714562480868706, "эту"),
                                       (2129705524248034976, "она"),
                                       (2012190347040969121, "к"),
                                       (8492191906990725281, "может"),
                                       (437931943123597731, "бы"),
                                       (-7168451125007926621, "когда"),
                                       (-5547261072114006363, "нет"),
                                       (-6662573010703116893, "свою"),
                                       (-2472637487437553241, "были"),
                                       (-992655037168797528, "он"),
                                       (2712483228512082601, "иногда"),
                                       (1999657447067501482, "о"),
                                       (-7111153398766524501, "во"),
                                       (-3127344096962494806, "два"), (
    8560694776341641389, "наконец"),
                                       (9014667994215435179, "после"),
                                       (-8531485703620180049, "из"),
                                       (-3604492468051652432, "как"),
                                       (6065621649437805489, "их"),
                                       (-4890379707450718800, "три"),
                                       (8883007168504565163, "всю"),
                                       (-8081412078980827980, "вам"),
                                       (-4889852775174138187, "уже"),
                                       (-8521650670659265354, "ничего"),
                                       (-4772755337066132553, "почти"),
                                       (4898141738929630136, "тут"),
                                       (4850528497850669492, "об"),
                                       (2334515824396510393, "более"),
                                       (7398832234261386171, "разве"),
                                       (875579028502215356, "вдруг"),
                                       (0, ""),
                                       (-5964001729658581826, "тебя"),
                                       (0, ""),
                                       (2694282152769452480, "тогда"),
                                       (0, ""),
                                       (6603774876609064898, "будет"),
                                       (0, ""), (0, ""), (0, ""),
                                       (-4241814024729697082, "чтоб"),
                                       (-2382723823344618809, "до"),
                                       (-2532551750301893176, "да"),
                                       (-7982979926057227575, "чем"),
                                       (6610612642353852615, "над"),
                                       (0, ""), (0, ""),
                                       (5025274468106201805, "ты"), (0, ""),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (0, ""),
                                       (-5765873203073152556, "нибудь"),
                                       (0, ""), (0, ""), (0, ""),
                                       (-4495104078901302568, "была"),
                                       (0, ""),
                                       (4559331127575672282, "только"),
                                       (8376278671331047386, "мне"),
                                       (800427812277160156, "между"),
                                       (7205757766918552541, "от"), (0, ""),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (-3590577472410612253, "вы"),
                                       (7613258207814523108, "этот"),
                                       (0, ""),
                                       (-1686978586901887514, "много"),
                                       (365566245769785831, "другой"),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (8760702521378512108, "все"),
                                       (-7700949044934296340, "один"),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (-5480018263803291150, "него"),
                                       (-6812818625445934349, "не"), (0, ""),
                                       (0, ""),
                                       (4926811517778251510, "вас"),
                                       (4784559936653214199, "там"),
                                       (7150142714131398648, "и"), (0, ""),
                                       (0, ""), (0, ""), (0, ""),
                                       (-8166195524388404227, "при"),
                                       (8300757542884741374, "меня"),
                                       (-5432801239925717249, "здесь")],
                                counter: 151)
```

### `EnStopWords`

```nim
EnStopWords: HashSet[string] = (data: [(-491557596864802435, "into"),
                                       (3043494581802008320, "is"), (0, ""),
                                       (1721948421937860227, "over"),
                                       (-2316120311002637437, "so"), (0, ""),
                                       (0, ""), (0, ""), (0, ""),
                                       (2333338297035482505, "one"),
                                       (-3190581501720739574, "they"),
                                       (-7097258458644303095, "will"), (0, ""),
                                       (6929542774839622797, "and"),
                                       (-3075234612834068466, "from"),
                                       (-8049552882523984625, "by"),
                                       (-8599311601565481072, "her"),
                                       (6210557612988583312, "no"),
                                       (-5824528248934402928, "that"),
                                       (4782600160200403345, "their"),
                                       (-8830352218323684464, "them"),
                                       (3681902991480312597, "be"),
                                       (1293913024355536790, "she"), (0, ""),
                                       (0, ""), (3182763688416902937, "with"),
                                       (3776718968847965850, "have"), (0, ""),
                                       (-6684565683675891172, "after"),
                                       (-6497591634051095267, "an"),
                                       (-8187130235926754404, "on"),
                                       (-335247128511887713, "who"),
                                       (-2613417747791147872, "more"),
                                       (4693675694147993889, "some"),
                                       (2305834452142496668, "you"),
                                       (8045710919545175971, "but"),
                                       (1553011270384213540, "has"),
                                       (-3861314181658709595, "than"), (0, ""),
                                       (-6805829943749871193, "out"),
                                       (7500349390622997928, "not"),
                                       (643434410652624423, "such"), (0, ""),
                                       (0, ""), (0, ""), (0, ""),
                                       (3313344794370536238, "been"),
                                       (-7635588056752202706, "did"),
                                       (-2202290457511280594, "in"),
                                       (-4840959370558533201, "or"),
                                       (7906306932573954354, "had"),
                                       (-5999615163280176975, "to"),
                                       (-9189916281559197516, "i"),
                                       (-3665103815662148300, "when"),
                                       (3963895319842097206, "can"),
                                       (4711005319130874806, "its"), (0, ""),
                                       (0, ""), (567920160913178554, "him"),
                                       (0, ""), (7204406195617384380, "at"),
                                       (3819552670560959293, "because"),
                                       (-7285794198674356036, "if"),
                                       (6260224989214919871, "as"),
                                       (-6911525115622645443, "then"), (0, ""),
                                       (0, ""), (0, ""), (0, ""),
                                       (-6492210088244491579, "your"),
                                       (-3235744654230487866, "could"),
                                       (0, ""), (-8854614127869016120, "all"),
                                       (486348234891119176, "there"), (0, ""),
                                       (0, ""), (174824348965000652, "would"),
                                       (0, ""), (5281165275786707534, "what"),
                                       (0, ""), (0, ""), (0, ""), (0, ""),
                                       (4833630981803941715, "my"),
                                       (-3211425112698602540, "he"),
                                       (9195835650530439509, "just"), (0, ""),
                                       (0, ""), (0, ""),
                                       (-3807444027335562151, "we"), (0, ""),
                                       (0, ""), (0, ""),
                                       (3069698059870436061, "of"),
                                       (623920994756026846, "which"),
                                       (7890543945712418783, "his"), (0, ""),
                                       (0, ""), (0, ""),
                                       (-5528939962900187677, "a"), (0, ""),
                                       (-3244075145711621147, "only"),
                                       (8337455986750270438, "it"),
                                       (-6369194408696028825, "me"),
                                       (-8453694397919869979, "was"),
                                       (-9053041825766806423, "how"),
                                       (7876088876044165226, "other"),
                                       (7003889267569045354, "the"),
                                       (4064080761860438252, "for"),
                                       (-2192447950155118355, "any"),
                                       (2668365800278513134, "do"), (0, ""),
                                       (0, ""), (-9135271549710250767, "up"),
                                       (0, ""), (7007935250803387123, "also"),
                                       (-9104930571150115597, "this"), (0, ""),
                                       (0, ""), (0, ""), (0, ""),
                                       (-777010915278800647, "were"),
                                       (8293039877578012794, "these"), (0, ""),
                                       (1234600449182003708, "our"),
                                       (-1707431972617445379, "does"),
                                       (2784935734391672062, "about"),
                                       (4868627160488147966, "are")],
                                counter: 81)
```

### `isStopWord`

```nim
proc isStopWord(word: string; lang: string = "ru"): bool
```

Whether word is a stop word. The word must be in canonical form (normalizeForSearch). lang: "ru" | "en"; for other languages always false.

### `detectLanguage`

```nim
proc detectLanguage(text: string; sampleBytes: int = 65536): string
```

Language from a fragment taken from the MIDDLE of the text: "ru" "uk" "be" "en" "de" "fr" "es" "it" "pt" "el" "ar" "he" "zh" "ja" "ko", or "" — if there are too few letters (< 20) or the language cannot be determined. Cyrillic is distinguished by letters (ы э ъ — ru; ї є ґ — uk; ў — be), Latin script — by the frequency of function words. Related languages (Bulgarian, Serbian, Kazakh) are identified as ru/uk by their set of letters — the result is approximate.

### `xapianStemmer`

```nim
func xapianStemmer(lang: string): string
```

The Xapian stemmer name by language code; "none" — if there is no stemmer.

### `countWordFreqs`

```nim
proc countWordFreqs(freq: var WordFreq; text: string; minLen: int = 1;
                    stop: HashSet[string] = initHashSet[string]())
```

Adds the words of text (in canonical form) to the frequency table. Words shorter than minLen runes, longer than MaxXapianTermBytes, or in stop are skipped.

### `mergeFreqs`

```nim
proc mergeFreqs(dst: var WordFreq; src: WordFreq)
```

dst += src: merges frequencies from threads or batches of books.

### `pruneFreqs`

```nim
proc pruneFreqs(freq: var WordFreq; minCount: int): int {.discardable.}
```

Removes words with frequency < minCount — limits memory when processing hundreds of thousands of books (call periodically). Returns the number removed.

### `topWords`

```nim
proc topWords(freq: WordFreq; n: int): seq[tuple[word: string, count: int]]
```

The n most frequent words (in descending order; ties are ordered alphabetically). n < 0 — all.

### `countNgrams`

```nim
proc countNgrams(freq: var WordFreq; text: string; n: int = 2;
                 maxBytes: int = MaxXapianTermBytes)
```

Counts phrases of n words (separated by spaces) in canonical form; phrases longer than maxBytes bytes are skipped. Filter out rare ones with pruneFreqs.


## Queries, highlighting, snippets

Module `textprocessing/search`.

### `queryTerms`

```nim
func queryTerms(raw: string; skipFields: openArray[string] = []): seq[string]
```

The words of a user query in canonical form (normalizeForSearch): without the operators AND OR NOT XOR NEAR ADJ (uppercase only — as in Xapian), without "+", "-", brackets, quotes and the wildcard character, without field prefixes («title:»). Fields from skipFields («ext», «lang»…) are discarded together with their value. Needed for highlighting and for choosing the snippet fragment.

### `wordMatchSpans`

```nim
func wordMatchSpans(text: string; terms: openArray[string]; prefix: bool = true): seq[
    tuple[a, b: int]]
```

Byte boundaries [a, b) of the words of text that match one of terms, ignoring case, ё/е and stress marks. prefix = true — it is enough for a word to BEGIN with the term (the stem «кошк» finds «кошками»; stems of Russian words are prefixes of their forms).

### `highlightSpans`

```nim
func highlightSpans(text: string; spans: openArray[tuple[a, b: int]];
                    openMark, closeMark: string): string
```

Wraps regions of text in openMark … closeMark in a single pass; overlapping and touching regions are merged into one; boundaries outside the text are clipped. Inserted marks (ANSI codes, HTML tags) are not distorted again.

### `highlightWords`

```nim
func highlightWords(text: string; terms: openArray[string];
                    openMark, closeMark: string; prefix: bool = true): string
```

highlightSpans for the words found by wordMatchSpans: highlighting of query words taking case, ё/е and word forms into account. The caller sets the marks (ANSI, <mark> and the like).

### `makeSnippet`

```nim
func makeSnippet(text: string; terms: openArray[string]; maxRunes: int = 200;
                 before: int = 50; mark: string = "…"): string
```

A fragment of text no longer than maxRunes characters around the FIRST word found from terms (before characters of context on the left), on one line, starting and ending on word boundaries. Truncated edges are marked with mark. No matches — the beginning of the text. Positions are calculated in the original text, so case, ё/е and length changes during lowercasing do not shift the boundaries (unlike searching a toLower copy).


## Fingerprints and duplicates

Module `textprocessing/hashing`.

### `fnv1a64`

```nim
func fnv1a64(data: string; seed: uint64 = Fnv64Offset): uint64
```

A stable (independent of platform and Nim version) 64-bit FNV-1a hash. seed allows hashing to be continued (a chain of parts).

### `contentHash`

```nim
func contentHash(text: string): uint64
```

Hash of the normalized word stream: independent of case, ё/е, spaces, line breaks and markup. A match = "the same text in another format".

### `simHash64`

```nim
func simHash64(text: string; shingle: int = 3; maxWords: int = 0): uint64
```

SimHash over shingles of shingle consecutive words: texts similar in content produce fingerprints with a small Hamming distance. maxWords > 0 limits the analysis to the beginning of the text. Empty text → 0. A text shorter than shingle words is treated as a single shingle (otherwise all short texts would have hash 0). To search for duplicates among hundreds of thousands of books, use SimHashIndex.

### `hammingDistance`

```nim
func hammingDistance(a, b: uint64): int
```

The number of differing bits of two 64-bit fingerprints.

### `isNearDuplicate`

```nim
func isNearDuplicate(a, b: uint64; maxDistance: int = 3): bool
```

For simHash64: a distance ≤ maxDistance (by default 3 bits out of 64) — practically the same text.

### `fingerprintHex`

```nim
func fingerprintHex(h: uint64): string
```

A fingerprint as 16 hex characters (uppercase, with leading zeros).

### `hashHex`

```nim
func hashHex(data: string): string
```

16 hex characters of the FNV-1a hash of a string: an ASCII-safe key for a path, title and the like (a Xapian term "prefix + 16 bytes" fits within the 245-byte limit).

### `SimHashIndex`

```nim
SimHashIndex = object
```

An index for finding near-duplicates among hundreds of thousands of simHash64 fingerprints without pairwise comparison. The hash is divided into bands; two hashes at a distance ≤ maxDistance < bands always coincide in at least one band (pigeonhole principle).

### `newSimHashIndex`

```nim
func newSimHashIndex(maxDistance: int = 3): SimHashIndex
```

An index for Hamming distances 0 .. maxDistance (0 ≤ maxDistance ≤ 15; a value outside the range is clamped to the boundary). The number of bands grows with the distance: 0 → 1, 1 → 2, 2–3 → 4, 4–7 → 8, 8–15 → 16. Typically: newSimHashIndex(3).

### `len`

```nim
func len(ix: SimHashIndex): int
```

The number of documents in the SimHashIndex.

### `addHash`

```nim
func addHash(ix: var SimHashIndex; id: int; h: uint64)
```

Adds document id with fingerprint h. The same id may be added several times (for example, for parts of a book). Memory — about 40 bytes per document.

### `findNear`

```nim
func findNear(ix: SimHashIndex; h: uint64; maxDistance: int = -1): seq[int]
```

The ids of all documents whose fingerprint differs from h by no more than maxDistance bits (by default and at most — the index's maxDistance). The document itself (if already added) is also included in the result — exclude your own id. Time is on the order of the bucket size, not of the number of documents.


## Files

Module `textprocessing/files`.

### `writeFileAtomic`

```nim
proc writeFileAtomic(FN, data: string)
```

Writes a file via a temporary file (with the process and thread numbers in its name) and renaming: on failure the original remains intact, readers never see a half-written file. Raises IOError.

### `write2File`

```nim
proc write2File(FN: string; flag: int; VARS: varargs[string, `$`])
```

Writes the values VARS (of any types) to the file FN, each on a separate line. flag = 0 — the file is overwritten, flag = 1 — appended to the end. Any other value of flag — ValueError.

### `getFileExtension`

```nim
func getFileExtension(FN: string): string
```

The extension in lower case without the dot; for compound names — the last one. Hidden files («.bashrc») and names without a dot have no extension.

### `isDocument`

```nim
func isDocument(FN: string; exts: seq[string] = CoreDocs): bool
```

true if the EXTENSION of the file name is in exts (by default CoreDocs: pdf, djv, djvu, fb2). The content is not read; for reliable detection use getFileType.

### `isBookFile`

```nim
func isBookFile(FN: string): bool
```

The file looks like a book: an extension from BookExts (including «.fb2.zip» — by «zip»).

### `titleFromFileName`

```nim
func titleFromFileName(FN: string): string
```

The book title from the file name: without the directory, without format extensions (including double ones like «.fb2.zip»), «_» → space, spaces squeezed. Dots inside the title («Л.Н.») are preserved.

### `bytesToString`

```nim
func bytesToString(buf: openArray[byte]): string
```

A copy of the buffer bytes as a string.

### `isThisInArray`

```nim
func isThisInArray(str: string; A: openArray[byte]): bool
```

true if str occurs as a byte sequence in A. An empty str is contained in any array. Without copying the array.

### `readHead`

```nim
proc readHead(FN: string; maxBytes: int): string
```

The first no more than maxBytes bytes of the file (may cut off a UTF-8 character). Raises IOError if the file could not be opened. maxBytes ≤ 0 → "".

### `saveCBTtoFile`

```nim
proc saveCBTtoFile[T](dict: CritBitTree[T]; FN: string)
```

Saves a CritBit tree to a text file: a line = "key TAB value" (keys in ascending order). Values: string, numbers (via $), seq (joined with ", "). TAB and line breaks inside keys and values are replaced with a space. An empty tree produces an empty file. The write is atomic. Reading — loadCBTfromFile.

### `loadCBTfromFile`

```nim
proc loadCBTfromFile[T: SomeNumber | string](FN: string): CritBitTree[T]
```

Loads a tree from a saveCBTtoFile file (string or numeric values; seq is not supported). The key is separated from the value by the first TAB, or, if there is none, by the first space (old format; in that case the key cannot contain spaces). Empty, broken and unconvertible lines are skipped; for a repeated key — the last value.

### `getNumsAtStringEnd`

```nim
func getNumsAtStringEnd[T: SomeNumber](S: string): seq[T]
```

Numbers from the tail of a line (space-separated); the search goes from right to left up to the first non-number. Type T — integer or floating-point.

### `saveFreqs`

```nim
proc saveFreqs(freq: WordFreq; FN: string; minCount: int = 1)
```

Saves frequencies as TSV "word TAB count" (in descending order of frequency; ties alphabetically); words with frequency < minCount are not written. The write is atomic.

### `loadFreqs`

```nim
proc loadFreqs(FN: string): WordFreq
```

Reads a saveFreqs file; repeated words are summed, broken lines are skipped.


## HTML

Module `textprocessing/readers/html`.

### `htmlToText`

```nim
proc htmlToText(html: string): string
```

Text from an HTML/XHTML page (tolerant parsing that respects the page encoding): block tags → paragraphs, <br> → line break, scripts/styles/images are discarded, entities are decoded. For fast markup removal without building a tree there is stripTags.

### `stripTags`

```nim
func stripTags(html: string): string
```

Fast markup removal without building a tree (unlike htmlToText): comments, <script>, <style>, <!DOCTYPE>, <?xml?> are discarded; block tags and <br> produce a line break, inline ones (<b>, <i>, <a>) — nothing, so «сло<b>во</b>» remains a single word. Entities are decoded (unescapeHtml); a lone "<" outside a tag is kept; ">" inside attribute quotes does not close the tag. The result is passed through normalizeParagraphs.


## EPUB

Module `textprocessing/readers/epub`.

### `readEpub`

```nim
proc readEpub(FN: string): string
```

The full text of EPUB 2/3 in reading order (spine); if the OPF is damaged — a fallback scan of the pages. Manifest links are matched against the archive tolerantly with respect to case and directories. Raises TextError.

### `readEpubMeta`

```nim
proc readEpubMeta(FN: string): BookMeta
```

Title, authors, language (first 2 letters, lower case), date, subjects and annotation from the OPF (Dublin Core tags, dc:title and the like). Raises TextError if the file could not be opened as a ZIP.


## FB2

Module `textprocessing/readers/fb2`.

### `readFb2Bytes`

```nim
proc readFb2Bytes(data: string; includeNotes: bool = true): string
```

FB2 text from memory. The encoding is taken from the XML declaration (windows-1251, koi8-r, etc.) or detected automatically. A truncated file is not fatal: the part that was read is returned (the last unfinished paragraph is discarded). includeNotes — add footnotes.

### `readFb2`

```nim
proc readFb2(FN: string; includeNotes: bool = true): string
```

The text of an FB2 file: headings, paragraphs, epigraphs, verse, quotations, tables (each row is a separate paragraph), nested sections. Without metadata, images and cover. includeNotes — add footnotes (<body name="notes">). Raises TextError.

### `readFb2MetaBytes`

```nim
proc readFb2MetaBytes(data: string): BookMeta
```

Metadata from <description><title-info>: title, authors («Фамилия Имя Отчество», i.e. surname, first name, patronymic, or a nickname), language (lower case), genres, date, series, annotation (paragraphs separated by "n"). Parsing stops at </description> — the beginning of the file is enough.


## DOCX

Module `textprocessing/readers/docx`.

### `readDocx`

```nim
proc readDocx(FN: string; includeDeleted: bool = false; extras: DocExtras = {}): string
```

extras — additional parts (DocExtras), not read by default. DOCX text: paragraphs, headings, lists (with real numbering), tables (TSV), footnotes and endnotes. Headers/footers, comments and pictures are not extracted. includeDeleted — include text deleted in revision mode. Raises TextError.


## DOC

Module `textprocessing/readers/doc`.

### `readDoc`

```nim
proc readDoc(FN: string; includeDeleted: bool = false; extras: DocExtras = {}): string
```

extras — additional parts (DocExtras), not read by default. DOC text (Word 6, 95, 97–2003) without external programs: paragraphs, tables (cells separated by TAB), footnotes, endnotes and text boxes. Headers/footers, comments, pictures and field codes are not extracted; automatic list numbers are not restored. includeDeleted — include text deleted in revision mode (as in readDocx; for Word 6/95 it is not separated out and remains). An encrypted file — UnsupportedFormatError. Raises TextError.


## ODT, ODS, ODP

Module `textprocessing/readers/odf`.

### `readOdt`

```nim
proc readOdt(FN: string; extras: DocExtras = {}): string
```

extras — additional parts (DocExtras), not read by default. ODT text from content.xml: paragraphs, headings, lists, tables (TSV), frames. Metadata, styles, pictures and reviewer comments are not extracted. Raises TextError.

### `readOds`

```nim
proc readOds(FN: string): string
```

ODS text (LibreOffice Calc): sheet names and rows (TSV) as they are displayed in the spreadsheet. Repeated cells are taken once. Raises TextError.

### `readOdp`

```nim
proc readOdp(FN: string): string
```

ODP text (LibreOffice Impress): slides and speaker notes. Raises TextError.


## XLSX, PPTX

Module `textprocessing/readers/ooxml`.

### `readXlsx`

```nim
proc readXlsx(FN: string; extras: DocExtras = {}): string
```

extras — additional parts (DocExtras), not read by default. XLSX/XLSM text: for each sheet — its name and rows (TSV, non-empty cells only). For formulas the stored result is taken, dates are "yyyy-mm-dd". Cell notes and charts are not extracted. Raises TextError.

### `readPptx`

```nim
proc readPptx(FN: string; extras: DocExtras = {}): string
```

extras — additional parts (DocExtras), not read by default. PPTX/PPTM/PPSX text slide by slide in show order, together with the speaker notes. Tables — TSV. Raises TextError.


## XLS

Module `textprocessing/readers/xls`.

### `readXls`

```nim
proc readXls(FN: string): string
```

XLS text (Excel 5, 95, 97–2003) without external programs, in the same form as readXlsx: for each sheet — the name and rows (TSV, non-empty cells only). For formulas the stored result is taken, dates are "yyyy-mm-dd". Cell notes and charts are not extracted. An encrypted file — UnsupportedFormatError. Raises TextError.


## PPT

Module `textprocessing/readers/ppt`.

### `readPpt`

```nim
proc readPpt(FN: string): string
```

Text of a PowerPoint 95–2003 presentation (.ppt, .pps) without external programs: slides and notes; slide masters are skipped. Encrypted files are not read. Raises TextError.


## RTF

Module `textprocessing/readers/rtf`.

### `readRtfBytes`

```nim
proc readRtfBytes(data: string; includeDeleted: bool = false;
                  extras: DocExtras = {}): string
```

extras — additional parts (DocExtras), not read by default. RTF text from memory: paragraphs, lists (with the numbers written by the editor), tables (cells separated by TAB), text frames, footnotes (at the end). Headers/footers, comments and pictures are not extracted. includeDeleted — include content deleted in revision mode. Raises TextError.

### `readRtf`

```nim
proc readRtf(FN: string; includeDeleted: bool = false; extras: DocExtras = {}): string
```

extras — additional parts (DocExtras), not read by default. The text of an RTF file without external programs (see readRtfBytes). Raises TextError.


## PDF and DjVu

Module `textprocessing/readers/external`.

### `ToolTimeoutMs`

```nim
ToolTimeoutMs = 120000
```

Time limit for pdftotext/djvutxt per book (ms).

### `readPdf`

```nim
proc readPdf(FN: string; timeoutMs: int = ToolTimeoutMs): string
```

PDF text via pdftotext (poppler-utils); the utility must be in PATH. Word hyphenation and hard line breaking are removed; columns are read one after another (pdflayout). The PDF is parsed twice: text and word coordinates. No more than timeoutMs ms per book (ToolTimeoutMs). A PDF without a text layer (a scan) yields an empty string — no OCR is performed here.

### `readDjvu`

```nim
proc readDjvu(FN: string; timeoutMs: int = ToolTimeoutMs): string
```

DjVu text via djvutxt (djvulibre); the utility must be in PATH. No more than timeoutMs ms per book. A DjVu without a text layer yields an empty string.

