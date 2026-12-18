#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d ".checks.XXXXXXXX")
export TMPDIR="$PWD/$work"
trap 'rm -rf "$work"' EXIT
for case_name in test_rules test_spans; do
    "${CC:-cc}" -std=c11 -Wall -Wextra -Wpedantic -Werror -IBeleef/Rules/include \
        Beleef/Rules/FieldRules.c "Checks/$case_name.c" -lm -o "$work/$case_name"
    "$work/$case_name"
done
python3 -B Checks/test_replay.py
python3 -B Checks/check_pdf.py
python3 -B Checks/check_project.py
if [ "$#" -gt 0 ]; then
    python3 -B Checks/check_legacy_samples.py "$@"
    python3 -B Checks/check_field_rules_samples.py "$@"
fi
