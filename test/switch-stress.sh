#!/bin/sh
# flips through a library of long recipes in the real app, built the way it ships, and prints what the main thread did
# usage: test/switch-stress.sh, or FLOW_RECIPES=200 test/switch-stress.sh for a bigger library
FLOW_CONFIGURATION=Release exec sh "$(dirname "$0")/app-flows.sh" switch
