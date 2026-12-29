#!/bin/bash
# L'imitateur entre trois instances : voir net_imitator.gd.
exec bash "$(dirname "${BASH_SOURCE[0]}")/run_net_test.sh" net_imitator 2
