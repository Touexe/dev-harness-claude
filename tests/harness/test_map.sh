#!/usr/bin/env bash
# scripts/check-map.sh and the done-epic rule of check-epics.sh.
. "$(dirname "$0")/lib.sh"
epic() { printf '### %s Orders\n- **Outcome:** o\n- **In scope:** a\n- **Out of scope:** b\n- **Depends on:** none\n- **UI impact:** none\n- **Risk:** low\n- **Status:** %s\n\n' "$1" "$2"; }
prd() { { echo "## 4. Epics"; echo; epic E01 done; epic E02 planned; } > PRD.md; }
map() { mkdir -p docs; printf '| ID | Capability |\n|---|---|\n' > docs/PRODUCT_MAP.md; printf '%s\n' "$@" >> docs/PRODUCT_MAP.md; run bash scripts/check-map.sh; }

t "decided rows pass, open ones are exit 3"
prd
map '| C01 | add | core | `src/add.js:1` | none | match | keep | E01 | none |' '| C02 | mail | core | - | none | missing | build | E02 | none |' '| C03 | fax | core | - | none | missing | drop | - | none |'
expect_rc 0
map '| C01 | add | core | `src/add.js:1` | none | extra | ? | - | none |'
expect_rc 3
expect_out "open: C01 add \(extra\)"

t "a proposed PRD.md.new is used until it is accepted"
prd; mv PRD.md PRD.md.new; echo "old free-form PRD" > PRD.md
map '| C01 | add | core | `src/add.js:1` | none | match | keep | E01 | none |'
expect_rc 0
expect_out "PRD.md.new"

t "inconsistent rows are errors"
prd
bad_row() { map "$1"; expect_rc 1; expect_out "$2"; }
bad_row '| C01 | add | core | `src/gone.js:1` | none | match | keep | E01 | none |' "does not exist"
bad_row '| C01 | add | core | somewhere | none | extra | keep | E01 | none |' "no evidence path"
bad_row '| C01 | add | core | `src/add.js` | none | match | keep | E02 | none |' "not done"
bad_row '| C01 | add | core | `src/add.js` | none | differs | change | E01 | none |' "is done"
bad_row '| C01 | add | core | `src/add.js` | none | extra | keep | E09 | none |' "not in the PRD"
bad_row '| C01 | add | core | `src/add.js` | none | match | drop | - | none |' "does not fit"
bad_row '| C01 | Add Two | core | `src/add.js` | none | match | keep | E01 | none |' "kebab-case"
bad_row '| C01 | add | core | `src/add.js` | none | match | keep | E01 | baselined |' "spec.md is missing"
map
expect_rc 1

t "a done epic needs no candidate stories, a planned one does"
prd
run bash scripts/check-epics.sh
expect_rc 1
expect_out "E02: needs at least one candidate story"
expect_no "E01"

done_tests
