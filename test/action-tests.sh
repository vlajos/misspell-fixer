#!/usr/bin/env bash

# The tests of the GitHub Action: they run action/run.sh as action.yml
# does, with the inputs in the environment, and with files at the places
# of the outputs which GitHub would give.
#
# (The typos are written in two pieces here, because the self spelling
# test reads this file too.)

export TEMP=/tmp/misspell-fixer-test/action-$$
export LC_ALL=C
ROOT=$PWD

oneTimeSetUp(){
    mkdir -p $TEMP
}

oneTimeTearDown(){
    rm -rf $TEMP
}

setUp(){
    rm -rf $TEMP/repo $TEMP/runner $TEMP/fake
    mkdir -p $TEMP/repo/src $TEMP/runner
    printf 'a succ''esful line\n' >$TEMP/repo/src/typo.txt
    echo 'a fine line' >$TEMP/repo/src/fine.txt
    unset INPUT_TARGETS INPUT_FIX INPUT_RULE_SETS INPUT_IDENTIFIERS
    unset INPUT_IGNORE_FILE INPUT_OPTIONS INPUT_FAIL_ON_TYPOS
    ACTION_PATH=$ROOT
}

# Runs the action in the repository of the test. Its exit code is
# $ACTION_CODE, its output is $TEMP/action.log, and what it gave to GitHub
# is in $TEMP/github.output and in $TEMP/github.summary.
runAction(){
    : >$TEMP/github.output
    : >$TEMP/github.summary
    (
        cd $TEMP/repo &&
        GITHUB_ACTION_PATH=$ACTION_PATH\
        GITHUB_OUTPUT=$TEMP/github.output\
        GITHUB_STEP_SUMMARY=$TEMP/github.summary\
        RUNNER_TEMP=$TEMP/runner\
            "$ROOT/action/run.sh" >$TEMP/action.log 2>$TEMP/action.err
    )
    ACTION_CODE=$?
}

outputs(){
    sort $TEMP/github.output|tr '\n' ' '|sed -e 's/ $//'
}

# A misspell-fixer which only writes its arguments down, one on a line.
useFakeTool(){
    mkdir -p $TEMP/fake
    {
        echo '#!/usr/bin/env bash'
        echo "printf '%s\\n' \"\$@\" >$TEMP/fake/arguments"
    } >$TEMP/fake/misspell-fixer
    chmod +x $TEMP/fake/misspell-fixer
    ACTION_PATH=$TEMP/fake
}

fakeArguments(){
    tr '\n' ' ' <$TEMP/fake/arguments|sed -e 's/ $//'
}

testCheckOfFineFiles(){
    export INPUT_TARGETS=src/fine.txt
    runAction
    assertSame 'The check of a fine file failed.' 0 $ACTION_CODE
    assertSame 'exit-code=0 fixed=false typos-found=false' "$(outputs)"
    assertFalse 'There is a summary without typos.' "[ -s $TEMP/github.summary ]"
    assertSame 'Something was left in the temporary directory.' ''\
        "$(ls $TEMP/runner)"
}

testCheckFindsTheTypos(){
    runAction
    assertSame 'The typo did not fail the step.' 1 $ACTION_CODE
    assertSame 'exit-code=1 fixed=false typos-found=true' "$(outputs)"
    grep -q '^+a successful line$' $TEMP/action.log
    assertTrue 'The fix is not in the log.' $?
    grep -q '^::error::misspell-fixer: Typos were found' $TEMP/action.log
    assertTrue 'The error is not in the log.' $?
    grep -q '^### misspell-fixer found these typos$' $TEMP/github.summary
    assertTrue 'The summary has no title.' $?
    grep -q '^+a successful line$' $TEMP/github.summary
    assertTrue 'The fix is not in the summary.' $?
    assertSame 'The check changed the file.'\
        "$(printf 'a succ''esful line')" "$(cat $TEMP/repo/src/typo.txt)"
}

testCheckWhichOnlyWarns(){
    export INPUT_FAIL_ON_TYPOS=false
    runAction
    assertSame 'The step failed.' 0 $ACTION_CODE
    assertSame 'exit-code=1 fixed=false typos-found=true' "$(outputs)"
    grep -q '^::warning::misspell-fixer: Typos were found' $TEMP/action.log
    assertTrue 'The warning is not in the log.' $?
}

