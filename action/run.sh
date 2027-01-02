#!/usr/bin/env bash

# The GitHub Action of misspell-fixer: action.yml runs this script.
#
# It builds the arguments from the inputs of the action, runs the
# misspell-fixer which is next to it, and turns the result into the
# result of the step, its outputs and the summary of the job.
#
# The inputs are environment variables (INPUT_TARGETS, INPUT_FIX,
# INPUT_RULE_SETS, INPUT_IDENTIFIERS, INPUT_IGNORE_FILE, INPUT_OPTIONS,
# INPUT_FAIL_ON_TYPOS), action.yml describes them. The places of the
# outputs are the ones GitHub gives: GITHUB_OUTPUT, GITHUB_STEP_SUMMARY.
# Without those nothing is written there, so the script can be run (and
# tested) without GitHub too.

# The options of misspell-fixer itself. (A test compares it with the one
# in lib/initialisation_functions.sh.)
tool_options=':dvorfsibnRVDGImughWN:P:w:'

# The words of the inputs are split at the spaces, and a "*.md" has to
# stay as it is.
set -f

action_path=${GITHUB_ACTION_PATH:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
tool=$action_path/misspell-fixer

# An input which can not be used: it is told, and the step fails as
# misspell-fixer does for a wrong option.
function refuse {
    echo "::error::misspell-fixer action: $*"
    exit 100
}

# Sets the named variable to 1 for "true" and to 0 for "false".
function read_switch {
    local variable=$1
    local name=$2
    local value=$3
    case $value in
        true|True|TRUE)
            printf -v "$variable" 1
        ;;
        false|False|FALSE)
            printf -v "$variable" 0
        ;;
        *)
            refuse "the input \"$name\" is \"true\" or \"false\","\
                "not \"$value\"."
        ;;
    esac
}

function set_output {
    if [[ -n $GITHUB_OUTPUT ]]; then
        echo "$1=$2" >>"$GITHUB_OUTPUT"
    fi
}

# (The defaults are the ones of action.yml.)
read_switch fix fix "${INPUT_FIX:-false}"
read_switch identifiers identifiers "${INPUT_IDENTIFIERS:-false}"
read_switch fail_on_typos fail-on-typos "${INPUT_FAIL_ON_TYPOS:-true}"

# The diff of the fixes is always asked for: it is the output of the step,
# and it tells whether a file was (or would be) changed.
arguments=(-s)
if [[ $fix = 1 ]]; then
    # No backups: they would get into the commit with the fixes.
    arguments+=(-r -n)
fi
if [[ $identifiers = 1 ]]; then
    arguments+=(-I)
fi

for rule_set in ${INPUT_RULE_SETS//,/ }; do
    case $rule_set in
        rare)
            arguments+=(-R)
        ;;
        very-rare)
            arguments+=(-V)
        ;;
        debian)
            arguments+=(-D)
        ;;
        unsafe)
            arguments+=(-u)
        ;;
        gb-to-us)
            arguments+=(-g)
        ;;
        *)
            refuse "\"$rule_set\" is not a rule set. The rule sets: rare,"\
                "very-rare, debian, unsafe, gb-to-us."
        ;;
    esac
done

if [[ -n $INPUT_IGNORE_FILE ]]; then
    arguments+=(-w "$INPUT_IGNORE_FILE")
fi

# The other options. The ones which have an input of their own, and the
# ones which have no use here, are refused with the reason.
# shellcheck disable=SC2206
options=($INPUT_OPTIONS)
OPTIND=1
while getopts "$tool_options" option "${options[@]}"; do
    case $option in
        r)
            refuse 'the option -r is the input "fix: true".'
        ;;
        w)
            refuse 'the option -w is the input "ignore-file".'
        ;;
        I)
            refuse 'the option -I is the input "identifiers: true".'
        ;;
        W)
            refuse 'the option -W saves the ignore file, it has no use'\
                'here. Run it in your working directory, and commit the'\
                'file.'
        ;;
        h)
            refuse 'the option -h shows the help, it has no use here.'
        ;;
        f|P)
            refuse "the option -$option (the parallel mode) can not be"\
                'used here: it can not show the fixes.'
        ;;
        '?')
            refuse "misspell-fixer has no option -$OPTARG."
        ;;
        :)
            refuse "the option -$OPTARG needs an argument."
        ;;
    esac
done
if [[ $OPTIND -le ${#options[@]} ]]; then
    refuse "\"${options[$((OPTIND - 1))]}\" in the input \"options\" is not"\
        'an option. The files and the directories are the input "targets".'
fi
arguments+=("${options[@]}")

# The targets: one on each line, so a name can have spaces in it.
targets=()
while IFS= read -r target || [[ -n $target ]]; do
    target=${target%$'\r'}
    # (without the spaces around it)
    target=${target#"${target%%[![:space:]]*}"}
    target=${target%"${target##*[![:space:]]}"}
    if [[ -n $target ]]; then
        targets+=("$target")
    fi
done <<<"${INPUT_TARGETS-.}"
if [[ ${#targets[@]} = 0 ]]; then
    refuse 'the input "targets" is empty.'
fi

diff_file=$(mktemp "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/misspell-fixer-action.XXXXXX") ||\
    exit 106
trap 'rm -f "$diff_file"' EXIT

"$tool" "${arguments[@]}" -- "${targets[@]}"|tee "$diff_file"
exit_code=${PIPESTATUS[0]}

changes=false
if [[ -s $diff_file ]]; then
    changes=true
fi
typos_found=$changes
if [[ $exit_code = 1 ]]; then
    typos_found=true
fi
fixed=false
if [[ $fix = 1 ]]; then
    fixed=$changes
fi
set_output exit-code "$exit_code"
set_output typos-found "$typos_found"
set_output fixed "$fixed"

if [[ $changes = true && -n $GITHUB_STEP_SUMMARY ]]; then
    # The diff is shown as code, between two lines of backticks. There
    # are more of them than in any line of the diff, so the diff can not
    # end the code.
    fence=$(awk '{
            while (match($0, /`+/)) {
                if (RLENGTH > longest) {
                    longest = RLENGTH
                }
                $0 = substr($0, RSTART + RLENGTH)
            }
        }
        END {
            count = longest + 1
            if (count < 3) {
                count = 3
            }
            while (count-- > 0) {
                printf "`"
            }
        }' "$diff_file")
    limit=60000
    {
        if [[ $fix = 1 ]]; then
            echo '### misspell-fixer fixed these typos'
        else
            echo '### misspell-fixer found these typos'
        fi
        echo
        echo "${fence}diff"
        head -c "$limit" "$diff_file"
        if [[ $(wc -c <"$diff_file") -gt $limit ]]; then
            echo
            echo '(The rest is in the log of the step.)'
        fi
        echo "$fence"
    } >>"$GITHUB_STEP_SUMMARY"
fi

case $exit_code in
    0)
        exit 0
    ;;
    1)
        if [[ $fix = 1 ]]; then
            message='Some typos could not be fixed.'
        else
            message='Typos were found, the fixes are shown above.'
        fi
        if [[ $fail_on_typos = 1 ]]; then
            echo "::error::misspell-fixer: $message"
            exit 1
        fi
        echo "::warning::misspell-fixer: $message"
        exit 0
    ;;
    *)
        # (A check which could not see every file must not pass.)
        echo "::error::misspell-fixer failed with the exit code $exit_code,"\
            'see its messages above.'
        exit "$exit_code"
    ;;
esac
