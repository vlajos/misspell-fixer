function warning {
    echo "misspell-fixer: $*" >&2
}
export -f warning

function verbose {
    if [[ $opt_verbose = 1 ]]; then
        warning "$@"
    fi
}
export -f verbose

function initialise_variables {
    set -f

    # Every tool works with bytes here: a word is made of ASCII letters,
    # digits and underscores for all of them. LC_ALL is set too: it
    # overrides the other two, so with a UTF-8 locale in it the grep took
    # the letters of other alphabets as parts of the words, while the
    # collecting of the words for the narrowing did not.
    export LC_ALL=C
    export LC_CTYPE=C
    export LANG=C

    export opt_debug=0
    export opt_verbose=0
    export opt_show_diff=0
    export opt_real_run=0
    export opt_backup=1
    export opt_dots=0
    export bash_arg=''
    file_listing_failed=0
    search_failed=0
    # The exit code of an error which is found in the middle of the run.
    error_code=0
    help_shown=0

    export opt_gitignore=0
    export opt_identifiers=0
    export opt_whitelist_save=0

    export opt_whitelist_filename=".misspell-fixer.ignore"

    rules_safe0="${rules_directory}/safe.0.sed"
    rules_safe1="${rules_directory}/safe.1.sed"
    rules_safe2="${rules_directory}/safe.2.sed"
    rules_safe3="${rules_directory}/safe.3.sed"
    rules_not_so_safe="${rules_directory}/not-so-safe.sed"
    rules_gb_to_us="${rules_directory}/gb-to-us.sed"
    export enabled_rules="$rules_safe0"

    export cmd_part_ignore_scm="\
        -o -iname .git\
        -o -iname .svn\
        -o -iname .hg\
        -o -iname CVS"
    export cmd_part_ignore_bin="\
        -o -iname *.gif\
        -o -iname *.jpg\
        -o -iname *.jpeg\
        -o -iname *.png\
        -o -iname *.zip\
        -o -iname *.gz\
        -o -iname *.bz2\
        -o -iname *.xz\
        -o -iname *.rar\
        -o -iname *.po\
        -o -iname *.pdf\
        -o -iname *.woff\
        -o -iname *.mov\
        -o -iname *.svg\
        -o -iname *.tiff\
        -o -iname *.mp4\
        -o -iname *.jar\
        -o -iname *.class\
        -o -iname *.pyc\
        -o -iname *.o\
        -o -iname *.a\
        -o -iname *.so\
        -o -iname *.so.[0-9]*\
        -o -iname *.dylib\
        -o -iname *.dll\
        -o -iname *.exe\
        -o -iname yarn.lock\
        -o -iname package-lock.json\
        -o -iname composer.lock\
        -o -iname *.mo"
    # The arguments of find are in arrays (so they are not exported): a
    # name with a space is one argument there.
    cmd_part_ignore=()

    export cmd_part_parallelism=''

    export loop_function=apply_rules_on_one_file
    export prefilter_progress_function=prefilter_progress_none

    opt_name_filter=()
    export cmd_size="-and ( -size -1024k )"  # find will ignore files > 1MB
    export smart_sed
    export sed_inplace_takes_argument
    export sed_word_boundaries

    export directories

    # Every temporary file lives in one private directory outside of the
    # working directory. (Except the work file and the backup of a target
    # file: those have to stay next to the file itself.)
    export tmpdir
    if ! tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/misspell-fixer.XXXXXX"); then
        warning "Unable to create a temporary directory. => Exiting."
        return 106
    fi
    export tmpfile=$tmpdir/tmp

    echo '/// ///' >"$tmpfile.git.ignore"

    # The quickest available grep is used, unless one is named.
    if [[ -n $MISSPELL_FIXER_GREP ]]; then
        GREP=$MISSPELL_FIXER_GREP
        if ! command -v "$GREP" >/dev/null 2>&1; then
            warning "The grep named in MISSPELL_FIXER_GREP ($GREP)"\
                "is not available. => Exiting."
            return 107
        fi
    else
        GREP=$((ugrep --version >/dev/null 2>&1 && echo 'ugrep') \
            || (ggrep --version >/dev/null 2>&1 && echo 'ggrep') \
            || echo 'grep')
    fi
    export GREP

    # The matches are listed as "file:line:match", one line for each
    # match. An older ugrep (for example 3.7) groups the matches of a
    # line with these options: only the first one gets the file name and
    # the line number. So its output format is spelled out.
    grep_match_options=(-a -noH)
    grep_is_ugrep=0
    if [[ $("$GREP" --version 2>/dev/null|head -1) = ugrep* ]]; then
        grep_is_ugrep=1
        grep_match_options=(-a '--format=%f:%n:%o%~')
        # An older ugrep (for example 3.7) can also count the lines wrong
        # when it reads a file in more than one piece: a match after the
        # first 256KB is reported one line later. It does not happen when
        # the file is memory mapped, so that is asked for, if it is
        # supported. (grep exits with 1 here: nothing matches.)
        "$GREP" --mmap -q -e x /dev/null >/dev/null 2>&1
        if [[ $? = 1 ]]; then
            grep_match_options=("${grep_match_options[@]}" --mmap)
        fi
    fi
}

