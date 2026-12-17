"""macOS provider for the M4 camera tool.

Mirrors the interface of the Windows ``user_provider.Provider`` but removes the
entire WinUSB driver-swap layer: on macOS libusb accesses the camera directly.

Implemented interface (see workflow/user_provider.py and receiver_stock/orchestrator.py):
    check(), binding_path(), load_legacy(), same_body(), storage_accessible()
    preflight(folder), bind(folder), session(folder) [contextmanager],
    hold_session(session), normal_ready(folder), wait_for_normal(folder, timeout=),
    restore(folder, confirmation=False), enroll(), rebind()
"""
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path
import hashlib
import json
import os
import shutil
import sys
import time

from data_paths import data_root
from diagnostics import OperationFailure

CASE = Path(__file__).resolve().parents[0] / 'workflow'
ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / 'app'
ENROLLMENT = data_root(ROOT) / 'workflow' / 'enrollment.mac.json'


def _sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def _require(value, message):
    if not value:
        raise ValueError(message)


def _atomic(path, value):
    from state_io import atomic_json
    atomic_json(path, value)


def _utc():
    return datetime.now(timezone.utc).isoformat()


def binding_path():
    return ENROLLMENT


class CommunicationNotReady(RuntimeError):
    pass


class Provider:
    """macOS equivalent of the reviewed Windows Provider, minus driver swaps."""

    @staticmethod
    def storage_accessible(state):
        # macOS mounts the camera mass storage automatically; nothing to check.
        return bool(state.get('normal_count', 0) == 1)

    def __init__(self):
        self.binding = None
        self.legacy = None

    # ---- environment / enrollment -------------------------------------
    def check(self):
        from product_integrity import verify_release
        self.manifest = verify_release()
        _require(ENROLLMENT.exists(),
                 '首次使用：请先将相机以 USB 海量存储模式连接，然后运行初始化。')
        self.binding = json.loads(ENROLLMENT.read_text(encoding='utf-8'))
        _require(self.binding.get('schema') == 'm4-user-enrollment/1' and
                 self.binding.get('model') == 'ILCE-7M4' and
                 self.binding.get('platform') == 'macos',
                 '机身配置格式不匹配或不是 Mac 初始化记录。')
        _require(isinstance(self.binding.get('identity'), dict) and
                 self.binding['identity'].get('model') == 'ILCE-7M4' and
                 len(self.binding['identity'].get('normal_usb_serial_sha256', '')) == 64,
                 'USB 机身绑定不完整。')
        free = shutil.disk_usage(BASE).free
        _require(free >= 2 * 1024 ** 3, '请至少保留 2 GiB 可用磁盘空间。')
        return dict(passed=True, hardware_operations=0, model='ILCE-7M4',
                    scope='enrolled_user_body', platform='macos')

    def load_legacy(self):
        import importlib.util
        path = BASE / 'reader/current_reader.py'
        spec = importlib.util.spec_from_file_location('m4_current_reader', path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        self.legacy = module
        return module

    # ---- device identity ----------------------------------------------
    def same_body(self, state):
        _require(state.get('normal_count') == 1 and len(state.get('normal', [])) == 1
                 and state.get('service_count', 0) == 0,
                 '请只连接这一台已绑定的 M4，并切至 USB 海量存储模式。')
        return state['normal'][0]

    def connection_state(self, folder=None):
        import mac_usb
        state = mac_usb.connection_state()
        if state['normal_count'] == 1:
            identity, serial = mac_usb.read_identity()
            digest = hashlib.sha256(serial.upper().encode()).hexdigest()
            state['normal'] = [dict(model=identity['model'], instance=serial,
                                    status='OK', service='USBSTOR', inf='usbstor.inf',
                                    camera_instance_sha256=digest, identity=identity)]
        else:
            state['normal'] = []
        return state

    def snapshot(self, folder, *, connection_only=False, wait_seconds=None):
        state = self.connection_state(folder)
        return None, state

    # ---- workflow steps -------------------------------------------------
    def preflight(self, folder):
        # After a service session the camera re-enumerates before returning to
        # normal USB identity. The Windows provider waits up to 30s here and
        # raises CommunicationNotReady so install_controller can stop cleanly
        # and offer "replug USB, then continue menu" instead of failing the run.
        if not self.wait_for_normal(folder, timeout=30):
            raise CommunicationNotReady('相机通信身份尚未恢复，请保持开机，重新插拔 USB 后重试。')
        state = self.connection_state(folder)
        if state.get('normal_count') != 1 or state.get('service_count') != 0:
            raise CommunicationNotReady('相机通信身份尚未就绪，请保持开机，重新插拔 USB 后重试。')
        row = self.same_body(state)
        expected = self.binding.get('camera_instance_sha256')
        if expected:
            _require(row['camera_instance_sha256'].lower() == expected.lower(),
                     '连接的不是已绑定机身。')
        _require(row.get('identity') == self.binding['identity'],
                 '当前 USB 机身与已绑定相机不一致。')
        _atomic(folder / 'driver_readiness.json', dict(
            schema='m4-driver-readiness/1', reused=True, platform='macos',
            storage_volume_required=False, driver_swap_required=False,
            camera_instance_sha256=row['camera_instance_sha256']))

    def bind(self, folder):
        # macOS needs no driver binding; reverify the device is in normal mode.
        self.preflight(folder)

    @contextmanager
    def session(self, folder):
        import importlib.util
        out = folder / 'execution'
        out.mkdir(exist_ok=True)
        path = BASE / 'protocol/identity.py'
        spec = importlib.util.spec_from_file_location('oneclick_bound_session', path)
        helper = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(helper)
        backend = helper.backend(out)
        with backend.ResearchSession(out / 'session', expected=self.binding['identity']) as session:
            _atomic(out / 'identity.private.json', session.identity)
            _atomic(out / 'libraries.json', helper.libraries(session, out))
            yield session

    def hold_session(self, session):
        try:
            session.wire.healthy = False
        except Exception:
            pass

    def normal_ready(self, folder):
        try:
            state = self.connection_state(folder)
            return state.get('normal_count') == 1 and state.get('service_count') == 0
        except Exception:
            return False

    def wait_for_normal(self, folder, *, timeout=45, clock=time.monotonic, sleep=time.sleep):
        deadline = clock() + timeout
        while True:
            if self.normal_ready(folder):
                return True
            if clock() >= deadline:
                return False
            sleep(min(2, max(0, deadline - clock())))

    def restore(self, folder, confirmation=False):
        # macOS has no driver to restore. The camera returns to normal USB on its
        # own after any service session ends; only verify that state.
        if self.wait_for_normal(folder, timeout=30):
            return 'VERIFIED'
        return 'NORMAL_CONNECTION_PENDING'

    def tasks_clear(self, snapshot):
        # No Windows scheduled driver tasks exist on macOS.
        return None

    def service_package_staged(self):
        return True


def enroll():
    """First-run binding: read the camera's normal USB identity and bind to it."""
    from product_integrity import verify_release
    verify_release()
    _require(not ENROLLMENT.exists(),
             '此 Mac 已完成初始化。如需重新绑定，请使用“绑定新机身”入口。')
    import mac_usb
    state = mac_usb.connection_state()
    _require(state.get('normal_count') == 1 and state.get('service_count') == 0,
             '未检测到唯一的普通 USB 模式 M4。请将相机开机、设为 USB 海量存储模式并重新连接。')
    identity, serial = mac_usb.read_identity()
    digest = hashlib.sha256(serial.upper().encode()).hexdigest()
    binding = dict(schema='m4-user-enrollment/1', model='ILCE-7M4', platform='macos',
                   identity=identity, camera_instance_sha256=digest,
                   created_utc=_utc(), firmware_operations=0)
    _atomic(ENROLLMENT, binding)
    Provider().check()
    return dict(passed=True, scope='macos_current_user_and_one_body', firmware_operations=0)


def rebind():
    """Explicitly bind the tool to the currently connected ILCE-7M4 body.

    The old binding is archived before replacement; no firmware operation is
    performed and the same model / single-device checks still apply.
    """
    from product_integrity import verify_release
    verify_release()
    import mac_usb
    state = mac_usb.connection_state()
    _require(state.get('normal_count') == 1 and state.get('service_count') == 0,
             '未检测到唯一的普通 USB 模式 M4。请只连接一台已开机的 ILCE-7M4，设为 USB 海量存储模式后重新连接。')
    identity, serial = mac_usb.read_identity()
    digest = hashlib.sha256(serial.upper().encode()).hexdigest().lower()
    previous, archive = None, None
    if ENROLLMENT.exists():
        old = json.loads(ENROLLMENT.read_text(encoding='utf-8'))
        _require(old.get('schema') == 'm4-user-enrollment/1' and
                 old.get('model') == 'ILCE-7M4' and old.get('platform') == 'macos' and
                 isinstance(old.get('identity'), dict) and
                 old['identity'].get('model') == 'ILCE-7M4' and
                 len(old['identity'].get('normal_usb_serial_sha256', '')) == 64,
                 '现有绑定记录格式异常，请先查看运行记录，不要自动覆盖。')
        previous = str(old.get('camera_instance_sha256', '')).lower()
        _require(len(previous) == 64 and all(c in '0123456789abcdef' for c in previous),
                 '现有绑定记录的机身摘要无效，请先查看运行记录，不要自动覆盖。')
        if previous == digest:
            Provider().check()
            return dict(passed=True, unchanged=True, model='ILCE-7M4', platform='macos',
                        camera_instance_sha256=digest, firmware_operations=0)
        import uuid
        stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ') + '-' + uuid.uuid4().hex[:8]
        archive = ENROLLMENT.parent / ('enrollment.mac.' + previous[:12] + '.' + stamp + '.archive.json')
        _require(not archive.exists(), '归档文件已存在，请保留原记录后重试。')
        _atomic(archive, dict(old, archived_utc=_utc(), reason='rebind_to_current_body'))
        _require(archive.exists(), '原绑定记录归档失败，未更换绑定。')
    binding = dict(schema='m4-user-enrollment/1', model='ILCE-7M4', platform='macos',
                   identity=identity, camera_instance_sha256=digest,
                   created_utc=_utc(), firmware_operations=0, rebound_from=previous)
    _atomic(ENROLLMENT, binding)
    Provider().check()
    return dict(passed=True, unchanged=False, model='ILCE-7M4', platform='macos',
                camera_instance_sha256=digest, previous_camera_instance_sha256=previous,
                archive=str(archive) if archive else None, firmware_operations=0)
