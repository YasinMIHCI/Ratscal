#!/bin/bash
# Vérité ou arnaque entre trois instances : voir net_truth.gd.
exec bash "$(dirname "${BASH_SOURCE[0]}")/run_net_test.sh" net_truth 2
