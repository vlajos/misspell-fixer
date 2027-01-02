function prepare_rules_for_prefiltering {
    local tab=$'\t'
    "$GREP"\
        -vh\
        'bin/sed'\
        $enabled_rules\
        >"$tmpfile.prepared.sed.all_rules"
    # The rules by the text which the search reports for them: the key
    # of the rule without its boundaries. A rule is looked up by this
    # whole text, never by a part of it.
    awk '{
        key = $0
        sub(/^s\//, "", key)
        sub(/\/.*/, "", key)
        gsub(/\\[bB]/, "", key)
        print key "\t" $0
    }' "$tmpfile.prepared.sed.all_rules"|\
        rules_for_this_sed >"$tmpfile.prepared.rules_by_key"
    # The rule keys: the text between "s/" and the next "/".
    sed\
        -e 's/^s\///'\
        -e 's/\/.*//'\
        "$tmpfile.prepared.sed.all_rules"\
        >"$tmpfile.prepared.keys"
    # 1. substring rules: no \b at all.
    "$GREP"\
        -v '\\b'\
        "$tmpfile.prepared.keys"\
        >"$tmpfile.prepared.grep.patterns"
    # 2. whole word rules: \b on both ends. (A typo which ends with a
    # character which is not part of a word has \B as its end: no
    # character of a word follows it. grep -w looks for the same.)
    "$GREP"\
        '^\\b.*\\[bB]$'\
        "$tmpfile.prepared.keys"|\
        sed -e 's/\\[bB]//g'\
        >"$tmpfile.prepared.grep.patterns.word_limited"
    # 3. one sided rules: \b on one end only. (The \b is kept.)
    "$GREP"\
        '\\b'\
        "$tmpfile.prepared.keys"|\
        "$GREP" -v '^\\b.*\\[bB]$'\
        >"$tmpfile.prepared.grep.patterns.one_sided"

    if [[ $opt_identifiers = 1 ]]; then
        prepare_rules_for_identifiers
    fi

    decide_narrowing
    if [[ $narrow = 1 ]]; then
        # "simple" patterns consist of word characters only, so they can
        # be looked up in the vocabulary of the target files.
        # The few "complex" ones (with a hyphen or a space in them) can not.
        "$GREP" -v '[^A-Za-z0-9_]' "$tmpfile.prepared.grep.patterns.word_limited"|\
            LC_ALL=C sort -u >"$tmpfile.prepared.narrow.word_limited.simple"
        # complex whole word patterns are keyed by their leading word:
        "$GREP" '[^A-Za-z0-9_]' "$tmpfile.prepared.grep.patterns.word_limited"|\
            sed -e "s/^\([A-Za-z0-9_]*\).*/\1${tab}&/"|\
            LC_ALL=C sort -u >"$tmpfile.prepared.narrow.word_limited.complex"
        "$GREP" -v '[^A-Za-z0-9_]' "$tmpfile.prepared.grep.patterns"\
            >"$tmpfile.prepared.narrow.patterns.simple"
        "$GREP" '[^A-Za-z0-9_]' "$tmpfile.prepared.grep.patterns"\
            >"$tmpfile.prepared.narrow.patterns.complex"
        # one sided rules become a sed script printing "token<TAB>key"
        # for every vocabulary token they would change.
        while IFS= read -r key; do
            case $key in
                '\b'*)
                    key=${key#'\b'}
                    printf '/^%s/{\nh\ns/$/%s%s/p\ng\n}\n' "$key" "$tab" "$key"
                ;;
                *)
                    key=${key%'\b'}
                    printf '/%s$/{\nh\ns/$/%s%s/p\ng\n}\n' "$key" "$tab" "$key"
                ;;
            esac
        done <"$tmpfile.prepared.grep.patterns.one_sided"\
            >"$tmpfile.prepared.narrow.one_sided.sed"
    fi
}

# Narrowing: instead of searching the files for every rule, first collect
# the vocabulary of the files (their distinct words), keep only the rules
# which can match at least one of those words, and search the files only
# for the remaining few. Collecting the vocabulary has a fixed cost, so
# by default (auto) a GNU grep or an ugrep handles the small rule sets
# directly. MISSPELL_FIXER_NARROW=1 or 0 forces one of the ways.
function decide_narrowing {
    local narrow_above=3000
    narrow=${MISSPELL_FIXER_NARROW:-auto}
    if [[ $narrow != 0 && $narrow != 1 ]]; then
        narrow=1
        # (For the identifiers the words are collected anyway.)
        if [[ $opt_identifiers != 1 ]] &&\
            "$GREP" --version 2>/dev/null|\
            head -1|\
            "$GREP" -q -e 'GNU grep' -e 'ugrep'
        then
            local pattern_count
            pattern_count=$(wc -l <"$tmpfile.prepared.keys")
            if [[ $pattern_count -le $narrow_above ]]; then
                narrow=0
            fi
        fi
    fi
    export narrow
}

