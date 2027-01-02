#!/usr/bin/make

.PHONY: test test_action test_self prepare_environment coveralls lint_dicts check_dicts

# The linter rewrites the dictionaries, the check and the rules are made
# from them: these steps have to follow each other.
.NOTPARALLEL:

all: lint_dicts check_dicts $(wildcard rules/*.sed)

rules/%.sed: dict/%.dict
	./util/convert-dict-to-sed.pl <$< >./$@
	chmod a+x ./$@

lint_dicts:
	./util/lint-dicts.sh

# Reports the contradicting rules, and fails when there is one.
check_dicts:
	./util/check-dicts.sh

ifeq ($(wildcard /usr/local/bin/kcov),)
    KCOV_BIN = kcov
else
    KCOV_BIN = /usr/local/bin/kcov
endif

# Where shunit2 is: a SHUNIT_PREFIX from the environment (or from the
# command line) is kept. Without one a local shunit2-2.1.8 directory is
# used, and without that the shunit2 found in the PATH.
ifeq ($(wildcard shunit2-2.1.8),)
    SHUNIT_PREFIX ?=
else
    SHUNIT_PREFIX ?= shunit2-2.1.8/
endif

KCOV=${KCOV_BIN} --include-pattern=misspell-fixer/misspell-fixer,misspell-fixer/lib --path-strip-level=1
COV_DIR=/tmp/coverage
# (These run with an empty environment, so what the tests need from it is
# passed on: the place of shunit2 and the grep to test with.)
KCOV_WITH_ENV=env -i COVERAGE_WRAPPER="${KCOV} ${COV_DIR}-forks $(CURDIR)/test/coverage_wrapper.sh" SHUNIT_PREFIX="${SHUNIT_PREFIX}" MISSPELL_FIXER_GREP="${MISSPELL_FIXER_GREP}" ${KCOV}
test_with_coverage:
	${KCOV_WITH_ENV} ${COV_DIR}-main test/tests.sh &&\
	${KCOV_WITH_ENV} --coveralls-id=${TRAVIS_JOB_ID} --merge ${COV_DIR} ${COV_DIR}-main ${COV_DIR}-forks

test:
	SHUNIT_PREFIX="${SHUNIT_PREFIX}" /bin/bash -c 'source test/tests.sh'

# The tests of the GitHub Action (action.yml, action/run.sh).
test_action:
	SHUNIT_PREFIX="${SHUNIT_PREFIX}" /bin/bash test/action-tests.sh

test_self:
	env -i SHUNIT_PREFIX="${SHUNIT_PREFIX}" MISSPELL_FIXER_GREP="${MISSPELL_FIXER_GREP}" test/self-spelling-test.sh

prepare_environment:
	sudo apt-get update -qq
	sudo apt-get install -y elfutils libdw1 libasm1 libdw-dev libelf-dev libcurl4-openssl-dev cmake g++ zlib1g-dev python3 libssl-dev shunit2
	cd /tmp;git clone --branch v41 https://github.com/SimonKagstrom/kcov kcov
	cd /tmp/kcov;cmake ./;make;sudo make install

man:
	ronn --roff --manual=misspell-fixer README.md
	sed -i -e 's/README/misspell-fixer/g' -e '/travis/d' -e '/Jump to docker/d' README
	sed -i '/.TH /a .SH NAME\
	misspell-fixer \- misspell-fixer' README
	sed -e "s/\\\'/'/g" README >doc/misspell-fixer.1
	rm README
