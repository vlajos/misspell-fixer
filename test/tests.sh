#!/usr/bin/env bash

export TEMP=/tmp/misspell-fixer-test/$$
export RUN=". $PWD/misspell-fixer"
export LC_ALL=C

oneTimeSetUp(){
    mkdir -p $TEMP $TEMP/work/ $TEMP/expected/
}

oneTimeTearDown(){
    rm -rf $TEMP
}

setUp(){
    set +f
    cp -a test/stubs/* $TEMP/work/
    cp -a test/stubs/* $TEMP/expected/
    set -f
}

# Every test cleans up after itself: what a test leaves behind can change
# the results of the tests after it. Anything in the directory of the
# tests besides the stubs fails the test which left it there, and it is
# removed.
tearDown(){
    local usual
    local left_behind
    local name
    if [[ ! -d $TEMP ]]; then
        # shunit2 calls it once more at its end, after oneTimeTearDown
        return
    fi
    # (Under the coverage wrapper the fixing of the files prints into this
    # file. No test reads it after its own run.)
    rm -f "$TEST_OUTPUT"
    usual=$(
        echo ./work
        echo ./expected
        ls test/stubs|sed -e 's|^|./work/|'
        ls test/stubs|sed -e 's|^|./expected/|'
    )
    left_behind=$(cd $TEMP && find . -mindepth 1|grep -Fvx "$usual"|sort)
    if [[ -n $left_behind ]]; then
        fail "The test left these behind: $(echo "$left_behind"|tr '\n' ' ')"
        while IFS= read -r name; do
            rm -rf "$TEMP/$name"
        done <<<"$left_behind"
    fi
    return 0
}

# The exit code: a real run fixes everything (0), the other runs only
# find the typos (1). (-w has the name of a file after it.)
runAndCompare(){
    local expected_code=1
    if [[ ${1%%w*} = -*r* ]]; then
        expected_code=0
    fi
    cd "$TEMP"
    $RUN ${1:+"$1"} work
    assertSame 'The exit code differs.' $expected_code $?
    cd -
    while [ "$2" != "" ]; do
        cp -a "test/expecteds/$2.txt" $TEMP/expected/
        shift
    done
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
}

# Runs the tool, and tells its exit code and the number of the iterations
# which processed files, as "code iterations". A real run which fixes
# everything in one iteration gives "0 1".
RUN_RESULT=''
runAndCountIterations(){
    local code
    $RUN "$@" 2>$TEMP/iterations.err
    code=$?
    cat $TEMP/iterations.err >&2
    RUN_RESULT="$code $(grep -c '^misspell-fixer: Iteration [0-9]*: processing\.$'\
        $TEMP/iterations.err)"
    rm $TEMP/iterations.err
}

# Runs the tool, and prints what the fixing of the files printed too:
# under the coverage wrapper that is written into $TEST_OUTPUT.
runAndPrintOutput(){
    local saved_test_output=$TEST_OUTPUT
    local return_code
    TEST_OUTPUT=$TEMP/output.printed
    : >"$TEST_OUTPUT"
    $RUN "$@"
    return_code=$?
    cat "$TEST_OUTPUT"
    rm "$TEST_OUTPUT"
    TEST_OUTPUT=$saved_test_output
    return $return_code
}

runAndCompareOutput(){
    export TEST_OUTPUT=$TEMP/output.$2

    cd "$TEMP"
    $RUN "$1" "work" >>"$TEST_OUTPUT" 2>&1
    cd -
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?

    # (The last one: a BSD diff prints the times without the fraction of
    # the second and without the time zone.)
    local tab=$'\t'
    sed \
        -e 's/[0-9][0-9]*/X/g' \
        -e 's/X -X$/X +X/g' \
        -e "s/^\\([-+][-+][-+] .*${tab}X-X-X X:X:X\\)\$/\\1.X +X/" \
        -e 's/ugrep/grep/g' \
        -e 's#temp file: .*/misspell-fixer\.[^/]*/#temp file: TMPDIR/#' \
        "$TEST_OUTPUT" |\
    grep -v \
        -e kcov \
        -e 'grep -vh bin/sed' \
        -e 'current_version=' \
        -e 'Your grep version is' \
        -e '%s\\n%s\\n' \
        >"$TEST_OUTPUT.standard"
    if [[ "$3" = "1" ]]; then
        sort -f "$TEST_OUTPUT.standard" >"$TEST_OUTPUT.standard.sorted"
        mv "$TEST_OUTPUT.standard.sorted" "$TEST_OUTPUT.standard"
    fi
    diff -ruwb "$TEST_OUTPUT.standard" "test/expected.$2.output"
    assertTrue 'Expected output differs.' $?
    rm "$TEST_OUTPUT" "$TEST_OUTPUT.standard"
}

testErrors(){
    TMP=$($RUN 2>&1)
    assertSame 102 $?
    echo "$TMP"|\
        grep -q\
        "misspell-fixer: Not enough arguments."
    assertTrue 'No argument handling problem.' $?
    $RUN -h >/dev/null
    assertSame 'Showing the help is not a success.' 0 $?
    $RUN -p /dev/null
    assertSame 100 $?
    $RUN -P
    assertSame 101 $?
    $RUN -fs /dev/null
    assertSame 104 $?
}

# Every run starts from the defaults. (The tests run in one shell, so
# without this the parallel mode of a run stayed on for the later ones.)
testSettingsDoNotLeakIntoTheNextRun(){
    cd $TEMP
    $RUN -f work
    assertSame '-P 4' "$cmd_part_parallelism"
    $RUN work
    assertSame 'The parallel mode stayed on.' '' "$cmd_part_parallelism"
    $RUN -fs work
    assertSame 104 $?
    $RUN -s work >/dev/null
    assertSame 'The parallel mode stayed on.' 1 $?
    cd -
}

testOnlyDir(){
    runAndCompare '';
}

testSpaceInFileName(){
    mv $TEMP/work/0.txt "$TEMP/work/0 0.txt"
    rm $TEMP/expected/0.txt
    cp -a test/expecteds/0.txt "$TEMP/expected/0 0.txt"
    cd $TEMP
    $RUN -rn work
    cd -
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
    rm "$TEMP/work/0 0.txt" "$TEMP/expected/0 0.txt"
}

# A file name is data: it must not stop the run and it must not be
# executed.
testApostropheInFileName(){
    mv $TEMP/work/0.txt "$TEMP/work/0'0.txt"
    rm $TEMP/expected/0.txt
    cp -a test/expecteds/0.txt "$TEMP/expected/0'0.txt"
    cd $TEMP
    $RUN -rn work
    cd -
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
    rm "$TEMP/work/0'0.txt" "$TEMP/expected/0'0.txt"
}

testShellSyntaxInFileName(){
    local name="0\"';touch INJECTED;'\".txt"
    mv $TEMP/work/0.txt "$TEMP/work/$name"
    rm $TEMP/expected/0.txt
    cp -a test/expecteds/0.txt "$TEMP/expected/$name"
    cd $TEMP
    $RUN work
    $RUN -rn work
    assertFalse 'The file name was executed.' "[ -e INJECTED ]"
    rm -f INJECTED
    cd -
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
    rm "$TEMP/work/$name" "$TEMP/expected/$name"
}

# The temporary files do not belong to the working directory.
testReadOnlyWorkingDirectory(){
    mkdir $TEMP/readonly
    chmod a-w $TEMP/readonly
    cp -a test/expecteds/0.txt $TEMP/expected/
    cd $TEMP/readonly
    $RUN -rn ../work
    assertSame 0 $?
    cd -
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
    chmod u+w $TEMP/readonly
    rmdir $TEMP/readonly
    assertTrue 'Something was left in the working directory.' $?
}

# A dry run does not write anything, so it has to work on targets which
# are read-only, and it has to show the same diff there.
testDryRunOnReadOnlyTargets(){
    local normalise='s/[0-9][0-9]*/X/g'
    cd $TEMP
    runAndPrintOutput -s work 2>$TEMP/writable.err|\
        sed -e "$normalise" >$TEMP/writable.out
    chmod -R a-w work
    runAndPrintOutput -s work 2>$TEMP/readonly.err|\
        sed -e "$normalise" >$TEMP/readonly.out
    assertSame 'The typos of the read-only files were not found.'\
        1 "${PIPESTATUS[0]}"
    chmod -R u+w work
    cd -
    assertTrue 'There is no diff to compare.' "[ -s $TEMP/writable.out ]"
    diff -u $TEMP/writable.out $TEMP/readonly.out
    assertTrue 'The diff of the read-only targets differs.' $?
    diff -u $TEMP/writable.err $TEMP/readonly.err
    assertTrue 'The messages of the read-only targets differ.' $?
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'A dry run changed the targets.' $?
    rm $TEMP/writable.out $TEMP/writable.err $TEMP/readonly.out $TEMP/readonly.err
}

testNoTemporaryFilesAreLeftBehind(){
    local tmp=$TEMP/tmp
    mkdir $tmp
    cd $TEMP
    TMPDIR=$tmp $RUN -rn work
    TMPDIR=$tmp $RUN -h >/dev/null
    TMPDIR=$tmp $RUN -fs work
    cd -
    rmdir $tmp
    assertTrue 'Temporary files were left behind.' $?
    assertSame 'Something was left next to the target files.'\
        '' "$(ls -A $TEMP/work|grep -v '^[^.]*\.txt$')"
}

# Puts a stand-in for a command of the run in $TEMP/blocked. It reports
# its process id and then it blocks, so the run can be interrupted at a
# known point.
blockRunAt(){
    mkdir -p $TEMP/blocked
    printf '#!/bin/sh\necho $$ >%s\nexec sleep 60\n' "$TEMP/blocked/pid"\
        >"$TEMP/blocked/$1"
    chmod +x "$TEMP/blocked/$1"
}

waitUntilBlocked(){
    local i=0
    while [ ! -s $TEMP/blocked/pid ] && [ $i -lt 100 ]; do
        sleep 0.1
        i=$((i + 1))
    done
    [ -s $TEMP/blocked/pid ]
}

unblockRun(){
    kill "$(cat $TEMP/blocked/pid)"
    rm -rf $TEMP/blocked
}

testInterruptedRunCleansUp(){
    local tmp=$TEMP/tmp
    mkdir $tmp
    blockRunAt find
    cd $TEMP
    PATH=$TEMP/blocked:$PATH TMPDIR=$tmp SHUNIT_VERSION=''\
        bash "${RUN#. }" work 2>/dev/null &
    local run=$!
    waitUntilBlocked
    assertTrue 'The run did not reach find.' $?
    assertNotSame 'There is nothing to clean up.' '' "$(ls -A $tmp)"
    kill -TERM $run
    unblockRun
    wait $run
    assertSame 'The run was not stopped by the signal.' 143 $?
    assertSame 'Something was left in the working directory.'\
        '' "$(ls -A|grep '^\.misspell-fixer')"
    cd -
    rmdir $tmp
    assertTrue 'Temporary files were left behind.' $?
}

testInterruptedFixLeavesNoWorkFile(){
    # load the functions and their settings
    $RUN -h >/dev/null
    blockRunAt diff
    : >$TEMP/empty
    # (a real run: its work file is next to the file)
    opt_real_run=1 PATH=$TEMP/blocked:$PATH\
        bash -c 'decorate_one_iteration "$@"' _\
        $TEMP/empty $TEMP/empty $TEMP/work/0.txt 1 &
    local fix=$!
    waitUntilBlocked
    assertTrue 'The fix did not reach diff.' $?
    assertTrue 'There is no work file to clean up.'\
        "[ -e $TEMP/work/0.txt.$fix ]"
    kill -TERM $fix
    unblockRun
    wait $fix
    assertFalse 'The work file was left behind.'\
        "[ -e $TEMP/work/0.txt.$fix ]"
    rm -f $TEMP/empty $TEMP/work/0.txt.$fix
}

# File names with characters which mean something in a regular expression
# or in the "filename:line:pattern" list of the matches, in a directory
# with a space in its name. Some names look like the others as patterns
# (a.txt, aXtxt), and some start with the name of another one.
ODD_FILE_NAMES=('a:b.txt' 'a:1:b.txt' 'a[1].txt' 'a*b.txt' 'a?b.txt'
    'a$b.txt' 'a\b.txt' 'a(b).txt' 'a+b.txt' 'a^b.txt' 'a.txt' 'aXtxt'
    'a.txt.old' 'a.txt:2:x')

createOddFiles(){
    local name
    rm -rf "$TEMP/odd dir"
    mkdir "$TEMP/odd dir"
    for name in "${ODD_FILE_NAMES[@]}"; do
        printf 'first line\naccid''ently\n' >"$TEMP/odd dir/$name"
    done
    # the same typo in another line of a file with a similar name
    printf 'accid''ently\nsecond line\n' >"$TEMP/odd dir/aXtxt"
}

