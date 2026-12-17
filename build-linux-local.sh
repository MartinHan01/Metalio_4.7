#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BR="$ROOT/buildroot"
EXT="$ROOT/esp-buildroot-external"
OUT="$ROOT/buildroot-out"
KERNEL="$ROOT/linux_Metalio_4.7"

export BR2_DL_DIR="${BR2_DL_DIR:-$HOME/buildroot-dl}"
export ESP_ESPTOOL="${ESP_ESPTOOL:-$HOME/.espressif/tools/shims/v6.1/esptool}"

# 默认不生成编译数据库；用 --compile-db 或 GEN_COMPILE_DB=1 打开。
GEN_COMPILE_DB="${GEN_COMPILE_DB:-0}"

usage() {
  cat <<EOF
用法: $0 [--compile-db|--no-compile-db]

  --compile-db     构建完成后生成 linux_Metalio_4.7/compile_commands.json
                   （等价 GEN_COMPILE_DB=1），供 VSCode/clangd 跳转
  --no-compile-db  不生成编译数据库（默认，等价 GEN_COMPILE_DB=0）
  -h, --help       显示本帮助

环境变量: BR2_DL_DIR, ESP_ESPTOOL, GEN_COMPILE_DB
EOF
}

for arg in "$@"; do
  case "$arg" in
    --compile-db)    GEN_COMPILE_DB=1 ;;
    --no-compile-db) GEN_COMPILE_DB=0 ;;
    -h|--help)       usage; exit 0 ;;
    *)
      echo "未知参数: $arg" >&2
      usage >&2
      exit 2
      ;;
  esac
done

# 在 $KERNEL/build 里维护一份与 Buildroot 内核配置一致的索引构建：
# 内核自带的 compile_commands.json 目标依赖 .cmd 文件，只有真正编译过的
# 对象才会产生，所以这里需要完整构建一次（之后是增量）。
# 这样 DB 里的 directory 是 .../linux_Metalio_4.7/build，源文件条目经
# ../ 解析回真实源码，include/generated 等生成头文件也都在 ./ 下。
gen_compile_db() {
  local ldir tcross
  ldir="$(ls -d "$OUT"/build/linux-*/ 2>/dev/null | head -n1)" || true
  ldir="${ldir%/}"
  if [ -z "$ldir" ]; then
    echo "找不到内核构建树 $OUT/build/linux-*" >&2
    return 1
  fi
  tcross="$OUT/host/bin/riscv64-esp-linux-musl-"

  mkdir -p "$KERNEL/build" || return 1
  # 配置内容一致时不拷贝，避免 mtime 变化触发无谓的全量重建。
  if ! cmp -s "$ldir/.config" "$KERNEL/build/.config"; then
    cp -f "$ldir/.config" "$KERNEL/build/.config" || return 1
  fi

  make -C "$KERNEL" O=build ARCH=riscv CROSS_COMPILE="$tcross" \
    HOSTCC=gcc WERROR=0 olddefconfig || return 1
  make -C "$KERNEL" O=build ARCH=riscv CROSS_COMPILE="$tcross" \
    HOSTCC=gcc WERROR=0 -j"$(nproc)" compile_commands.json || return 1
  # 目标写在 build/ 下，链接到内核根目录供 VSCode 发现（已被 .gitignore 忽略）。
  ln -sfn build/compile_commands.json "$KERNEL/compile_commands.json" || return 1
  echo "编译数据库: $KERNEL/compile_commands.json"
}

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
LINUX_OVERRIDE_SRCDIR_RSYNC_EXCLUSIONS = --exclude=build --exclude=compile_commands.json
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

# 编译数据库放在固件产物之后生成；失败只告警，不影响已产出的固件。
if [ "$GEN_COMPILE_DB" = 1 ]; then
  if ! gen_compile_db; then
    echo "WARN: 编译数据库生成失败，固件产物不受影响" >&2
  fi
fi
