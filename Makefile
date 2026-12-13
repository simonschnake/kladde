.DEFAULT_GOAL := dist

LUA ?= lua
PACKAGE ?= kladde
# The release. scripts/bundle.lua writes it into kladde.lua, where the CLI
# reads it; teal-check makes sure kladde.sty and the agent plugin name it.
VERSION ?= 0.6.0
REVISION ?= 6
DIST_DIR ?= dist
DIST_BUILD_DIR := $(DIST_DIR)/build/$(PACKAGE)
DIST_ARCHIVE := $(DIST_DIR)/$(PACKAGE).tar.xz
OVERLEAF_BUILD_DIR := $(DIST_DIR)/build/$(PACKAGE)-overleaf
OVERLEAF_ARCHIVE := $(DIST_DIR)/$(PACKAGE)-overleaf.zip
TLMGR_USER_TREE ?= $(abspath $(DIST_DIR)/tlmgr-usertree)
# The documentation and every file it links to, shipped with their paths in
# the repository so that the links work in both archives.
DOC_MARKDOWN := README.md CHANGELOG.md CONTRIBUTING.md LATEX-MAPPING.md $(wildcard manual/*.md)
DOC_FILES := $(DOC_MARKDOWN) LICENSE $(wildcard examples/cli/*.md examples/cli/*.tex) \
	tests/lecture/lecture.md tests/lecture/handout.tex tests/lecture/slides.tex \
	tests/lecture/style.tex tests/commonmark/report.md
DOC_BUILD_DIR := $(DIST_DIR)/build/$(PACKAGE)-doc

.PHONY: test doc-tree coverage coverage-cli parser-diff realdocs-diff pdf-diff compile-fuzz golden-update fuzz latex-smoke latex-lecture lecture-handout lecture-slides lecture-blocks cli-texlua install-cli uninstall-cli cli-dist-check dist overleaf-zip clean-dist tlmgr-install-dry-run

test:
	$(LUA) tests/run.lua
	$(LUA) tests/doc_links.lua . $(DOC_MARKDOWN)
	$(LUA) tests/golden.lua
	@$(MAKE) --no-print-directory fuzz FUZZ_SAMPLES=$(TEST_FUZZ_SAMPLES)

# make test runs a short fuzz pass; make fuzz runs a long one.
TEST_FUZZ_SAMPLES ?= 2000

# Line coverage of src/kladde/*.tl from the unit, golden and a short fuzz
# run; annotated listings land in tests/tmp/coverage/. Fails below COVERAGE_MIN.
COVERAGE_MIN ?= 99.5
coverage: teal-check
	@rm -f tests/tmp/coverage.hits
	$(TEXLUA) tests/coverage.lua run tests/run.lua >/dev/null
	$(TEXLUA) tests/coverage.lua run tests/golden.lua >/dev/null
	$(TEXLUA) tests/coverage.lua run tests/fuzz.lua 300 $(FUZZ_SEED) >/dev/null
	$(TEXLUA) tests/coverage.lua report $(COVERAGE_MIN)

# Line coverage of the CLI from its end-to-end suite. A texlua shim first in
# PATH sends every run of kladde-cli.lua through tests/coverage.lua: the
# shebang, the watch hooks and nested processes all find texlua there.
COVERAGE_CLI_MIN ?= 98
COVERAGE_BIN := $(CURDIR)/tests/tmp/coverage-bin
coverage-cli: teal-check
	@set -e; real=$$(command -v $(TEXLUA)); \
	mkdir -p "$(COVERAGE_BIN)" "$(CURDIR)/tests/tmp/coverage-cli"; \
	find "$(CURDIR)/tests/tmp/coverage-cli" -name '*.hits' -type f -exec rm -f {} +; \
	{ echo '#!/bin/sh'; \
	  echo 'case "$$1" in */kladde-cli.lua|*/kladde) exec "'"$$real"'" "$(CURDIR)/tests/coverage.lua" run "$$@";; esac'; \
	  echo 'exec "'"$$real"'" "$$@"'; } > "$(COVERAGE_BIN)/texlua"; \
	chmod +x "$(COVERAGE_BIN)/texlua"; \
	PATH="$(COVERAGE_BIN):$$PATH" KLADDE_COVERAGE_DIR="$(CURDIR)/tests/tmp/coverage-cli" \
		"$$real" tests/cli_texlua.lua; \
	"$$real" tests/coverage.lua report-cli $(COVERAGE_CLI_MIN)

