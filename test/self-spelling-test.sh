#!/usr/bin/env bash

export TEMP=/tmp/misspell-fixer-test/$$
export RUN=". misspell-fixer"
export LC_ALL=C
export SPELLING_ERR="$TEMP/self/spelling.txt"

oneTimeSetUp(){
    mkdir -p $TEMP $TEMP/self/
}

oneTimeTearDown(){
    rm -rf $TEMP
}

# copy code, but remove data which is not needed or we know it contains errors. ( like the dict )
# In a git checkout only the tracked files are copied: the notes, patches
# and build results lying around are not part of the code.
setUp(){
    set +f
    if git ls-files >/dev/null 2>&1 && [[ -n $(git ls-files|head -1) ]]; then
        git ls-files -z|\
            tar -cf - --null -T - 2>/dev/null|\
            (cd $TEMP/self/ && tar -xf -)
    else
        cp -a ./* $TEMP/self/
    fi
    rm -R $TEMP/self/dict/*.dict
    rm $TEMP/self/rules/*.sed
    rm -R $TEMP/self/test/expected/
    rm $TEMP/self/test/expected*
    rm -R $TEMP/self/.git
    rm -R $TEMP/self/test/stubs
    rm -R $TEMP/self/X/
    rm -Rf $TEMP/self/shunit2*/
    rm -Rf $TEMP/self/doc/example*
    set -f
}

# run over own code, assume zero errors.
testSelf(){
    $RUN -s -D $TEMP/self/ > $SPELLING_ERR
    count=$(grep -c "^+" <$SPELLING_ERR)
    if [[ $count -eq 0 ]]; then
        echo "*** * * * * * * * * * * * * * * * * * * ***"
        echo "*** hurray, no spelling errors detected ***"
        echo "*** * * * * * * * * * * * * * * * * * * ***"
    else
        echo "*** * * * * * * * * * * * * * * * * * * ***"
        echo "*** those spelling errors found...      ***"
        echo "*** * * * * * * * * * * * * * * * * * * ***"
        cat $SPELLING_ERR
    fi
    assertEquals "found some spelling-errors. :-( " "$count" 0
}

suite(){
    suite_addTest testSelf
}


# load shunit2
. ${SHUNIT_PREFIX}shunit2
