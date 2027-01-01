# Tesla-Advanced-Set / CarWith — 2026.26.300.12 独立移植项目

面向 Intel Atom（MCU2）特斯拉车机的原生高级设置与 CarWith（ICCOA CarLink）全功能增强套件——零只读根分区写入、全功能可逆，参考特斯拉官方 2026.44.25.2 OTA 逻辑深度优化 Atom 车机娱乐系统与浏览器流畅度（1G/1.5G/2G 内存三挡、1.22× 缩放与会话恢复、512MB 缓存扩容、广告拦截、一键优化释放内存），并集成硬件 AES-NI 加速投屏、5 GHz 自愈无线热点与有线 USB 投屏、纵向实时硬件监控、Atom 原生全屏 UI、哨兵模式远程查看、5 项纯内存 OTA 屏蔽、QtCar 防重启补丁、维护模式与 P 挡软重启。

**仅供 2026.26.300.12 Intel Atom（MCU2）车机使用，其他车机系统版本请勿直接使用！** 已验证的参考环境：2021 款特斯拉 Model Y，Intel Atom（MCU2）车机芯片，车机版本 2026.26.300.12。

其他功能参考上游：https://github.com/VictorHall6055/Tesla-Advanced-Set/blob/main/README.zh-CN.md

面向 2021 Tesla Model 3 / Intel Atom MCU2、`customer-2026.26.300.12`（`feature-2026.26.300-fsd-cn-v2-10-4edbc2fc76`）的独立可构建项目。基于上游 `VictorHall6055/Tesla-Advanced-Set`（含最新 `b0abf6f5` BLE 共存修复），完成新固件适配并额外修复车机原生 `btd` 配对崩溃。

## 实车效果

| 分栏（音乐 + 导航） | 宽屏导航 |
|---|---|
| ![CarWith 实车效果-分栏](docs/images/carwith-live-1.jpg) | ![CarWith 实车效果-宽屏](docs/images/carwith-live-2.jpg) |

## 目录

| 目录/文件 | 内容 |
|---|---|
| `src/` | 完整可构建源码（含 `build_stage4.py`、上游源码、移植改动、vendored `touareg-iccoa`、部署/卸载/功能脚本） |
| `deps/` | Ubuntu noble 头文件、Qt 4.8.7 头文件、链接用 soname 运行库 |
| `tools/zig` | Zig 0.14.1（macOS arm64） |
| `dist/` | 已构建安装包、sha256、相对上游的完整补丁、移植说明 |
| `btd-guard/` | 可独立编译/使用的 `btd` 配对崩溃修复说明与源码 |
| `car/` | `car-ssh.sh`（SSH 连接）、`collect_ble_diag.sh`（蓝牙诊断采集） |
| `build.sh` | 一键重建安装包并同步 `dist/` |

## 相对上游的修改范围

### 1. 新固件二进制适配
- `src/common/carwith_build.h`：BuildID（QtCar `bb6dc9bd…`、GUI `68e34f2e…`、UIFW `bebd6ca6…`、libc `57a4cc6d…`）；`CARWITH_VIEW_SIZE` 0x900 → 0x968
- `src/plugin/carwith_tweaks.cpp/.h`：makeBoomboxButtons 0x25b/0x404、startTheater 0x1fc、OTA 原字节校验、updateAvailableChanged 0x94、Vohico vtable 改 `dlsym` 动态解析、移除会返回空指针被解引用的 `schedulerPopup` 补丁；`kPatchCount` 30 → 29
- `src/plugin/carwith_values.cpp`：移除新固件已消失的两个 TypedDataValue holder
- `src/plugin/carwith_layout.cpp`、`src/inject/carwith_sched4.cpp`：`VAPI_shiftState` 改动态 `readQtCarValue`
- `third_party/touareg-iccoa`：补 `iccoa_session_on_touch_direct_wh()`（UIBC JSON，1/2 指）
- `scripts/sentry_live_cam.sh`：QtCarServer 新 MD5 `e85fdc46…`、4 处文件偏移（12007960/12008192/12057168/12055872）、挡位判断改用 `lv VAPI_shiftState`

### 2. btd 配对崩溃修复（本项目新增）
- `src/inject/btd_pairing_guard.c`：见 `btd-guard/README.md`
- 集成于 `build_stage4.py`、`scripts/deploy.sh`、`scripts/uninstall.sh`

## 构建与部署

```bash
# 重建（macOS arm64，自包含工具链）
sh build.sh

# 连接车机：先把 x.x.x.x 换成你的车机实际 IP（下方 car/car-ssh.sh 同样需替换）
sh car/car-ssh.sh 'uptime'

# 上传并部署
scp -i /path/to/id_car_atom -P 2222 -o StrictHostKeyChecking=no \
    dist/carwith-stage4-0.1.0-2026.26.300.tar.gz root@x.x.x.x:/tmp/
sh car/car-ssh.sh 'tar xzf /tmp/carwith-stage4-0.1.0-2026.26.300.tar.gz -C /tmp && cd /tmp/carwith-0.1.0 && sh scripts/deploy.sh'

# 回滚
sh car/car-ssh.sh 'sh /tmp/carwith-0.1.0/scripts/uninstall.sh'
```

部署前提：P 挡、车机静止、AppArmor `/usr/tesla/UI/bin/QtCar (enforce)`、RootSSH 已开启。

## 实车结论
- 插件注入与加载成功，`carwith-ctl status` 显示 `abi_ok:1`、`_CARWITH_SCHED_STATUS_V1=OK`，无 FAIL-CLOSED
- CarWith BLE 配对（PIN 123456）在加入 `btd_pairing_guard` 后实测通过；`btd` 不再崩溃
- 也可用设置页关闭 BLE 广播、仅用 5GHz 热点（`TeslaCW-5G`，密码 `11223344`）作为备用连接路径

## 从源码重建
`tools/`（Zig 0.14.1，350MB）与 `deps/`（Ubuntu noble 头文件/Qt 4.8.7 头文件/链接库，66MB）体积较大，**不纳入 Git 仓库**。如需从源码重建：
1. 准备 `tools/zigpkg/ziglang/zig`（Zig 0.14.1 macOS arm64，含 `lib/`）
2. 准备 `deps/sdk/usr/include`、`deps/qt4/usr/include/qt4`、`deps/syslibs/usr/lib`（见 `dist/PORT-2026.26.300.md`「构建环境」）
3. 运行 `sh build.sh`

不重建时直接使用 `dist/` 中已验证的安装包即可。

## 其他
- `dist/` 中的安装包（sha256 `15bb632fb4cc7967194d6df515d9fc6b96d178ccaf4dc6e3c384b6fbf5766bfa`）为实车验证版本（`52f3eedda2b4eeb52b2a47371c5840a6ff3952842c4d8e7c56482b32e96c763d`）之后仅把默认设备文案从 Xiaomi/小米改为 Android设备 的重建包；在项目根目录运行 `sh build.sh` 可独立重建，因编译时嵌入的绝对路径不同，重建产物哈希会变化，但功能等价。
- 详细技术记录：`dist/PORT-2026.26.300.md`
- 相对上游完整补丁：`dist/tas-port-2026.26.300.patch`
- 本次改动只在 `/tmp` 内存中生效，车机重启后自动恢复原厂；需重新部署。