# The names of the files are handled line by line, so a name with a
# newline in it would be read as two names: the file would not be found,
# and another file could be processed in its place. Such files (and the
# directories named like this) are skipped with a warning.
function list_files_from_find {
    local newline=$'\n'
    local warning='misspell-fixer: !! Skipping it because of the newline'
    warning+=' in its name:'
    find\
        "${directories[@]}"\
        "${cmd_part_ignore[@]}"\
        -path "*$newline*" -prune\
        \( -exec bash -c 'echo "$1 $(printf %q "$2")" >&2'\
            _ "$warning" '{}' \; -o -true \) -o\
        -type f\
        -and \( "${opt_name_filter[@]}" \)\
        $cmd_size\
        -print
}

function list_files_from_last_iteration {
    cat "$1"
}

function prefilter_progress_none {
    cat >/dev/null
}

function prefilter_progress_dots {
    while IFS= read -r -d '' filename; do
        echo -n "." >&2
    done
}

# Runs the grep on the listed files, 100 files at once. The parallel
# greps (-P) must not write into the same output: a grep writes whole
# blocks and not whole lines, so the records of one grep were cut by the
# records of another one, and the files of the cut records were not
# fixed. Each of them writes into a file of its own.
# A grep ends with 1 when it found nothing: that is fine. It failed when
# it ends with 2 or more, or when it has an error message: an ugrep ends
# with 0 when it could not read a file, but found something in another
# one. That, and a failing xargs, is the return code here.
function grep_file_list {
    local file_list=$1
    shift
    local status=0
    local work
    work=$(mktemp -d "$tmpfile.grep.XXXXXX")
    # (A process id can be used again, but not by two greps running at
    # the same time, so the outputs are appended.)
    xargs\
        <"$file_list"\
        -0\
        $cmd_part_parallelism\
        -n 100\
        bash -c 'work=$1
            shift
            "$@" >>"$work/output.$$" 2>>"$work/errors.$$"
            [[ $? -lt 2 ]]'\
            _ "$work"\
            "$GREP"\
                "${grep_match_options[@]}"\
                "$@"
    status=$?
    find "$work" -type f -name 'output.*' -exec cat {} +
    if [[ -n $(find "$work" -type f -name 'errors.*' -size +0) ]]; then
        find "$work" -type f -name 'errors.*' -exec cat {} + >&2
        status=1
    fi
    rm -rf "$work"
    return $status
}

# Searches the listed files for the whole words of the pattern file.
# An older ugrep (3.7) misses some of the whole words with -w, when
# other patterns are the starts of them (the test has three such typos,
# the middle one is not found). It finds them when the boundaries
# are parts of the patterns, so an ugrep gets them like that: the start
# of a word before the pattern, and after it the end of the word, or no
# character of a word when the pattern ends with another kind of
# character. (That is what -w means for the other greps.)
function grep_whole_words {
    local file_list=$1
    local patterns=$2
    if [[ $grep_is_ugrep != 1 ]]; then
        grep_file_list "$file_list" -F -w -f "$patterns"
        return
    fi
    awk '{
        # the characters with a meaning in a pattern are only characters
        gsub(/[][\\.*^$+?(){}|]/, "\\\\&")
        if ($0 ~ /[A-Za-z0-9_]$/) {
            print "\\<" $0 "\\>"
        } else {
            print "\\<" $0 "\\B"
        }
    }' "$patterns" >"$patterns.with_boundaries"
    grep_file_list "$file_list" -f "$patterns.with_boundaries"
    local status=$?
    rm -f "$patterns.with_boundaries"
    return $status
}

# The vocabulary of the listed files: their distinct words.
function collect_vocabulary {
    local file_list=$1
    local vocabulary=$2

    # A file may end without a newline, and then its last word would be
    # read as one word with the first word of the next file. So a file
    # of one newline is read after every file.
    echo >"$tmpfile.prepared.newline"
    tr '\0' '\n' <"$file_list"|\
        NEWLINE_FILE=$tmpfile.prepared.newline\
            awk '{ print; print ENVIRON["NEWLINE_FILE"] }'|\
        tr '\n' '\0'|\
        xargs -0 cat 2>/dev/null|\
        LC_ALL=C tr -cs 'A-Za-z0-9_' '\n'|\
        LC_ALL=C sort -u >"$vocabulary"
}

# The rules which can fix a part of an identifier, as
# "kind<TAB>typo<TAB>fix". The kinds: W is a whole word rule, P fixes the
# start of a word, S fixes the end of a word. Only the rules of letters
# are used: a fix with a space or with an apostrophe in it would break
# the identifier. (The rules without word boundaries find their typos in
# the identifiers without this.)
function prepare_rules_for_identifiers {
    awk '{
        if (substr($0, 1, 2) != "s/" || substr($0, length($0) - 1) != "/g") {
            next
        }
        if (split(substr($0, 3, length($0) - 4), parts, "/") != 2) {
            next
        }
        typo = parts[1]
        fix = parts[2]
        if (fix !~ /^[A-Za-z]+$/) {
            next
        }
        if (typo ~ /^\\b[A-Za-z]+\\b$/) {
            print "W\t" substr(typo, 3, length(typo) - 4) "\t" fix
        } else if (typo ~ /^\\b[A-Za-z]+$/) {
            print "P\t" substr(typo, 3) "\t" fix
        } else if (typo ~ /^[A-Za-z]+\\b$/) {
            print "S\t" substr(typo, 1, length(typo) - 2) "\t" fix
        }
    }' "$tmpfile.prepared.sed.all_rules"\
        >"$tmpfile.prepared.identifier.rules"
}

