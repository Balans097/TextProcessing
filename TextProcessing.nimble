version       = "1.5.1"
author        = "Balans097"
description   = "Базовые операции с текстами и извлечение текста из документов"
license       = "MIT"
srcDir        = "src"

requires "nim >= 2.0"
requires "zippy >= 0.10.0"
requires "htmlparser"

task test, "Регрессионные тесты и примеры из документации":
  exec "nim c -r tests/regression_test.nim"
  exec "nim r --hints:off tests/run_examples.nim"