# Compare what the parser at PARSER_BASE (a git revision) and the current
# bundle make of every golden input, the CommonMark examples, a fuzz corpus
# and the Markdown files in PARSER_DIFF_EXTRA (directories, e.g. a thesis).
PARSER_BASE ?= main
PARSER_DIFF_EXTRA ?=
# tex compares only TeX and warnings, loose also ignores blank lines.
PARSER_DIFF_MODE ?=
parser-diff: teal-check
	@mkdir -p tests/tmp
	@git show $(PARSER_BASE):kladde.lua > tests/tmp/parser-base.lua
	@$(TEXLUA) tests/fuzz.lua --corpus tests/tmp/parser-diff-corpus 3000
	@$(TEXLUA) tests/parser_diff.lua record tests/tmp/parser-base.lua tests/tmp/parser-base.record $(PARSER_DIFF_EXTRA)
	@$(TEXLUA) tests/parser_diff.lua record kladde.lua tests/tmp/parser-new.record $(PARSER_DIFF_EXTRA)
	@$(TEXLUA) tests/parser_diff.lua compare tests/tmp/parser-base.record tests/tmp/parser-new.record $(PARSER_DIFF_MODE)

# Your own documents, which stay outside the repository, are set in local.mk
# (ignored by git):
#   REALDOCS = ../thesis ../lectures  folders of Markdown documents
#   PDF_PROJECT = ../lectures         a project that builds PDFs with the
#                                     Kladde in KLADDE_DIR (make KLADDE_DIR=...)
#   PDF_TARGETS = pdf/a.pdf pdf/b.pdf its PDFs, relative to the project
#   PDF_MAKEFLAGS = TEXINPUTS=...     further make arguments for it
#   PDF_CLEAN = rm -rf aux pdf        removes old build output from its copy
# Before a release, compare with the last one: make realdocs-diff pdf-diff
# PARSER_BASE=v0.6.0.
-include local.mk

# parser-diff over REALDOCS, comparing the TeX and warnings.
realdocs-diff:
	@test -n "$(REALDOCS)" || { echo "Set REALDOCS in local.mk (see the Makefile)" >&2; exit 1; }
	@$(MAKE) --no-print-directory parser-diff PARSER_DIFF_EXTRA="$(REALDOCS)" PARSER_DIFF_MODE=tex

# PDF_PROJECT built with the Kladde at PARSER_BASE and with this checkout,
# every page compared as an image.
pdf-diff: teal-check
	@test -n "$(PDF_PROJECT)" || { echo "Set PDF_PROJECT and PDF_TARGETS in local.mk (see the Makefile)" >&2; exit 1; }
	@PDF_MAKEFLAGS='$(PDF_MAKEFLAGS)' PDF_CLEAN='$(PDF_CLEAN)' sh tests/pdf_diff.sh "$(PARSER_BASE)" "$(PDF_PROJECT)" "$(PDF_TARGETS)"

# Accept intended output changes into tests/golden/ (review the diff first).
golden-update:
	$(LUA) tests/golden.lua --update

# Compile fuzzing: COMPILE_FUZZ_SAMPLES clean generated documents, whose raw
# TeX is valid, through LuaLaTeX as article and as beamer slides; what stops
# LaTeX is written to tests/tmp/compile-fuzz-failure-N.md.
COMPILE_FUZZ_SAMPLES ?= 200
compile-fuzz:
	@rm -rf tests/tmp/tex-corpus tests/tmp/compile-fuzz tests/tmp/compile-fuzz-failure-*
	@$(LUA) tests/fuzz.lua --tex-corpus tests/tmp/tex-corpus $(COMPILE_FUZZ_SAMPLES) $(FUZZ_SEED)
	@$(TEXLUA) tests/compile_fuzz.lua tests/tmp/tex-corpus

