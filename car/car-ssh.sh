#!/bin/bash
exec ssh -i /Users/can/WorkBuddy/2026-12-31-16-39-22/tesla-usb/keys/id_car_atom -p 2222 -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@10.53.203.60 "$@"
