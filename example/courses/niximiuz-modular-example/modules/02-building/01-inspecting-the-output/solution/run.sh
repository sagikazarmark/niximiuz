#!/usr/bin/env bash
# niximiuz example, modular course lesson solver.
#
# Argument: a running playground ID. Creates the marker file that
# verify_checklist_done checks for.

set -euo pipefail

playId="${1:?usage: $0 <play-id>}"

labctl ssh --machine ubuntu --user laborant "$playId" -- touch /tmp/niximiuz-modular-course-checked
