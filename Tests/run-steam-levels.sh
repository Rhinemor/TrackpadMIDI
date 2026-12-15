#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/Recorder.h" <<'HEADER'
#include "Steam.h"
int recordedGain(int channel);
int recordedFrequency(int channel);
HEADER
cat > "$tmp/Recorder.c" <<'RECORDER'
#include "Recorder.h"
static int gains[5], frequencies[5];
void *steamConnect(int *status) { *status = 0; return gains; }
void steamDisconnect(void *dev) {}
int steamSend(void *dev, int channel, int frequency, int gain) {
    gains[channel] = gain;
    frequencies[channel] = frequency;
    return 0;
}
int recordedGain(int channel) { return frequencies[channel] ? gains[channel] : -999; }
int recordedFrequency(int channel) { return frequencies[channel]; }
RECORDER
xcrun clang -I../Source -c "$tmp/Recorder.c" -o "$tmp/Recorder.o"
xcrun swiftc -I ../Source -import-objc-header "$tmp/Recorder.h" ../Source/{Steam,Trackpad,MIDI,Playback}.swift SteamLevels.swift "$tmp/Recorder.o" -framework IOKit -o "$tmp/test"
"$tmp/test"