# The identifiers (-I): a rule with word boundaries does not find its
# typo in the middle of "some_typo_here" or of "someTypoHere", because
# the whole identifier is one word for grep and for sed. So the words of
# the files are cut into their parts: at the underscores, at the digits
# and where the case changes ("some", "Typo", "Here", or "HTTP" and
# "Server"). When a rule fixes a part, a rule is made for the whole
# identifier: its typo is the identifier, its fix is the identifier with
# the fixed part. These rules are looked for and used as the other whole
# word rules. They are printed here as "identifier<TAB>rule".
#
# A part is fixed only when
# - it has at least five letters (the shorter ones are mostly
#   abbreviations, which only look like the typos of short words),
# - its fix has the same case as the part itself (lower case, upper case
#   or capitalised), so the identifier keeps its style.
# A rule for the start of a word is not used for the first part, and a
# rule for the end of a word is not used for the last one: those rules
# match there by themselves.
function derive_rules_for_identifiers {
    local vocabulary=$1

    sed -n\
        -e 's/\([a-z]\)\([A-Z]\)/\1 \2/g'\
        -e 's/\([A-Z]\)\([A-Z][a-z]\)/\1 \2/g'\
        -e 's/[_0-9][_0-9]*/ & /g'\
        -e '/ /p'\
        "$vocabulary"|\
    MISSPELL_FIXER_RULES=$tmpfile.prepared.identifier.rules\
    LC_ALL=C awk '
        function case_of(text) {
            if (text ~ /^[a-z]+$/) {
                return "lower"
            }
            if (text ~ /^[A-Z]+$/) {
                return "upper"
            }
            if (text ~ /^[A-Z][a-z]+$/) {
                return "capitalised"
            }
            return "mixed"
        }
        # The fix of a part by the rules of one kind, or the part itself.
        # These rules are listed by the first (or by the last) three
        # letters of their typos.
        function fixed_by(rules, part, at_start,    count, i, typo, list) {
            count = split(rules, list, " ")
            for (i = 1; i <= count; i++) {
                typo = typos[list[i]]
                if (length(typo) > length(part)) {
                    continue
                }
                if (at_start) {
                    if (substr(part, 1, length(typo)) == typo) {
                        return fixes[list[i]] substr(part, length(typo) + 1)
                    }
                } else if (substr(part, length(part) - length(typo) + 1)\
                    == typo)
                {
                    return substr(part, 1, length(part) - length(typo))\
                        fixes[list[i]]
                }
            }
            return part
        }
        BEGIN {
            shortest = 5
            rules = ENVIRON["MISSPELL_FIXER_RULES"]
            while ((getline line < rules) > 0) {
                split(line, rule, "\t")
                if (rule[1] == "W") {
                    whole[rule[2]] = rule[3]
                    continue
                }
                count++
                typos[count] = rule[2]
                fixes[count] = rule[3]
                if (rule[1] == "P") {
                    start = substr(rule[2], 1, 3)
                    for_start[start] = for_start[start] " " count
                } else {
                    end = substr(rule[2], length(rule[2]) - 2)
                    for_end[end] = for_end[end] " " count
                }
            }
        }
        {
            identifier = ""
            fixed = ""
            for (i = 1; i <= NF; i++) {
                part = $i
                identifier = identifier part
                fix = part
                if (length(part) >= shortest && part ~ /^[A-Za-z]+$/) {
                    if (part in whole) {
                        fix = whole[part]
                    } else {
                        start = substr(part, 1, 3)
                        end = substr(part, length(part) - 2)
                        if (i > 1 && (start in for_start)) {
                            fix = fixed_by(for_start[start], part, 1)
                        }
                        if (fix == part && i < NF && (end in for_end)) {
                            fix = fixed_by(for_end[end], part, 0)
                        }
                    }
                    if (case_of(fix) != case_of(part)) {
                        fix = part
                    }
                }
                fixed = fixed fix
            }
            if (fixed != identifier) {
                print identifier "\ts/\\b" identifier "\\b/" fixed "/g"
            }
        }
    '|\
        rules_for_this_sed
}

