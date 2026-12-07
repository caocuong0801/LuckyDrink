#!/usr/bin/env bash
# Plays one full round on three devices at once, driving the real app UI via
# integration_test, and screenshots every device at each popup.
#
#   tool/three_device_round.sh <host-device> <guest-device-1> <guest-device-2> [logdir]
#
# Device ids come from `flutter devices` (e.g. a simulator UDID, emulator-5554).
# MODE=online (default): a Rust server must already be running and reachable
#   from every device at its platform default URL (README). Optional env:
#   WS_URL=ws://<LAN-IP>:3000/ws
# MODE=wifi: no server. The host device runs the in-app server; the guests type
#   its ip:port. Optional env: ADDR=<ip:port> to force the address the guests use
#   (default: the first address the host shows under its QR code, e.g. a Mac LAN
#   IP for simulators, or 10.0.2.2:47391 for an Android emulator guest).
set -u
HOST=${1:?host device}; G1=${2:?guest 1 device}; G2=${3:?guest 2 device}
OUT=${4:-/tmp/luckydrink-round}
mkdir -p "$OUT"
cd "$(dirname "$0")/.."

MODE=${MODE:-online}
DEFINES=("--dart-define=MODE=$MODE")
[ -n "${WS_URL:-}" ] && DEFINES+=("--dart-define=WS_URL=$WS_URL")
[ "$MODE" = online ] && DEFINES+=("--dart-define=LUCKYDRINK_ONLINE=true")

shot() { # device label
  local dev=$1 label=$2
  if [[ $dev == emulator-* ]]; then
    # shell+pull avoids the "Multiple displays" warning polluting exec-out.
    adb -s "$dev" shell screencap -p "/sdcard/ld_$label.png" >/dev/null 2>&1 &&
      adb -s "$dev" pull "/sdcard/ld_$label.png" "$OUT/${label}_$dev.png" >/dev/null 2>&1
  else
    xcrun simctl io "$dev" screenshot "$OUT/${label}_$dev.png" >/dev/null 2>&1
  fi
}
shot_all() { shot "$HOST" "$1"; shot "$G1" "$1"; shot "$G2" "$1"; }

run() { # device role name [code] [addr]
  flutter test integration_test/round_test.dart -d "$1" \
    --dart-define=ROLE="$2" --dart-define=NAME="$3" --dart-define=ROOM_CODE="${4:-}" \
    --dart-define=ADDR="${5:-}" \
    ${DEFINES[@]+"${DEFINES[@]}"} > "$OUT/$3.log" 2>&1
}

run "$HOST" host An & HP=$!
CODE=""
for _ in $(seq 1 300); do
  CODE=$(grep -o 'ROOM_CODE=[A-Z0-9]*' "$OUT/An.log" 2>/dev/null | head -1 | cut -d= -f2)
  [ -n "$CODE" ] && break; sleep 2
done
[ -z "$CODE" ] && { echo "host never created a room"; tail -20 "$OUT/An.log"; kill $HP 2>/dev/null; exit 1; }
echo "room code: $CODE"
ADDR_ARG=""
if [ "$MODE" = wifi ]; then
  for _ in $(seq 1 60); do
    ADDRS=$(grep -o 'ADDR=[0-9.:,]*' "$OUT/An.log" 2>/dev/null | head -1 | cut -d= -f2)
    [ -n "$ADDRS" ] && break; sleep 1
  done
  ADDR_ARG=${ADDR:-${ADDRS%%,*}}
  [ -z "$ADDR_ARG" ] && { echo "host shows no address"; kill $HP 2>/dev/null; exit 1; }
  echo "host address used by guests: $ADDR_ARG"
fi

run "$G1" guest Binh "$CODE" "$ADDR_ARG" & P1=$!
for _ in $(seq 1 300); do grep -q 'JOINED' "$OUT/Binh.log" 2>/dev/null && break; sleep 2; done
run "$G2" guest Chi "$CODE" "$ADDR_ARG" & P2=$!

# Screenshot all devices at lobby-full and at each popup.
lobby=0; r1=0; r2=0; r3=0
while kill -0 $HP 2>/dev/null || kill -0 $P1 2>/dev/null || kill -0 $P2 2>/dev/null; do
  if [ $lobby = 0 ] && grep -q LOBBY_FULL "$OUT/An.log" 2>/dev/null; then sleep 1; shot_all lobby; lobby=1; fi
  for n in 1 2 3; do
    eval "seen=\$r$n"
    if [ "$seen" = 0 ] && cat "$OUT"/*.log 2>/dev/null | grep -q "POPUP_OPEN.*round=$n"; then
      sleep 2; shot_all "round$n"; eval "r$n=1"
    fi
  done
  sleep 1
done
wait $HP; E1=$?; wait $P1; E2=$?; wait $P2; E3=$?
echo "exit codes: host=$E1 guest1=$E2 guest2=$E3"
grep -h "POPUP_OPEN\|ROUND_COMPLETE\|LOBBY_FULL\|GAME_STARTED" "$OUT"/*.log | sort
[ $E1 = 0 ] && [ $E2 = 0 ] && [ $E3 = 0 ]
