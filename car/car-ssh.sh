#!/bin/bash
# 使用前把 x.x.x.x 替换为车机实际 IP，并把 /path/to/id_car_atom 替换为你的私钥路径
exec ssh -i /path/to/id_car_atom -p 2222 -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@x.x.x.x "$@"
