"""Platform facade for the reviewed Provider interface.

On macOS the WinUSB driver-swap layer is unnecessary: libusb accesses the camera
directly. This module exposes the Mac provider under the exact names the reviewed
workflow modules import, so no workflow logic needs to change.

The original Windows implementation is preserved as user_provider_windows.py.
"""
import sys
from pathlib import Path

# Ensure the app root is importable when loaded by path from various modules.
APP = Path(__file__).resolve().parents[1]
if str(APP) not in sys.path:
    sys.path.insert(0, str(APP))

import mac_provider as _impl

Provider = _impl.Provider
binding_path = _impl.binding_path
enroll = _impl.enroll
rebind = _impl.rebind
CommunicationNotReady = _impl.CommunicationNotReady

__all__ = ['Provider', 'binding_path', 'enroll', 'rebind', 'CommunicationNotReady']
