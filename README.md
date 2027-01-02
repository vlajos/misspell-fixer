# Misspell Fixer

[![Build Status](https://travis-ci.org/vlajos/misspell-fixer.svg?branch=master)](https://travis-ci.org/vlajos/misspell-fixer)
[![Coverage Status](https://img.shields.io/coveralls/vlajos/misspell-fixer.svg)](https://coveralls.io/r/vlajos/misspell-fixer?branch=master)
[![Circle CI Build Status](https://circleci.com/gh/vlajos/misspell-fixer.svg?style=svg)](https://circleci.com/gh/vlajos/misspell-fixer)
[![Issue Count](https://codeclimate.com/github/vlajos/misspell-fixer/badges/issue_count.svg)](https://codeclimate.com/github/vlajos/misspell-fixer)
[![Average time to resolve an issue](https://isitmaintained.com/badge/resolution/vlajos/misspell-fixer.svg)](https://isitmaintained.com/project/vlajos/misspell-fixer "Average time to resolve an issue")
[![Percentage of issues still open](https://isitmaintained.com/badge/open/vlajos/misspell-fixer.svg)](https://isitmaintained.com/project/vlajos/misspell-fixer "Percentage of issues still open")

Misspell Fixer is a command-line utility designed to automatically detect and correct common misspellings and typos in source code.
The tool addresses frequent spelling errors that commonly appear in program code, including those found in comments, documentation, examples, and code samples.
This utility enables rapid correction of numerous spelling errors across large codebases.

Please note that this utility does not modify file names. If a misspelled word appears in both a file's content and its name, only the content will be corrected; the file must be manually renamed.

Exercise extreme caution when applying corrections to public APIs, as spelling changes may introduce breaking changes for dependent systems.

Manual code review is always required after running this tool to ensure that corrections have not introduced unintended changes or broken functionality.

[Jump to Docker usage](#docker-usage)

### Synopsis
    
    misspell-fixer	[OPTION] target[s]

### Options and Arguments

`target[s]` can be any combination of files or directories.

#### Core Execution Options:

* `-r` Execute in real mode: Overwrites original files with corrected versions. Without this option, original files remain unmodified.
* `-n` Disable backup creation. By default, the original of a modified file is kept next to it with a `.BAK` suffix (`file.txt.BAK`). A backup which exists already is not overwritten, so it holds the oldest version. The `*.BAK` files are not checked.
* `-P n` Enable parallel processing using `n` worker processes. Example: `-P 4` processes files using 4 threads. Note: `-s` option is incompatible with parallel processing.
* `-f` Enable fast mode (equivalent to `-P4`).
* `-h` Display help information.

Performance considerations: The `-s`, `-v` options, or absence of `-n` or `-r` utilize slower internal processing loops. For optimal performance, use `-frn` without `-s` and `-v`.

#### Output Control Options:

* `-s` Display diff output showing proposed changes.
* `-v` Enable verbose mode: Display each file as it is processed (excludes prefiltering step).
* `-o` Enable progress mode: Display processing progress (prints a dot for each scanned file, comma for each fix iteration).
* `-d` Enable debug mode: Display detailed information about core logic steps.

#### Rule Set Options:

By default, approximately 100 carefully selected rules are enabled. Additional rule sets can be activated using the following options:

* `-u` Enable less conservative rules (requires more careful manual review). Adds approximately 10 rules.
* `-g` Enable British English to US English conversion rules. These address regional spelling differences rather than actual errors. Adds approximately 10 rules.
* `-R` Enable rare misspelling rules. Adds several hundred additional rules.
* `-V` Enable very rare misspelling rules, primarily sourced from Wikipedia articles. Adds over 4,000 rules.
* `-D` Enable rules derived from lintian.debian.org (git:ebac9a7). Adds approximately 1,900 rules. Its rules which are part of the rare (`-R`) or the very rare (`-V`) rules too are listed only there, so use `-RVD` to have all of them.
* `-I` Check the parts of the identifiers too. A rule for a whole word does not find its typo in the middle of an identifier, because the identifier is one word. With this option the words of the files are cut into parts at the underscores, at the digits and where the case changes, and a typo which is such a part is fixed inside the identifier (`MY_ACHEIVE_COUNT`, `my_acheive_count`, `theAcheivedValue`, `HTTPAcheiveServer`). Parts shorter than five letters are left alone, because those are mostly abbreviations. So are the typos whose fix is not one word of letters, or has another case than the part. The reported typo is the whole identifier, so that is what `-W` saves. Renaming an identifier can break the code which uses it from elsewhere: check these changes with a dry run (`-s`) first.

Processing performance decreases with additional rule sets enabled, though rule narrowing significantly mitigates this impact:
with the larger rule sets the distinct words of the target files are collected first, and the files are searched only for the rules which can match at least one of those words.
A GNU grep or an ugrep handles the smaller rule sets directly, because collecting the words has its own cost. Any other grep always works with narrowed rules.
The `MISSPELL_FIXER_NARROW` environment variable overrides this choice: `1` always narrows the rules, `0` never does. (`0` needs a GNU grep or an ugrep.)

The grep itself is chosen in this order: `ugrep`, `ggrep`, `grep`. The `MISSPELL_FIXER_GREP` environment variable names another one, for example `MISSPELL_FIXER_GREP=grep` keeps the system grep in use when an ugrep is installed too.

#### File Filtering Options:

* `-G` Respect `.gitignore` files (requires `git` command in PATH). This feature is experimental.
* `-N` Enable filename pattern filtering. Example: `-N '*.cpp' -N '*.h'` processes only C++ source files.
* `-i` Include version control system directories (process `.git`, `.svn`, `.hg`, `CVS` directories).
* `-b` Process binary and generated files (do not ignore `*.gif`, `*.jpg`, `*.jpeg`, `*.png`, `*.zip`, `*.svg`, `*.tiff`, `*.gz`, `*.bz2`, `*.xz`, `*.rar`, `*.po`, `*.pdf`, `*.woff`, `yarn.lock`, `package-lock.json`, `composer.lock`, `*.mo`, `*.mov`, `*.mp4`, `*.jar`, `*.class`, `*.pyc`, `*.o`, `*.a`, `*.so`, `*.so.1` (with any version number), `*.dylib`, `*.dll`, `*.exe`).
* `-m` Disable file size filtering. Default behavior ignores files larger than 1MB (typically CSV files, minified JavaScript, etc.).

Files and directories with a newline character in their name are always skipped, with a warning naming them.
UTF-16 and UTF-32 files (the ones which start with a byte order mark) are not checked: an ugrep would find their typos, but they can not be fixed, so such files are left out with a warning.

#### Whitelisting and Ignore Functionality:

Misspell Fixer has two ignore files. An issue listed in either of them is excluded.
They are looked for in the current directory or in `.github/` (but not in both).

* `-W` Append discovered issues to the file of the ignored lines instead of applying fixes based on other settings.
* `-w filename` Specify a custom ignore file path (overrides default ignore file locations). The file of the ignored lines is `filename.lines`.

##### Ignored lines: `.misspell-fixer.ignore.lines`

The file of the ignored lines, `.misspell-fixer.ignore.lines`, is the one `-W` writes. It has one line for every accepted issue:

`filename<TAB>matched word<TAB>text of the line`

An issue is recognised by the text of its line and not by the number of the line, so an entry stays valid when the line gets to another place of the file.
Whitespace does not matter: in the text every run of whitespace is one space, and there is none at its ends. Only the first 200 bytes of the text count.
The entries are compared as they are, they are not patterns. Identical lines of a file share one entry.

An entry is lost when its line changes, also when Misspell Fixer fixes another typo in that line. The issue is reported again then, and `-W` saves it again.

##### Patterns: `.misspell-fixer.ignore`

The file of the patterns, `.misspell-fixer.ignore`, is written by hand. It follows the prefiltering temporary result format:

`^filename:line number:matched word`

The file functions as a grep exclusion list, applied after the prefiltering step.
Its lines are regular expressions, so the characters of a file name which have a meaning there have to be written as a one character set (`a[1].txt` as `a[[]1[]].txt`).
This enables exclusion of specific prefixes or entire files.
To exclude complete files, use only the filename:

`^filename`

To exclude an entire directory:

`^directory`

Earlier versions of `-W` wrote their entries, with the line numbers, into this file. Those entries keep working; deleting them and running `-W` once moves them to the file of the ignored lines.

Path matching is based on the current invocation context in both files.
Accessing the same target via different paths from the same working directory may not apply
the entries consistently. For example, in directory `x`, entries created with
target `.` will not apply to target `../x`, despite referencing identical content.
Manual editing of the ignore files can work around this limitation.

### Exit Codes

* `0` Success: no typos were found, or a real run (`-r`) fixed every typo it found. Also after displaying the help and after saving the whitelist file
* `1` Typos were found by a run without `-r`, or some typos remained after a real run
* `100+` Errors (invalid, missing, or conflicting options and arguments; no temporary directory; the named grep is not available)
* `108` Not every target file could be listed (a missing or an unreadable target for example). The files which were listed are still processed
* `109` Not every target file could be searched (an unreadable file, or a failing grep for example). What was found is still processed
* `110` An ignore file can not be used: the file of the patterns has a pattern which the grep does not accept, or `-W` can not write the file of the ignored lines

### Usage Examples

#### Basic Usage

Check for typos without making changes (minimal output):
Return value can be used to detect whether it found any typos or not.

    $ misspell-fixer target

Apply fixes with verbose file reporting:

    $ misspell-fixer -rv target

Display proposed changes without modifying files:

    $ misspell-fixer -sv target

Display changes with progress indicators and apply fixes:

    $ misspell-fixer -rsv target

#### Performance-Optimized Usage

Maximum performance mode (fast processing, no backups):

    $ misspell-fixer -frn target

Maximum performance with all rule sets enabled:

    $ misspell-fixer -frunRVD target

### Data Sources

This tool incorporates misspelling databases from the following sources:

* https://en.wikipedia.org/wiki/Commonly_misspelled_words
* https://github.com/neleai/stylepp
* https://en.wikipedia.org/wiki/Wikipedia:Lists_of_common_misspellings/For_machines
* https://anonscm.debian.org/git/lintian/lintian.git/tree/data/spelling/corrections
* http://www.how-do-you-spell.com/
* http://www.wrongspelled.com/

### Docker Usage

For environments where dependency management presents challenges (macOS, Windows, legacy Linux distributions),
Misspell Fixer is available as a Docker container image.

Pull the latest container image:

    $ docker pull vlajos/misspell-fixer

Process the contents of `targetdir`:

    $ docker run -ti --rm -v targetdir:/work vlajos/misspell-fixer -frunRVD .

#### Alternative Docker Usage Patterns:

Standard Docker execution:

    $ docker run -ti --rm -v targetdir:/work vlajos/misspell-fixer [arguments]

The `targetdir` becomes the working directory within the container and can be referenced as `.` in the arguments.

Using the included `dockered-fixer` wrapper script:

    $ dockered-fixer [arguments]

Creating a shell function for convenience (bash/zsh):

    $ function misspell-fixer { docker run -ti --rm -v $(pwd):/work vlajos/misspell-fixer "$@"; }

Using the shell function:

    $ misspell-fixer [arguments]

Both the wrapper script and shell function can only access directories below the current working directory, as only the current directory is mounted as a volume in the container.

To build the container locally:

    $ docker build . -t misspell-fixer

### GitHub Actions Integration

This repository is a GitHub Action too: a workflow can check the files of a repository with it, or fix them.
It runs the `misspell-fixer` of the version which the workflow names, on the runner itself (Linux and macOS runners).

A workflow which checks every push and pull request, and fails when it finds a typo:

    name: Spelling
    on: [push, pull_request]
    permissions:
      contents: read
    jobs:
      misspell-fixer:
        runs-on: ubuntu-latest
        steps:
          - uses: actions/checkout@v7
          - uses: vlajos/misspell-fixer@v0
            with:
              rule-sets: rare

The fixes are shown in the log of the step and in the summary of the job.

#### Inputs of the action:

The action has these inputs, all of them are optional:

* `targets` The files and the directories to check, one on each line. Default: `.`
* `fix` `false` only checks, and shows the fixes. `true` fixes the files too (`-r -n`: without backups). Default: `false`
* `rule-sets` The additional rule sets, separated by spaces or by commas: `rare` (`-R`), `very-rare` (`-V`), `debian` (`-D`), `unsafe` (`-u`), `gb-to-us` (`-g`). Default: none
* `identifiers` `true` checks the parts of the identifiers too (`-I`). Default: `false`
* `ignore-file` The ignore file of the patterns (`-w`). Default: the usual ignore files, in the working directory or in its `.github` directory.
* `options` Other options, separated by spaces, for example `-G -m -N *.md`. The options which have an input of their own (`-r`, `-w`, `-I`), the parallel mode (`-f`, `-P`), `-W` and `-h` are refused.
* `fail-on-typos` `true` fails the step when a check finds typos, or when some of them remain after fixing. `false` only warns then. Default: `true`
* `working-directory` The directory to run in. The targets and the ignore files are relative to it. Default: `.`

#### Outputs of the action:

The action has these outputs:

* `typos-found` `true` when typos were found (fixed or not).
* `fixed` `true` when the run changed a file.
* `exit-code` The exit code of `misspell-fixer` itself, see [Exit Codes](#exit-codes).

The result of the step follows the exit code: `0` is a success, `1` is a failure (unless `fail-on-typos` is `false`), and an error (`100` and above) is always a failure.

A reported typo which is fine as it is can be saved into the ignore file: run `misspell-fixer -W .` in the top directory of the repository, with the rule sets of the workflow, and commit `.misspell-fixer.ignore.lines`.
(The entries have the names of the files as the tool saw them, so use the same directory and targets as the workflow.)

#### Fixing the typos with a pull request:

The action only changes the files of the runner. Another action can make a pull request of the changes, for example [peter-evans/create-pull-request](https://github.com/peter-evans/create-pull-request):

    name: Fix typos
    on:
      schedule:
        - cron: '0 6 * * 1'
      workflow_dispatch:
    permissions:
      contents: write
      pull-requests: write
    jobs:
      misspell-fixer:
        runs-on: ubuntu-latest
        steps:
          - uses: actions/checkout@v7
          - id: typos
            uses: vlajos/misspell-fixer@v0
            with:
              fix: true
          - if: ${{ !cancelled() && steps.typos.outputs.fixed == 'true' }}
            uses: peter-evans/create-pull-request@v8
            with:
              branch: misspell-fixer
              commit-message: Fix typos with misspell-fixer
              title: Fix typos with misspell-fixer
              body: Typos fixed by misspell-fixer. Please review every change.

The repository has to allow this in its settings ("Allow GitHub Actions to create and approve pull requests").
A pull request made with the token of the workflow does not start other workflows: give another token to that action when the checks have to run on it.

#### Versions of the action:

`vlajos/misspell-fixer@v0` is the latest release of the version 0. A tag of a release (`@v0.7`) or the id of a commit names one exact version.

#### Coming from sobolevn/misspell-fixer-action:

The earlier, community made [action](https://github.com/sobolevn/misspell-fixer-action) keeps working. The differences, when a workflow moves to this one:

* `uses: sobolevn/misspell-fixer-action@master` becomes `uses: vlajos/misspell-fixer@v0`.
* The default is checking, not fixing: the old default (`options: '-rsvn .'`) fixed the files and never failed because of a typo. `fix: true` fixes.
* `options: '-rsvn src/'` becomes `fix: true` and `targets: src/`. (`-s` and `-n` are always there, `-v` can stay in `options`.)
* There is no `output` output: use `typos-found`, `fixed` and `exit-code`. The fixes are in the log and in the summary.
* It does not run in a container, so the fixed files belong to the user of the runner, and `-G` works.

### Git Pre-commit Hook

[doc/pre-commit.example](doc/pre-commit.example) is an example hook which stops a commit when the files to be committed have typos in them.
To use it in a repository, copy it there as `.git/hooks/pre-commit` and make it executable:

    $ cp doc/pre-commit.example /path/to/repository/.git/hooks/pre-commit
    $ chmod +x /path/to/repository/.git/hooks/pre-commit

The hook checks the staged versions of the added and of the changed files, shows the fixes Misspell Fixer would make, and never changes anything.
The `MISSPELL_FIXER_OPTIONS` environment variable gives it options (the rule sets for example: `-RVD`),
and `MISSPELL_FIXER` names the command when `misspell-fixer` is not in the `PATH`.

A reported typo which is fine as it is can be saved into the ignore file: run `misspell-fixer -W .` in the top directory of the repository, with the options of the hook.
`git commit --no-verify` skips the hook.

### Dependencies

Misspell Fixer is implemented as a bash script that coordinates between established Unix utilities (mainly `grep` and `sed`.
The core functionality leverages `grep`'s `-F` flag for efficient parallel pattern matching using the [Aho–Corasick algorithm](https://en.wikipedia.org/wiki/Aho%E2%80%93Corasick_algorithm), combined with `sed`'s targeted line modifications.
Proper `-w` (whole word) support requires grep version 2.28 or later.

#### Required Dependencies:

* bash
* find
* sed
* grep (version 2.28+ recommended)
* diff
* sort
* cut
* awk
* cat, tr, comm, join (for narrowing the rules)
* rm, cp, mv, mktemp
* xargs

#### Optional Dependencies:

* git (required for `.gitignore` file support)
* ugrep (provides significant performance improvements when available)

### Authors

* Veres Lajos
* ka7

### Project Repository

https://github.com/vlajos/misspell-fixer

This project is open source and freely available for use.