# The argument is the expected number of the fixed files.
assertOddFilesFixed(){
    local name
    local fixed=0
    for name in "${ODD_FILE_NAMES[@]}"; do
        if grep -q '^accidentally$' "$TEMP/odd dir/$name" &&
            ! grep -q 'accid''ently' "$TEMP/odd dir/$name"
        then
            fixed=$((fixed + 1))
        elif [[ $1 != 0 ]]; then
            echo "not fixed: $name"
        fi
    done
    assertSame 'The number of the fixed files differs.' "$1" "$fixed"
}

testOddFileNames(){
    local options
    for options in -rn -frn -r; do
        createOddFiles
        cd $TEMP
        runAndCountIterations $options 'odd dir'
        assertSame "Not fixed in one iteration with $options." '0 1'\
            "$RUN_RESULT"
        cd -
        assertOddFilesFixed ${#ODD_FILE_NAMES[@]}
    done
    # the backups of the last run are the original files
    assertSame 'The number of the backups differs.' ${#ODD_FILE_NAMES[@]}\
        "$(find "$TEMP/odd dir" -name '*.BAK' -exec grep -l 'accid''ently' {} +|wc -l|tr -d ' ')"

    # a dry run shows the fix of every file
    createOddFiles
    cd $TEMP
    TMP=$(runAndPrintOutput -s 'odd dir' 2>/dev/null|\
        grep -c '^+accidentally$')
    cd -
    assertSame 'The number of the diffs differs.' ${#ODD_FILE_NAMES[@]} "$TMP"
    assertOddFilesFixed 0
    rm -rf "$TEMP/odd dir"
}

# A saved whitelist has to match the files it was saved from, whatever
# is in their names.
testWhitelistWithOddFileNames(){
    createOddFiles
    cd $TEMP
    $RUN -W 'odd dir'
    assertSame 'Saving the whitelist is not a success.' 0 $?
    $RUN -rn 'odd dir'
    assertSame 'Whitelisted matches were found.' 0 $?
    assertOddFilesFixed 0
    rm .misspell-fixer.ignore.lines
    cd -
    rm -rf "$TEMP/odd dir"
}

testMultipleFileNames(){
    cp $TEMP/work/0.txt $TEMP/work/1.txt
    cp -a test/expecteds/0.txt $TEMP/expected/0.txt
    cp -a test/expecteds/0.txt $TEMP/expected/1.txt
    cd $TEMP
    $RUN -rn work/0.txt work/1.txt
    cd -
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

testShowDiff(){
    runAndCompareOutput -s diff
}

testParallel(){
    runAndCompare -frnP4 0
}

testBackup(){
    cd $TEMP
    $RUN -r work
    assertSame 0 $?
    cd -
    diff -ruwb test/expecteds/0.txt $TEMP/work/0.txt
    assertTrue 'Expected output differs.' $?
    diff -ruwb test/stubs/0.txt $TEMP/work/0.txt.BAK
    assertTrue 'Backup mismatch.' $?
    rm $TEMP/work/0.txt.BAK
}

# The backup has a name which can be told from the name of the file, and
# a backup which is there already is kept: it is the older version.
# (The backups had the id of a process in their names, so every run, and
# every iteration of a run, left one more of them there.)
testBackupIsNotOverwritten(){
    printf 'all''ways\n' >$TEMP/work/1.txt
    cd $TEMP
    $RUN -r work/1.txt
    printf 'always acc''idently\n' >work/1.txt
    $RUN -r work/1.txt
    assertSame 'The second run did not fix the file.' 0 $?
    cd -
    assertSame 'The file was not fixed.'\
        'always accidentally' "$(cat $TEMP/work/1.txt)"
    assertSame 'The backup is not the first version of the file.'\
        'all''ways' "$(cat $TEMP/work/1.txt.BAK)"
    assertSame 'There are other backups or work files.' "$TEMP/work/1.txt.BAK"\
        "$(find $TEMP/work -name '1.txt?*')"
    rm $TEMP/work/1.txt $TEMP/work/1.txt.BAK
}

testSCMdirsuntouched(){
    mkdir $TEMP/work/.git/
    cp test/stubs/0.txt $TEMP/work/.git/0.txt
    cd $TEMP
    $RUN -rn work
    assertSame 0 $?
    cd -
    diff -ruwb test/expecteds/0.txt $TEMP/work/0.txt
    assertTrue 'Expected output differs.' $?
    diff -ruwb test/stubs/0.txt $TEMP/work/.git/0.txt
    assertTrue 'SCM dir differs.' $?
    rm -rf $TEMP/work/.git/
}

testSCMdirstouched(){
    mkdir $TEMP/work/.git/
    cp test/stubs/0.txt $TEMP/work/.git/0.txt
    cd $TEMP
    $RUN -rni work
    assertSame 0 $?
    cd -
    diff -ruwb test/expecteds/0.txt $TEMP/work/0.txt
    assertTrue 'Expected output differs.' $?
    diff -ruwb test/expecteds/0.txt $TEMP/work/.git/0.txt
    assertTrue 'SCM dir unchanged.' $?
    rm -rf $TEMP/work/.git/
}

testGitIgnoreNotRespected(){
    cd $TEMP/work/
    git init
    echo 0.txt >.gitignore
    cd -
    cp test/stubs/0.txt $TEMP/work/0.txt
    cd $TEMP/work
    $RUN -rn .
    assertSame 0 $?
    cd -
    diff -ruwb test/expecteds/0.txt $TEMP/work/0.txt
    assertTrue 'Gitignore respected.' $?
    rm -rf $TEMP/work/.git/ $TEMP/work/.gitignore $TEMP/work/0.txt
}

testGitIgnoreRespected(){
    cd $TEMP/work/
    git init
    echo 0.txt >.gitignore
    cd -
    cp test/stubs/0.txt $TEMP/work/0.txt
    cp test/stubs/0.txt $TEMP/work/1.txt
    cd $TEMP/work
    $RUN -rnG .
    assertSame 0 $?
    cd -
    diff -ruwb test/stubs/0.txt $TEMP/work/0.txt
    assertTrue 'Gitignore not respected.' $?
    diff -ruwb test/expecteds/0.txt $TEMP/work/1.txt
    assertTrue 'Fixing with gitignore enabled failed' $?
    rm -rf $TEMP/work/.git/ $TEMP/work/.gitignore $TEMP/work/0.txt $TEMP/work/1.txt
}

# The example pre-commit hook: it refuses the commit of a typo and shows
# the fix, it checks the staged version of a file and not the one of the
# working directory, and it accepts the typos saved into the ignore file.
testPreCommitHookExample(){
    local repo=$TEMP/hook
    local commit='git -c user.name=Test -c user.email=test@example.invalid'
    commit+=' -c commit.gpgsign=false -c core.hooksPath=.git/hooks commit -q'
    # The hook runs the tool as a program of its own. The coverage
    # wrapper would take the shown fixes away from it.
    local coverage_wrapper=$COVERAGE_WRAPPER
    unset COVERAGE_WRAPPER
    export MISSPELL_FIXER=$PWD/misspell-fixer
    mkdir $repo
    git init -q $repo
    cp doc/pre-commit.example $repo/.git/hooks/pre-commit
    chmod +x $repo/.git/hooks/pre-commit
    cd $repo

    printf 'succ''esful\n' >typo.txt
    echo fine >fine.txt
    git add typo.txt fine.txt
    TMP=$($commit -m first 2>&1)
    assertFalse 'The commit of a typo was accepted.' $?
    echo "$TMP"|grep -q '^+successful$'
    assertTrue "The fix was not shown: $TMP" $?
    assertSame 'The hook changed the file.' 'succ''esful' "$(cat typo.txt)"
    assertSame 'The hook left something in the repository.'\
        'fine.txt typo.txt' "$(ls|tr '\n' ' '|sed -e 's/ $//')"

    # the staged version is fine, the one of the working directory is not
    echo successful >typo.txt
    git add typo.txt
    printf 'succ''esful\n' >typo.txt
    TMP=$($commit -m first 2>&1)
    assertTrue "The fixed staged version was refused: $TMP" $?

    # the typo is staged again, then it is saved into the ignore file
    git add typo.txt
    $commit -m second >/dev/null 2>&1
    assertFalse 'The commit of the typo staged again was accepted.' $?
    "$MISSPELL_FIXER" -W . >/dev/null 2>&1
    TMP=$($commit -m second 2>&1)
    assertTrue "The ignored typo was refused: $TMP" $?

    # a commit which adds nothing to check
    git rm -q --cached fine.txt
    TMP=$($commit -m third 2>&1)
    assertTrue "The commit of a removal was refused: $TMP" $?

    # The command given with a path from the top directory: the hook
    # runs it in another directory, where that path led nowhere.
    ln -s "${MISSPELL_FIXER%/*}" tool
    printf 'succ''esful again\n' >again.txt
    git add again.txt
    TMP=$(cd "$repo" && MISSPELL_FIXER=tool/misspell-fixer $commit -m fourth 2>&1)
    assertFalse 'A typo was accepted (command with a path).' $?
    echo "$TMP"|grep -q '^+successful again$'
    assertTrue "The fix was not shown (command with a path): $TMP" $?
    rm tool

    cd -
    unset MISSPELL_FIXER
    if [[ -n $coverage_wrapper ]]; then
        export COVERAGE_WRAPPER=$coverage_wrapper
    fi
    rm -rf $repo
}

# Two ignored files and a not ignored one in a repository at work/.
# The arguments are the directory to start from and the targets.
gitIgnoreRespectedWithTargets(){
    local start=$1
    shift
    cd $TEMP/work/
    git init
    printf '0.txt\n2.txt\n' >.gitignore
    cd -
    cp test/stubs/0.txt $TEMP/work/0.txt
    cp test/stubs/0.txt $TEMP/work/1.txt
    cp test/stubs/0.txt $TEMP/work/2.txt
    cd "$start"
    $RUN -rnG "$@"
    assertSame 0 $?
    cd -
    diff -ruwb test/stubs/0.txt $TEMP/work/0.txt
    assertTrue 'Gitignore not respected (first file).' $?
    diff -ruwb test/stubs/0.txt $TEMP/work/2.txt
    assertTrue 'Gitignore not respected (second file).' $?
    diff -ruwb test/expecteds/0.txt $TEMP/work/1.txt
    assertTrue 'Fixing with gitignore enabled failed' $?
    rm -rf $TEMP/work/.git/ $TEMP/work/.gitignore
    rm $TEMP/work/0.txt $TEMP/work/1.txt $TEMP/work/2.txt
}

testGitIgnoreRespectedForMoreFiles(){
    gitIgnoreRespectedWithTargets $TEMP/work .
}

testGitIgnoreRespectedFromOutside(){
    gitIgnoreRespectedWithTargets $TEMP work
}

testGitIgnoreRespectedWithOtherSpellings(){
    gitIgnoreRespectedWithTargets $TEMP ./work/
    gitIgnoreRespectedWithTargets / $TEMP/work
    # (with two slashes at its end nothing was ignored)
    gitIgnoreRespectedWithTargets $TEMP work//
}

testGitIgnoreRespectedForFileTargets(){
    gitIgnoreRespectedWithTargets $TEMP work/0.txt work/1.txt work/2.txt
}

testNamefilter(){
    cp test/stubs/0.txt $TEMP/work/0.aaa
    cp test/stubs/0.txt $TEMP/work/0.yyy
    cp test/stubs/0.txt $TEMP/work/0.zzz
    cd $TEMP
    $RUN -rni -N '*.aaa' -N '*.yyy' work
    assertSame 0 $?
    cd -
    diff -ruwb test/stubs/0.txt $TEMP/work/0.txt
    assertTrue 'Expected output differs.' $?
    diff -ruwb test/expecteds/0.txt $TEMP/work/0.aaa
    assertTrue 'Expected output differs.' $?
    diff -ruwb test/expecteds/0.txt $TEMP/work/0.yyy
    assertTrue 'Expected output differs.' $?
    diff -ruwb test/expecteds/0.txt $TEMP/work/0.zzz
    assertFalse 'Expected output equal?.' $?
    rm -rf $TEMP/work/0.aaa $TEMP/work/0.yyy $TEMP/work/0.zzz
}

# The filters of the names are arguments of find: one with a space in it
# was split, find failed, and the run found nothing (with a zero status).
testNamefilterWithSpace(){
    cp test/stubs/0.txt "$TEMP/work/my notes.aaa"
    cp test/stubs/0.txt "$TEMP/work/my other.aaa"
    cp test/stubs/0.txt "$TEMP/work/code.yyy"
    cp test/stubs/0.txt "$TEMP/work/code.zzz"
    cd $TEMP
    $RUN -rn -N 'my n*.aaa' -N '*.yyy' work 2>$TEMP/namefilter.err
    assertSame 'The typos were not fixed.' 0 $?
    assertSame 'The typos were not fixed in one iteration.' 1\
        "$(grep -c ': processing\.$' $TEMP/namefilter.err)"
    cd -
    assertSame 'find had an error.' '' "$(grep 'find:' $TEMP/namefilter.err)"
    diff -ruwb test/expecteds/0.txt "$TEMP/work/my notes.aaa"
    assertTrue 'The file of the filter with a space was not fixed.' $?
    diff -ruwb test/expecteds/0.txt $TEMP/work/code.yyy
    assertTrue 'The file of the other filter was not fixed.' $?
    diff -ruwb test/stubs/0.txt "$TEMP/work/my other.aaa"
    assertTrue 'A file outside of the filters was changed.' $?
    diff -ruwb test/stubs/0.txt $TEMP/work/code.zzz
    assertTrue 'A file outside of the filters was changed.' $?
    diff -ruwb test/stubs/0.txt $TEMP/work/0.txt
    assertTrue 'A file outside of the filters was changed.' $?
    rm "$TEMP/work/my notes.aaa" "$TEMP/work/my other.aaa"
    rm $TEMP/work/code.yyy $TEMP/work/code.zzz $TEMP/namefilter.err
}

# The whitelist file is left out of the scan by its name, also when the
# name has a space in it.
testWhitelistNameWithSpace(){
    cd $TEMP
    printf '^work/0.txt:\n' >'work/my ignore'
    printf 'accid''ently\n' >>'work/my ignore'
    cp 'work/my ignore' 'my ignore'
    TMP=$($RUN -v -w 'my ignore' work 2>&1)
    assertSame 'The run failed.' 0 $?
    cd -
    assertSame 'find had an error.' '' "$(echo "$TMP"|grep 'find:')"
    assertSame 'Something was reported.' '' "$(echo "$TMP"|grep '^work/')"
    rm "$TEMP/work/my ignore" "$TEMP/my ignore"
}

# The permissions of a file, as ls prints them.
modeOf(){
    ls -ld "$1"|cut -c1-10
}

# The same for a file which has the given mode.
modeFor(){
    : >$TEMP/mode.sample
    chmod "$1" $TEMP/mode.sample
    modeOf $TEMP/mode.sample
    rm -f $TEMP/mode.sample
}

testKeepPermissionsNormal(){
    tests=(0000 777u 444g 222R 111V)
    for i in ${tests[*]}; do
        chmod "${i:0:3}" "$TEMP/work/${i:3}.txt"
    done
    cd $TEMP
    $RUN -fnuV work
    cd -
    for i in ${tests[*]}; do
        assertSame "Permissions broken:$i" "$(modeFor "${i:0:3}")"\
            "$(modeOf "$TEMP/work/${i:3}.txt")"
        chmod 644 "$TEMP/work/${i:3}.txt"
    done
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
}

testKeepPermissionsFast(){
    tests=(0000 777u 444g 222R 111V)
    for i in ${tests[*]}; do
        chmod "${i:0:3}" "$TEMP/work/${i:3}.txt"
    done
    cd $TEMP
    $RUN -frnuV work
    cd -
    for i in ${tests[*]}; do
        assertSame "Permissions broken:$i" "$(modeFor "${i:0:3}")"\
            "$(modeOf "$TEMP/work/${i:3}.txt")"
        chmod 644 "$TEMP/work/${i:3}.txt"
    done
    # only u.txt was readable and writable
    cp -a test/expecteds/u.txt $TEMP/expected/
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
}

# The same when the fixed file is written next to the original one (that
# is how the diff is made for -s and for -v).
testKeepPermissionsWithDiff(){
    tests=(0000 777u 444g 222R 111V)
    for i in ${tests[*]}; do
        chmod "${i:0:3}" "$TEMP/work/${i:3}.txt"
    done
    cd $TEMP
    $RUN -rsnuV work >/dev/null
    cd -
    for i in ${tests[*]}; do
        assertSame "Permissions broken:$i" "$(modeFor "${i:0:3}")"\
            "$(modeOf "$TEMP/work/${i:3}.txt")"
        chmod 644 "$TEMP/work/${i:3}.txt"
    done
    # only u.txt was readable and writable
    cp -a test/expecteds/u.txt $TEMP/expected/
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
}

# Without a place for the temporary files nothing can be done.
testNoTemporaryDirectory(){
    cd $TEMP
    TMP=$(TMPDIR=$TEMP/missing-directory $RUN work 2>&1)
    assertSame 'The missing temporary directory is not in the exit code.'\
        106 $?
    cd -
    echo "$TMP"|grep -q 'Unable to create a temporary directory'
    assertTrue "The reason was not told: $TMP" $?
}

# Every rule fixes its own typo: a file with the typos of all the rules,
# one on each line, has no line left as it was, and the run finds
# nothing to fix at its end. (Some typos are fixed by a chain of rules,
# so it takes more than one iteration.)
testEveryRuleFixesItsTypo(){
    set +f
    cat rules/*.sed|\
        sed -n -e 's/^s\/\([^/]*\)\/.*$/\1/p'|\
        sed -e 's/\\[bB]//g' >$TEMP/every.typo
    set -f
    assertTrue 'The typos of the rules were not collected.'\
        "[ $(wc -l <$TEMP/every.typo) -gt 15000 ]"
    cp $TEMP/every.typo $TEMP/work/every.txt
    cd $TEMP
    $RUN -rnRVDug work/every.txt >/dev/null 2>&1
    assertSame 'Some typos were left there.' 0 $?
    cd -
    assertSame 'The number of the lines changed.'\
        "$(wc -l <$TEMP/every.typo)" "$(wc -l <$TEMP/work/every.txt)"
    assertSame 'These typos were not fixed:' ''\
        "$(paste $TEMP/every.typo $TEMP/work/every.txt|\
            awk -F '\t' '$1 == $2 { print $1 }'|head -20)"
    rm $TEMP/every.typo $TEMP/work/every.txt
}

# A read-only file is fixed by a real run in every mode (with a backup,
# with a diff, verbose), not only by -rn, and it stays read-only.
testReadOnlyFilesAreFixed(){
    local options
    local mode
    local name
    for options in -rn -r -rns -rnv; do
        for mode in 444 400 555; do
            name=$TEMP/work/readonly.$mode.txt
            printf 'accid''ently\n' >$name
            chmod $mode $name
            ls -l $name|cut -c1-10 >$TEMP/mode.$mode
        done
        cd $TEMP
        $RUN $options work >/dev/null 2>$TEMP/readonly.err
        cd -
        assertSame "There were errors with $options." ''\
            "$(grep -i -e denied -e 'cannot' $TEMP/readonly.err)"
        for mode in 444 400 555; do
            name=$TEMP/work/readonly.$mode.txt
            assertSame "The file of mode $mode was not fixed by $options."\
                'accidentally' "$(cat $name)"
            assertSame "The mode $mode was not kept by $options."\
                "$(cat $TEMP/mode.$mode)" "$(ls -l $name|cut -c1-10)"
            chmod u+w $name
            rm $name $TEMP/mode.$mode
        done
        find $TEMP/work -name '*.BAK' -exec rm -f {} +
        cp -a test/stubs/0.txt $TEMP/work/
    done
    rm $TEMP/readonly.err
}

testIgnoreBinary(){
    tests=(gif jpg png gz zip rar so so.1 o pyc dll)
    for i in ${tests[*]}; do
        cp test/stubs/0.txt "$TEMP/work/0.$i"
    done
    cd $TEMP
    $RUN -rn work
    cd -
    for i in ${tests[*]}; do
        diff -uwb test/stubs/0.txt "$TEMP/work/0.$i"
        assertTrue "Binary files changed:$i" $?
    done
    cd $TEMP
    $RUN -rnb work
    cd -
    for i in ${tests[*]}; do
        diff -uwb test/expecteds/0.txt "$TEMP/work/0.$i"
        assertTrue "Binary files unchanged:$i" $?
        rm "$TEMP/work/0.$i"
    done
}

# Each option announces itself under its own name.
testOptionsAnnounceThemselves(){
    cd $TEMP
    TMP=$($RUN -b work 2>&1)
    echo "$TMP"|grep -q '^misspell-fixer: -b Disable binary ignoring\.$'
    assertTrue 'The -b option is not announced as -b.' $?
    TMP=$($RUN -i work 2>&1)
    echo "$TMP"|grep -q '^misspell-fixer: -i Disable scm dir ignoring\.$'
    assertTrue 'The -i option is not announced as -i.' $?
    echo "$TMP"|grep -q 'binary'
    assertFalse 'The -i option talks about the binary files.' $?
    cd -
}

testVerbose(){
    runAndCompareOutput -v verbose
}

testDebug(){
    runAndCompareOutput -d debug 1
}

testDots(){
    runAndCompareOutput -o dots
}

testMNoChange(){
    cp test/nochange.txt $TEMP/work/
    cp test/nochange.txt $TEMP/expected/
    cd $TEMP
    $RUN -mvRV work
    cd -
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'Expected output differs.' $?
    rm -rf $TEMP/work/nochange.txt $TEMP/expected/nochange.txt
}

testWhitelistConflictWithRealRun(){
    runAndCompareOutput -rW whitelist_vs_real
}

testWhitelist(){
    cp test/stubs/0.txt $TEMP/work/0.txt
    cp test/stubs/0.txt $TEMP/expected/0.txt
    local whitelist=".misspell-fixer.ignore.lines"
    cd $TEMP
    assertFalse 'Whitelist should not exist' "[ -s $whitelist ]"
    $RUN -W work
    assertTrue 'Whitelist should exist' "[ -s $whitelist ]"
    cd -
    cp test/stubs/0.txt $TEMP/work/1.txt
    cp test/expecteds/0.txt $TEMP/expected/1.txt
    runAndCompare -rn
    cd $TEMP
    rm $whitelist work/1.txt expected/1.txt
    cd -
}

testWhitelistWithFileNameOverride(){
    cp test/stubs/0.txt $TEMP/work/0.txt
    cp test/stubs/0.txt $TEMP/expected/0.txt
    local whitelist=".misspell-fixer.ignore.override"
    cd $TEMP
    assertFalse 'Whitelist should not exist' "[ -s $whitelist.lines ]"
    $RUN "-Ww$whitelist" work
    assertTrue 'Whitelist should exist' "[ -s $whitelist.lines ]"
    cd -
    cp test/stubs/0.txt $TEMP/work/1.txt
    cp test/expecteds/0.txt $TEMP/expected/1.txt
    runAndCompare "-rnw$whitelist"
    cd $TEMP
    rm $whitelist.lines work/1.txt expected/1.txt
    cd -
}

# The ignore file of the patterns works as it did before the file of the
# ignored lines: with the entries which an earlier -W saved into it (they
# have the numbers of the lines, and the escaped characters of the file
# names) and with the ones written by hand, in the current directory and
# in .github too. A new -W does not touch it.
testIgnoreFileOfThePatterns(){
    local place
    local ignore
    for place in . .github; do
        ignore=$TEMP/$place/.misspell-fixer.ignore
        mkdir -p "$TEMP/$place" $TEMP/work/skipped
        cp test/stubs/0.txt $TEMP/work/0.txt
        printf 'acc''idently\n' >"$TEMP/work/a[1].txt"
        printf 'acc''idently\n' >$TEMP/work/a1.txt
        printf 'acc''idently\n' >$TEMP/work/whole.txt
        printf 'acc''idently\n' >$TEMP/work/skipped/in.txt
        {
            # as -W saved them
            printf '^work/0.txt:1:succ''esful\n'
            printf '^work/0.txt:2:succ''esful\n'
            printf '^work/a[[]1[]].txt:1:acc''idently\n'
            # a file and a directory, written by hand
            printf '^work/whole.txt\n'
            printf '^work/skipped\n'
        } >"$ignore"
        cp "$ignore" $TEMP/ignore.saved

        cd $TEMP
        runAndCountIterations -rn work
        cd -
        assertSame "Not fixed in one iteration ($place)." '0 1' "$RUN_RESULT"
        assertSame "The lines of the saved entries were not kept ($place)."\
            "$(printf 'succ''esful\nsucc''esfully\nlower than')"\
            "$(cat $TEMP/work/0.txt)"
        assertSame "The file of the escaped name was not kept ($place)."\
            'acc''idently' "$(cat "$TEMP/work/a[1].txt")"
        assertSame "The escaped name ignored another file too ($place)."\
            'accidentally' "$(cat $TEMP/work/a1.txt)"
        assertSame "The ignored file was not kept ($place)."\
            'acc''idently' "$(cat $TEMP/work/whole.txt)"
        assertSame "The ignored directory was not kept ($place)."\
            'acc''idently' "$(cat $TEMP/work/skipped/in.txt)"

        # the new entries get into the other file, next to this one
        cp test/stubs/0.txt $TEMP/work/later.txt
        cd $TEMP
        $RUN -W work
        assertSame "Saving failed ($place)." 0 $?
        $RUN work
        assertSame "Something is still found after saving ($place)." 0 $?
        cd -
        assertSame "The new entries are not next to the patterns ($place)."\
            3 "$(wc -l <"$ignore.lines"|tr -d ' ')"
        diff -u $TEMP/ignore.saved "$ignore"
        assertTrue "The file of the patterns was changed ($place)." $?

        rm "$ignore" "$ignore.lines" $TEMP/ignore.saved
        rm "$TEMP/work/a[1].txt" $TEMP/work/a1.txt $TEMP/work/whole.txt
        rm -r $TEMP/work/skipped $TEMP/work/later.txt
    done
    rmdir $TEMP/.github
}

# An ignored line is recognised by its text, so it stays ignored when it
# gets to another line of the file, or when it is indented in another
# way. (The saved entries had the line numbers in them, so they were
# lost when a line was put in above them.)
testIgnoredLinesAreFoundAnywhere(){
    local tab=$'\t'
    mkdir $TEMP/lines
    cd $TEMP/lines
    printf 'first\n  the all''ways  here\n' >a.txt
    $RUN -W .
    assertSame 'Saving the ignored lines failed.' 0 $?
    assertSame 'The saved entry differs.'\
        "./a.txt${tab}all""ways${tab}the all""ways here"\
        "$(cat .misspell-fixer.ignore.lines)"

    printf 'new\n\nfirst\n\tthe   all''ways here\n' >a.txt
    cp a.txt $TEMP/lines.expected
    runAndCountIterations -rn .
    assertSame 'The ignored line was found at its new place.'\
        '0 0' "$RUN_RESULT"
    diff -u $TEMP/lines.expected a.txt
    assertTrue 'The ignored line was changed.' $?
    rm $TEMP/lines.expected
    $RUN -W .
    assertSame 'An entry was saved again.'\
        1 "$(wc -l <.misspell-fixer.ignore.lines|tr -d ' ')"

    # a line with another text is not the ignored one
    printf 'first\nthe all''ways there\n' >a.txt
    $RUN .
    assertSame 'A changed line is still ignored.' 1 $?
    # the file of the patterns is used together with this one
    printf '^./a.txt:2:\n' >.misspell-fixer.ignore
    $RUN .
    assertSame 'The patterns were not used.' 0 $?
    cd -
    rm -rf $TEMP/lines
}

# The ignored typo of a line stays there when another typo of the line
# is fixed: the fix changes the text of the line, so the next iteration
# of the run would not recognise it.
testIgnoredTypoStaysWhenItsLineIsFixed(){
    mkdir $TEMP/lines
    cd $TEMP/lines
    printf 'all''ways dif''erent\n' >a.txt
    # (the second typo is found only with -u)
    $RUN -W a.txt
    runAndCountIterations -rnu a.txt
    assertSame 'The other typo was not fixed in one iteration.'\
        '0 1' "$RUN_RESULT"
    assertSame 'The ignored typo was fixed.'\
        'all''ways different' "$(cat a.txt)"
    cd -
    rm -rf $TEMP/lines
}

testIgnoredLinesInTheGithubDirectory(){
    mkdir -p $TEMP/lines/.github
    cd $TEMP/lines
    printf 'all''ways\n' >a.txt
    printf 'other\tentry\tof a line\n' >.github/.misspell-fixer.ignore.lines
    $RUN -W a.txt
    assertSame 'The entry was not saved next to the other ones.'\
        2 "$(wc -l <.github/.misspell-fixer.ignore.lines|tr -d ' ')"
    assertFalse 'An ignore file was made in the current directory.'\
        "[ -e .misspell-fixer.ignore.lines ]"
    $RUN a.txt
    assertSame 'The ignored line was found.' 0 $?
    cp .github/.misspell-fixer.ignore.lines .
    $RUN a.txt
    assertSame 'The ignore files of two places were accepted.' 105 $?
    cd -
    rm -rf $TEMP/lines
}

testWhitelistConflictWithDoubleWhitelist(){
    echo x > $TEMP/.misspell-fixer.ignore
    mkdir $TEMP/.github
    echo x > $TEMP/.github/.misspell-fixer.ignore
    runAndCompareOutput -r whitelist_vs_double_configs

    cd $TEMP
    $RUN -r .
    assertSame 105 $?
    cd -

    rm -rf $TEMP/.github $TEMP/.misspell-fixer.ignore
}

# The misspellings below are written in two pieces
# to keep them hidden from the self spelling test.
testOneSidedWordBoundaries(){
    printf 'dif''erent indiferent\nxaddresse addresses\n' >$TEMP/work/1.txt
    printf 'different indiferent\nxaddress addresses\n' >$TEMP/expected/1.txt
    runAndCompare -rnu 0 u
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

testOneSidedWordBoundariesNarrowed(){
    MISSPELL_FIXER_NARROW=1 testOneSidedWordBoundaries
}

# A file without a newline at its end: its last word is not one word
# with the first word of the next file. (Whichever of the two is the
# next one.)
testWordsAtTheEndsOfTheFilesNarrowed(){
    printf 'all''ways' >$TEMP/work/1.txt
    printf 'dif''erent' >$TEMP/work/2.txt
    printf 'always' >$TEMP/expected/1.txt
    printf 'different' >$TEMP/expected/2.txt
    MISSPELL_FIXER_NARROW=1 runAndCompare -rnu 0 u
    rm $TEMP/work/1.txt $TEMP/work/2.txt
    rm $TEMP/expected/1.txt $TEMP/expected/2.txt
}

# When sed fails on a file, the file stays as it was. (The runs which
# write the fixed text into a work file first, as the ones with -v, -s
# or with backups, put the cut output of the failed sed in its place.)
# The sed of this test fails only when it gets its script as the fixing
# of a file gives it.
testFailingSedKeepsTheFile(){
    local options
    mkdir $TEMP/failing-sed
    {
        echo '#!/bin/bash'
        echo 'for argument; do'
        echo '    case $argument in'
        echo '        /dev/fd/*|/proc/*/fd/*)'
        echo '            echo "sed: failing for the test" >&2'
        echo '            exit 1'
        echo '        ;;'
        echo '    esac'
        echo 'done'
        echo 'exec "$REAL_SED" "$@"'
    } >$TEMP/failing-sed/sed
    chmod +x $TEMP/failing-sed/sed
    export REAL_SED
    REAL_SED=$(command -v sed)
    printf 'all''ways\n' >$TEMP/failing-sed/original.txt
    for options in -rn -rnv -r -rs -frnv -fr; do
        cp $TEMP/failing-sed/original.txt $TEMP/work/1.txt
        cd $TEMP
        PATH=$TEMP/failing-sed:$PATH $RUN $options work/1.txt >/dev/null 2>&1
        TMP=$?
        cd -
        assertSame "The remained typo is not in the exit code with $options."\
            1 $TMP
        diff -u $TEMP/failing-sed/original.txt $TEMP/work/1.txt
        assertTrue "The file was changed by a failing sed with $options." $?
        assertSame "Files were left behind with $options." ''\
            "$(find $TEMP/work -name '1.txt?*')"
    done
    # and a dry run shows no diff of it
    cd $TEMP
    TMP=$(PATH=$TEMP/failing-sed:$PATH runAndPrintOutput -s work/1.txt\
        2>/dev/null|grep -c '^[-+]')
    cd -
    assertSame 'A dry run showed the diff of a failing sed.' 0 "$TMP"
    unset REAL_SED
    rm -rf $TEMP/failing-sed $TEMP/work/1.txt
}

# When find can not list every target file, the run tells it with its
# exit code (it returned the code of a run without any problem), and it
# still processes the files which were listed.
testFailingFindIsReported(){
    cd $TEMP
    TMP=$($RUN work not-existing-target 2>&1|\
        grep -c 'not every file was checked')
    assertSame 'The failure of find was not told.' 1 "$TMP"
    $RUN -rn work not-existing-target
    assertSame 'The failure of find is not in the exit code.' 108 $?
    cd -
    cp -a test/expecteds/0.txt $TEMP/expected/
    diff -ruwb $TEMP/expected/ $TEMP/work/
    assertTrue 'The listed files were not fixed.' $?
}

# The identifiers (-I): a rule with word boundaries did not find its typo
# in a part of an identifier (some_typo_here, someTypoHere), because the
# identifier is one word. With -I the parts are fixed too.
writeIdentifiers(){
    {
        printf 'int MY_ACH''EIVE_COUNT = 1;\n'
        printf 'int my_ach''eive_count(int theAch''eivedValue);\n'
        printf 'int HTTPAch''eiveServer, ach''eive2, _ach''eive;\n'
        # the rules for the end and for the start of a word
        printf 'char *isSuccess''fullNow, *was_success''full_then;\n'
        printf 'char *not_di''ferentiate_it, *x_di''fer;\n'
        # a whole word rule and a rule without boundaries in one identifier
        printf 'int ach''eive_succ''esful, some_Ach''eivements99x;\n'
        # These stay: the parts are short, or the fix is not one word.
        printf 'int cl''as_n''am, my_every''time_flag, my_has''nt_flag;\n'
    } >"$1"
}

testIdentifierParts(){
    local narrow
    {
        echo 'int MY_ACHIEVE_COUNT = 1;'
        echo 'int my_achieve_count(int theAchievedValue);'
        echo 'int HTTPAchieveServer, achieve2, _achieve;'
        echo 'char *isSuccessfulNow, *was_successful_then;'
        echo 'char *not_differentiate_it, *x_differ;'
        echo 'int achieve_successful, some_Achievements99x;'
        printf 'int cl''as_n''am, my_every''time_flag, my_has''nt_flag;\n'
    } >$TEMP/expected/1.txt
    for narrow in 0 1; do
        writeIdentifiers $TEMP/work/1.txt
        cd $TEMP
        MISSPELL_FIXER_NARROW=$narrow\
            runAndCountIterations -rnIuRVD work/1.txt 2>/dev/null
        cd -
        assertSame "Not fixed in one iteration (narrow: $narrow)." '0 1'\
            "$RUN_RESULT"
        diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
        assertTrue "Expected output differs (narrow: $narrow)." $?
    done

    # without the option only the rule without boundaries has a match
    writeIdentifiers $TEMP/work/1.txt
    writeIdentifiers $TEMP/expected/1.txt
    sed -i.bak -e 's/_succ''esful/_successful/' $TEMP/expected/1.txt
    rm $TEMP/expected/1.txt.bak
    cd $TEMP
    runAndCountIterations -rnuRVD work/1.txt 2>/dev/null
    cd -
    assertSame 'Not fixed in one iteration (without -I).' '0 1'\
        "$RUN_RESULT"
    diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
    assertTrue 'The identifiers were fixed without -I.' $?
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# The identifier is the typo which is reported, so that is what the
# ignore file has, and a dry run shows its fix.
testIdentifierPartsAreReportedAndIgnored(){
    printf 'int my_ach''eive_count;\n' >$TEMP/work/1.txt
    cd $TEMP
    TMP=$(runAndPrintOutput -sIV work/1.txt 2>/dev/null)
    echo "$TMP"|grep -q '^+int my_achieve_count;$'
    assertTrue "The fix was not shown: $TMP" $?
    $RUN -IV work/1.txt 2>/dev/null
    assertSame 'The dry run did not report the typo.' 1 $?
    $RUN -W -IV work/1.txt 2>/dev/null
    assertSame 'Saving failed.' 0 $?
    assertSame 'The saved entry is not the expected one.'\
        "$(printf 'work/1.txt\tmy_ach''eive_count\tint my_ach''eive_count;')"\
        "$(cat .misspell-fixer.ignore.lines)"
    runAndCountIterations -rnIV work/1.txt 2>/dev/null
    assertSame 'The ignored identifier was not ignored.' '0 0' "$RUN_RESULT"
    cd -
    assertSame 'The ignored identifier was fixed.'\
        "$(printf 'int my_ach''eive_count;')" "$(cat $TEMP/work/1.txt)"
    rm $TEMP/.misspell-fixer.ignore.lines $TEMP/work/1.txt
}

# The same with the sed of BSD and macOS (its stand-in), which needs its
# own word boundaries in the rules made for the identifiers too.
testIdentifierPartsWithBsdSed(){
    if [[ $(echo 'a b'|sed -e 's/\bb\b/x/' 2>/dev/null) != 'a x' ]]; then
        echo 'The sed is not a GNU one so we do not test with the stand-in.'
        return
    fi
    local options
    export REAL_SED
    REAL_SED=$(command -v sed)
    for options in -rnIV -frnIV -rnvIV; do
        printf 'int my_ach''eive_count, theAch''eivedValue;\n'\
            >$TEMP/work/1.txt
        cd $TEMP
        PATH=$OLDPWD/test/bsd-sed:$PATH\
            runAndCountIterations $options work/1.txt 2>/dev/null
        cd -
        assertSame "Not fixed in one iteration by $options." '0 1'\
            "$RUN_RESULT"
        assertSame "Expected output differs with $options."\
            'int my_achieve_count, theAchievedValue;'\
            "$(cat $TEMP/work/1.txt)"
    done
    unset REAL_SED
    rm $TEMP/work/1.txt
}

# An older ugrep (3.7) does not find some of the whole words when other
# patterns are the starts of them: with these three typos in the files
# the second one stayed there, and the run ended with 0.
testWholeWordsWhichStartWithOtherTypos(){
    local narrow
    for narrow in 0 1; do
        {
            printf 'a com''and\n'
            printf 'x com''ando y\n'
            printf 'the com''any\n'
            printf "it did""nt' work\n"
        } >$TEMP/work/1.txt
        {
            echo 'a command'
            echo 'x commando y'
            echo 'the company'
            echo "it didn't work"
        } >$TEMP/expected/1.txt
        cd $TEMP
        MISSPELL_FIXER_NARROW=$narrow\
            runAndCountIterations -rnVD work/1.txt 2>/dev/null
        cd -
        assertSame "Not fixed in one iteration (narrow: $narrow)." '0 1'\
            "$RUN_RESULT"
        diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
        assertTrue "Expected output differs (narrow: $narrow)." $?
    done
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# A UTF-16 file (with its byte order mark): an ugrep reads it as such,
# and finds its typos, but sed can not fix them, so every real run ended
# with 1 because of it. Such a file is left out now, as with the other
# greps.
testUtf16FileIsLeftOut(){
    printf '\377\376s\000u\000c\000c\000e\000s\000f\000u\000l\000\n\000'\
        >$TEMP/work/utf16.txt
    cp $TEMP/work/utf16.txt $TEMP/utf16.saved
    printf 'succ''esful\n' >$TEMP/work/1.txt
    cd $TEMP
    runAndCountIterations -rn work/utf16.txt work/1.txt 2>/dev/null
    cd -
    assertSame 'Not fixed in one iteration.' '0 1' "$RUN_RESULT"
    assertSame 'The other file was not fixed.'\
        'successful' "$(cat $TEMP/work/1.txt)"
    cmp -s $TEMP/utf16.saved $TEMP/work/utf16.txt
    assertTrue 'The UTF-16 file was changed.' $?
    rm $TEMP/utf16.saved $TEMP/work/utf16.txt $TEMP/work/1.txt
}

# The sed of BusyBox: it does not know -b, as the one of BSD, but its -i
# is like the one of the GNU sed. It was taken for a GNU one (by the
# text of its error message), so every fix failed with it.
testSedOfBusyBox(){
    local options
    if ! echo x|busybox sed -e 's/x/y/' >/dev/null 2>&1; then
        echo 'There is no BusyBox sed here so we do not test with it.'
        return
    fi
    mkdir $TEMP/busybox-sed
    printf '#!/bin/bash\nexec busybox sed "$@"\n' >$TEMP/busybox-sed/sed
    chmod +x $TEMP/busybox-sed/sed
    for options in -rn -frn -rnv; do
        printf 'succ''esful all''ways\n' >$TEMP/work/1.txt
        cd $TEMP
        PATH=$TEMP/busybox-sed:$PATH\
            runAndCountIterations $options -u work/1.txt 2>/dev/null
        cd -
        assertSame "Not fixed in one iteration by $options." '0 1'\
            "$RUN_RESULT"
        assertSame "Expected output differs with $options."\
            'successful always' "$(cat $TEMP/work/1.txt)"
    done
    rm -r $TEMP/busybox-sed $TEMP/work/1.txt
}

# The names of the binary files were used for the directories too (a
# directory named proj.a was skipped with everything in it), and a text
# file with .so. in its name was taken as a versioned library.
testBinaryNamesAreForFilesOnly(){
    mkdir -p $TEMP/names/proj.a $TEMP/names/build.o
    cd $TEMP/names
    printf 'succ''esful\n' >proj.a/1.txt
    printf 'succ''esful\n' >build.o/2.txt
    printf 'succ''esful\n' >notes.so.txt
    printf 'succ''esful\n' >libsome.so.1
    printf 'succ''esful\n' >libsome.so.1.2.3
    printf 'succ''esful\n' >some.a
    runAndCountIterations -rn . 2>/dev/null
    assertSame 'Not fixed in one iteration.' '0 1' "$RUN_RESULT"
    assertSame 'The text files were not fixed, or a binary one was.'\
        'libsome.so.1 libsome.so.1.2.3 some.a'\
        "$(grep -rl 'succ''esful' .|sed -e 's/^\.\///'|sort|tr '\n' ' '|sed -e 's/ $//')"
    cd -
    rm -r $TEMP/names
}

# Only the first 200 bytes of the text of a line are saved, and those
# are what count later. The cut was made in the middle of a UTF-8
# character too, which left a broken character in the ignore file.
testLongIgnoredLines(){
    local xs
    local ys
    local e_acute
    xs=$(printf '%188s' ''|tr ' ' x)
    ys=$(printf '%189s' ''|tr ' ' y)
    e_acute=$(printf '\303\251')
    {
        # the character is the 199th and the 200th byte: it is kept
        echo "succ""esful $xs$e_acute the rest of the first"
        # it is the 200th and the 201st byte: it is left out
        echo "succ""esful $ys$e_acute the rest of the second"
    } >$TEMP/work/1.txt
    cd $TEMP
    $RUN -W work/1.txt 2>/dev/null
    assertSame 'Saving failed.' 0 $?
    {
        printf 'work/1.txt\tsucc''esful\tsucc''esful %s%s\n' "$xs" "$e_acute"
        printf 'work/1.txt\tsucc''esful\tsucc''esful %s\n' "$ys"
    } >$TEMP/long.expected
    diff $TEMP/long.expected .misspell-fixer.ignore.lines >/dev/null
    assertTrue 'The saved texts are not the expected ones.' $?

    # a change after the saved part of the line does not matter
    {
        echo "succ""esful $xs$e_acute another rest"
        echo "succ""esful $ys$e_acute another rest too"
    } >work/1.txt
    $RUN work/1.txt 2>/dev/null
    assertSame 'A change after the saved part lost the entry.' 0 $?
    # a change in the saved part does
    echo "succ""esful ${xs}w$e_acute the rest" >work/1.txt
    $RUN work/1.txt 2>/dev/null
    assertSame 'A changed line is still ignored.' 1 $?
    cd -
    rm $TEMP/.misspell-fixer.ignore.lines $TEMP/long.expected
    rm $TEMP/work/1.txt
}

# A file of the ignored lines with the line ends of Windows (git can
# check it out like that): none of its entries matched.
testIgnoredLinesWithWindowsLineEnds(){
    printf 'succ''esful\n' >$TEMP/work/1.txt
    printf 'work/1.txt\tsucc''esful\tsucc''esful\r\n'\
        >$TEMP/.misspell-fixer.ignore.lines
    cd $TEMP
    runAndCountIterations -rn work/1.txt 2>/dev/null
    cd -
    assertSame 'The entry did not match.' '0 0' "$RUN_RESULT"
    rm $TEMP/.misspell-fixer.ignore.lines $TEMP/work/1.txt
}

# A file of the ignored lines which has no newline at its end (it was
# edited by hand): the first new entry of -W was written after the last
# line, as its rest, so both of them were lost.
testSavingAfterALineWithoutNewline(){
    printf 'succ''esful\n' >$TEMP/work/1.txt
    printf 'other\tentry\tof a line' >$TEMP/.misspell-fixer.ignore.lines
    cd $TEMP
    $RUN -W work/1.txt 2>/dev/null
    assertSame 'Saving failed.' 0 $?
    cd -
    assertSame 'The entries are not on lines of their own.'\
        "$(printf 'other\tentry\tof a line\nwork/1.txt\tsucc''esful\tsucc''esful')"\
        "$(cat $TEMP/.misspell-fixer.ignore.lines)"
    rm $TEMP/.misspell-fixer.ignore.lines $TEMP/work/1.txt
}

# -W ended with 0 when it could not write its file (in a directory
# which is not there for example), so nothing was saved, without a sign
# in the exit code.
testSavingIntoAMissingDirectoryFails(){
    printf 'succ''esful\n' >$TEMP/work/1.txt
    cd $TEMP
    TMP=$($RUN -W -w missing-directory/ignore work/1.txt 2>&1)
    assertSame 'The failing save is not in the exit code.' 110 $?
    cd -
    echo "$TMP"|grep -q 'missing-directory/ignore.lines can not be written'
    assertTrue "The failing save was not told: $TMP" $?
    rm $TEMP/work/1.txt
}

# The file was moved to its backup, then the fixed one was moved to its
# place: a run which was stopped between the two left the file only as
# its backup. Now the backup is a copy, and there is one move. The stub
# mv fails on every move which puts a file to the place of another one,
# as a run stopped at that point.
testFailingMoveKeepsTheFile(){
    local options
    mkdir $TEMP/failing-mv
    {
        echo '#!/bin/bash'
        echo 'if [[ $1 = -n ]]; then'
        echo '    exec "$REAL_MV" "$@"'
        echo 'fi'
        echo 'exit 1'
    } >$TEMP/failing-mv/mv
    chmod +x $TEMP/failing-mv/mv
    export REAL_MV
    REAL_MV=$(command -v mv)
    for options in -r -rs -frv; do
        printf 'succ''esful\n' >$TEMP/work/1.txt
        cd $TEMP
        PATH=$TEMP/failing-mv:$PATH $RUN $options work/1.txt >/dev/null 2>&1
        assertSame "The failing move is not in the exit code ($options)."\
            1 $?
        cd -
        assertSame "The file is not there as it was ($options)."\
            'succ''esful' "$(cat $TEMP/work/1.txt 2>&1)"
        assertSame "The backup is not the copy of the file ($options)."\
            'succ''esful' "$(cat $TEMP/work/1.txt.BAK 2>&1)"
        rm -f $TEMP/work/1.txt.BAK
        assertSame "Something was left next to the file ($options)."\
            '1.txt' "$(cd $TEMP/work && ls|grep '^1\.'|tr '\n' ' '|sed -e 's/ $//')"
    done
    unset REAL_MV
    rm -r $TEMP/failing-mv $TEMP/work/1.txt
}

# An ignore file given with a directory (-w conf/ignore): the real run
# did not skip it, so it fixed the saved typos in the ignore file
# itself, and the next run fixed the typo which was ignored before.
testIgnoreFileInADirectoryIsNotFixed(){
    mkdir -p $TEMP/own/conf $TEMP/own/src
    printf 'succ''esful\n' >$TEMP/own/src/1.txt
    cd $TEMP/own
    $RUN -W -w conf/ignore . 2>/dev/null
    assertSame 'Saving failed.' 0 $?
    cp conf/ignore.lines $TEMP/ignore.saved
    printf '^nothing:1:succ''esful\n' >conf/ignore
    runAndCountIterations -rn -w conf/ignore . 2>/dev/null
    assertSame 'The first real run fixed something.' '0 0' "$RUN_RESULT"
    runAndCountIterations -rn -w conf/ignore . 2>/dev/null
    assertSame 'The second real run fixed something.' '0 0' "$RUN_RESULT"
    cd -
    diff -u $TEMP/ignore.saved $TEMP/own/conf/ignore.lines
    assertTrue 'The file of the ignored lines was changed.' $?
    assertSame 'The file of the patterns was changed.'\
        '^nothing:1:succ''esful' "$(cat $TEMP/own/conf/ignore)"
    assertSame 'The ignored typo was fixed.'\
        'succ''esful' "$(cat $TEMP/own/src/1.txt)"
    rm -r $TEMP/own $TEMP/ignore.saved
}

# The rules of a match were looked up by its text as a part of the rule,
# so the rules of the longer typos with this one in them were used too:
# an ignored typo was fixed when a typo which is a part of it was in the
# same line. Now a rule belongs to a match when that is its whole key.
testIgnoredTypoWithAnotherTypoInIt(){
    printf 'qou''te unqou''tes\n' >$TEMP/work/1.txt
    printf 'work/1.txt\tunqou''tes\tqou''te unqou''tes\n'\
        >$TEMP/.misspell-fixer.ignore.lines
    cd $TEMP
    runAndCountIterations -rnD work/1.txt 2>/dev/null
    cd -
    assertSame 'Not fixed in one iteration.' '0 1' "$RUN_RESULT"
    assertSame 'The ignored typo was fixed.'\
        'quote unqou''tes' "$(cat $TEMP/work/1.txt)"
    rm $TEMP/.misspell-fixer.ignore.lines $TEMP/work/1.txt
}

# A grep which knows only the short options (the one of BusyBox): the
# text option was given in its long form, so such a grep failed, and
# the run ended with nothing found.
testGrepWithShortOptionsOnly(){
    if ! echo x|busybox grep -q x 2>/dev/null; then
        echo 'There is no BusyBox grep here so we do not test with it.'
        return
    fi
    mkdir $TEMP/short-grep
    printf '#!/bin/bash\nexec busybox grep "$@"\n' >$TEMP/short-grep/grep
    chmod +x $TEMP/short-grep/grep
    MISSPELL_FIXER_GREP=$TEMP/short-grep/grep\
        runAndCompare -rnRVDug 0 R V D u g 2>/dev/null
    rm -r $TEMP/short-grep
}

# A pattern of the ignore file which the grep does not accept: the
# filtering failed, its empty output was taken as the list of the matches,
# so the run ended as if there were no typos. Now it is refused at the
# start. (A grep which does not tell about the wrong pattern can not be
# checked this way.)
testWrongPatternInTheIgnoreFile(){
    printf '^a[1.txt\n' >$TEMP/wrong.ignore
    grep -q -f $TEMP/wrong.ignore /dev/null 2>/dev/null
    if [[ $? -lt 2 ]]; then
        echo 'The grep accepts this pattern so we do not test it.'
        rm $TEMP/wrong.ignore
        return
    fi
    mv $TEMP/wrong.ignore $TEMP/.misspell-fixer.ignore
    printf 'succ''esful\n' >$TEMP/work/1.txt
    cd $TEMP
    TMP=$($RUN -rn work/1.txt 2>&1)
    assertSame 'The wrong pattern is not in the exit code.' 110 $?
    cd -
    echo "$TMP"|grep -q 'The patterns of .misspell-fixer.ignore can not be used'
    assertTrue "The wrong pattern was not told: $TMP" $?
    assertSame 'The file was changed.' 'succ''esful' "$(cat $TEMP/work/1.txt)"
    rm $TEMP/.misspell-fixer.ignore $TEMP/work/1.txt
}

# A failing search was taken as a search which found nothing: a real run
# ended with 0 while a file was not even read. Now the files which can
# be read are fixed, and the exit code tells about the others.
testFailingSearchIsReported(){
    local narrow
    printf 'succ''esful\n' >$TEMP/work/unreadable.txt
    chmod a-r $TEMP/work/unreadable.txt
    if [[ -r $TEMP/work/unreadable.txt ]]; then
        echo 'Every file can be read here (root?) so we do not test this.'
        rm $TEMP/work/unreadable.txt
        return
    fi
    for narrow in 0 1; do
        printf 'succ''esful\n' >$TEMP/work/1.txt
        cd $TEMP
        TMP=$(MISSPELL_FIXER_NARROW=$narrow $RUN -rn work 2>&1)
        assertSame "The failing search is not in the exit code ($narrow)."\
            109 $?
        cd -
        echo "$TMP"|grep -q 'The search failed for a part of the files'
        assertTrue "The failing search was not told ($narrow): $TMP" $?
        assertSame "The file which can be read was not fixed ($narrow)."\
            'successful' "$(cat $TEMP/work/1.txt)"
    done
    chmod u+rw $TEMP/work/unreadable.txt
    rm $TEMP/work/unreadable.txt $TEMP/work/1.txt
}

# -P takes a number. Anything else made xargs fail, which was taken as
# nothing found.
testParallelismHasToBeANumber(){
    cd $TEMP
    TMP=$($RUN -rn -P x work 2>&1)
    assertSame 'A -P which is not a number was accepted.' 101 $?
    cd -
    echo "$TMP"|grep -q 'Option -P requires a number: x'
    assertTrue "The wrong -P was not told: $TMP" $?
}

# With a UTF-8 locale in LC_ALL the grep took a letter of another
# alphabet as a part of the word, the collecting of the words for the
# narrowing did not: the narrowed rules missed the typo next to such a
# letter, which the direct search fixed. Now both work with bytes.
testLocaleDoesNotChangeTheWords(){
    local locale
    local options
    locale=$(locale -a 2>/dev/null|grep -i 'utf-*8'|head -1)
    if [[ -z $locale ]]; then
        echo 'There is no UTF-8 locale here so we do not test with one.'
        return
    fi
    for options in -rnu -rnuRVD; do
        {
            printf '\303\251add''resse\n'
            printf 'di''ferent\303\251\n'
        } >$TEMP/work/1.txt
        {
            printf '\303\251address\n'
            printf 'different\303\251\n'
        } >$TEMP/expected/1.txt
        cd $TEMP
        LC_ALL=$locale runAndCountIterations $options work/1.txt 2>/dev/null
        cd -
        assertSame "Not fixed in one iteration by $options." '0 1'\
            "$RUN_RESULT"
        diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
        assertTrue "Expected output differs with $options." $?
    done
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# The parallel greps (-P, -f) wrote into the same output, and cut the
# records of each other, so a part of the files stayed as it was. It
# needs more than 100 files (so more than one grep), and more output
# from a grep than what it writes at once. -W saves what the search
# found, so every match has to be there, as it is.
testParallelSearchKeepsTheMatches(){
    local dir=parallel/a_long_name_to_have_long_records_in_the_match_list
    local files=300
    local lines=40
    mkdir -p $TEMP/$dir
    cd $TEMP
    awk -v dir=$dir -v files=$files -v lines=$lines 'BEGIN {
        for (f = 1; f <= files; f++) {
            file = dir "/file_" f ".txt"
            for (l = 1; l <= lines; l++) {
                print "succ""esful line " l >file
                print file "\tsucc""esful\tsucc""esful line " l
            }
            close(file)
        }
    }' | LC_ALL=C sort >$TEMP/parallel.expected
    # (xargs is watched: the search has to get the asked parallelism)
    mkdir $TEMP/watched-xargs
    {
        echo '#!/bin/bash'
        echo 'echo "$*" >>"$XARGS_LOG"'
        echo 'exec "$REAL_XARGS" "$@"'
    } >$TEMP/watched-xargs/xargs
    chmod +x $TEMP/watched-xargs/xargs
    export REAL_XARGS XARGS_LOG=$TEMP/xargs.log
    REAL_XARGS=$(command -v xargs)
    PATH=$TEMP/watched-xargs:$PATH $RUN -W -P 8 parallel 2>/dev/null
    assertSame 'Saving failed.' 0 $?
    grep -q -e '-P 8 ' $TEMP/xargs.log
    assertTrue 'The search was not parallel.' $?
    unset REAL_XARGS XARGS_LOG
    rm -r $TEMP/watched-xargs $TEMP/xargs.log
    LC_ALL=C sort .misspell-fixer.ignore.lines >$TEMP/parallel.saved
    cd -
    TMP=$(diff $TEMP/parallel.expected $TEMP/parallel.saved|grep -c '^[<>]')
    assertSame 'The saved matches differ from the expected ones.' 0 "$TMP"
    rm -r $TEMP/parallel $TEMP/parallel.expected $TEMP/parallel.saved
    rm $TEMP/.misspell-fixer.ignore.lines
}

# A file name which is not valid UTF-8 (a Latin-1 one for example): an
# ugrep read the list of the matches as a binary file because of it, so
# the run fixed nothing at all, and said that everything was fine.
testFileNameOfAnotherEncoding(){
    local odd
    odd=$(printf 'caf\351.txt')
    mkdir $TEMP/odd
    if ! printf 'succ''esful\n' 2>/dev/null >"$TEMP/odd/$odd"; then
        echo 'Such a file name is not accepted here so we do not test it.'
        rmdir $TEMP/odd
        return
    fi
    printf 'succ''esful\n' >$TEMP/odd/a.txt
    printf 'succ''esful\n' >$TEMP/odd/b.txt
    # with the ignore files in use too
    printf '^odd/nothing\n' >$TEMP/.misspell-fixer.ignore
    printf 'odd/b.txt\tsucc''esful\tsucc''esful\n'\
        >$TEMP/.misspell-fixer.ignore.lines
    cd $TEMP
    runAndCountIterations -rn odd 2>/dev/null
    cd -
    assertSame 'Not fixed in one iteration.' '0 1' "$RUN_RESULT"
    assertSame 'The file with the odd name was not fixed.'\
        'successful' "$(cat "$TEMP/odd/$odd")"
    assertSame 'The other file was not fixed.'\
        'successful' "$(cat $TEMP/odd/a.txt)"
    assertSame 'The ignored typo was fixed.'\
        'succ''esful' "$(cat $TEMP/odd/b.txt)"
    rm -r $TEMP/odd $TEMP/.misspell-fixer.ignore
    rm $TEMP/.misspell-fixer.ignore.lines
}

# A name with a newline in it was read as two names: the file was not
# found, and the file named as the second part was processed in its
# place, even when it was not among the targets.
testNewlineInFileNames(){
    local newline=$'\n'
    mkdir -p "$TEMP/newline/target/a${newline}directory"
    if ! printf 'all''ways\n' 2>/dev/null\
        >"$TEMP/newline/target/one${newline}two.txt"
    then
        echo 'No newline in the file names here so we do not test it.'
        rm -rf $TEMP/newline
        return
    fi
    printf 'all''ways\n' >"$TEMP/newline/target/a${newline}directory/two.txt"
    printf 'all''ways\n' >$TEMP/newline/target/plain.txt
    printf 'all''ways\n' >$TEMP/newline/two.txt
    cd $TEMP/newline
    TMP=$($RUN -rn target 2>&1|grep -c 'Skipping it because of the newline')
    cd -
    assertSame 'The skipped names were not told.' 2 "$TMP"
    assertSame 'The file with a usual name was not fixed.'\
        always "$(cat $TEMP/newline/target/plain.txt)"
    assertSame 'A file which is not a target was changed.'\
        'all''ways' "$(cat $TEMP/newline/two.txt)"
    assertSame 'The file with a newline in its name was changed.'\
        'all''ways' "$(cat "$TEMP/newline/target/one${newline}two.txt")"
    rm -rf $TEMP/newline
}

testPatternsWithPunctuationNarrowed(){
    printf 'greater t''hen carnagie-mellon\n' >$TEMP/work/1.txt
    printf 'greater than carnegie-mellon\n' >$TEMP/expected/1.txt
    MISSPELL_FIXER_NARROW=1 runAndCompare -rnV 0 V
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# Every typo of a line has to be listed, not only the first one.
# (An older ugrep names the file and the line only for the first match
# of a line.)
moreTyposInOneLine(){
    printf 'accid''ently allw''ays accid''ently\nallw''ays dif''erent\n'\
        >$TEMP/work/1.txt
    printf 'accidentally always accidentally\nalways different\n'\
        >$TEMP/expected/1.txt
    cd $TEMP
    TMP=$($RUN -vu work/1.txt 2>&1|grep '^work/1.txt:'|tr '\n' ' ')
    cd -
    assertSame 'Not every typo is listed.'\
        "$(printf 'work/1.txt:1:%s work/1.txt:1:%s work/1.txt:2:%s work/1.txt:2:%s '\
            'accid''ently' 'allw''ays' 'allw''ays' 'dif''er')"\
        "$TMP"
    cd $TEMP
    runAndCountIterations -rnu work/1.txt
    assertSame 'The typos were not fixed in one iteration.' '0 1' "$RUN_RESULT"
    cd -
    diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
    assertTrue 'Expected output differs.' $?
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

testMoreTyposInOneLine(){
    moreTyposInOneLine
}

testMoreTyposInOneLineNarrowed(){
    MISSPELL_FIXER_NARROW=1 moreTyposInOneLine
}

# Rules which contradicted each other: the default rules turned these
# words into other typos (the first two lost their last letter, the last
# one got a second s).
testWordsOfTheResolvedContradictions(){
    printf 'pre''ceed pre''ceeds pre''ceeding pre''ceeded\n' >$TEMP/work/1.txt
    printf 'expre''sssion expre''sssions\n' >>$TEMP/work/1.txt
    printf 'precede precedes preceding preceded\n' >$TEMP/expected/1.txt
    printf 'expression expressions\n' >>$TEMP/expected/1.txt
    cd $TEMP
    runAndCountIterations -rn work/1.txt
    assertSame 'The words were not fixed in one iteration.' '0 1' "$RUN_RESULT"
    cd -
    diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
    assertTrue 'Expected output differs.' $?
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# Rules which matched inside of longer words changed real words too
# (the first word of this list became "halways"). These words stay now.
testRealWordsAreNotChanged(){
    {
        echo 'hallways bellwether bellwethers zealot zealots cadres padres'
        echo 'accoutrements carefully carefuller stomachache commingle'
        echo 'commingled depressions repressions cancelation'
        echo 'Abbott corset corsets programmes Barrera customising'
        echo 'factorisation ferrosilicon labiovelar subterraneously'
        echo 'bevelment manway underriver vacual Caswellite virtuless'
    } >$TEMP/work/1.txt
    cp $TEMP/work/1.txt $TEMP/expected/1.txt
    cd $TEMP
    runAndCountIterations -rnRVDu work/1.txt
    assertSame 'Something was found in the real words.' '0 0' "$RUN_RESULT"
    cd -
    diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
    assertTrue 'Real words were changed.' $?
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# The typos of the same rules are still fixed where they are words (or
# the start, the end of words).
testTyposOfTheNarrowedRulesAreFixed(){
    {
        printf 'all''ways we''ther\n'
        printf 'acc''out acc''outs acc''outing care''full cha''che cha''ched\n'
        printf 'com''ming upcom''ming incom''ming epr''essions er''ros\n'
        printf 'elm''ent elm''ents der''rive der''rives as''well\n'
        printf 'bar''rer bar''rers abi''ove erran''eously an''way an''ways\n'
        printf 'acu''al acu''ally ule''ss\n'
        printf 'deri''vate deri''vates\n'
        printf 'accoutr''ements custo''mising factori''sation\n'
    } >$TEMP/work/1.txt
    {
        echo 'always whether'
        echo 'account accounts accounting careful cache cached'
        echo 'coming upcoming incoming expressions errors'
        echo 'element elements derive derives as well'
        echo 'barrier barriers above erroneously anyway anyways'
        echo 'actual actually unless'
        echo 'derivative derivatives'
        echo 'accouterments customizing factorization'
    } >$TEMP/expected/1.txt
    cd $TEMP
    runAndCountIterations -rnRVug work/1.txt
    assertSame 'The typos were not fixed in one iteration.' '0 1' "$RUN_RESULT"
    cd -
    diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
    assertTrue 'Expected output differs.' $?
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# The sed of BSD and macOS does not know \b, the word boundary of the
# rules: those rules found their typos there, but did not fix them.
# test/bsd-sed/sed is a stand-in for such a sed. (Where the sed is such a
# one itself, every other test checks this.)
testWordBoundariesWithBsdSed(){
    if [[ $(echo 'a b'|sed -e 's/\bb\b/x/' 2>/dev/null) != 'a x' ]]; then
        echo 'The sed is not a GNU one so we do not test with the stand-in.'
        return
    fi
    local options
    # (The PATH is set for the run only, and it is exported for that time
    # even when it was not exported before, as under "env -i".)
    export REAL_SED
    REAL_SED=$(command -v sed)
    for options in -rn -frn -rnv; do
        {
            printf 'all''ways xall''ways all''waysx\n'
            printf 'di''ferent in''diferent\n'
            printf 'xadd''resse add''resses\n'
            printf 'succ''esful\n'
        } >$TEMP/work/1.txt
        {
            echo 'always xall''ways all''waysx'
            echo 'different in''diferent'
            echo 'xaddress addresses'
            echo 'successful'
        } >$TEMP/expected/1.txt
        cd $TEMP
        PATH=$OLDPWD/test/bsd-sed:$PATH\
            runAndCountIterations $options -u work/1.txt 2>/dev/null
        cd -
        assertSame "The typos were not fixed in one iteration by $options."\
            '0 1' "$RUN_RESULT"
        diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
        assertTrue "Expected output differs with $options." $?
    done
    unset REAL_SED
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# A typo which ends with a character which is not part of a word (an
# apostrophe at the wrong place for example): its rule asked for a word
# boundary after it, and there is one only when a letter follows. So the
# typo was found, but it was never fixed, and the real run ended with 1.
# Now the rule asks for what the search does: no character of a word
# after the typo. The sed of BSD and macOS has nothing for that, it gets
# two rules. (See the stand-in of that sed above.)
testTyposEndingWithPunctuation(){
    local narrow
    local sed_kind
    local path
    export REAL_SED
    REAL_SED=$(command -v sed)
    for narrow in 0 1; do
        for sed_kind in own bsd; do
            path=$PATH
            if [[ $sed_kind = bsd ]]; then
                if [[ $(echo 'a b'|sed -e 's/\bb\b/x/' 2>/dev/null) != 'a x' ]]
                then
                    continue
                fi
                path=$PWD/test/bsd-sed:$PATH
            fi
            {
                printf "it did""nt' work\n"
                printf "it does""nt'\n"
                printf "(do""nt') do""nt'\n"
                printf "the air""crafts' wings\n"
                printf 'night''fa;; came\n'
                printf "does""nt't do""nt't\n"
            } >$TEMP/work/1.txt
            {
                echo "it didn't work"
                echo "it doesn't"
                echo "(don't) don't"
                echo "the aircraft's wings"
                echo 'nightfall came'
                echo "doesn't don't"
            } >$TEMP/expected/1.txt
            cd $TEMP
            PATH=$path MISSPELL_FIXER_NARROW=$narrow\
                runAndCountIterations -rnVD work/1.txt 2>/dev/null
            cd -
            assertSame\
                "Not fixed in one iteration (narrow: $narrow, sed: $sed_kind)."\
                '0 1' "$RUN_RESULT"
            diff -u $TEMP/expected/1.txt $TEMP/work/1.txt
            assertTrue\
                "Expected output differs (narrow: $narrow, sed: $sed_kind)." $?
        done
    done
    unset REAL_SED
    rm $TEMP/work/1.txt $TEMP/expected/1.txt
}

# A file which an older ugrep (3.7) reads in more than one piece: it
# reported the typo of the last line one line later, so that typo stayed
# there. The two typos are 4KB from each other around the end of the
# first 256KB, and the line ends are at the places which bring it out.
testLineNumbersOfABigFile(){
    local xs='head -c'
    {
        $xs 65511 /dev/zero; echo
        $xs 65509 /dev/zero; echo
        $xs 65512 /dev/zero; echo
        $xs 61499 /dev/zero; printf 'atl''east'; $xs 4024 /dev/zero; echo
        echo 'zz atl''east zz'
    }|tr '\0' 'x' >$TEMP/work/1.txt
    cd $TEMP
    TMP=$($RUN -v work/1.txt 2>&1|grep '^work/1.txt:'|tr '\n' ' ')
    assertSame 'The line numbers of the typos differ.'\
        "$(printf 'work/1.txt:4:%s work/1.txt:5:%s ' 'atl''east' 'atl''east')"\
        "$TMP"
    runAndCountIterations -rn work/1.txt
    assertSame 'The typos were not fixed in one iteration.' '0 1' "$RUN_RESULT"
    cd -
    assertSame 'A typo stayed in the file.' 0\
        "$(grep -c 'atl''east' $TEMP/work/1.txt)"
    assertSame 'zz at least zz' "$(tail -1 $TEMP/work/1.txt)"
    rm $TEMP/work/1.txt
}

# Prefiltering without narrowing needs a GNU grep or an ugrep.
directPrefilteringIsAvailable(){
    if [[ -n $MISSPELL_FIXER_GREP ]]; then
        "$MISSPELL_FIXER_GREP" --version 2>/dev/null|head -1|\
            grep -q -e 'GNU grep' -e 'ugrep'
        return
    fi
    ugrep --version >/dev/null 2>&1 ||
        ggrep --version >/dev/null 2>&1 ||
        grep --version 2>/dev/null|head -1|grep -q 'GNU grep'
}

# A grep which leaves a mark when it is used.
testGrepCanBeNamed(){
    printf '#!/bin/sh\n: >%s\nexec grep "$@"\n' "$TEMP/named-grep.used"\
        >$TEMP/named-grep
    chmod +x $TEMP/named-grep
    MISSPELL_FIXER_GREP=$TEMP/named-grep runAndCompare -rn 0
    assertTrue 'The named grep was not used.' "[ -e $TEMP/named-grep.used ]"
    rm -f $TEMP/named-grep $TEMP/named-grep.used

    cd $TEMP
    MISSPELL_FIXER_GREP=$TEMP/no-such-grep $RUN -rn work
    assertSame 107 $?
    cd -
}

# The argument is the first line of the output of grep --version.
grepVersionCheckOutput(){
    printf '#!/bin/sh\necho "%s"\n' "$1" >$TEMP/versioned-grep
    chmod +x $TEMP/versioned-grep
    # load the functions and their settings
    $RUN -h >/dev/null
    GREP=$TEMP/versioned-grep opt_verbose=1 check_grep_version 2>&1
    rm $TEMP/versioned-grep
}

testGrepVersionCheck(){
    TMP=$(grepVersionCheckOutput 'grep (GNU grep) 3.7')
    assertSame 'misspell-fixer: Your grep version is 3.7 which is at least the optimal: 2.28.' "$TMP"
    TMP=$(grepVersionCheckOutput 'grep (GNU grep) 2.5.1')
    echo "$TMP"|grep -q 'Your grep version is 2.5.1 which is less than the optimal: 2.28.'
    assertTrue 'An old GNU grep was accepted.' $?
    TMP=$(grepVersionCheckOutput 'grep (BSD grep, GNU compatible) 2.6.0-FreeBSD')
    echo "$TMP"|grep -q 'Your grep version is 2.6.0 which is less than the optimal: 2.28.'
    assertTrue 'A BSD grep was accepted.' $?
    # an ugrep does not end its version line with its version
    TMP=$(grepVersionCheckOutput 'ugrep 3.7.2 x86_64-pc-linux-gnu +sse2 +pcre2_jit +zlib +zstd')
    assertSame 'misspell-fixer: Your grep version is ugrep 3.7.2 which is the quickest choice.' "$TMP"
    TMP=$(grepVersionCheckOutput 'ugrep 1.0.0 x86_64-pc-linux-gnu')
    assertSame 'misspell-fixer: Your grep version is ugrep 1.0.0 which is the quickest choice.' "$TMP"
}

testNarrowingKeepsTheMatchList(){
    cd $TEMP
    MISSPELL_FIXER_NARROW=0 $RUN -vuRVD work 2>&1|grep '^work/' >$TEMP/matches.direct
    MISSPELL_FIXER_NARROW=1 $RUN -vuRVD work 2>&1|grep '^work/' >$TEMP/matches.narrowed
    cd -
    assertTrue 'No matches found.' "[ -s $TEMP/matches.direct ]"
    diff -u $TEMP/matches.direct $TEMP/matches.narrowed
    assertTrue 'Narrowing changed the match list.' $?
    rm $TEMP/matches.direct $TEMP/matches.narrowed
}

# The linter of the dictionaries has to give the same files on every
# machine, whatever the locale is.
testDictionaryLintIgnoresTheLocale(){
    local other_locale
    other_locale=$(locale -a 2>/dev/null|grep -i -E '^en_(GB|US)\.utf-?8$'|head -1)
    if [[ -z $other_locale ]]; then
        echo 'No en_GB or en_US UTF-8 locale so we do not test the linter with it.'
        return
    fi
    mkdir -p $TEMP/lint.c $TEMP/lint.other
    set +f
    cp dict/*.dict $TEMP/lint.c/
    cp dict/*.dict $TEMP/lint.other/
    set -f
    LC_ALL=C util/lint-dicts.sh $TEMP/lint.c 2>/dev/null
    assertTrue 'The linter failed.' $?
    LC_ALL=$other_locale util/lint-dicts.sh $TEMP/lint.other 2>/dev/null
    assertTrue "The linter failed with $other_locale." $?
    diff -r $TEMP/lint.c $TEMP/lint.other >/dev/null
    assertTrue "The linter gives different files with $other_locale." $?
    LC_ALL=C sort -c $TEMP/lint.other/safe.0.dict
    assertTrue 'The linted dictionary is not in the C order.' $?
    rm -rf $TEMP/lint.c $TEMP/lint.other
}

# A rule is kept only in the first dictionary which lists it, whichever
# that one is.
testDictionaryLintRemovesTheRepeatedRules(){
    mkdir $TEMP/lint $TEMP/lint.expected
    printf 'aaa|bbb\n' >$TEMP/lint/safe.0.dict
    printf 'ccc|ddd\naaa|bbb\n' >$TEMP/lint/safe.1.dict
    printf 'eee|fff\nccc|ddd\neee|fff\n' >$TEMP/lint/safe.2.dict
    printf 'ggg|hhh\neee|fff\naaa|bbb\n' >$TEMP/lint/safe.3.dict
    printf 'ggg|hhh\naaa|zzz\n' >$TEMP/lint/not-so-safe.dict
    printf 'iii|jjj\nccc|ddd\nggg|hhh\n' >$TEMP/lint/gb-to-us.dict

    printf 'aaa|bbb\n' >$TEMP/lint.expected/safe.0.dict
    printf 'ccc|ddd\n' >$TEMP/lint.expected/safe.1.dict
    printf 'eee|fff\n' >$TEMP/lint.expected/safe.2.dict
    printf 'ggg|hhh\n' >$TEMP/lint.expected/safe.3.dict
    # the same typo with another correction is another rule
    printf 'aaa|zzz\n' >$TEMP/lint.expected/not-so-safe.dict
    printf 'iii|jjj\n' >$TEMP/lint.expected/gb-to-us.dict

    util/lint-dicts.sh $TEMP/lint 2>/dev/null
    assertTrue 'The linter failed.' $?
    diff -r $TEMP/lint.expected $TEMP/lint
    assertTrue 'The linted dictionaries differ from the expected ones.' $?
    rm -rf $TEMP/lint $TEMP/lint.expected
}

testDictionaryCheckReportsContradictions(){
    mkdir $TEMP/check
    printf 'aaa|bbb\n\\bccc\\b|ddd\n' >$TEMP/check/first.dict
    printf 'eee|fff\n' >$TEMP/check/second.dict
    TMP=$(util/check-dicts.sh $TEMP/check)
    assertTrue 'Consistent dictionaries were rejected.' $?
    assertSame 'Consistent dictionaries were reported.' '' "$TMP"

    # the same typo with another correction, in another form
    printf 'ccc|xxx\n' >>$TEMP/check/second.dict
    TMP=$(util/check-dicts.sh $TEMP/check)
    assertFalse 'Conflicting corrections were accepted.' $?
    assertSame 'conflicting corrections: ccc: first.dict:ddd second.dict:xxx'\
        "$TMP"

    # a correction which is a typo of another rule
    printf 'eee|fff\nggg|aaa\n' >$TEMP/check/second.dict
    TMP=$(util/check-dicts.sh $TEMP/check)
    assertFalse 'A correction which is a typo was accepted.' $?
    assertSame 'correction is a listed typo: second.dict: ggg|aaa' "$TMP"

    # the same rule twice is not a contradiction
    printf 'eee|fff\naaa|bbb\n' >$TEMP/check/second.dict
    util/check-dicts.sh $TEMP/check
    assertTrue 'A repeated rule was rejected.' $?

    # a rule of longer words (hhh -> ccc, for hhhx -> cccx) next to a
    # whole word rule of its correction (ccc) is fine
    printf 'eee|fff\nhhh|ccc\n' >$TEMP/check/second.dict
    util/check-dicts.sh $TEMP/check
    assertTrue 'A rule of longer words was rejected.' $?
    # but a whole word rule is not: it gives exactly that whole word
    printf 'eee|fff\n\\bhhh\\b|ccc\n' >$TEMP/check/second.dict
    TMP=$(util/check-dicts.sh $TEMP/check)
    assertFalse 'A whole word correction which is a typo was accepted.' $?
    assertSame 'correction is a listed typo: second.dict: hhh|ccc' "$TMP"

    # a word boundary next to a character which is not part of a word:
    # only the end of a whole word rule is handled
    printf "eee|fff\n\\\\biii'\\\\b|jjj\n" >$TEMP/check/second.dict
    util/check-dicts.sh $TEMP/check
    assertTrue 'A whole word rule ending with punctuation was rejected.' $?
    printf "eee|fff\niii'\\\\b|jjj\n" >$TEMP/check/second.dict
    TMP=$(util/check-dicts.sh $TEMP/check)
    assertFalse 'A boundary after punctuation was accepted.' $?
    assertSame "word boundary which can not match: second.dict: iii'\\b|jjj"\
        "$TMP"
    printf "eee|fff\n\\\\b'iii\\\\b|jjj\n" >$TEMP/check/second.dict
    TMP=$(util/check-dicts.sh $TEMP/check)
    assertFalse 'A boundary before punctuation was accepted.' $?
    assertSame\
        "word boundary which can not match: second.dict: \\b'iii\\b|jjj"\
        "$TMP"

    # a British spelling is a word, not a typo
    printf 'eee|fff\n' >$TEMP/check/second.dict
    printf 'fff|ggg\n' >$TEMP/check/gb-to-us.dict
    util/check-dicts.sh $TEMP/check
    assertTrue 'A British spelling as a correction was rejected.' $?
    rm -rf $TEMP/check
}

# The dictionaries of the project have no contradicting rules.
testDictionariesAreConsistent(){
    TMP=$(util/check-dicts.sh)
    assertTrue "The dictionaries have contradicting rules: $TMP" $?
}

# "make -j all" ran the linter, which rewrites the dictionaries, at the
# same time as it made the rules from them: a set of rules could be made
# from a half written dictionary, and make did not fail.
testParallelMakeKeepsTheRules(){
    local rules
    mkdir $TEMP/make
    cp -a Makefile util dict rules $TEMP/make/
    set +f
    touch $TEMP/make/dict/*.dict
    # (The coverage run has an empty environment, where the PATH is only
    # a variable of the shell: make needs it to find its commands.)
    (cd $TEMP/make && PATH=$PATH MAKEFLAGS='' make -j 8 all >/dev/null 2>&1)
    assertSame 'The parallel make failed.' 0 $?
    for rules in rules/*.sed; do
        cmp -s $rules $TEMP/make/$rules
        assertTrue "The parallel make made other rules: $rules" $?
    done
    set -f
    rm -r $TEMP/make
}

# The make target of the self spelling test has to run the test: its
# script is the command, not a part of an environment variable.
testMakeRunsTheSelfSpellingTest(){
    TMP=$(make -n test_self 2>/dev/null)
    assertTrue 'make -n test_self failed.' $?
    echo "$TMP"|grep -q -E '(^|[[:space:]])test/self-spelling-test\.sh$'
    assertTrue "The self spelling test is not the command: $TMP" $?
    # it runs with an empty environment: the grep to test with is kept
    TMP=$(MAKEFLAGS='' MISSPELL_FIXER_GREP=some-grep make -n test_self\
        2>/dev/null)
    echo "$TMP"|grep -q 'MISSPELL_FIXER_GREP="some-grep"'
    assertTrue "The self spelling test does not get the grep: $TMP" $?
}

# The make targets of the tests have to pass on the place of shunit2:
# the one given in the environment, otherwise their own default.
# (MAKEFLAGS is cleared, because it carries the variables of the command
# line of an outer make, and those are stronger than the environment.)
testMakeKeepsTheShunitPrefixOfTheEnvironment(){
    local target
    local default_prefix=''
    if [[ -d shunit2-2.1.8 ]]; then
        default_prefix=shunit2-2.1.8/
    fi
    for target in test test_self; do
        TMP=$(MAKEFLAGS='' SHUNIT_PREFIX=/some/where/ make -n $target 2>/dev/null)
        echo "$TMP"|grep -q -F 'SHUNIT_PREFIX="/some/where/" '
        assertTrue "make $target drops the SHUNIT_PREFIX of the environment: $TMP" $?
        TMP=$(unset SHUNIT_PREFIX; MAKEFLAGS='' make -n $target 2>/dev/null)
        echo "$TMP"|grep -q -F "SHUNIT_PREFIX=\"$default_prefix\" "
        assertTrue "make $target has a wrong default SHUNIT_PREFIX: $TMP" $?
    done
}

suite(){
    export TEST_OUTPUT=$TEMP/output.default
    suite_addTest testWhitelist
    suite_addTest testWhitelistWithFileNameOverride
    suite_addTest testIgnoreFileOfThePatterns
    suite_addTest testIgnoredLinesAreFoundAnywhere
    suite_addTest testIgnoredTypoStaysWhenItsLineIsFixed
    suite_addTest testIgnoredLinesInTheGithubDirectory
    suite_addTest testWhitelistConflictWithRealRun
    suite_addTest testWhitelistConflictWithDoubleWhitelist
    suite_addTest testShowDiff
    suite_addTest testErrors
    suite_addTest testSettingsDoNotLeakIntoTheNextRun
    suite_addTest testOnlyDir
    suite_addTest testSpaceInFileName
    suite_addTest testOddFileNames
    suite_addTest testWhitelistWithOddFileNames
    suite_addTest testApostropheInFileName
    suite_addTest testShellSyntaxInFileName
    suite_addTest testReadOnlyWorkingDirectory
    suite_addTest testDryRunOnReadOnlyTargets
    suite_addTest testNoTemporaryFilesAreLeftBehind
    suite_addTest testInterruptedRunCleansUp
    suite_addTest testInterruptedFixLeavesNoWorkFile
    suite_addTest testMultipleFileNames
    suite_addTest testParallel
    suite_addTest testBackup
    suite_addTest testBackupIsNotOverwritten
    suite_addTest testSCMdirsuntouched
    suite_addTest testSCMdirstouched
    suite_addTest testNamefilter
    suite_addTest testNamefilterWithSpace
    suite_addTest testWhitelistNameWithSpace
    suite_addTest testKeepPermissionsNormal
    suite_addTest testKeepPermissionsFast
    suite_addTest testKeepPermissionsWithDiff
    suite_addTest testNoTemporaryDirectory
    suite_addTest testEveryRuleFixesItsTypo
    suite_addTest testReadOnlyFilesAreFixed
    suite_addTest testIgnoreBinary
    suite_addTest testOptionsAnnounceThemselves
    suite_addTest testVerbose
    suite_addTest testDots
    suite_addTest testMNoChange
    for i in '' R V u g 'R V D' 'R V u g D'; do
        allarg=${i// }
        eval "testMainNormal$allarg(){ runAndCompare -rn$allarg 0 $i; }"
        suite_addTest "testMainNormal$allarg"
        eval "testMainFast$allarg(){ runAndCompare -frn$allarg 0 $i; }"
        suite_addTest "testMainFast$allarg"
        eval "testMainNarrowed$allarg(){ MISSPELL_FIXER_NARROW=1 runAndCompare -rn$allarg 0 $i; }"
        suite_addTest "testMainNarrowed$allarg"
    done
    suite_addTest testOneSidedWordBoundaries
    suite_addTest testOneSidedWordBoundariesNarrowed
    suite_addTest testFailingSedKeepsTheFile
    suite_addTest testFailingFindIsReported
    suite_addTest testNewlineInFileNames
    suite_addTest testFileNameOfAnotherEncoding
    suite_addTest testParallelSearchKeepsTheMatches
    suite_addTest testLocaleDoesNotChangeTheWords
    suite_addTest testIdentifierParts
    suite_addTest testIdentifierPartsAreReportedAndIgnored
    suite_addTest testIdentifierPartsWithBsdSed
    suite_addTest testWholeWordsWhichStartWithOtherTypos
    suite_addTest testUtf16FileIsLeftOut
    suite_addTest testSedOfBusyBox
    suite_addTest testBinaryNamesAreForFilesOnly
    suite_addTest testLongIgnoredLines
    suite_addTest testIgnoredLinesWithWindowsLineEnds
    suite_addTest testSavingAfterALineWithoutNewline
    suite_addTest testSavingIntoAMissingDirectoryFails
    suite_addTest testFailingMoveKeepsTheFile
    suite_addTest testIgnoreFileInADirectoryIsNotFixed
    suite_addTest testIgnoredTypoWithAnotherTypoInIt
    suite_addTest testGrepWithShortOptionsOnly
    suite_addTest testWrongPatternInTheIgnoreFile
    suite_addTest testFailingSearchIsReported
    suite_addTest testParallelismHasToBeANumber
    suite_addTest testWordsAtTheEndsOfTheFilesNarrowed
    suite_addTest testPatternsWithPunctuationNarrowed
    suite_addTest testWordsOfTheResolvedContradictions
    suite_addTest testMoreTyposInOneLine
    suite_addTest testMoreTyposInOneLineNarrowed
    suite_addTest testRealWordsAreNotChanged
    suite_addTest testTyposOfTheNarrowedRulesAreFixed
    suite_addTest testWordBoundariesWithBsdSed
    suite_addTest testTyposEndingWithPunctuation
    suite_addTest testLineNumbersOfABigFile
    suite_addTest testGrepCanBeNamed
    suite_addTest testGrepVersionCheck
    suite_addTest testDictionaryLintIgnoresTheLocale
    suite_addTest testDictionaryLintRemovesTheRepeatedRules
    suite_addTest testDictionaryCheckReportsContradictions
    suite_addTest testDictionariesAreConsistent
    if directPrefilteringIsAvailable
    then
        suite_addTest testNarrowingKeepsTheMatchList
    else
        echo 'Neither GNU grep nor ugrep is available so we do not compare the narrowed prefiltering with the direct one.'
    fi
    if command -v make >/dev/null 2>/dev/null
    then
        suite_addTest testParallelMakeKeepsTheRules
        suite_addTest testMakeRunsTheSelfSpellingTest
        suite_addTest testMakeKeepsTheShunitPrefixOfTheEnvironment
    else
        echo 'Make is not available so we do not test its targets.'
    fi
    if command -v git >/dev/null 2>/dev/null
    then
        suite_addTest testPreCommitHookExample
        suite_addTest testGitIgnoreNotRespected
        suite_addTest testGitIgnoreRespected
        suite_addTest testGitIgnoreRespectedForMoreFiles
        suite_addTest testGitIgnoreRespectedFromOutside
        suite_addTest testGitIgnoreRespectedWithOtherSpellings
        suite_addTest testGitIgnoreRespectedForFileTargets
    else
        echo 'Git is not available so we do not test .gitignore related functionality.'
    fi
#    if [[ "$COVERAGE_WRAPPER" = "" ]]; then
#        suite_addTest testDebug
#    else
#        echo "Skipping testDebug under kcov."\
#            "Set -x does not cascade through all the processes unfortunately."
#    fi
}


# load shunit2
. ${SHUNIT_PREFIX}shunit2 >&2
