# 车机连接（SSH）

| 项 | 值 |
|---|---|
| 车机 IP | `10.53.203.60`（连手机热点时可能变化，以实际为准） |
| 端口 / 用户 | `2222` / `root` |
| 私钥 | `/Users/can/WorkBuddy/2026-12-31-16-39-22/tesla-usb/keys/id_car_atom` |

```bash
sh car/car-ssh.sh 'uptime'
scp -i /Users/can/WorkBuddy/2026-12-31-16-39-22/tesla-usb/keys/id_car_atom -P 2222 \
    -o StrictHostKeyChecking=no dist/carwith-stage4-0.1.0-2026.26.300.tar.gz root@10.53.203.60:/tmp/
```

- `collect_ble_diag.sh`：一次性拉取 `btd`、`bsa_server`、`libbsa.so`、历史 `btd-crash-*.txt.gz` 与蓝牙日志到 `carsrc/ble_diag/`。
- RootSSH 隧道备选入口 `127.0.0.1:2200` 需本地启动隧道后才可用；超时通常表示车休眠、热点断开或 RootSSH 未开启。
