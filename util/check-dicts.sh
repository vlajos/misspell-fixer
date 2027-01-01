#!/bin/bash

# Reports the rules of the dictionaries which contradict each other:
#  - a typo with more than one correction,
#  - a correction which is listed as a typo itself,
#  - a word boundary (\b) next to a character which is not part of a
#    word, where it can not match. (Only the end of a whole word rule
#    is handled: there it means that no character of a word follows.)
# Two kinds of the second one are fine, so they are not reported:
#  - the typo is a British spelling in gb-to-us. (That is a word, the
#    dictionary only converts it.)
#  - the typo is only a whole word rule, and the correction comes from a
#    rule which also fixes longer words: the rule of a misspelled stem
#    gives the right stem, for every word which starts with it. The whole
#    word rule of that stem does not touch those words.
# The exit status is 1 when there is anything to report.
# The optional argument is the directory of the dictionaries.

export LC_ALL=C

dict_dir=${1:-dict}

report=$(
    awk -F '|' '
        function key(typo) {
            sub(/^\\b/, "", typo)
            sub(/\\b$/, "", typo)
            return typo
        }
        FNR == 1 {
            file = FILENAME
            sub(/.*\//, "", file)
        }
        $0 == "" {
            next
        }
        NF != 2 {
            printf "unreadable line: %s:%d: %s\n", file, FNR, $0
            next
        }
        $1 ~ /^\\b[^A-Za-z0-9_]/ ||\
            ($1 ~ /[^A-Za-z0-9_]\\b$/ && $1 !~ /^\\b/) {
            printf "word boundary which can not match: %s: %s\n", file, $0
        }
        {
            whole_word = ($1 ~ /^\\b.*\\b$/)
            typo = key($1)
            if (file != "gb-to-us.dict") {
                if (whole_word) {
                    whole_word_typo[typo] = 1
                } else {
                    partial_typo[typo] = 1
                }
            }
            if (!((typo, $2) in pairs)) {
                pairs[typo, $2] = 1
                corrections[typo]++
                listed[typo] = listed[typo] " " file ":" $2
            }
            rules++
            rule_file[rules] = file
            rule_typo[rules] = typo
            rule_correction[rules] = $2
            rule_whole_word[rules] = whole_word
        }
        END {
            for (typo in corrections) {
                if (corrections[typo] > 1) {
                    printf "conflicting corrections: %s:%s\n",\
                        typo, listed[typo]
                }
            }
            for (i = 1; i <= rules; i++) {
                if (rule_correction[i] in partial_typo ||\
                    (rule_correction[i] in whole_word_typo &&\
                        rule_whole_word[i])) {
                    printf "correction is a listed typo: %s: %s|%s\n",\
                        rule_file[i], rule_typo[i], rule_correction[i]
                }
            }
        }
    ' "$dict_dir"/*.dict | sort
)

if [[ -n $report ]]; then
    echo "$report"
    exit 1
fi
