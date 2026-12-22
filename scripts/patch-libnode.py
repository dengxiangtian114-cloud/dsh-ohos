#!/usr/bin/env python3
"""给 oh_modules 里的 libnode.so 打 DF_1_GLOBAL 标记（幂等）。

为什么需要：
  OpenHarmony musl 的 dynlink 在重定位时只搜「is_global」的库 + 当前 dlopen 的
  head 依赖闭包。is_global 只对主程序/preload/DT_FLAGS_1 带 DF_1_GLOBAL 的库
  设置；运行时 dlopen(RTLD_GLOBAL) 只是把库挂进 syms_next（dlsym 可见），不会
  让后续 dlopen 的 addon 在重定位时搜到它的符号。
  libnode.so 由 node-bridge 运行时 dlopen(RTLD_GLOBAL)，而 @ohos-ports 的
  sharp native 库（libsharp_ohos.so，放在 HAP libs）在稍后 dlopen 时重定位
  napi_* 符号，需要 libnode 的导出可见 —— 给 libnode.so 的 DT_FLAGS_1 加上
  DF_1_GLOBAL(0x2) 后，它被视作全局库，addon 重定位即可解析 napi_fatal_error
  等符号。

何时运行：
  ohpm install 覆盖 oh_modules 之后重新跑一次，再构建 HAP：
      python3 scripts/patch-libnode.py
"""
import glob
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATTERN = os.path.join(
    ROOT, "oh_modules/.ohpm/@fellow99+node-runtime@*/oh_modules/@fellow99/node-runtime/libs/arm64-v8a/libnode.so"
)
DT_FLAGS_1 = 0x6FFFFFFB
DF_1_GLOBAL = 0x2


def patch(path: str) -> bool:
    data = bytearray(open(path, "rb").read())
    if data[:4] != b"\x7fELF" or data[4] != 2:
        raise SystemExit("not an ELF64 file: " + path)
    e_phoff = struct.unpack_from("<Q", data, 0x20)[0]
    e_phentsize = struct.unpack_from("<H", data, 0x36)[0]
    e_phnum = struct.unpack_from("<H", data, 0x38)[0]
    dyn = None
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        if struct.unpack_from("<I", data, off)[0] == 2:  # PT_DYNAMIC
            p_offset, _vaddr, _paddr, p_filesz = struct.unpack_from("<QQQQ", data, off + 8)
            dyn = (p_offset, p_filesz)
            break
    if dyn is None:
        raise SystemExit("no PT_DYNAMIC in " + path)
    o, sz = dyn
    for j in range(0, sz, 16):
        tag, val = struct.unpack_from("<QQ", data, o + j)
        if tag == DT_FLAGS_1:
            if val & DF_1_GLOBAL:
                print("already has DF_1_GLOBAL:", path)
                return False
            struct.pack_into("<Q", data, o + j + 8, val | DF_1_GLOBAL)
            open(path, "wb").write(data)
            print("patched DF_1_GLOBAL (FLAGS_1 %#x -> %#x): %s" % (val, val | DF_1_GLOBAL, path))
            return True
    raise SystemExit("no DT_FLAGS_1 entry in " + path)


def main() -> int:
    hits = glob.glob(PATTERN)
    if not hits:
        print("libnode.so not found under", PATTERN, file=sys.stderr)
        return 1
    changed = False
    for p in hits:
        changed = patch(p) or changed
    return 0


if __name__ == "__main__":
    sys.exit(main())
