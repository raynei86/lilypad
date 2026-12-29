## The project's own rules, checked by `nimble lint`.
## See https://iftech.github.io/nim-lint/ for the rules to choose from.

import lint
import lint/checks

runLint:
  sources = ["src/", "tests/", "linter.nim"]

  step "Rules":
    check globals:
      severity = error
    check todo:
      severity = error