function narrow_rules_to_vocabulary {
    local narrow_tmp=$1
    local tab=$'\t'

    # whole word rules: the patterns which are words of the vocabulary.
    LC_ALL=C comm -12\
        "$narrow_tmp.vocabulary"\
        "$tmpfile.prepared.narrow.word_limited.simple"\
        >"$narrow_tmp.word_limited"
    LC_ALL=C join -t "$tab"\
        "$narrow_tmp.vocabulary"\
        "$tmpfile.prepared.narrow.word_limited.complex"|\
        cut -f 2 >>"$narrow_tmp.word_limited"
    "$GREP" "^$tab" "$tmpfile.prepared.narrow.word_limited.complex"|\
        cut -f 2 >>"$narrow_tmp.word_limited"

    # substring rules: the patterns which are part of a vocabulary word.
    cp "$tmpfile.prepared.narrow.patterns.complex" "$narrow_tmp.patterns"
    if [[ -s "$tmpfile.prepared.narrow.patterns.simple" ]]; then
        "$GREP" -F -o\
            -f "$tmpfile.prepared.narrow.patterns.simple"\
            "$narrow_tmp.vocabulary"|\
            LC_ALL=C sort -u >>"$narrow_tmp.patterns"
    fi

    # one sided rules: "token<TAB>key" for each word they would change.
    sed -n\
        -f "$tmpfile.prepared.narrow.one_sided.sed"\
        "$narrow_tmp.vocabulary"|\
        LC_ALL=C sort -u >"$narrow_tmp.one_sided.map"
    cut -f 1 "$narrow_tmp.one_sided.map"|\
        LC_ALL=C sort -u >"$narrow_tmp.one_sided.tokens"
}

# An ugrep reads a file which starts with the byte order mark of UTF-16
# (or of UTF-32) in that encoding, so it finds the typos of such a file.
# sed works with bytes, it can not fix them: every real run ended with 1
# because of such a file. (The other greps do not find these typos.)
# The matches of these files are left out, with a warning.
function drop_matches_of_other_encodings {
    if [[ $grep_is_ugrep != 1 ]]; then
        cat
        return
    fi
    LC_ALL=C awk '
        {
            # "filename:line:pattern", the file name can have colons
            file = $0
            sub(/:[0-9]+:[^:]*$/, "", file)
            if (!(file in fixable)) {
                first = ""
                getline first < file
                close(file)
                mark = substr(first, 1, 2)
                fixable[file] = !(mark == "\377\376" || mark == "\376\377")
                if (!fixable[file]) {
                    print "misspell-fixer: !! Skipping it because it is"\
                        " not a file of bytes (UTF-16 or UTF-32): " file\
                        >"/dev/stderr"
                }
            }
            if (fixable[file]) {
                print
            }
        }
    '
}

# The lists of the files and of the matches are text for every grep
# here (-a): a file name does not have to be valid in the encoding which
# the grep expects. Without that one such name made the whole list a
# "binary file", and nothing was fixed.
function execute_prefiltering {
    local file_lister_function=$1
    local iteration_tmp_file=$2
    local previously_matched_files=$3
    local file_list=$iteration_tmp_file.file_list
    local narrow_tmp=$iteration_tmp_file.narrow
    local tab=$'\t'

    "$file_lister_function"\
        "$previously_matched_files"|\
        grep -a -Fvx -f "$tmpfile.git.ignore"|\
        tr '\n' '\0' >"$file_list"
    if [[ ${PIPESTATUS[0]} != 0 ]]; then
        # (A missing or an unreadable target for example. The files which
        # were listed are still processed.)
        warning "!! The listing of the target files failed (see the"\
            "message above), so not every file was checked."
        file_listing_failed=1
    fi
    $prefilter_progress_function <"$file_list"

    local patterns=$tmpfile.prepared.grep.patterns
    local patterns_word_limited=$tmpfile.prepared.grep.patterns.word_limited
    if [[ $narrow = 1 || $opt_identifiers = 1 ]]; then
        collect_vocabulary "$file_list" "$narrow_tmp.vocabulary"
    fi
    if [[ $narrow = 1 ]]; then
        narrow_rules_to_vocabulary "$narrow_tmp"
        patterns=$narrow_tmp.patterns
        patterns_word_limited=$narrow_tmp.word_limited
    fi
    if [[ $opt_identifiers = 1 ]]; then
        # The rules of the identifiers of these files, and the
        # identifiers themselves among the whole words to look for.
        derive_rules_for_identifiers "$narrow_tmp.vocabulary"\
            >"$iteration_tmp_file.identifier.rules_by_key"
        cut -f 1 "$iteration_tmp_file.identifier.rules_by_key"|\
            cat "$patterns_word_limited" - |\
            LC_ALL=C sort -u >"$iteration_tmp_file.identifier.word_limited"
        patterns_word_limited=$iteration_tmp_file.identifier.word_limited
    fi

    # The searches run at the same time. A failing one is not the same
    # as one which found nothing, so their return codes are collected.
    local searches=()
    local search
    if [[ -s $patterns ]]; then
        grep_file_list "$file_list" -F -f "$patterns"\
            >"$iteration_tmp_file.part.1" &
        searches+=($!)
    fi
    if [[ -s $patterns_word_limited ]]; then
        grep_whole_words "$file_list" "$patterns_word_limited"\
            >"$iteration_tmp_file.part.2" &
        searches+=($!)
    fi
    if [[ $narrow = 1 ]]; then
        if [[ -s $narrow_tmp.one_sided.tokens ]]; then
            # find the words, then report them under the key of their rule.
            (
                set -o pipefail
                grep_whole_words "$file_list"\
                    "$narrow_tmp.one_sided.tokens"|\
                sed -e "s/^\(.*:[0-9][0-9]*\):\([^:]*\)$/\2${tab}\1/"|\
                LC_ALL=C sort|\
                LC_ALL=C join -t "$tab" - "$narrow_tmp.one_sided.map"|\
                sed -e "s/^[^${tab}]*${tab}\(.*\)${tab}\([^${tab}]*\)$/\1:\2/"\
                >"$iteration_tmp_file.part.3"
            ) &
            searches+=($!)
        fi
    elif [[ -s $tmpfile.prepared.grep.patterns.one_sided ]]; then
        grep_file_list "$file_list"\
            -E -f "$tmpfile.prepared.grep.patterns.one_sided"\
            >"$iteration_tmp_file.part.3" &
        searches+=($!)
    fi
    local failed=0
    for search in "${searches[@]}"; do
        if ! wait "$search"; then
            failed=1
        fi
    done
    if [[ $failed = 1 ]]; then
        # (The matches which were found are still processed.)
        warning "!! The search failed for a part of the files (see the"\
            "message above), so not every file was checked."
        search_failed=1
    fi
    cat\
        "$iteration_tmp_file.part.1"\
        "$iteration_tmp_file.part.2"\
        "$iteration_tmp_file.part.3"\
        2>/dev/null|\
    LC_ALL=C sort\
        -u\
        |\
    "$GREP" -a ':' |\
    drop_matches_of_other_encodings\
        >"$iteration_tmp_file.matches.all"
    rm -f\
        "$iteration_tmp_file.part.1"\
        "$iteration_tmp_file.part.2"\
        "$iteration_tmp_file.part.3"\
        "$file_list"\
        "$iteration_tmp_file.identifier.word_limited"\
        "$narrow_tmp.vocabulary"\
        "$narrow_tmp.word_limited"\
        "$narrow_tmp.patterns"\
        "$narrow_tmp.one_sided.map"\
        "$narrow_tmp.one_sided.tokens"
}