testFix(){
    export INPUT_FIX=true
    runAction
    assertSame 'The fixing failed.' 0 $ACTION_CODE
    assertSame 'exit-code=0 fixed=true typos-found=true' "$(outputs)"
    assertSame 'The file was not fixed.'\
        'a successful line' "$(cat $TEMP/repo/src/typo.txt)"
    assertSame 'There is a backup, or something else next to the files.'\
        'fine.txt typo.txt' "$(ls $TEMP/repo/src|tr '\n' ' '|sed -e 's/ $//')"
    grep -q '^### misspell-fixer fixed these typos$' $TEMP/github.summary
    assertTrue 'The summary has no title.' $?

    # nothing to fix the second time
    runAction
    assertSame 'The second fixing failed.' 0 $ACTION_CODE
    assertSame 'exit-code=0 fixed=false typos-found=false' "$(outputs)"
}

testArgumentsOfACheck(){
    useFakeTool
    runAction
    assertSame '-s -- .' "$(fakeArguments)"
}

testArgumentsOfAFix(){
    useFakeTool
    export INPUT_FIX=true
    export INPUT_IDENTIFIERS=true
    export INPUT_RULE_SETS='rare, very-rare,debian unsafe gb-to-us'
    export INPUT_IGNORE_FILE=conf/ignore
    export INPUT_OPTIONS='-v -G -N *.md -N *.txt'
    export INPUT_TARGETS='src
  a name with spaces

docs/'
    runAction
    assertSame 'The action failed.' 0 $ACTION_CODE
    assertSame '-s|-r|-n|-I|-R|-V|-D|-u|-g|-w|conf/ignore|-v|-G|-N|*.md|-N|*.txt|--|src|a name with spaces|docs/'\
        "$(tr '\n' '|' <$TEMP/fake/arguments|sed -e 's/|$//')"
}

testTargetWithSpaces(){
    mkdir "$TEMP/repo/a name"
    mv $TEMP/repo/src/typo.txt "$TEMP/repo/a name/the typo.txt"
    export INPUT_TARGETS='src
a name'
    export INPUT_FIX=true
    runAction
    assertSame 'The fixing failed.' 0 $ACTION_CODE
    assertSame 'The file was not fixed.'\
        'a successful line' "$(cat "$TEMP/repo/a name/the typo.txt")"
}

testIdentifiers(){
    printf 'int my_ach''eive_count;\n' >$TEMP/repo/src/typo.txt
    export INPUT_RULE_SETS=very-rare
    runAction
    assertSame 'The identifier was reported without the input.' 0 $ACTION_CODE
    export INPUT_IDENTIFIERS=true
    runAction
    assertSame 'The identifier was not reported.' 1 $ACTION_CODE
    grep -q '^+int my_achieve_count;$' $TEMP/action.log
    assertTrue 'The fix is not in the log.' $?
}

testIgnoreFiles(){
    # the default one, written by -W
    (cd $TEMP/repo && "$ROOT/misspell-fixer" -W . >/dev/null 2>&1)
    runAction
    assertSame 'The ignored typo failed the step.' 0 $ACTION_CODE
    assertSame 'exit-code=0 fixed=false typos-found=false' "$(outputs)"

    # one at another place
    mkdir $TEMP/repo/conf
    mv $TEMP/repo/.misspell-fixer.ignore.lines $TEMP/repo/conf/ignore.lines
    runAction
    assertSame 'The typo was ignored without its ignore file.' 1 $ACTION_CODE
    export INPUT_IGNORE_FILE=conf/ignore
    runAction
    assertSame 'The named ignore file was not used.' 0 $ACTION_CODE
}

testMissingTarget(){
    export INPUT_TARGETS='src
missing'
    runAction
    assertSame 'The missing target did not fail the step.' 108 $ACTION_CODE
    assertSame 'exit-code=108 fixed=false typos-found=true' "$(outputs)"
    grep -q '^::error::misspell-fixer failed with the exit code 108' $TEMP/action.log
    assertTrue 'The error is not in the log.' $?

    # a failure is a failure when the typos only warn too
    export INPUT_FAIL_ON_TYPOS=false
    runAction
    assertSame 'The missing target did not fail the warning step.'\
        108 $ACTION_CODE
}