# Lists the files ignored by git under the targets, one per line, spelled
# the same way as find prints them: with the target as their prefix.
# Each target is asked in its own directory, so it does not matter
# where the working directory is.
function collect_git_ignored_files {
    local target
    local directory
    local filename
    for target in "${directories[@]}"; do
        if [[ -d $target ]]; then
            # find prints the target as it was given, and a slash after
            # it only when it does not end with one ("dir//file" for
            # "dir//").
            directory=$target
            if [[ $directory != */ ]]; then
                directory=$directory/
            fi
            git -C "$target" ls-files -z\
                --others --ignored --exclude-standard|\
            tr '\0' '\n'|\
            while IFS= read -r filename; do
                printf '%s%s\n' "$directory" "$filename"
            done
        else
            directory=.
            if [[ $target = */* ]]; then
                directory=${target%/*}
            fi
            if git -C "${directory:-/}" check-ignore -q "${target##*/}"; then
                printf '%s\n' "$target"
            fi
        fi
    done >>"$tmpfile.git.ignore"
}

function cleanup_temporary_files {
    if [[ -n $tmpdir ]]; then
        rm -rf "$tmpdir"
    fi
}

function process_command_arguments {
    local OPTIND
    while getopts ":dvorfsibnRVDGImughWN:P:w:" opt; do
        case $opt in
            d)
                warning "-d Enable debug mode."
                opt_debug=1
                bash_arg=x
            ;;
            v)
                warning "-v Enable verbose mode."
                opt_verbose=1
            ;;
            o)
                warning "-o Print dots for each file scanned,"\
                    "comma for each file fix iteration/file."
                opt_dots=1
                prefilter_progress_function=prefilter_progress_dots
            ;;
            r)
                warning "-r Enable real run. Overwrite original files!"
                opt_real_run=1
            ;;
            f)
                warning "-f Enable fast mode. (Equivalent with -P4)"
                cmd_part_parallelism="-P 4"
            ;;
            s)
                warning "-s Enable showing of diffs."
                opt_show_diff=1
            ;;
            i)
                warning "-i Disable scm dir ignoring."
                cmd_part_ignore_scm=''
            ;;
            b)
                warning "-b Disable binary ignoring."
                cmd_part_ignore_bin=''
            ;;
            I)
                warning "-I Fix the parts of the identifiers too."
                opt_identifiers=1
            ;;
            G)
                warning "-G Respect .gitignore."
                opt_gitignore=1
            ;;
            n)
                warning "-n Disable backups."
                opt_backup=0
            ;;
            u)
                warning "-u Enable unsafe rules."
                enabled_rules="$enabled_rules $rules_not_so_safe"
            ;;
            R)
                warning "-R Enable rare rules."
                enabled_rules="$enabled_rules $rules_safe1"
            ;;
            V)
                warning "-V Enable very-rare rules."
                enabled_rules="$enabled_rules $rules_safe2"
            ;;
            D)
                warning "-D Enable rules from lintian.debian.org / spelling."
                enabled_rules="$enabled_rules $rules_safe3"
            ;;
            m)
                warning "-m Disable max-size check. "\
                    "Default is to ignore files > 1MB."
                cmd_size=" "
            ;;
            g)
                warning "-g Enable GB to US rules."
                enabled_rules="$enabled_rules $rules_gb_to_us"
            ;;
            N)
                warning "-N Enable name filter: $OPTARG"
                if [[ ${#opt_name_filter[@]} != 0 ]]; then
                    opt_name_filter=("${opt_name_filter[@]}" -or)
                fi
                opt_name_filter=("${opt_name_filter[@]}" -name "$OPTARG")
            ;;
            P)
                if [[ ! $OPTARG =~ ^[0-9]+$ ]]; then
                    warning "Option -P requires a number: $OPTARG"
                    return 101
                fi
                warning "-P Enable parallelism: $OPTARG"
                cmd_part_parallelism="-P $OPTARG"
            ;;
            h)
                d="dirname ${BASH_SOURCE[0]}"
                if [[ -f "$($d)"/../README.md ]]; then
                    cat "$($d)"/../README.md
                else
                    zcat /usr/share/doc/misspell-fixer/README.md.gz
                fi
                # There is nothing else to do, and it is not an error.
                help_shown=1
                return 0
            ;;
            w)
                warning "-w Use $OPTARG as white list file instead of "\
                    "$opt_whitelist_filename."
                opt_whitelist_filename=$OPTARG
            ;;
            W)
                warning "-W Save found misspelled file entries into "\
                    "$opt_whitelist_filename.lines instead of fixing them."
                opt_whitelist_save=1
            ;;
            \?)
                warning "Invalid option: -$OPTARG"
                return 100
            ;;
            :)
                warning "Option -$OPTARG requires an argument."
                return 101
            ;;
        esac
    done

    if [[ ${#opt_name_filter[@]} = 0 ]]; then
        opt_name_filter=(-true)
    fi

    shift $((OPTIND-1))

    if [[ "$*" = "" ]]; then
        warning "Not enough arguments."\
            "(target directory not found) => Exiting."
        return 102
    fi

    # (find compares the names of the files, without their directories,
    # so the ignore files are looked for by their names too: a real run
    # fixed the saved typos in an ignore file given with a directory.)
    directories=( "$@" )
    if [[ $opt_gitignore = 1 ]]; then
        collect_git_ignored_files
    fi
    cmd_part_ignore=(
        '('
        -iname "${tmpdir##*/}"
        -o -iname "${opt_whitelist_filename##*/}"
        -o -iname "${opt_whitelist_filename##*/}.lines"
        -o -iname '*.BAK'
        $cmd_part_ignore_scm
        # The names of the binary files are the names of files: a
        # directory with such a name is not skipped.
        -o '(' -type f '(' -false $cmd_part_ignore_bin ')' ')'
        ')' -prune -o
    )
    warning "Target directories: ${directories[*]}"

    if [[ $opt_show_diff = 1 ||\
        $opt_backup = 1 ||\
        $opt_real_run = 0 ||\
        $opt_verbose = 1 ]]
    then
        loop_function=decorate_one_iteration
    fi

    return 0
}

function handle_parameter_conflicts {
    if [[ $opt_whitelist_save = 1 && $opt_real_run = 1 ]]; then
        warning "Whitelist cannot be generated in real run mode. => Exiting."
        return 103
    fi
    if [[ $opt_whitelist_save = 0 && $opt_real_run = 0 ]]; then
        warning "Real run (-r) has not been enabled."\
            "Files will not be changed. Use -r to override this."
    fi
    if [[ -z $cmd_part_parallelism ]]; then
        return 0
    fi
    if [[ $opt_show_diff = 1 ]]; then
        warning "Parallel mode cannot show diffs."\
            "Showing diffs is turned on. => Exiting."
        return 104
    fi
    return 0
}

# There are two ignore files: the one of the patterns, and the one of
# the ignored lines next to it, with ".lines" after its name. They are
# in the current directory or in .github, but not in both.
function handle_whitelist_configfile {
    local in_current_directory=$opt_whitelist_filename
    local in_github_directory=.github/$opt_whitelist_filename
    local found_in_current_directory=0
    local found_in_github_directory=0

    if [[ -s $in_current_directory || -s $in_current_directory.lines ]]; then
        found_in_current_directory=1
    fi
    if [[ -s $in_github_directory || -s $in_github_directory.lines ]]; then
        found_in_github_directory=1
    fi
    if [[ $found_in_current_directory = 1 &&\
        $found_in_github_directory = 1 ]]
    then
        warning "We found both .github/$opt_whitelist_filename and $opt_whitelist_filename."\
            " We can handle only one at the moment."
        return 105
    fi

    if [[ $found_in_github_directory = 1 ]]; then
        opt_whitelist_filename=$in_github_directory
    fi
    opt_ignored_lines_filename=$opt_whitelist_filename.lines

    # A pattern which the grep does not accept would make the filtering
    # fail later, and a failed filtering leaves nothing to fix: the run
    # would end as if there were no typos at all. (A grep ends with 1
    # here, nothing matches in an empty file. 2 or more is an error.)
    if [[ -s $opt_whitelist_filename ]]; then
        "$GREP" -a -q -f "$opt_whitelist_filename" /dev/null
        if [[ $? -ge 2 ]]; then
            warning "The patterns of $opt_whitelist_filename can not be"\
                "used (see the message above). => Exiting."
            return 110
        fi
    fi
}

function check_grep_version {
    local version_line
    local current_version
    version_line=$("$GREP" --version 2>/dev/null|head -1)
    # the first number of the line: "grep (GNU grep) 3.7",
    # "ugrep 3.7.2 x86_64-pc-linux-gnu +sse2 ..."
    current_version=$(echo "$version_line"|\
        sed -e 's/^[^0-9]*\([0-9][0-9.]*\).*/\1/')
    local required_version="2.28"
    if [[ $version_line = ugrep* ]]; then
        # The required version is the one of the GNU grep.
        verbose "Your grep version is ugrep $current_version"\
            "which is the quickest choice."
    elif printf '%s\n%s\n' "$required_version" "$current_version" | sort -VC
    then
        verbose "Your grep version is $current_version"\
            "which is at least the optimal: $required_version."
    else
        warning "!! Your grep version is $current_version"\
            "which is less than the optimal: $required_version."\
            "This may degrade misspell fixer's performance"\
            "significantly! (100x) !! Alternatively install ugrep "\
            "which is even quicker."
    fi
}

function check_sed_arguments {
    # The two things which differ between the seds are tried, and not
    # guessed from a message: the sed of BusyBox is like the one of BSD
    # and macOS in the first, and like the GNU one in the second.
    # 1. -b (binary mode) is known by the GNU sed only.
    smart_sed=0
    if sed -b -e '' </dev/null >/dev/null 2>&1; then
        smart_sed=1
    fi
    # 2. The sed of BSD and macOS takes the suffix of the backup as the
    # argument after -i. For the others that would be the first file.
    sed_inplace_takes_argument=0
    : >"$tmpfile.sed_probe"
    if sed -i '' -e '' "$tmpfile.sed_probe" >/dev/null 2>&1; then
        sed_inplace_takes_argument=1
    fi
    rm -f "$tmpfile.sed_probe"
    # The rules mark the word boundaries with \b. The sed of BSD and macOS
    # does not know that: it has [[:<:]] and [[:>:]] for the start and for
    # the end of a word, so the rules are rewritten for it.
    sed_word_boundaries=gnu
    if [[ $(echo 'a b'|sed -e 's/\bb\b/x/' 2>/dev/null) != 'a x' ]]; then
        if [[ $(echo 'a b'|sed -e 's/[[:<:]]b[[:>:]]/x/' 2>/dev/null)\
            = 'a x' ]]
        then
            sed_word_boundaries=bsd
        else
            warning "!! Your sed does not know the word boundaries, so"\
                "the rules of whole words will not fix anything."
        fi
    fi
}
