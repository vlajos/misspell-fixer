#!/bin/bash

d=$(dirname "${BASH_SOURCE[0]}")
# shellcheck source=lib/initialisation_functions.sh shell=bash
source "$d/../lib/initialisation_functions.sh"
# shellcheck source=lib/main_functions.sh shell=bash
source "$d/../lib/main_functions.sh"

# This script is put in front of the command which fixes one file:
#     bash -c 'script' name arguments...
# The script is evaluated here with its arguments, so the functions run
# in this process, and their lines are covered.
script=$3
shift 4
eval "$script" >>"$TEST_OUTPUT" 2>&1
