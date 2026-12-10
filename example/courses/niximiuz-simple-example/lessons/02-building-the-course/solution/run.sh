#!/usr/bin/env bash
# niximiuz example, simple course lesson solver.
#
# Argument: a running playground ID. Creates the marker file that
# verify_course_checked checks for.

set -euo pipefail

playId="${1:?usage: $0 <play-id>}"

labctl ssh --machine ubuntu --user laborant "$playId" -- touch /tmp/niximiuz-simple-course-checked
