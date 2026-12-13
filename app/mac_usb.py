"""macOS USB access helpers for the M4 camera tool.

On Windows the tool swaps the camera's kernel driver to WinUSB before using
libusb. On macOS libusb can claim the interface directly, but the kernel's
mass-storage / MTP driver must first be detached. This module centralizes that
platform-specific step without modifying the reviewed protocol code.
"""
import hashlib
import os
import sys
import time

SONY_VID = 0x054C
NORMAL_PID = 0x0DA5   # 3493 - normal / mass-storage identity
SERVICE_PID = 0x0336  # 822  - service identity after authentication


def backend_module():
    """Load protocol/auth.py through the same path usb_session expects."""
    from pathlib import Path
    import importlib.util
    root = Path(__file__).resolve().parents[1]
    path = root / 'app/protocol/auth.py'
    spec = importlib.util.spec_from_file_location('m4_auth', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _backend():
    import libusb_package
    return libusb_package.get_libusb1_backend()


def list_devices(pid=NORMAL_PID):
    import usb.core
    backend = _backend()
    return list(usb.core.find(find_all=True, idVendor=SONY_VID, idProduct=pid, backend=backend))


def detach_kernel(dev):
    """Detach any kernel driver claiming interface 0 (best effort on macOS)."""
    if sys.platform != 'darwin':
        return
    try:
        if dev.is_kernel_driver_active(0):
            dev.detach_kernel_driver(0)
    except Exception:
        # libusb on macOS may report "not supported"; claiming still often works.
        pass


def read_identity(timeout=12, sleep=0.4, clock=time.monotonic):
    """Read normal-mode model + serial hash. Returns (identity, serial)."""
    import usb.core
    import usb.util
    deadline = clock() + timeout
    last = None
    while True:
        try:
            devs = list_devices(NORMAL_PID)
            service = list_devices(SERVICE_PID)
            if service:
                raise RuntimeError('相机处于服务连接模式，请先拔插 USB 使其回到普通模式。')
            if len(devs) != 1:
                raise RuntimeError('请只连接一台处于普通 USB 模式的 ILCE-7M4。')
            dev = devs[0]
            detach_kernel(dev)
            langids = usb.util.get_langids(dev)
            if not langids:
                raise RuntimeError('相机 USB 语言描述符尚未就绪。')
            product = usb.util.get_string(dev, dev.iProduct, langid=langids[0])
            serial = usb.util.get_string(dev, dev.iSerialNumber, langid=langids[0])
            if not product or not serial:
                raise RuntimeError('相机型号或序列号尚不可读。')
            if product != 'ILCE-7M4':
                raise RuntimeError('连接的不是 ILCE-7M4。')
            identity = dict(model=product,
                            normal_usb_serial_sha256=hashlib.sha256(serial.encode('utf-8')).hexdigest())
            usb.util.dispose_resources(dev)
            return identity, serial
        except Exception as error:
            last = error
            if clock() >= deadline:
                raise RuntimeError('等待相机普通 USB 身份超时：' + str(error)) from error
            time.sleep(sleep)


def connection_state():
    """Passive enumeration, mirrors WindowsHost.probe() shape."""
    try:
        normal = len(list_devices(NORMAL_PID))
        service = len(list_devices(SERVICE_PID))
    except Exception as error:
        return dict(normal_count=0, service_count=0, scope='macos_libusb_passive',
                    device_operations=0, error=str(error))
    return dict(normal_count=normal, service_count=service,
                scope='macos_libusb_passive', device_operations=0)
