#!/bin/bash
# Sonnerie fantôme entre trois instances : voir net_ghost.gd.
exec bash "$(dirname "${BASH_SOURCE[0]}")/run_net_test.sh" net_ghost 2