# Property-based fuzzing; failures are shrunk and written to tests/tmp/.
# FUZZ_JOBS processes run in parallel, each with its own seed (FUZZ_SEED,
# FUZZ_SEED+1, ...) and an equal share of FUZZ_SAMPLES.
FUZZ_SAMPLES ?= 16000
FUZZ_SEED ?= 20261128
FUZZ_JOBS ?= $(shell getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)
fuzz:
	@mkdir -p tests/tmp; status=0; pids=""; \
	share=$$(( ($(FUZZ_SAMPLES) + $(FUZZ_JOBS) - 1) / $(FUZZ_JOBS) )); \
	for job in $$(seq 0 $$(( $(FUZZ_JOBS) - 1 ))); do \
		$(LUA) tests/fuzz.lua $$share $$(( $(FUZZ_SEED) + job )) > tests/tmp/fuzz-job-$$job.log 2>&1 & pids="$$pids $$!"; \
	done; \
	for pid in $$pids; do wait $$pid || status=1; done; \
	for job in $$(seq 0 $$(( $(FUZZ_JOBS) - 1 ))); do cat tests/tmp/fuzz-job-$$job.log; done; \
	exit $$status

TEAL_VERSION := 0.24.1
TEXLUA ?= texlua
TEAL_LOCAL := .luarocks/teal-$(TEAL_VERSION)/tl
ifeq ($(origin TL),undefined)
TL := $(shell command -v tl 2>/dev/null)
ifeq ($(TL),)
TL := $(TEXLUA) $(TEAL_LOCAL)
TEAL_PREREQUISITE := $(TEAL_LOCAL)
endif
endif
TEAL_SOURCES := $(filter-out %.d.tl,$(wildcard src/kladde/*.tl))
# The texlua CLI is bundled on its own into the executable kladde-cli.lua:
# src/cli/kladde-cli.tl runs, the other src/cli modules are required by it
# (see scripts/bundle.lua). It loads kladde.lua when it needs the library.
CLI_MAIN := src/cli/kladde-cli.tl
CLI_SOURCES := $(CLI_MAIN) $(filter-out $(CLI_MAIN) %.d.tl,$(wildcard src/cli/*.tl))
CLI_BUILD_DIR = $(TEAL_BUILD_DIR)/cli
cli_gen = mkdir -p "$(CLI_BUILD_DIR)"; \
	for src in $(CLI_SOURCES); do \
		log=$$($(TEAL_GEN) -o "$(CLI_BUILD_DIR)/$$(basename "$$src" .tl).lua" "$$src" 2>&1) || { echo "$$log" >&2; exit 1; }; \
	done; \
	$(LUA) scripts/bundle.lua --cli "$(1)" "$(TEAL_VERSION)" $(patsubst src/cli/%.tl,$(CLI_BUILD_DIR)/%.lua,$(CLI_SOURCES))
# Compiler settings (include path, gen target) live in tlconfig.lua.
TEAL_GEN = $(TL) gen --check

.PHONY: teal-version teal-gen teal-check
teal-version: $(TEAL_PREREQUISITE)
	@test "$$($(TL) --version)" = "$(TEAL_VERSION)" || { echo "Expected Teal $(TEAL_VERSION) (set TL to override the compiler command)" >&2; exit 1; }

$(TEAL_LOCAL): scripts/bootstrap-teal.sh
	sh scripts/bootstrap-teal.sh "$(TEAL_VERSION)" "$(@D)"

# Per-module Lua is an intermediate build product; only the bundle is committed.
TEAL_BUILD_DIR := build/teal
TEAL_MODULES := $(patsubst src/kladde/%.tl,$(TEAL_BUILD_DIR)/%.lua,$(TEAL_SOURCES))

# $(call teal_bundle,output.lua): compile every Teal module into $(TEAL_BUILD_DIR)
# and combine them into one bundle (see scripts/bundle.lua).
teal_bundle = mkdir -p $(TEAL_BUILD_DIR); \
	for src in $(TEAL_SOURCES); do \
		log=$$($(TEAL_GEN) -o "$(TEAL_BUILD_DIR)/$$(basename "$$src" .tl).lua" "$$src" 2>&1) || { echo "$$log" >&2; exit 1; }; \
	done; \
	$(LUA) scripts/bundle.lua "$(1)" "$(VERSION)" "$(TEAL_VERSION)" $(TEAL_MODULES)

# Regenerate the committed bundle after changing a Teal source.
teal-gen: teal-version
	@set -e; $(call teal_bundle,kladde.lua); echo "Wrote kladde.lua"
	@set -e; mkdir -p $(TEAL_BUILD_DIR); $(call cli_gen,kladde-cli.lua); chmod +x kladde-cli.lua; echo "Wrote kladde-cli.lua"

# Fail when the committed bundle does not match the Teal sources.
teal-check: teal-version
	@set -e; $(call teal_bundle,$(TEAL_BUILD_DIR)/bundle-check.lua); \
	if ! cmp -s kladde.lua "$(TEAL_BUILD_DIR)/bundle-check.lua"; then \
		diff -u kladde.lua "$(TEAL_BUILD_DIR)/bundle-check.lua" | head -40; \
		echo "kladde.lua is out of date; run 'make teal-gen'." >&2; exit 1; \
	fi; \
	$(call cli_gen,$(TEAL_BUILD_DIR)/cli-check.lua); \
	if ! cmp -s kladde-cli.lua "$(TEAL_BUILD_DIR)/cli-check.lua"; then \
		diff -u kladde-cli.lua "$(TEAL_BUILD_DIR)/cli-check.lua" | head -40; \
		echo "kladde-cli.lua is out of date; run 'make teal-gen'." >&2; exit 1; \
	fi; \
	grep -q ' v$(VERSION) ' kladde.sty || { echo "kladde.sty does not name version $(VERSION)" >&2; exit 1; }; \
	grep -q '"version": "$(VERSION)"' editors/agents/.claude-plugin/plugin.json \
		|| { echo "editors/agents/.claude-plugin/plugin.json does not name version $(VERSION)" >&2; exit 1; }

latex-smoke:
	cd tests/latex-smoke && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -recorder -interaction=nonstopmode -halt-on-error main.tex
	cd tests/latex-smoke && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -recorder -interaction=nonstopmode -halt-on-error main.tex
	grep -Eq '^INPUT (\./)?content\.md$$' tests/latex-smoke/main.fls
	cd tests/latex-smoke && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -file-line-error -interaction=nonstopmode -halt-on-error layout.tex
	cd tests/latex-smoke && texlua ../../kladde-cli.lua --explain-log layout.log 2>&1 | grep -Fq 'wide.md:3:1: warning: [layout] Overfull \hbox ('
	grep -Eq '^INPUT (\./)?chapter\.md$$' tests/latex-smoke/main.fls
	! grep -Eq '^INPUT (\./)?excluded\.md$$' tests/latex-smoke/main.fls
	grep -Fq '\subsection{Smoke}' tests/latex-smoke/kladde-output/content_*.tex
	grep -Fq '\textbf{single}' tests/latex-smoke/kladde-output/content_*.tex
	grep -Fq '\textit{group}' tests/latex-smoke/kladde-output/content_*.tex
	$(LUA) tests/check_links_pdf.lua
	$(LUA) tests/check_footnotes.lua
	cd tests/latex-smoke && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -interaction=nonstopmode -halt-on-error pandoc.tex
	cd tests/latex-smoke && biber --quiet pandoc
	cd tests/latex-smoke && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -interaction=nonstopmode -halt-on-error pandoc.tex
	cd tests/latex-smoke && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -interaction=nonstopmode -halt-on-error pandoc.tex
	$(LUA) tests/check_pandoc.lua

latex-lecture: lecture-handout lecture-slides lecture-blocks
	cd tests/lecture && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -interaction=nonstopmode -halt-on-error annotations.tex
	cd tests/lecture && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -interaction=nonstopmode -halt-on-error -jobname=annotations-instructor '\def\LectureInstructor{}\input{annotations.tex}'
	cd tests/lecture && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -interaction=nonstopmode -halt-on-error -jobname=annotations-handout '\def\LectureHandout{}\input{annotations.tex}'
	cd tests/lecture && sh check-pdfs.sh

lecture-handout: LECTURE_JOB = handout
lecture-slides: LECTURE_JOB = slides
lecture-blocks: LECTURE_JOB = blocks
lecture-handout lecture-slides lecture-blocks:
	cd tests/lecture && TEXINPUTS=.:$(CURDIR): LUAINPUTS=$(CURDIR): lualatex -recorder -interaction=nonstopmode -halt-on-error $(LECTURE_JOB).tex

# End-to-end tests of the texlua CLI (needs latexmk, LuaLaTeX and pdftotext).
cli-texlua:
	$(TEXLUA) tests/cli_texlua.lua

# Link the CLI from this checkout as $(BINDIR)/kladde. The script finds
# kladde.sty, kladde.lua and templates/ beside its link target.
PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin
install-cli: kladde-cli.lua
	@mkdir -p "$(BINDIR)"
	@ln -sf "$(CURDIR)/kladde-cli.lua" "$(BINDIR)/kladde"
	@echo "Linked $(BINDIR)/kladde -> $(CURDIR)/kladde-cli.lua"

uninstall-cli:
	@if [ -L "$(BINDIR)/kladde" ] && [ "$$(readlink "$(BINDIR)/kladde")" = "$(CURDIR)/kladde-cli.lua" ]; then \
		rm "$(BINDIR)/kladde"; echo "Removed $(BINDIR)/kladde"; \
	else echo "$(BINDIR)/kladde is not a link to this checkout; left alone."; fi

# Install the TeX Live archive into a TEXMFHOME under dist/ and run the CLI
# tests against the installed command, outside this checkout's search paths.
CLI_DIST_CHECK_DIR := $(abspath $(DIST_DIR)/cli-dist-check)
cli-dist-check: $(DIST_ARCHIVE)
	@set -e; \
	check="$(CLI_DIST_CHECK_DIR)"; \
	mkdir -p "$$check/bin"; \
	xz -dc "$(DIST_ARCHIVE)" | tar -C "$$check" -xf -; \
	ln -sf "$$check/texmf-dist/scripts/kladde/kladde-cli.lua" "$$check/bin/kladde"; \
	export TEXMFHOME="$$check/texmf-dist" TEXINPUTS= LUAINPUTS=; \
	"$$check/bin/kladde" --version; \
	$(TEXLUA) "$(CURDIR)/tests/cli_texlua.lua" "$$check/bin/kladde"

dist: teal-check
	$(MAKE) test
	$(MAKE) "$(DIST_ARCHIVE)"

overleaf-zip: $(OVERLEAF_ARCHIVE)


# The documentation folder of both archives; it fails when a shipped page
# links to a file that is not shipped.
doc-tree: $(DOC_FILES) tests/doc_links.lua
	@rm -rf "$(DOC_BUILD_DIR)"
	@for file in $(DOC_FILES); do \
		mkdir -p "$(DOC_BUILD_DIR)/$$(dirname "$$file")" && cp "$$file" "$(DOC_BUILD_DIR)/$$file" || exit 1; \
	done
	@$(LUA) tests/doc_links.lua "$(DOC_BUILD_DIR)" $(DOC_MARKDOWN)

$(DIST_ARCHIVE): kladde.sty kladde.lua kladde-cli.lua $(wildcard templates/*.tex) $(DOC_FILES) tests/doc_links.lua
	@$(MAKE) --no-print-directory doc-tree
	@mkdir -p "$(DIST_BUILD_DIR)/texmf-dist/tex/latex/kladde"
	@mkdir -p "$(DIST_BUILD_DIR)/texmf-dist/scripts/kladde"
	@rm -rf "$(DIST_BUILD_DIR)/texmf-dist/doc/lualatex/kladde"
	@mkdir -p "$(DIST_BUILD_DIR)/texmf-dist/doc/lualatex"
	@mkdir -p "$(DIST_BUILD_DIR)/tlpkg/tlpobj"
	@cp kladde.sty "$(DIST_BUILD_DIR)/texmf-dist/tex/latex/kladde/"
	@cp kladde.lua kladde-cli.lua "$(DIST_BUILD_DIR)/texmf-dist/scripts/kladde/"
	@cp templates/*.tex "$(DIST_BUILD_DIR)/texmf-dist/tex/latex/kladde/"
	@cp -R "$(DOC_BUILD_DIR)" "$(DIST_BUILD_DIR)/texmf-dist/doc/lualatex/kladde"
	@{ \
		echo "name $(PACKAGE)"; \
		echo "category Package"; \
		echo "revision $(REVISION)"; \
		echo "shortdesc Markdown-like fragments for LuaLaTeX documents"; \
		echo "longdesc Kladde reads Markdown-like .md files during LuaLaTeX compilation,"; \
		echo "longdesc converts the supported LaTeX-oriented subset to TeX, and inputs"; \
		echo "longdesc the generated file back into the document."; \
		echo "depend latex"; \
		echo "depend luacode"; \
		echo "depend kvoptions"; \
		echo "depend ulem"; \
		echo "depend tools"; \
		echo "depend tabulary"; \
		echo "depend adjustbox"; \
		echo "depend pgf"; \
		echo "depend booktabs"; \
		echo "runfiles size=1"; \
		find "$(DIST_BUILD_DIR)/texmf-dist/tex" "$(DIST_BUILD_DIR)/texmf-dist/scripts" -type f | LC_ALL=C sort | sed 's#^$(DIST_BUILD_DIR)/# #'; \
		echo "docfiles size=1"; \
		find "$(DIST_BUILD_DIR)/texmf-dist/doc" -type f | LC_ALL=C sort | sed 's#^$(DIST_BUILD_DIR)/# #'; \
		echo "catalogue-license mit"; \
		echo "catalogue-version $(VERSION)"; \
	} > "$(DIST_BUILD_DIR)/tlpkg/tlpobj/$(PACKAGE).tlpobj"
	@COPYFILE_DISABLE=1 tar -C "$(DIST_BUILD_DIR)" -cf - texmf-dist tlpkg | xz -9e > "$(DIST_ARCHIVE)"
	@echo "Built $(DIST_ARCHIVE)"

# kladde.sty and kladde.lua belong at the top of the Overleaf project; the
# documentation stays together in kladde-doc/, so its links work there too.
$(OVERLEAF_ARCHIVE): kladde.sty kladde.lua $(DOC_FILES) tests/doc_links.lua
	@$(MAKE) --no-print-directory doc-tree
	@rm -rf "$(OVERLEAF_BUILD_DIR)" "$(OVERLEAF_ARCHIVE)"
	@mkdir -p "$(OVERLEAF_BUILD_DIR)"
	@cp kladde.sty kladde.lua LICENSE "$(OVERLEAF_BUILD_DIR)/"
	@cp -R "$(DOC_BUILD_DIR)" "$(OVERLEAF_BUILD_DIR)/kladde-doc"
	@cd "$(OVERLEAF_BUILD_DIR)" && zip -qr "$(abspath $(OVERLEAF_ARCHIVE))" kladde.sty kladde.lua LICENSE kladde-doc
	@echo "Built $(OVERLEAF_ARCHIVE)"

tlmgr-install-dry-run: dist
	@if [ ! -f "$(TLMGR_USER_TREE)/tlpkg/texlive.tlpdb" ]; then \
		tlmgr --usermode --usertree "$(TLMGR_USER_TREE)" init-usertree; \
	fi
	tlmgr --usermode --usertree "$(TLMGR_USER_TREE)" install --dry-run --file "$(DIST_ARCHIVE)"

clean-dist:
	rm -rf "$(DIST_DIR)"
