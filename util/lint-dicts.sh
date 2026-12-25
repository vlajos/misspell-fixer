#!/bin/bash -x

# Sorts the dictionaries and removes the entries which are already listed
# in safe.0 from the other ones. The optional argument is the directory
# of the dictionaries.

# The order must not depend on the locale of the machine.
export LC_ALL=C

dict_dir=${1:-dict}
tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/misspell-fixer-lint.XXXXXX") || exit 1
trap 'rm -rf "$tmp_dir"' EXIT
processed=$tmp_dir/already-processed.dict

function remove_duplications {
    local actual=$1
    sort -u "$processed" > "$processed.su"
    sort -u "$dict_dir/$actual.dict" > "$tmp_dir/$actual.dict.su"
    comm -23 "$tmp_dir/$actual.dict.su" "$processed.su" \
        > "$dict_dir/$actual.dict"
    mv "$processed.su" "$processed"
}

sort -u "$dict_dir/safe.0.dict" >"$processed"
cp "$processed" "$dict_dir/safe.0.dict"

for i in safe.1 safe.2 safe.3 not-so-safe gb-to-us; do
    remove_duplications $i
done
