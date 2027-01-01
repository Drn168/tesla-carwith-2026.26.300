# btd_pairing_guard — 独立 BTD 配对崩溃修复

## 问题
Tesla Atom MCU2 `2026.26.300.12`，`/usr/bin/btd`（md5 `78bc57b56a53d7f7cacc4841af573a70`）：

手机在配对 CarWith BLE（PIN 123456）时，车机 `btd` 收到 `cm_pairing_ind`，用手机 BD 地址查设备表（`QHash::value` @ `0x4c74f0`）；地址不在表中时返回 NULL，随后 `btd+0x38fa75` 无条件调用 `0x389cc0`，在 `btd+0x389cd4` 触发 `mov rsi,[rdi]`（rdi=0）空指针崩溃 → `bt-reset` 重启蓝牙栈 → BLE 断链 → CarWith PIN 流程失败。

## 修复
ptrace 将 `btd+0x38fa75` 的 5 字节 `call 0x389cc0`（`e8 46 a2 ff ff`）替换为 `xor eax,eax; nop; nop; nop`（`31 c0 90 90 90`）。后续 `test rax,rax; je 0x38fd14` 走原厂 `unknown device id` 日志分支，不再崩溃。

- 只改内存，不写 `/usr/bin/btd`（squashfs 只读），完全可回滚
- MD5 fail-closed 校验；字节签名不符直接拒绝修改
- `btd` 重启后自动重新打补丁

## 用法
```bash
sh build.sh                          # 生成 btd_pairing_guard（x86_64 Linux）
scp -P 2222 btd_pairing_guard root@<车机IP>:/tmp/
ssh -p 2222 root@<车机IP> '/tmp/btd_pairing_guard --once'      # 打一次
ssh -p 2222 root@<车机IP> '/tmp/btd_pairing_guard'             # 常驻监控
ssh -p 2222 root@<车机IP> '/tmp/btd_pairing_guard --revert'    # 恢复原厂字节
```

在 CarWith 完整部署中，本工具由 `deploy.sh` 自动启动、`uninstall.sh` 自动 `--revert`，无需手动执行。
