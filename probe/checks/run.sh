#!/bin/bash
# Copyright (C) 2027 chayanutTh
# SPDX-License-Identifier: GPL-3.0-only
# Runs every check that needs no screen: hardware decoding, words in each language, and sending a report.
# The relay has its own: python3 report-relay/tests/run.py (needs Docker).
set -uo pipefail
cd "$(dirname "$0")/../.."; T="$(mktemp -d)"; S=(Sources/{Report,Sampler,Machine,Model,Strings,Theme,Asanoha,Viz}.swift Sources/Languages/*.swift)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$T"' EXIT
swiftc -swift-version 5 Sources/{Sampler,Machine}.swift probe/checks/main.swift -o "$T/hardware" 2>"$T/1" & A=$!
swiftc -swift-version 5 -parse-as-library "${S[@]}" probe/checks/words.swift -o "$T/words" 2>"$T/2" & B=$!
swiftc -swift-version 5 -D SIMULATE -parse-as-library "${S[@]}" Sources/Simulated.swift probe/checks/delivery.swift -o "$T/delivery" 2>"$T/3" & C=$!
kill_server() { kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; }
wait $A && wait $B && wait $C || { grep -h error: "$T"/[123]; exit 1; }
python3 -B probe/checks/fault_server.py 18098 & SERVER=$!; sleep 1
R=0
"$T/hardware" || R=1; "$T/words" || R=1; "$T/delivery" http://127.0.0.1:18098 || R=1
kill_server; exit $R
