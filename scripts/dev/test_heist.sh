#!/bin/bash
# Casse du fromage entre trois instances : voir net_heist.gd.
exec bash "$(dirname "${BASH_SOURCE[0]}")/run_net_test.sh" net_heist 2
