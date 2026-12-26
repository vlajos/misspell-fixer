#!/bin/bash -x

# Sorts the dictionaries and removes the entries which are already listed
# in an earlier one. Their order is safe.0, safe.1, safe.2, safe.3,
# not-so-safe, gb-to-us. The optional argument is the directory of the
# dictionaries.

# The order must not depend on the locale of the machine.
export LC_ALL=C

dict_dir=${1:-dict}
tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/misspell-fixer-lint.XXXXXX") || exit 1
trap 'rm -rf "$tmp_dir"' EXIT
processed=$tmp_dir/already-processed.dict

function remove_duplications {
    local actual=$1
    sort -u "$dict_dir/$actual.dict" > "$tmp_dir/$actual.dict.su"
    comm -23 "$tmp_dir/$actual.dict.su" "$processed" \
        > "$dict_dir/$actual.dict"
    # the later dictionaries are compared with this one too
    sort -u "$processed" "$tmp_dir/$actual.dict.su" > "$processed.su"
    mv "$processed.su" "$processed"
}

sort -u "$dict_dir/safe.0.dict" >"$processed"
cp "$processed" "$dict_dir/safe.0.dict"

for i in safe.1 safe.2 safe.3 not-so-safe gb-to-us; do
    remove_duplications $i
done
