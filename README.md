# Metalio 4.7 — Linux BSP 工作区

Metalio E-Ink4 Plus（ESP32-S31，RISC-V 32 位，16 MB NOR）的 Linux 启动栈。
本仓库是**伞形工作区**：自身只保存子模块指针、构建脚本和文档，源码都在独立子仓库里。

```
SPL (u-boot)  →  OpenSBI (fw_dynamic.bin)  →  U-Boot  →  Linux (xipImage)  →  rootfs.cramfs
```

## 仓库结构

| 路径 | 类型 | 说明 |
|---|---|---|
| `linux_Metalio_4.7/` | submodule | 内核 + 板级 DTS + `esp32_acm` 串口驱动，**主要改动** |
| `esp-buildroot-external/` | submodule | BR2_EXTERNAL 树：板级 defconfig、post-image 打包、rootfs overlay，**主要改动** |
| `buildroot/` | submodule | 官方 Buildroot `2025.02.x`，未修改 |
| `u-boot/` | submodule | 官方 espressif `integration/v2024.07-esp32s31`，未修改 |
| `buildroot-out/` | 忽略 | 构建产物（含 host 工具链、根文件系统、`images/`） |
| `Metalio-E-INK4-Plus/` | 忽略 | 参照项目（ESP-IDF 产品栈），独立仓库，不属于本构建链 |

OpenSBI 没有本地副本，由 Buildroot 在构建时从
`https://github.com/espressif/opensbi.git` 的 `integration/v1.6-esp32s31` 分支拉取。

## 快速开始

```bash
git clone --recurse-submodules git@github.com:MartinHan01/Metalio_4.7.git
cd Metalio_4.7
./build-linux-local.sh
```

已克隆但没带子模块时：

```bash
git submodule update --init --recursive
```

子模块使用 SSH 地址（`git@github.com:...`）。没有配置 SSH key 的环境，先临时把
SSH 地址改写成 HTTPS 再克隆：

```bash
git config --global url."https://github.com/".insteadOf "git@github.com:"
```

### 依赖

- 主机：`make gcc g++ bison flex rsync bc cpio unzip file python3 perl patch wget`
- `esptool`（v6.1 或更新，用于 ESP32-S31），默认从
  `~/.espressif/tools/shims/v6.1/esptool` 读取，可用 `ESP_ESPTOOL` 覆盖
- 首次构建会下载 `riscv64-esp-linux-musl` 预编译工具链和 OpenSBI，
  默认缓存到 `$BR2_DL_DIR`（缺省 `~/buildroot-dl`），可用同名环境变量覆盖

### 产物

`buildroot-out/images/` 下：

| 文件 | 说明 |
|---|---|
| `s31_full_flash.bin` | 16 MB 完整烧录镜像（0x0 起始） |
| `spl_app.bin` | 二级引导，与 `s31_full_flash.bin` 一起烧 |
| `xipImage` / `metalio-e-ink4-plus.dtb` | 内核与设备树 |
| `rootfs.cramfs` | 根文件系统 |

```bash
esptool --chip esp32s31 -p /dev/ttyACM0 -b 921600 \
  write_flash 0x0 buildroot-out/images/s31_full_flash.bin
```

## 日常开发

子项目自己提交、自己推送；伞仓只负责"记录整机版本"。

```bash
# 1. 在子模块里改代码并推送
cd linux_Metalio_4.7 && git commit -am "..." && git push

# 2. 回伞仓升级指针（这一步才产生“整机版本”）
cd .. && git add linux_Metalio_4.7 && git commit -m "bump(linux): ..." && git push

# 3. 打一个可复现的整机版本
git tag v0.2.0 && git push --tags
```

上游前进（buildroot / u-boot）：

```bash
git submodule update --remote buildroot u-boot
git add buildroot u-boot && git commit -m "bump(upstream): buildroot/u-boot"
```

### 编译数据库（VSCode 跳转）

`compile_commands.json` 默认不生成。需要内核代码跳转时：

```bash
./build-linux-local.sh --compile-db      # 等价 GEN_COMPILE_DB=1 ./build-linux-local.sh
```

构建结束后会按 Buildroot 内核的 `.config`，在 `linux_Metalio_4.7/build`
里做一次增量索引构建，并生成 `linux_Metalio_4.7/compile_commands.json`
（链接到 `build/compile_commands.json`）。数据库指向真实源码，包含
`samples/` 等按配置启用的模块。首次开启会完整编译一次索引树，之后只编译改动的文件。

VSCode 直接打开 `linux_Metalio_4.7/` 即可自动发现；如果打开的是伞仓根目录，
需要在 `.vscode/settings.json` 里指定：

```json
{ "C_Cpp.default.compileCommands": "${workspaceFolder}/linux_Metalio_4.7/compile_commands.json" }
```

规则：**子模块先 push，再回伞仓 `git add`**，避免伞仓指向一个别人拉不到的提交。

## 当前锁定的版本

| 组件 | 分支 | 提交 |
|---|---|---|
| buildroot | `2025.02.x` | `7ce1b3ce` |
| u-boot | `integration/v2024.07-esp32s31` | `e5dff8d3` |
| linux_Metalio_4.7 | `integration/v6.18-esp32s31` | `a120e028` |
| esp-buildroot-external | `buildroot/v2025.02-esp32s31` | `14a89ace` |
| opensbi | `integration/v1.6-esp32s31` | 不固定（见下） |

以 `git submodule status` 的实际输出为准。

## 已知限制

1. **OpenSBI 不可复现**：defconfig 里
   `BR2_TARGET_OPENSBI_CUSTOM_REPO_VERSION` 是分支名而不是提交，
   两次构建之间该分支若前进了，`fw_dynamic.bin` 会不同。
   需要固定时，把该值改成 40 位 commit id 即可。
2. **上游分支可能被 rebase**：espressif 的 `integration/*` 分支若重写历史，
   伞仓记录的提交可能失效，`git submodule update` 会报错；
   此时用 `git submodule update --remote` 前进到分支尖端。
3. **linux 子模块体积大**：完整历史约 5.9 GB。临时验证或 CI 可用
   `git clone --filter=blob:none --recurse-submodules`。
4. **`buildroot-out/` 不复用**：本机已存在的构建目录不会随仓库分发，
   新环境首次构建会重新下载工具链。

## 许可

本仓库内容（脚本、文档）为项目管理用途；
`buildroot`、`u-boot`、`linux` 各自遵循其原始许可证（GPL-2.0 等），
以对应子仓库中的 `COPYING` / `LICENSE` 为准。
