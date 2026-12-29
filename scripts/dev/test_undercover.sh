#!/bin/bash
# Le mot de travers entre quatre instances : voir net_undercover.gd.
exec bash "$(dirname "${BASH_SOURCE[0]}")/run_net_test.sh" net_undercover 3
