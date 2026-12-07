#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BR="$ROOT/buildroot"
EXT="$ROOT/esp-buildroot-external"
OUT="$ROOT/buildroot-out"
KERNEL="$ROOT/linux_Metalio_4.7"

export BR2_DL_DIR="${BR2_DL_DIR:-$HOME/buildroot-dl}"
export ESP_ESPTOOL="${ESP_ESPTOOL:-$HOME/.espressif/tools/shims/v6.1/esptool}"

cd "$ROOT"

# 四个子模块必须就位；缺失时给出初始化命令，不在这里隐式 clone。
for d in buildroot u-boot linux_Metalio_4.7 esp-buildroot-external; do
  if [ ! -e "$d/.git" ]; then
    echo "缺少子模块 $d，请先执行: git submodule update --init --recursive" >&2
    exit 1
  fi
done

make -C "$BR" \
  BR2_EXTERNAL="$EXT" \
  O="$OUT" \
  metalio_e_ink4_plus_nor_defconfig

DTS_NAME="$(
  sed -n 's/^BR2_LINUX_KERNEL_INTREE_DTS_NAME="\(.*\)"$/\1/p' "$OUT/.config"
)"

cat > "$OUT/local.mk" <<EOF
LINUX_OVERRIDE_SRCDIR = $KERNEL
LINUX_OVERRIDE_SRCDIR_RSYNC_EXCLUSIONS = --exclude=build
UBOOT_OVERRIDE_SRCDIR = $ROOT/u-boot
# post-image 打包脚本从环境变量读取内核 DTB 名称；.config 中的值带引号，
# local.mk 在 .config 之后被 include，这里用不带引号的值覆盖并导出。
export BR2_LINUX_KERNEL_INTREE_DTS_NAME = $DTS_NAME
EOF

# Buildroot 只在 .stamp_rsynced 不存在时才把 LINUX_OVERRIDE_SRCDIR 同步到
# 构建目录。删掉 rsync/build stamp，确保 linux_Metalio_4.7 的本地改动生效。
rm -f "$OUT"/build/linux-*/.stamp_rsynced "$OUT"/build/linux-*/.stamp_built

ESP_ESPTOOL="$ESP_ESPTOOL" \
  make -C "$BR" O="$OUT" -j"$(nproc)"

ls -lh "$OUT/images/"
