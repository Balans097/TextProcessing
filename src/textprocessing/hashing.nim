## TextProcessing: Отпечатки содержимого и поиск дубликатов.

import tables, sets, bitops
import strutils except toLower, toUpper, splitWhitespace   # одноимённые есть у unicode
import segmentation

# --- Отпечатки (поиск дубликатов среди сотен тысяч книг) ----------------------------

const
  Fnv64Offset = 0xCBF29CE484222325'u64

  Fnv64Prime = 0x00000100000001B3'u64

func fnv1a64*(data: string; seed: uint64 = Fnv64Offset): uint64 =
  ## Стабильный (не зависит от платформы и версии Nim) 64-битный хэш FNV-1a.
  ## seed позволяет продолжить хэширование (цепочка частей).
  ##
  ## ПРИМЕРЫ
  ##   fnv1a64("") → 0xCBF29CE484222325'u64
  ##   fnv1a64("a") → 0xAF63DC4C8601EC8C'u64
  ##   fnv1a64("b", fnv1a64("a")) == fnv1a64("ab") → true
  result = seed
  for ch in data: result = (result xor uint64(ord(ch))) * Fnv64Prime

func mix64(x: uint64): uint64 =
  ## Служебная: финализатор splitmix64 — «размазывает» биты FNV, чтобы близкие
  ## значения давали далёкие хэши.
  ##
  ## ПРИМЕРЫ
  ##   mix64(0'u64) → 0xE220A8397B1DCDAF'u64
  ##   mix64(1'u64) != mix64(2'u64) → true
  var z = x + 0x9E3779B97F4A7C15'u64
  z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9'u64
  z = (z xor (z shr 27)) * 0x94D049BB133111EB'u64
  result = z xor (z shr 31)