# The inputs which can not be used are refused before anything runs, and
# the message tells what to use.
refused(){
    local expected=$1
    useFakeTool
    rm -f $TEMP/fake/arguments
    runAction
    assertSame "It was not refused ($expected)." 100 $ACTION_CODE
    grep -q "^::error::misspell-fixer action: .*$expected" $TEMP/action.log
    assertTrue "The reason is not in the log ($expected): $(cat $TEMP/action.log)" $?
    assertFalse "The tool was run ($expected)." "[ -e $TEMP/fake/arguments ]"
    unset INPUT_TARGETS INPUT_FIX INPUT_RULE_SETS INPUT_IDENTIFIERS
    unset INPUT_IGNORE_FILE INPUT_OPTIONS INPUT_FAIL_ON_TYPOS
}

testRefusedInputs(){
    export INPUT_OPTIONS=-r
    refused 'fix: true'
    export INPUT_OPTIONS='-v -rsvn .'
    refused 'fix: true'
    export INPUT_OPTIONS='-w file'
    refused 'ignore-file'
    export INPUT_OPTIONS=-I
    refused 'identifiers: true'
    export INPUT_OPTIONS=-W
    refused 'saves the ignore file'
    export INPUT_OPTIONS=-h
    refused 'shows the help'
    export INPUT_OPTIONS=-f
    refused 'the parallel mode'
    export INPUT_OPTIONS='-P 4'
    refused 'the parallel mode'
    export INPUT_OPTIONS=-x
    refused 'has no option -x'
    export INPUT_OPTIONS='-v -N'
    refused 'the option -N needs an argument'
    export INPUT_OPTIONS='-v src'
    refused '"src" in the input "options" is not an option'
    export INPUT_RULE_SETS='rare everything'
    refused '"everything" is not a rule set'
    export INPUT_FIX=yes
    refused 'the input "fix" is "true" or "false", not "yes"'
    export INPUT_IDENTIFIERS=1
    refused 'the input "identifiers" is "true" or "false"'
    export INPUT_FAIL_ON_TYPOS=no
    refused 'the input "fail-on-typos" is "true" or "false"'
    export INPUT_TARGETS='
  '
    refused 'the input "targets" is empty'
}

# The action checks the options with the list of the options of the tool:
# the two lists have to be the same.
testOptionsOfTheToolAreKnown(){
    local of_the_tool
    local of_the_action
    of_the_tool=$(sed -n -e 's/^.*while getopts "\([^"]*\)".*$/\1/p'\
        lib/initialisation_functions.sh)
    of_the_action=$(sed -n -e "s/^tool_options='\(.*\)'$/\1/p" action/run.sh)
    assertNotNull 'The options of the tool were not found.' "$of_the_tool"
    assertSame 'The action has another list of options than the tool.'\
        "$of_the_tool" "$of_the_action"
}

# The fixes are shown as code in the summary. A file with the mark of
# the code in it must not end that.
testSummaryWithCodeMarksInTheDiff(){
    printf 'a succ''esful line\n````\n' >$TEMP/repo/src/typo.txt
    runAction
    assertSame 'The typo did not fail the step.' 1 $ACTION_CODE
    assertSame 'The marks of the code are not longer than the ones in the diff.'\
        '`````diff `````'\
        "$(grep '^`' $TEMP/github.summary|tr '\n' ' '|sed -e 's/ $//')"
}

# Every input of action.yml gets to the script, and the script uses
# nothing else.
testInputsOfTheActionFile(){
    local in_the_file
    local in_the_script
    in_the_file=$(sed -n -e 's/^ *\(INPUT_[A-Z_]*\): .*$/\1/p' action.yml|\
        sort|tr '\n' ' ')
    in_the_script=$(grep -o 'INPUT_[A-Z_]*' action/run.sh|sort -u|\
        grep -v '_$'|tr '\n' ' ')
    assertNotNull 'The inputs were not found.' "$in_the_file"
    assertSame 'The inputs of action.yml and of the script differ.'\
        "$in_the_file" "$in_the_script"
}

# load shunit2
. ${SHUNIT_PREFIX}shunit2