function apply_whitelist_on_prefiltered_list {
    local iteration_tmp_file=$1
    local matches=$iteration_tmp_file.matches.all
    local ignored=$tmpfile.ignored_by_their_lines

    if [[ -s "$opt_whitelist_filename" ]]; then
        warning "Skipping whitelisted entries based"\
            "on $opt_whitelist_filename."
        "$GREP"\
            -a\
            -v\
            -f "$opt_whitelist_filename"\
            "$matches"\
            >"$matches.only_non_whitelisted"
        mv "$matches.only_non_whitelisted" "$matches"
    fi
    if [[ -s $ignored ]]; then
        # The matches which an earlier iteration ignored by their lines.
        # Fixing another typo of such a line changes its text, so it
        # would not be recognised anymore, but its number is the same.
        "$GREP" -a -Fxv -f "$ignored" "$matches"\
            >"$matches.only_non_whitelisted"
        mv "$matches.only_non_whitelisted" "$matches"
    fi
    if [[ -s "$opt_ignored_lines_filename" ]]; then
        warning "Skipping ignored lines based"\
            "on $opt_ignored_lines_filename."
        process_matches_with_their_lines\
            filter\
            "$opt_ignored_lines_filename"\
            "$ignored.new"\
            <"$matches"\
            >"$matches.only_non_whitelisted"
        if [[ -f $ignored.new ]]; then
            cat "$ignored.new" >>"$ignored"
            rm "$ignored.new"
        fi
        mv "$matches.only_non_whitelisted" "$matches"
    fi
}