func contentHash*(text: string): uint64 =
  ## Хэш нормализованного потока слов: не зависит от регистра, ё/е, пробелов,
  ## переносов строк и разметки. Совпадение = «тот же текст в другом формате».
  ##
  ## ПРИМЕРЫ
  ##   contentHash("Привет,   мир") == contentHash("привет\nМИР") → true
  ##   contentHash("мир привет") == contentHash("привет мир") → false
  ##   contentHash("") → 0xCBF29CE484222325'u64
  result = Fnv64Offset
  for w in words(text, true):
    result = fnv1a64(w, result)
    result = (result xor 0x20'u64) * Fnv64Prime

func voteBits(weights: var array[64, int]; h: uint64) =
  ## Служебная: голосование simHash — для каждого установленного бита h
  ## счётчик weights растёт на 1, для сброшенного — уменьшается на 1.
  ##
  ## ПРИМЕРЫ
  ##   (var w: array[64, int]; voteBits(w, 5'u64); (w[0], w[1], w[2], w[3])) → (1, -1, 1, -1)
  for bit in 0 ..< 64:
    if testBit(h, bit): inc(weights[bit])
    else: dec(weights[bit])

func simHash64*(text: string; shingle: int = 3; maxWords: int = 0): uint64 =
  ## SimHash по шинглам из shingle подряд идущих слов: близкие по содержанию тексты
  ## дают отпечатки с малым расстоянием Хэмминга. maxWords > 0 ограничивает анализ
  ## началом текста. Пустой текст → 0. Текст короче shingle слов считается одним
  ## шинглом (иначе все короткие тексты имели бы хэш 0). Для поиска дубликатов среди
  ## сотен тысяч книг используйте SimHashIndex.
  ##
  ## ПРИМЕРЫ
  ##   simHash64("") → 0'u64
  ##   simHash64("мама мыла раму") == simHash64("МАМА  мыла\nраму") → true
  ##   simHash64("а б") != simHash64("в г") → true
  ##   hammingDistance(simHash64("мама мыла раму каждый день"), simHash64("мама мыла раму каждый день")) → 0
  var
    weights: array[64, int]
    ring = newSeq[uint64](max(1, shingle))
    count = 0
  for w in words(text, true):
    ring[count mod len(ring)] = mix64(fnv1a64(w))
    inc(count)
    if count >= len(ring):
      var h = 0'u64
      for k in 0 ..< len(ring): h = mix64(h xor ring[(count + k) mod len(ring)])
      voteBits(weights, h)
    if maxWords > 0 and count >= maxWords: break
  if count == 0: return 0
  if count < len(ring):
    var h = 0'u64
    for k in 0 ..< count: h = mix64(h xor ring[k])
    voteBits(weights, h)
  for bit in 0 ..< 64:
    if weights[bit] > 0: result = result or (1'u64 shl uint64(bit))

func hammingDistance*(a, b: uint64): int =
  ## Число различающихся бит двух 64-битных отпечатков.
  ##
  ## ПРИМЕРЫ
  ##   hammingDistance(0'u64, 0'u64) → 0
  ##   hammingDistance(0b1011'u64, 0b0010'u64) → 2
  ##   hammingDistance(0'u64, high(uint64)) → 64
  result = countSetBits(a xor b)

func isNearDuplicate*(a, b: uint64; maxDistance: int = 3): bool =
  ## Для simHash64: расстояние ≤ maxDistance (по умолчанию 3 бита из 64) — практически
  ## один и тот же текст.
  ##
  ## ПРИМЕРЫ
  ##   isNearDuplicate(0'u64, 7'u64) → true
  ##   isNearDuplicate(0'u64, 15'u64) → false
  ##   isNearDuplicate(0'u64, 15'u64, 4) → true
  hammingDistance(a, b) <= maxDistance

func fingerprintHex*(h: uint64): string =
  ## Отпечаток в виде 16 hex-символов (заглавные, с ведущими нулями).
  ##
  ## ПРИМЕРЫ
  ##   fingerprintHex(0'u64) → "0000000000000000"
  ##   fingerprintHex(255'u64) → "00000000000000FF"
  ##   fingerprintHex(high(uint64)) → "FFFFFFFFFFFFFFFF"
  result = toHex(h, 16)

func hashHex*(data: string): string =
  ## 16 hex-символов FNV-1a хэша строки: ASCII-безопасный ключ для пути, названия и
  ## т.п. (терм Xapian «префикс + 16 байт» укладывается в лимит 245 байт).
  ##
  ## ПРИМЕРЫ
  ##   hashHex("") → "CBF29CE484222325"
  ##   hashHex("a") → "AF63DC4C8601EC8C"
  ##   len(hashHex("/любой/длинный/путь/к/книге.fb2")) → 16
  result = fingerprintHex(fnv1a64(data))

type
  SimHashIndex* = object
    ## Индекс для поиска почти-дубликатов среди сотен тысяч отпечатков simHash64
    ## без попарного сравнения. Хэш делится на bands полос; два хэша на расстоянии
    ## ≤ maxDistance < bands всегда совпадают хотя бы в одной полосе (принцип Дирихле).
    maxDistance: int
    bands, width: int
    ids: seq[int]
    hashes: seq[uint64]
    buckets: Table[uint64, seq[int32]]

func newSimHashIndex*(maxDistance: int = 3): SimHashIndex =
  ## Индекс для расстояний Хэмминга 0 .. maxDistance (0 ≤ maxDistance ≤ 15; вне
  ## диапазона значение приводится к границе). Число полос растёт с расстоянием:
  ## 0 → 1, 1 → 2, 2–3 → 4, 4–7 → 8, 8–15 → 16. Типично: newSimHashIndex(3).
  ##
  ## ПРИМЕРЫ
  ##   newSimHashIndex(3).bands → 4
  ##   newSimHashIndex(0).bands → 1
  ##   newSimHashIndex(7).bands → 8
  ##   newSimHashIndex(2).bands → 4
  ##   newSimHashIndex(100).maxDistance → 15
  ##   len(newSimHashIndex()) → 0
  let d = clamp(maxDistance, 0, 15)
  result.maxDistance = d
  result.bands = (if d < 1: 1 elif d < 2: 2 elif d < 4: 4 elif d < 8: 8 else: 16)
  result.width = 64 div result.bands
  result.buckets = initTable[uint64, seq[int32]]()

func len*(ix: SimHashIndex): int =
  ## Число документов в индексе SimHashIndex.
  ##
  ## ПРИМЕРЫ
  ##   (var ix = newSimHashIndex(); addHash(ix, 1, 0'u64); addHash(ix, 2, 1'u64); len(ix)) → 2
  result = len(ix.ids)

func bandKey(ix: SimHashIndex; h: uint64; band: int): uint64 =
  ## Служебная: ключ полосы band отпечатка h — номер полосы в старшем байте, значение
  ## полосы (width бит) в младших.
  ##
  ## ПРИМЕРЫ
  ##   bandKey(newSimHashIndex(3), 0x0001000200030004'u64, 0) → 4'u64
  ##   bandKey(newSimHashIndex(3), 0x0001000200030004'u64, 3) → (3'u64 shl 56) or 1'u64
  let mask = (if ix.width >= 64: high(uint64) else: (1'u64 shl uint64(ix.width)) - 1)
  result = (uint64(band) shl 56) or ((h shr uint64(band * ix.width)) and mask)

func addHash*(ix: var SimHashIndex; id: int; h: uint64) =
  ## Добавляет документ id с отпечатком h. Один и тот же id можно добавлять
  ## несколько раз (например, по частям книги). Память — порядка 40 байт на документ.
  ##
  ## ПРИМЕРЫ
  ##   (var ix = newSimHashIndex(3); addHash(ix, 7, 1'u64); len(ix)) → 1
  let pos = int32(len(ix.ids))
  add(ix.ids, id)
  add(ix.hashes, h)
  for band in 0 ..< ix.bands:
    let key = bandKey(ix, h, band)
    if key in ix.buckets: add(ix.buckets[key], pos)
    else: ix.buckets[key] = @[pos]

func findNear*(ix: SimHashIndex; h: uint64; maxDistance: int = -1): seq[int] =
  ## id всех документов, отпечаток которых отличается от h не более чем на
  ## maxDistance бит (по умолчанию и не более — maxDistance индекса). Сам документ
  ## (если он уже добавлен) тоже попадает в результат — исключайте свой id. Время —
  ## порядка размера корзин, а не числа документов.
  ##
  ## ПРИМЕРЫ
  ##   (var ix = newSimHashIndex(3); addHash(ix, 7, 0x1234'u64); addHash(ix, 8, 0xFFFF0000'u64); findNear(ix, 0x1234'u64 xor 5'u64)) → @[7]
  ##   (var ix = newSimHashIndex(3); addHash(ix, 7, 0x1234'u64); findNear(ix, 0x1234'u64 xor 0xFF'u64)) → newSeq[int]()
  ##   (var ix = newSimHashIndex(3); addHash(ix, 7, 0x1234'u64); findNear(ix, 0x1234'u64 xor 7'u64, 2)) → newSeq[int]()
  ##   (var ix = newSimHashIndex(3); addHash(ix, 7, 0x1234'u64); findNear(ix, 0x1234'u64 xor 7'u64, 3)) → @[7]
  let limit = (if maxDistance < 0: ix.maxDistance else: min(maxDistance, ix.maxDistance))
  var seen = initHashSet[int32]()
  for band in 0 ..< ix.bands:
    let key = bandKey(ix, h, band)
    if key notin ix.buckets: continue
    for pos in ix.buckets[key]:
      if pos in seen: continue
      incl(seen, pos)
      if hammingDistance(h, ix.hashes[pos]) <= limit: add(result, ix.ids[pos])
