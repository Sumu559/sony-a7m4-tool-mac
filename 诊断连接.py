#!/usr/bin/env python3
"""M4 相机工具 macOS 只读连接诊断。

只做被动 USB 枚举 + 读取型号/序列号描述符；不做认证、不建立服务会话、
不读写 p1、不写入任何固件。可安全地在接上相机后反复运行。

用法（在工具目录）:
    .venv/bin/python -B -u 诊断连接.py
"""
import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
# 第三方库全部走 venv（pyusb + macOS libusb dylib），不用 vendor 里的 Windows 版
sys.path[:] = [p for p in sys.path if 'vendor/python' not in p and 'vendor/usb' not in p]


def main():
    print('=' * 56)
    print('M4 相机工具 · macOS 只读连接诊断')
    print('=' * 56)

    # 1. 软件自检
    try:
        sys.path.insert(0, str(ROOT / 'app'))
        from product_integrity import verify_release
        manifest = verify_release()
        print(f'[1/3] 软件完整性: 通过（{len(manifest["files"])} 个文件）')
    except Exception as error:
        print(f'[1/3] 软件完整性: 失败 — {error}')
        print('      若刚改过文件，请在工具目录运行: .venv/bin/python resign.py')
        return

    # 2. libusb 后端
    try:
        import libusb_package
        backend = libusb_package.get_libusb1_backend()
        print(f'[2/3] USB 后端: {"可用" if backend is not None else "不可用"} '
              f'({Path(libusb_package.__file__).parent.name})')
        if backend is None:
            return
    except Exception as error:
        print(f'[2/3] USB 后端: 加载失败 — {error}')
        return

    # 3. 枚举相机
    print('[3/3] 相机枚举:')
    try:
        import usb.core
        import usb.util
        SONY_VID = 0x054C
        found = list(usb.core.find(find_all=True, idVendor=SONY_VID, backend=backend))
        if not found:
            print('      未发现任何索尼 USB 设备。')
            print('      请确认: 相机开机 / 数据线可传输数据 / USB 模式为「海量存储」。')
            return
        normal, service, other = [], [], []
        for dev in found:
            pid = dev.idProduct
            try:
                product = usb.util.get_string(dev, dev.iProduct) or '?'
                serial = usb.util.get_string(dev, dev.iSerialNumber) or '?'
            except Exception:
                product, serial = '(描述符暂不可读)', '?'
            entry = f'      - PID=0x{pid:04X} 型号={product} 序列号SHA256={hashlib.sha256(serial.encode()).hexdigest()[:16]}…'
            if pid == 0x0DA5:
                normal.append(entry)
            elif pid == 0x0336:
                service.append(entry)
            else:
                other.append(entry)
        print(f'      普通模式(PID 0x0DA5): {len(normal)} 台')
        for e in normal:
            print(e)
        print(f'      服务模式(PID 0x0336): {len(service)} 台')
        for e in service:
            print(e)
        if other:
            print(f'      其他索尼设备: {len(other)} 台')
            for e in other:
                print(e)

        print()
        if len(normal) == 1 and not service:
            print('✅ 连接正常：检测到唯一一台普通模式 M4，可以进入下一步（备份读取）。')
        elif service:
            print('⚠️ 相机处于服务连接模式。请拔插 USB 使其回到普通（海量存储）模式。')
        else:
            print('⚠️ 相机数量或模式不符合要求，请按上面提示调整后重试。')
    except Exception as error:
        print(f'      枚举失败 — {type(error).__name__}: {error}')
        print('      常见原因: macOS 未授权终端访问 USB / libusb 无法接管内核驱动。')

    print()
    print('说明: 本诊断只读，不会修改相机。真正的功能测试请在确认此项通过后，')
    print('      用桌面「启动.command」打开工具，按界面提示操作。')


if __name__ == '__main__':
    main()