# The entries of the file of the ignored lines are
#     filename<TAB>pattern<TAB>text of the line
# so a match ("filename:line:pattern", read from the standard input) is
# recognised by the text of its line, wherever that line is in the file.
# In the text every run of whitespace is one space, there is none at its
# ends, and a long text is cut (at 200 bytes, but not in the middle of a
# UTF-8 character), so indenting the line again does not matter. The
# entries are compared as they are, they are not patterns.
# $1: "save" prints the entries of the matches which are not among the
#     known entries yet. "filter" prints the matches which are not
#     ignored by the known entries, and writes the ignored ones into $3.
# $2: the file of the known entries.
function process_matches_with_their_lines {
    MISSPELL_FIXER_MODE=$1\
    MISSPELL_FIXER_ENTRIES=$2\
    MISSPELL_FIXER_IGNORED=$3\
    LC_ALL=C awk '
        BEGIN {
            mode = ENVIRON["MISSPELL_FIXER_MODE"]
            entries = ENVIRON["MISSPELL_FIXER_ENTRIES"]
            ignored_matches = ENVIRON["MISSPELL_FIXER_IGNORED"]
            limit = 200
            # The bytes of a UTF-8 character after its first one.
            for (i = 128; i < 192; i++) {
                later_bytes = later_bytes sprintf("%c", i)
            }
            if (entries != "") {
                while ((getline entry < entries) > 0) {
                    # (the file may have the line ends of Windows)
                    sub(/\r$/, "", entry)
                    known[entry] = 1
                }
                close(entries)
            }
        }
        {
            # The file name can have colons in it, so the line and the
            # pattern are taken from the end.
            i = length($0)
            while (i > 0 && substr($0, i, 1) != ":") {
                i--
            }
            rest = substr($0, 1, i - 1)
            j = length(rest)
            while (j > 0 && substr(rest, j, 1) != ":") {
                j--
            }
            file = substr(rest, 1, j - 1)
            number = substr(rest, j + 1) + 0
            match_record[NR] = $0
            match_pattern[NR] = substr($0, i + 1)
            match_file[NR] = file
            match_line[NR] = number
            wanted[file, number] = 1
            if (!(file in last_line)) {
                files[++file_count] = file
                last_line[file] = 0
            }
            if (number > last_line[file]) {
                last_line[file] = number
            }
        }
        END {
            for (f = 1; f <= file_count; f++) {
                file = files[f]
                number = 0
                while (number < last_line[file] &&
                    (getline text < file) > 0)
                {
                    number++
                    if ((file, number) in wanted) {
                        gsub(/[ \t\r\f\v]+/, " ", text)
                        sub(/^ /, "", text)
                        sub(/ $/, "", text)
                        end = limit
                        if (length(text) > limit) {
                            # A UTF-8 character is not cut into two.
                            while (end > 0 && index(later_bytes,\
                                substr(text, end + 1, 1)) > 0)
                            {
                                end--
                            }
                        }
                        texts[file, number] = substr(text, 1, end)
                    }
                }
                close(file)
            }
            for (m = 1; m <= NR; m++) {
                file = match_file[m]
                number = match_line[m]
                if ((file, number) in texts) {
                    entry = file "\t" match_pattern[m] "\t" texts[file, number]
                    if (mode == "save") {
                        if (!(entry in known)) {
                            known[entry] = 1
                            print entry
                        }
                        continue
                    }
                    if (entry in known) {
                        print match_record[m] >ignored_matches
                        continue
                    }
                }
                if (mode != "save") {
                    print match_record[m]
                }
            }
        }
    '
}

