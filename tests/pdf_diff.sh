#!/bin/sh
# Pixel comparison for a project of your own that builds PDFs with Kladde:
# build it once with the Kladde at a git revision and once with this
# checkout, render every page and compare the images.
#
#   sh tests/pdf_diff.sh REVISION PROJECT "TARGETS"
#
# make pdf-diff runs it with the settings from local.mk (see the Makefile).
# The project is copied to tests/tmp/pdf-diff twice and built there with
# make KLADDE_DIR=... $PDF_MAKEFLAGS TARGETS, after $PDF_CLEAN has removed
# old build output from the copy. TARGETS are the PDFs, relative to the
# project. Needs pdftoppm (Poppler).
set -eu
revision=$1 project=$2 targets=$3
root=$(pwd)
work=$root/tests/tmp/pdf-diff
rm -rf "$work"
mkdir -p "$work/base-kladde"
git show "$revision:kladde.lua" > "$work/base-kladde/kladde.lua"
git show "$revision:kladde.sty" > "$work/base-kladde/kladde.sty"

for side in base new; do
	if [ "$side" = base ]; then kladde=$work/base-kladde; else kladde=$root; fi
	copy=$work/$side-project
	mkdir -p "$copy"
	(cd "$project" && tar --exclude .git -cf - .) | (cd "$copy" && tar -xf -)
	(cd "$copy" && sh -c "${PDF_CLEAN:-true}")
	# shellcheck disable=SC2086
	if ! (cd "$copy" && make KLADDE_DIR="$kladde" ${PDF_MAKEFLAGS:-} $targets) > "$work/$side-build.log" 2>&1; then
		echo "building $project with the $side Kladde failed; see $work/$side-build.log" >&2
		exit 1
	fi
	mkdir -p "$work/$side-pages"
	for target in $targets; do
		pdftoppm -r 60 -png "$copy/$target" "$work/$side-pages/$(basename "$target" .pdf)"
	done
	(cd "$work/$side-pages" && for page in *.png; do echo "$(cksum < "$page" | cut -d' ' -f1) $page"; done) \
		> "$work/$side.pages"
done

pages=$(wc -l < "$work/new.pages" | tr -d ' ')
if diff "$work/base.pages" "$work/new.pages" > "$work/pages.diff"; then
	echo "pdf-diff: all $pages pages identical to $revision"
else
	echo "pdf-diff: pages differ from $revision (images in $work/base-pages and $work/new-pages):" >&2
	grep '^[<>]' "$work/pages.diff" | sed 's/^[<>] [0-9]* //' | sort -u >&2
	exit 1
fi
