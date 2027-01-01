#!/bin/bash
# Collect BLE/BSA/btd diagnostics from the car for the SMP-bypass fix (方案 B).
set -euo pipefail
PORT="/Users/can/WorkBuddy/2026-12-31-16-39-22/tesla-carwith-2026.26.300"
KEY="/Users/can/WorkBuddy/2026-12-31-16-39-22/tesla-usb/keys/id_car_atom"
HOST="root@10.53.203.60"
OUT="$PORT/carsrc/ble_diag"
mkdir -p "$OUT"
SSH="ssh -i $KEY -p 2222 -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null $HOST"
SCP="scp -i $KEY -P 2222 -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
$SSH 'echo CAR_ONLINE; date; uptime'
for f in /usr/bin/btd /usr/bin/bsa_server /usr/lib/libbsa.so; do
    echo "== pull $f"
    $SCP "$HOST:$f" "$OUT/" || echo "MISSING: $f"
done
for f in $(ls -t "/home/tesla/.crashlogs"/btd-crash-*.txt.gz 2>/dev/null | head -3); do
    echo "== pull $f"
    $SCP "$HOST:$f" "$OUT/" || true
done
$SSH 'echo "== syslog crashes/connect"; grep -h "EXE:/usr/bin/btd" /var/log/syslog/current | tail -20; grep -h "QtCarBluetooth.*connectDevice" /var/log/syslog/current | tail -10; echo "== link settings"; grep -E "ble_enabled|ap_enabled|ap_psk" /tmp/carwith-0.1.0/settings.conf 2>/dev/null; echo "== btd log tail"; tail -30 /var/log/btd/current; echo "== bsa log tail"; tail -30 /var/log/bsa_server/current' > "$OUT/car_status.txt" 2>&1
echo "DIAG READY: $OUT"