# The rules as the sed of this machine reads them. (See the check of the
# word boundaries.) The lines are "text of the match<TAB>rule". The key
# of a rule has \b only as its start or as its end, and it can have \B
# as its end: no character of a word follows it. That sed has nothing
# for \B, so such a rule becomes two rules there: one for another
# character after the typo (that is kept), and one for the end of the
# line.
function rules_for_this_sed {
    if [[ $sed_word_boundaries = bsd ]]; then
        awk '{
            tab = index($0, "\t")
            match_text = substr($0, 1, tab)
            rule = substr($0, tab + 1)
            sub(/^s\/\\b/, "s/[[:<:]]", rule)
            if (match(rule, /\\B\//)) {
                typo = substr(rule, 1, RSTART - 1)
                fix = substr(rule, RSTART + RLENGTH)
                sub(/\/g$/, "", fix)
                print match_text typo "\\([^[:alnum:]_]\\)/" fix "\\1/g"
                print match_text typo "$/" fix "/"
                next
            }
            sub(/\\b\//, "[[:>:]]/", rule)
            print match_text rule
        }'
    else
        cat
    fi
}

function iterate_through_prefiltered_files {
    local iteration=$1
    local iteration_tmp_file=$2

    # A match is "filename:line:pattern". The file name can have colons
    # in it, so the line and the pattern are taken from the end.
    # The rules of these patterns, as "pattern<TAB>rule":
    sed\
        -e 's/^.*:[0-9][0-9]*://'\
        "$iteration_tmp_file.matches.all"|\
    MISSPELL_FIXER_RULES=$tmpfile.prepared.rules_by_key\
    MISSPELL_FIXER_MORE_RULES=$iteration_tmp_file.identifier.rules_by_key\
    LC_ALL=C awk '
        function print_matched(rules,    line) {
            while ((getline line < rules) > 0) {
                if (substr(line, 1, index(line, "\t") - 1) in matched) {
                    print line
                }
            }
        }
        {
            matched[$0] = 1
        }
        END {
            print_matched(ENVIRON["MISSPELL_FIXER_RULES"])
            # the rules made for the identifiers of these files (-I),
            # when there are such rules
            print_matched(ENVIRON["MISSPELL_FIXER_MORE_RULES"])
        }
    ' >"$iteration_tmp_file.sed.matched_rules"
    warning "Iteration $iteration: processing."
    sed\
        -e 's/:[0-9][0-9]*:[^:]*$//'\
        "$iteration_tmp_file.matches.all"|\
    sort -u >"$iteration_tmp_file.matched_files"
    # The file names are passed as arguments (not as part of the command
    # string), so the shell never interprets them.
    tr '\n' '\0' <"$iteration_tmp_file.matched_files"|\
    xargs\
        -0\
        $cmd_part_parallelism\
        -n 1\
        $COVERAGE_WRAPPER\
        bash\
            -c$bash_arg\
            '"$1" "$2" "$3" "$4" 1'\
            _\
            "$loop_function"\
            "$iteration_tmp_file.matches.all"\
            "$iteration_tmp_file.sed.matched_rules"
    rm "$iteration_tmp_file.sed.matched_rules"
    if [[ $opt_dots = 1 ]]; then
        echo >&2
    fi
}

# Returns 0 when nothing was found, or when a real run fixed everything
# it found (so a later iteration found nothing). Returns 1 when typos
# were found by a dry run, or when some of them remained after a real
# run.
function iterate_through_targets {
    local file_lister_function=$1
    local iteration=$2
    local previously_matched_files=$3
    local prev_matches=$4

    local iteration_tmp_file=$tmpfile.$iteration
    local retval=0

    warning "Iteration $iteration: prefiltering."

    execute_prefiltering\
        "$file_lister_function"\
        "$iteration_tmp_file"\
        "$previously_matched_files"

    apply_whitelist_on_prefiltered_list "$iteration_tmp_file"

    if [[ $opt_verbose = 1 ]]; then
        verbose "Results of prefiltering: (filename:line:pattern)"
        cat "$iteration_tmp_file.matches.all" >&2
    fi

    if [[ -s $iteration_tmp_file.matches.all ]]; then
        if [[ $opt_whitelist_save = 1 ]]; then
            warning "Saving found misspells into $opt_ignored_lines_filename."
            process_matches_with_their_lines\
                save\
                "$opt_ignored_lines_filename"\
                <"$iteration_tmp_file.matches.all"\
                >"$iteration_tmp_file.new_entries"
            if [[ -s $opt_ignored_lines_filename &&\
                -n $(tail -c 1 "$opt_ignored_lines_filename") ]]
            then
                # Its last line has no newline at its end: the first new
                # entry would be the rest of that line.
                echo >>"$opt_ignored_lines_filename"
            fi
            if ! cat "$iteration_tmp_file.new_entries"\
                >>"$opt_ignored_lines_filename"
            then
                warning "!! $opt_ignored_lines_filename can not be written"\
                    "(see the message above), so nothing was saved."
                error_code=110
            fi
            rm "$iteration_tmp_file.new_entries"
        else
            iterate_through_prefiltered_files\
                "$iteration"\
                "$iteration_tmp_file"
            retval=1
        fi
    else
        warning "Iteration $iteration: nothing to replace."
    fi
    warning "Iteration $iteration: done."
    if [[\
        $iteration -lt 5 &&\
        -s "$iteration_tmp_file.matches.all" &&\
        $opt_real_run = 1 ]]
    then
        if diff\
            --text\
            -q\
            "$prev_matches"\
            "$iteration_tmp_file.matches.all"\
            >/dev/null
        then
            warning "Iteration $iteration: matchlist is the"\
                "same as in previous iteration..."
        else
            iterate_through_targets\
                list_files_from_last_iteration\
                $((iteration + 1))\
                "$iteration_tmp_file.matched_files"\
                "$iteration_tmp_file.matches.all"
            retval=$?
        fi
    fi
    if [[ -f $iteration_tmp_file.matched_files ]]; then
        rm "$iteration_tmp_file.matched_files"
    fi
    rm -f\
        "$iteration_tmp_file.matches.all"\
        "$iteration_tmp_file.identifier.rules_by_key"
    return $retval
}

function apply_rules_on_one_file {
    local all_matches=$1
    local sed_rules_matched=$2
    local filename=$3
    local inplaceflag=$4

    if [[ $opt_dots = 1 ]]; then
        echo -n "," >&2
    fi

    local sed=('sed')
    if [[ $smart_sed = 1 ]]; then
        # -b is useful on windows, harmless on linux, and only the GNU
        # sed knows it.
        sed=("${sed[@]}" '-b')
    fi
    if [[ $inplaceflag = 1 ]]; then
        if [[ $sed_inplace_takes_argument = 1 ]]; then
            # the suffix of the backup is a separate argument: none
            sed=("${sed[@]}" '-i' '')
        else
            sed=("${sed[@]}" '-i')
        fi
    fi

    "${sed[@]}" -f <(
        # The matches of this file ("filename:line:pattern") give the
        # script: the rules of each pattern for its line. The file name
        # is not a pattern here, it has to be there as it is. A rule is
        # the one of a pattern when that is its whole key: the rule of a
        # longer typo with this one in it is another rule. (It fixed
        # typos which were ignored.)
        MISSPELL_FIXER_FILE=$filename\
        MISSPELL_FIXER_MATCHES=$all_matches\
        MISSPELL_FIXER_RULES=$sed_rules_matched\
        LC_ALL=C awk 'BEGIN {
            prefix = ENVIRON["MISSPELL_FIXER_FILE"] ":"
            matches = ENVIRON["MISSPELL_FIXER_MATCHES"]
            rules = ENVIRON["MISSPELL_FIXER_RULES"]
            while ((getline line < rules) > 0) {
                tab = index(line, "\t")
                pattern = substr(line, 1, tab - 1)
                rule = substr(line, tab + 1)
                if (pattern in rules_of) {
                    rules_of[pattern] = rules_of[pattern] "\n" rule
                } else {
                    rules_of[pattern] = rule
                }
            }
            while ((getline line < matches) > 0) {
                if (substr(line, 1, length(prefix)) != prefix) {
                    continue
                }
                rest = substr(line, length(prefix) + 1)
                colon = index(rest, ":")
                number = substr(rest, 1, colon - 1)
                pattern = substr(rest, colon + 1)
                if (number !~ /^[0-9]+$/ || index(pattern, ":") > 0) {
                    # a match of another file, which has this name as
                    # the start of its own name
                    continue
                }
                if (pattern in rules_of) {
                    count = split(rules_of[pattern], list, "\n")
                    for (i = 1; i <= count; i++) {
                        print number list[i]
                    }
                }
            }
        }'
    ) "$filename"
}
export -f apply_rules_on_one_file

