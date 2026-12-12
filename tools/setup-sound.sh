#!/bin/bash
# setup-sound.sh -- everyday sound for the iMac19,1 speakers, in one go.
# Run as your normal user (not sudo), after install.sh and a reboot.
#
#   bash tools/setup-sound.sh                    find layout16.xml.zlib on a mounted USB stick
#   bash tools/setup-sound.sh /path/to/layout16.xml.zlib
#   LOUDNESS=10 bash tools/setup-sound.sh        a different loudness (0-12, default 12)
#
# What it does (README.md "Sound set-up" explains each part):
#   1. PipeWire at 44.1 kHz only     -> cures the distortion on YouTube (48 kHz) sound
#   2. 4-channel profile + upmix     -> stereo reaches the woofers as well as the tweeters
#   3. checks a 48 kHz sound really plays at 44.1 kHz on 4 channels
#   4. Apple's speaker tuning from macOS's layout16.xml.zlib (crossover + EQ), via eq.sh
#      (without the file: the simple equaliser, bass +4 treble +2)
#   5. loudness 12, EQ output at 100%; your volume keys then set the speakers' own volume
# Safe to run again: it just puts everything back to this state.
set -euo pipefail
cd "$(dirname "$0")/.."

CARD=alsa_card.pci-0000_00_1f.3
PROFILE=output:analog-surround-40+input:analog-stereo
HW=alsa_output.pci-0000_00_1f.3.analog-surround-40
PWDIR=${XDG_CONFIG_HOME:-$HOME/.config}/pipewire
LOUDNESS=${LOUDNESS:-12}

die() { echo "ERROR: $*" >&2; exit 1; }
step() { echo; echo "== $*"; }
[ "$(id -u)" != 0 ] || die "run as your normal user, without sudo: bash tools/setup-sound.sh"
for c in pactl pw-play python3; do command -v $c >/dev/null || die "$c is missing; run sudo ./install.sh first"; done

step "0. Driver"
if grep -qh 'Codec: Cirrus Logic CS8409/CS42L83' /proc/asound/card*/codec#* 2>/dev/null; then
	echo "cs8409-apple driver is active."
else
	die "the cs8409-apple driver isn't active (no 'CS8409/CS42L83' codec).
       Run sudo ./install.sh, reboot, then ./tools/check.sh"
fi

step "1-2. PipeWire: 44.1 kHz only, 4 channels with upmix"
mkdir -p "$PWDIR/pipewire.conf.d" "$PWDIR/client.conf.d" "$PWDIR/pipewire-pulse.conf.d"
install -m 0644 config/pipewire/50-imac-rate.conf  "$PWDIR/pipewire.conf.d/"
install -m 0644 config/pipewire/50-imac-upmix.conf "$PWDIR/client.conf.d/"
install -m 0644 config/pipewire/50-imac-upmix.conf "$PWDIR/pipewire-pulse.conf.d/"
echo "Installed 50-imac-rate.conf and 50-imac-upmix.conf in $PWDIR"
systemctl --user restart pipewire pipewire-pulse wireplumber
for _ in $(seq 40); do pactl list short cards 2>/dev/null | grep -q "$CARD" && break; sleep 0.25; done
pactl set-card-profile "$CARD" "$PROFILE" \
	|| die "couldn't select the 4-channel profile. Real names: pactl list cards | grep -A30 'Profiles:'"
for _ in $(seq 40); do pactl list short sinks | awk '{print $2}' | grep -qx "$HW" && break; sleep 0.25; done
pactl list short sinks | awk '{print $2}' | grep -qx "$HW" || die "the 4-channel speaker output $HW didn't appear"
# WirePlumber saves the profile a moment later; wait for it, so later restarts keep it.
state=${XDG_STATE_HOME:-$HOME/.local/state}/wireplumber/default-profile
for _ in $(seq 60); do grep -q "^$CARD=$PROFILE" "$state" 2>/dev/null && break; sleep 0.25; done
grep -q "^$CARD=$PROFILE" "$state" 2>/dev/null || echo "(WirePlumber will save the 4-channel profile shortly; eq.sh re-selects it if needed.)"
echo "Card profile: 4 channels (tweeters FL/FR, woofers RL/RR)."

step "3. Check: a 48 kHz sound plays at 44.1 kHz on 4 channels"
pcm=$(grep -lx 'PCH' /proc/asound/card*/id 2>/dev/null | head -1 | xargs -r dirname)
pcm=${pcm:-/proc/asound/card0}/pcm0p/sub0/hw_params
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
python3 -I -c "import math,struct,wave,sys;w=wave.open(sys.argv[1],'wb');w.setnchannels(2);w.setsampwidth(2);w.setframerate(48000);w.writeframes(b''.join(struct.pack('<hh',v,v) for v in (int(300*math.sin(2*math.pi*440*i/48000)) for i in range(48000*3))));w.close()" "$tmp/t48.wav"
pw-play --target "$HW" "$tmp/t48.wav" & pp=$!
sleep 1.5; hw=$(cat "$pcm" 2>/dev/null || true); wait $pp || true
rate=$(sed -n 's/^rate: \([0-9]*\).*/\1/p' <<<"$hw"); ch=$(sed -n 's/^channels: //p' <<<"$hw")
if [ "$rate" = 44100 ] && [ "$ch" = 4 ]; then
	echo "OK: rate 44100, channels 4 (no distortion)."
else
	echo "WARNING: the speakers ran at rate '${rate:-?}', channels '${ch:-?}' (want 44100 and 4)."
	echo "         README.md, Troubleshooting. Carrying on."
fi

step "4. Apple's speaker tuning"
file=${1:-}
if [ -z "$file" ]; then
	file=$(find /run/media/"$USER" /media/"$USER" /mnt -maxdepth 7 -iname 'layout16.xml.zlib' 2>/dev/null | head -1 || true)
fi
if [ -n "$file" ]; then
	[ -f "$file" ] || die "no such file: $file"
	echo "Using $file"
	bash tools/eq.sh apple "$file"
elif [ -f "$PWDIR/imac-apple-tuning.json" ]; then
	echo "No layout16.xml.zlib found, but Apple's tuning is already imported; keeping it."
	bash tools/eq.sh 0 0 "$LOUDNESS"
else
	echo "WARNING: layout16.xml.zlib not found (plug in the USB stick, or give its path)."
	echo "         Using the simple equaliser for now; run this again with the file later."
	bash tools/eq.sh 4 2 "$LOUDNESS"
fi

step "5. Loudness $LOUDNESS and volume"
if [ -f "$PWDIR/imac-apple-tuning.json" ]; then bash tools/eq.sh 0 0 "$LOUDNESS"; fi
bash tools/eq.sh fixvol

step "Done"
bash tools/eq.sh
echo
echo "Use your volume keys (or Omarchy's audio panel) as normal; up to 100% is clean."
echo "Fine-tune any time: bash tools/eq.sh BASS TREBLE LOUDNESS   (e.g. 2 1 12)"
