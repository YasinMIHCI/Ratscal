#!/bin/bash
# La poussée entre deux instances : voir net_shove.gd.
exec bash "$(dirname "${BASH_SOURCE[0]}")/run_net_test.sh" net_shove 1