# The diff of a dry run names its work file the same way as a real run
# does: the name of the original file (as diff printed it, maybe quoted)
# with the process id after it.
function print_diff_of_dry_run {
    local diff=$1
    local tab=$'\t'
    local newline=$'\n'
    local original=${diff%%"$newline"*}
    local rest=${diff#*"$newline"}
    local workfile=${rest%%"$newline"*}
    local name=${original#--- }
    name=${name%%"$tab"*}
    if [[ $name = *\" ]]; then
        name=${name%\"}.$$\"
    else
        name=$name.$$
    fi
    if [[ $workfile = *"$tab"* ]]; then
        name=$name$tab${workfile#*"$tab"}
    fi
    echo "$original"
    echo "+++ $name"
    echo "${rest#*"$newline"}"
}
export -f print_diff_of_dry_run

function decorate_one_iteration {
    local all_matches=$1
    local sed_rules_matched=$2
    local filename=$3
    # Passed, but not used at the moment:
    #local inplace=$4

    verbose "actual file: $filename"
    # A real run replaces the file with its work file, so that has to be
    # next to it. A dry run only compares them, and it must not write
    # next to the file: the targets may be read-only.
    local workfile_next_to_file=$filename.$$
    local workfile=$workfile_next_to_file
    if [[ $opt_real_run != 1 ]]; then
        workfile=$tmpfile.workfile.$$
    fi
    verbose "temp file: $workfile"
    if [[ -f $workfile ]]; then
        warning "Temp file ($workfile) for ($filename) already exists."\
            "Skipping it."
        return 1
    fi
    # Do not leave the work file behind when the run is interrupted.
    workfile_to_clean=$workfile
    trap 'rm -f "$workfile_to_clean"' EXIT
    local workfile_was_read_only=0
    if [[ $opt_real_run = 1 ]]; then
        # the fixed file keeps the permissions of the original one
        cp -a "$filename" "$workfile"
        if [[ ! -w $workfile ]]; then
            # A read-only file is fixed too (as without this decoration,
            # where sed replaces it), so its copy is opened for the time
            # of writing it.
            chmod u+w "$workfile"
            workfile_was_read_only=1
        fi
    fi
    if ! apply_rules_on_one_file\
        "$all_matches"\
        "$sed_rules_matched"\
        "$filename"\
        0\
        >"$workfile"
    then
        # The work file may be empty or cut now, it must not get to
        # the place of the file.
        warning "!! sed failed on $filename, so it is left as it was."
        rm -f "$workfile"
        return 1
    fi
    if [[ $workfile_was_read_only = 1 ]]; then
        chmod u-w "$workfile"
    fi
    if diff=$(diff -u "$filename" "$workfile"); then
        verbose "nothing changed"
        rm "$workfile"
    else
        if [[ $opt_show_diff = 1 ]]; then
            if [[ $opt_real_run = 1 ]]; then
                echo "$diff"
            else
                print_diff_of_dry_run "$diff"
            fi
        fi
        if [[ $opt_real_run = 1 ]]; then
            verbose "misspellings are fixed!"
            if [[ $opt_backup = 1 ]]; then
                # The backup is the file as it was before the first fix.
                # A backup which is there already is kept: it is from an
                # earlier iteration or from an earlier run, so it is
                # older than the file is now.
                # The backup is a copy: the file itself stays at its
                # place until the fixed one gets there in one step, so a
                # run which is stopped here does not leave the file
                # only as its backup.
                if [[ -e $filename.BAK || -L $filename.BAK ]]; then
                    verbose "the backup is there already, it is kept"
                elif ! cp -a "$filename" "$filename.BAK"; then
                    warning "!! No backup could be made of $filename,"\
                        "so it is left as it was."
                    rm -f "$workfile"
                    return 1
                fi
            fi
            if ! mv "$workfile" "$filename"; then
                warning "!! $filename could not be replaced,"\
                    "so it is left as it was."
                rm -f "$workfile"
                return 1
            fi
        else
            rm "$workfile"
        fi
    fi
}
export -f decorate_one_iteration
