"""Windows client for ieum — unified macOS-style UI with bidirectional Wi-Fi casting."""

from __future__ import annotations

import collections
import concurrent.futures
import ctypes
import ipaddress
import socket
import sys
import threading
import time
import webbrowser
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Dict, Optional

import av
import numpy as np
from PySide6.QtCore import QEasingCurve, Qt, QObject, QPropertyAnimation, QRectF, QTimer, Signal
from PySide6.QtGui import QAction, QColor, QCursor, QIcon, QImage, QKeySequence, QPainter, QPixmap
from PySide6.QtWidgets import (
    QApplication,
    QCheckBox,
    QComboBox,
    QDialog,
    QFrame,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QListWidget,
    QListWidgetItem,
    QMainWindow,
    QMessageBox,
    QPushButton,
    QSlider,
    QSizePolicy,
    QStackedWidget,
    QVBoxLayout,
    QWidget,
)

from ieum_protocol import (
    AUDIO_CHANNELS,
    AUDIO_SAMPLE_RATE,
    DEFAULT_PORT,
    SERVICE_TYPE,
    HelloPayload,
    PacketStreamParser,
    PacketType,
    avcc_to_annexb,
    decode_parameter_sets,
    encode_packet,
    parameter_sets_to_annexb,
)
from ieum_sender import SENDER_PRESETS, IeumSenderServer, get_local_ipv4, list_monitors

APP_VERSION = "1.8.1"
BLOG_URL = "https://blog.naver.com/josephk1010"
GITHUB_URL = "https://github.com/creatorjosephkr/usb-monitor-ieum"
PAYPAL_URL = "https://www.paypal.com/paypalme/tech1010?locale.x=ko_KR&country.x=KR"

APP_STYLESHEET = """
QMainWindow, QWidget#root, QWidget#page {
    background-color: #0f0f0f;
    color: #f4f4f5;
    font-family: "Segoe UI", "Malgun Gothic", sans-serif;
}
QMenuBar {
    background-color: #161618;
    color: #e4e4e7;
    border-bottom: 1px solid #27272a;
    padding: 2px 4px;
}
QMenuBar::item:selected {
    background-color: #2c2c30;
    border-radius: 4px;
}
QMenu {
    background-color: #1c1c1e;
    color: #f4f4f5;
    border: 1px solid #323236;
    border-radius: 6px;
    padding: 4px;
}
QMenu::item {
    padding: 6px 20px;
    border-radius: 4px;
}
QMenu::item:selected {
    background-color: #0a84ff;
    color: #ffffff;
}
QFrame#card {
    background-color: #19191c;
    border: 1px solid #2e2e33;
    border-radius: 14px;
}
QFrame#toolbar {
    background-color: #161618;
    border-bottom: 1px solid #27272a;
}
QFrame#peerPanel {
    background-color: #141417;
    border: 1px solid #27272a;
    border-radius: 10px;
}
QLineEdit, QComboBox {
    background-color: #222226;
    border: 1px solid #36363c;
    border-radius: 6px;
    padding: 5px 8px;
    color: #f4f4f5;
}
QLineEdit:focus, QComboBox:focus {
    border: 1px solid #0a84ff;
}
QListWidget {
    background-color: transparent;
    border: none;
    outline: none;
}
QListWidget::item {
    border-radius: 8px;
    padding: 2px;
}
QListWidget::item:hover {
    background-color: #222226;
}
QPushButton {
    background-color: #2c2c30;
    border: 1px solid #3a3a40;
    border-radius: 7px;
    padding: 6px 12px;
    color: #f4f4f5;
    font-size: 12px;
}
QPushButton:hover {
    background-color: #3a3a40;
}
QPushButton:disabled {
    color: #71717a;
    background-color: #1f1f22;
    border-color: #27272a;
}
QPushButton#primaryBlue {
    background-color: #0a84ff;
    border: none;
    color: #ffffff;
    font-weight: bold;
}
QPushButton#primaryBlue:hover {
    background-color: #0070e0;
}
QPushButton#primaryTeal {
    background-color: #32ade6;
    border: none;
    color: #0b0b0d;
    font-weight: bold;
}
QPushButton#primaryTeal:hover {
    background-color: #239ad1;
}
QPushButton#danger {
    background-color: #ff453a;
    border: none;
    color: #ffffff;
    font-weight: bold;
}
QPushButton#danger:hover {
    background-color: #e0372d;
}
QCheckBox {
    color: #d4d4d8;
    spacing: 6px;
}
QLabel#muted {
    color: #a0a0a8;
    font-size: 12px;
}
QSlider::groove:horizontal {
    height: 4px;
    background: #3a3a40;
    border-radius: 2px;
}
QSlider::handle:horizontal {
    background: #f4f4f5;
    width: 12px;
    height: 12px;
    margin: -4px 0;
    border-radius: 6px;
}
"""


def resource_path(filename: str) -> Path:
    base = Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parent))
    return base / filename


def load_app_icon() -> QIcon:
    for name in ("icon.ico", "icon.png"):
        path = resource_path(name)
        if path.exists():
            icon = QIcon(str(path))
            if not icon.isNull():
                return icon
    return QIcon()


@dataclass(frozen=True)
class PeerEntry:
    service_name: str
    display_name: str
    host: str
    port: int
    resolution: str = ""
    fps: str = ""

    @property
    def title(self) -> str:
        return self.display_name

    @property
    def subtitle(self) -> str:
        details = [p for p in (self.resolution, f"{self.fps}fps" if self.fps else "") if p]
        meta = " ".join(details)
        if meta:
            return f"{meta} · {self.host}:{self.port}"
        return f"{self.host}:{self.port}"


class AudioPlayer:
    """Thread-safe 48kHz stereo Int16 PCM player backed by sounddevice."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._buffer: collections.deque[bytes] = collections.deque(maxlen=12)
        self._pending = bytearray()
        self._stream = None
        self._volume = 0.7
        self._muted = False

    def set_volume(self, value: float) -> None:
        self._volume = max(0.0, min(1.0, value))

    def set_muted(self, muted: bool) -> None:
        self._muted = muted

    def start(self, sample_rate: int = AUDIO_SAMPLE_RATE, channels: int = AUDIO_CHANNELS) -> None:
        self.stop()
        if sd is None:
            return
        try:
            self._stream = sd.RawOutputStream(
                samplerate=sample_rate,
                channels=channels,
                dtype="int16",
                blocksize=0,
                latency="low",
                callback=self._callback,
            )
            self._stream.start()
        except Exception:
            self._stream = None

    def stop(self) -> None:
        stream = self._stream
        self._stream = None
        if stream is not None:
            try:
                stream.stop()
                stream.close()
            except Exception:
                pass
        with self._lock:
            self._buffer.clear()
            self._pending.clear()

    def enqueue(self, pcm_data: bytes) -> None:
        if not pcm_data or self._stream is None:
            return
        with self._lock:
            self._buffer.append(pcm_data)

    def _callback(self, outdata, frames: int, time_info, status) -> None:
        needed = frames * AUDIO_CHANNELS * 2
        with self._lock:
            while len(self._pending) < needed and self._buffer:
                self._pending.extend(self._buffer.popleft())
            if len(self._pending) >= needed:
                chunk = bytes(self._pending[:needed])
                del self._pending[:needed]
            else:
                chunk = bytes(self._pending) + b"\x00" * (needed - len(self._pending))
                self._pending.clear()

        if self._muted or self._volume <= 0.001:
            outdata[:] = b"\x00" * needed
            return

        if abs(self._volume - 1.0) < 0.001:
            outdata[:] = chunk
            return

        samples = np.frombuffer(chunk, dtype=np.int16).astype(np.float32) * self._volume
        np.clip(samples, -32768, 32767, out=samples)
        outdata[:] = samples.astype(np.int16).tobytes()


try:
    from PySide6.QtOpenGLWidgets import QOpenGLWidget
    _VIDEO_BASE = QOpenGLWidget
except Exception:  # pragma: no cover
    _VIDEO_BASE = QWidget

try:
    import sounddevice as sd
except Exception:  # pragma: no cover
    sd = None

try:
    from zeroconf import ServiceBrowser, ServiceInfo, ServiceListener, Zeroconf
except Exception:  # pragma: no cover
    ServiceBrowser = None
    ServiceInfo = None
    ServiceListener = object
    Zeroconf = None


class ReceiverSignals(QObject):
    status_changed = Signal(str)
    metadata_received = Signal(object)
    frame_ready = Signal(QImage)
    stats_updated = Signal(str)
    disconnected = Signal(str)
    peers_updated = Signal(list)
    sender_state_changed = Signal(bool, str)
    sender_clients_changed = Signal(int)
    lan_search_finished = Signal(int)


class BonjourScanner:
    def __init__(self, signals: ReceiverSignals) -> None:
        self._signals = signals
        self._zeroconf = None
        self._browser = None
        self._peers: Dict[str, PeerEntry] = {}
        self._lock = threading.Lock()

    @property
    def available(self) -> bool:
        return Zeroconf is not None and ServiceBrowser is not None

    def start(self) -> None:
        if not self.available:
            return
        self.stop()
        try:
            self._zeroconf = Zeroconf()
            listener = _Listener(self)
            self._browser = ServiceBrowser(self._zeroconf, SERVICE_TYPE, listener)
        except Exception:
            self.stop()

    def stop(self) -> None:
        if self._browser is not None:
            try:
                self._browser.cancel()
            except Exception:
                pass
            self._browser = None
        if self._zeroconf is not None:
            try:
                self._zeroconf.close()
            except Exception:
                pass
            self._zeroconf = None
        with self._lock:
            self._peers.clear()

    def restart(self) -> None:
        self.stop()
        self.start()

    def scan_lan_async(self, port: int = DEFAULT_PORT) -> None:
        """Probe the local /24 subnet for IEUM TCP listeners as a fallback to Bonjour."""
        def _worker() -> None:
            local_ip = get_local_ipv4()
            if local_ip:
                try:
                    network = ipaddress.IPv4Network(f"{local_ip}/24", strict=False)
                    candidates = [str(ip) for ip in network.hosts() if str(ip) != local_ip]

                    def _probe(ip: str) -> Optional[str]:
                        try:
                            with socket.create_connection((ip, port), timeout=0.35):
                                return ip
                        except Exception:
                            return None

                    with concurrent.futures.ThreadPoolExecutor(max_workers=64) as pool:
                        for ip in pool.map(_probe, candidates):
                            if not ip:
                                continue
                            key = f"lan:{ip}:{port}"
                            entry = PeerEntry(
                                service_name=key,
                                display_name=f"IEUM 기기 ({ip})",
                                host=ip,
                                port=port,
                            )
                            with self._lock:
                                if not any(p.host == ip and p.port == port for p in self._peers.values()):
                                    self._peers[key] = entry
                                    snapshot = list(self._peers.values())
                                    self._signals.peers_updated.emit(snapshot)
                except Exception:
                    pass
            with self._lock:
                total = len(self._peers)
            self._signals.lan_search_finished.emit(total)

        threading.Thread(target=_worker, daemon=True).start()

    def _add_or_update(self, name: str, info: Optional[ServiceInfo]) -> None:
        if info is None:
            return
        addresses = info.parsed_addresses()
        ipv4 = next((a for a in addresses if "." in a), None)
        host = ipv4 or (addresses[0] if addresses else "")
        if not host:
            return
        props = {}
        for k, v in (info.properties or {}).items():
            try:
                key = k.decode("utf-8", errors="ignore")
                val = v.decode("utf-8", errors="ignore") if isinstance(v, (bytes, bytearray)) else str(v)
                props[key] = val
            except Exception:
                continue

        display_name = props.get("host") or props.get("name") or name.replace(f".{SERVICE_TYPE}", "").strip(".")
        resolution = props.get("res", "")
        fps = props.get("fps", "")
        entry = PeerEntry(
            service_name=name,
            display_name=display_name,
            host=host,
            port=info.port or DEFAULT_PORT,
            resolution=resolution,
            fps=fps,
        )
        with self._lock:
            # Replace LAN placeholder with richer Bonjour info if same host:port
            for old_key in [k for k, p in self._peers.items() if p.host == host and p.port == entry.port and k != name]:
                del self._peers[old_key]
            self._peers[name] = entry
            snapshot = list(self._peers.values())
        self._signals.peers_updated.emit(snapshot)

    def _remove(self, name: str) -> None:
        with self._lock:
            self._peers.pop(name, None)
            snapshot = list(self._peers.values())
        self._signals.peers_updated.emit(snapshot)


class _Listener(ServiceListener):
    def __init__(self, scanner: BonjourScanner) -> None:
        self._scanner = scanner

    def add_service(self, zc: Zeroconf, type_: str, name: str) -> None:
        info = zc.get_service_info(type_, name, timeout=2000)
        self._scanner._add_or_update(name, info)

    def update_service(self, zc: Zeroconf, type_: str, name: str) -> None:
        info = zc.get_service_info(type_, name, timeout=2000)
        self._scanner._add_or_update(name, info)

    def remove_service(self, zc: Zeroconf, type_: str, name: str) -> None:
        self._scanner._remove(name)


class IeumReceiverWorker:
    def __init__(self, signals: ReceiverSignals, audio_player: AudioPlayer) -> None:
        self._signals = signals
        self._audio = audio_player
        self._stop_event = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self._sock: Optional[socket.socket] = None
        self._sock_lock = threading.Lock()
        self._last_kf_request = 0.0
        self._pending_lock = threading.Lock()
        self._pending_image: Optional[QImage] = None
        self._emit_scheduled = False

    def _publish_frame(self, image: QImage) -> None:
        """Keep only the newest frame so the UI thread never lags behind a queue."""
        with self._pending_lock:
            self._pending_image = image
            should_emit = not self._emit_scheduled
            self._emit_scheduled = True
        if should_emit:
            self._signals.frame_ready.emit(image)

    def consume_latest_frame(self, fallback: QImage) -> QImage:
        with self._pending_lock:
            img = self._pending_image
            self._pending_image = None
            self._emit_scheduled = False
        return img if img is not None else fallback

    @staticmethod
    def _create_h264_decoder(force_cpu: bool = False):
        """Try modern GPU hardware H.264 decoders first, falling back to low-delay CPU."""
        low_delay_flag = getattr(getattr(av.codec.context, "Flags", None), "LOW_DELAY", 0x00080000)
        candidates = ["h264"] if force_cpu else ["h264_cuvid", "h264_qsv", "h264_amf", "h264"]
        last_err: Optional[Exception] = None
        for name in candidates:
            try:
                ctx = av.CodecContext.create(name, "r")
                ctx.flags |= low_delay_flag
                if name == "h264":
                    ctx.thread_type = "AUTO"
                    ctx.options = {"flags2": "fast"}
                else:
                    ctx.thread_type = "SLICE"
                ctx.open()
                return ctx, name
            except Exception as exc:
                last_err = exc
                continue
        raise RuntimeError(f"H.264 디코더 초기화 실패: {last_err}")

    def connect(self, host: str, port: int) -> None:
        self.disconnect()
        self._stop_event = threading.Event()
        self._thread = threading.Thread(
            target=self._run,
            args=(host, port, self._stop_event),
            daemon=True,
        )
        self._thread.start()

    def disconnect(self) -> None:
        self._stop_event.set()
        with self._sock_lock:
            if self._sock is not None:
                try:
                    self._sock.shutdown(socket.SHUT_RDWR)
                except Exception:
                    pass
                try:
                    self._sock.close()
                except Exception:
                    pass
                self._sock = None
        if self._thread is not None and self._thread.is_alive():
            self._thread.join(timeout=1.5)
        self._thread = None
        self._audio.stop()

    def _send_packet(self, sock: socket.socket, data: bytes) -> None:
        try:
            with self._sock_lock:
                sock.sendall(data)
        except Exception:
            pass

    def _request_keyframe(self, sock: socket.socket) -> None:
        now = time.monotonic()
        if now - self._last_kf_request < 0.5:
            return
        self._last_kf_request = now
        self._send_packet(sock, encode_packet(PacketType.KEYFRAME_REQUEST))

    def _run(self, host: str, port: int, stop_event: threading.Event) -> None:
        self._signals.status_changed.emit(f"{host}:{port} 연결 중...")
        sock: Optional[socket.socket] = None
        decoder = None
        decoder_name = "h264"
        using_hw_decoder = False
        hw_decode_errors = 0
        parameter_sets_annexb = b""
        awaiting_keyframe = True
        frame_count = 0
        last_stats_time = time.monotonic()
        last_width = 0
        last_height = 0

        try:
            sock = socket.create_connection((host, port), timeout=5.0)
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            try:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 * 1024 * 1024)
            except Exception:
                pass
            sock.settimeout(1.0)
            with self._sock_lock:
                if stop_event.is_set():
                    sock.close()
                    return
                self._sock = sock

            self._signals.status_changed.emit(f"{host}:{port} 연결됨 · 영상 대기 중...")
            self._audio.start(AUDIO_SAMPLE_RATE, AUDIO_CHANNELS)
            self._request_keyframe(sock)

            parser = PacketStreamParser()

            while not stop_event.is_set():
                try:
                    chunk = sock.recv(262_144)
                except socket.timeout:
                    continue
                if not chunk:
                    raise ConnectionError("송신 Mac과 연결이 종료되었습니다.")

                packets, ok = parser.feed(chunk)
                if not ok:
                    raise ValueError("잘못된 IEUM 스트림 헤더입니다.")

                for header, payload in packets:
                    if header.packet_type == PacketType.HELLO:
                        hello = HelloPayload.from_json_bytes(payload)
                        if hello is not None:
                            self._signals.metadata_received.emit(hello)
                            if hello.audio_enabled:
                                self._audio.start(hello.audio_sample_rate, hello.audio_channels)
                            else:
                                self._audio.stop()

                    elif header.packet_type == PacketType.VIDEO_CONFIG:
                        decoded = decode_parameter_sets(payload)
                        if decoded is not None:
                            sps, pps = decoded
                            parameter_sets_annexb = parameter_sets_to_annexb(sps, pps)
                            decoder, decoder_name = self._create_h264_decoder(force_cpu=False)
                            using_hw_decoder = decoder_name != "h264"
                            hw_decode_errors = 0
                            awaiting_keyframe = True

                    elif header.packet_type == PacketType.VIDEO_FRAME:
                        if decoder is None or not parameter_sets_annexb:
                            self._request_keyframe(sock)
                            continue
                        if awaiting_keyframe:
                            if not header.is_keyframe:
                                continue
                            awaiting_keyframe = False

                        annexb = avcc_to_annexb(payload)
                        if not annexb:
                            continue
                        data = (parameter_sets_annexb + annexb) if header.is_keyframe else annexb

                        try:
                            packet = av.Packet(data)
                            frames = decoder.decode(packet)
                            hw_decode_errors = 0
                        except Exception:
                            if using_hw_decoder:
                                hw_decode_errors += 1
                                if hw_decode_errors >= 3:
                                    decoder, decoder_name = self._create_h264_decoder(force_cpu=True)
                                    using_hw_decoder = False
                            awaiting_keyframe = True
                            self._request_keyframe(sock)
                            continue

                        if frames:
                            # Only convert & publish the latest decoded frame in this batch
                            latest = frames[-1]
                            rgb = np.ascontiguousarray(latest.to_ndarray(format="rgb24"))
                            h, w, _ = rgb.shape
                            last_width, last_height = w, h
                            image = QImage(rgb.data, w, h, int(rgb.strides[0]), QImage.Format.Format_RGB888).copy()
                            self._publish_frame(image)
                            frame_count += len(frames)

                        now = time.monotonic()
                        elapsed = now - last_stats_time
                        if elapsed >= 1.0 and last_width > 0:
                            fps = frame_count / elapsed
                            mode_tag = "GPU" if using_hw_decoder else "CPU"
                            self._signals.stats_updated.emit(
                                f"{last_width}×{last_height} · {fps:.1f} fps · {decoder_name} ({mode_tag})"
                            )
                            frame_count = 0
                            last_stats_time = now

                    elif header.packet_type == PacketType.AUDIO_FRAME:
                        self._audio.enqueue(payload)

                    elif header.packet_type == PacketType.PING:
                        self._send_packet(sock, encode_packet(PacketType.PONG, timestamp_us=header.timestamp_us))

        except Exception as exc:
            if not stop_event.is_set():
                self._signals.disconnected.emit(str(exc))
        finally:
            self._audio.stop()
            with self._sock_lock:
                if self._sock is sock:
                    self._sock = None
            if sock is not None:
                try:
                    sock.close()
                except Exception:
                    pass


class VideoLabel(_VIDEO_BASE):
    """GPU-friendly video surface using QOpenGLWidget when available (with QWidget fallback)."""

    double_clicked = Signal()

    def __init__(self) -> None:
        super().__init__()
        self.setSizePolicy(QSizePolicy.Policy.Ignored, QSizePolicy.Policy.Ignored)
        self._current_image: Optional[QImage] = None
        self._placeholder = "상단의 [주변 기기 검색]을 눌러 Mac 송신 기기를 선택하거나 IP를 입력하세요."
        self._original_size_mode = False
        self._pan_offset_x = 0.0
        self._pan_offset_y = 0.0
        self._dragging = False
        self._drag_start_pos = None

    def set_original_size_mode(self, enabled: bool) -> None:
        self._original_size_mode = enabled
        self._pan_offset_x = 0.0
        self._pan_offset_y = 0.0
        self._dragging = False
        self.setCursor(Qt.CursorShape.OpenHandCursor if enabled else Qt.CursorShape.ArrowCursor)
        self.update()

    def update_frame(self, image: QImage) -> None:
        self._current_image = image
        self.update()

    def clear_frame(self, message: str = "연결 대기 중...") -> None:
        self._current_image = None
        self._placeholder = message
        self.update()

    def current_image(self) -> Optional[QImage]:
        return self._current_image

    def _clamp_pan(self, vw: float, vh: float, iw: float, ih: float) -> None:
        max_x = max(0.0, (iw - vw) / 2.0)
        max_y = max(0.0, (ih - vh) / 2.0)
        self._pan_offset_x = max(-max_x, min(max_x, self._pan_offset_x))
        self._pan_offset_y = max(-max_y, min(max_y, self._pan_offset_y))

    def mousePressEvent(self, event) -> None:
        if self._original_size_mode and event.button() == Qt.MouseButton.LeftButton:
            self._dragging = True
            self._drag_start_pos = event.position()
            self.setCursor(Qt.CursorShape.ClosedHandCursor)
            event.accept()
            return
        super().mousePressEvent(event)

    def mouseMoveEvent(self, event) -> None:
        if self._dragging and self._original_size_mode and self._drag_start_pos is not None:
            delta = event.position() - self._drag_start_pos
            self._drag_start_pos = event.position()
            self._pan_offset_x += delta.x()
            self._pan_offset_y += delta.y()
            if self._current_image is not None and not self._current_image.isNull():
                self._clamp_pan(
                    float(self.width()),
                    float(self.height()),
                    float(self._current_image.width()),
                    float(self._current_image.height()),
                )
            self.update()
            event.accept()
            return
        super().mouseMoveEvent(event)

    def mouseReleaseEvent(self, event) -> None:
        if self._dragging and event.button() == Qt.MouseButton.LeftButton:
            self._dragging = False
            self._drag_start_pos = None
            self.setCursor(
                Qt.CursorShape.OpenHandCursor if self._original_size_mode else Qt.CursorShape.ArrowCursor
            )
            event.accept()
            return
        super().mouseReleaseEvent(event)

    def mouseDoubleClickEvent(self, event) -> None:
        self.double_clicked.emit()
        super().mouseDoubleClickEvent(event)

    def paintEvent(self, event) -> None:
        painter = QPainter(self)
        painter.fillRect(self.rect(), QColor("#0a0a0c"))
        if self._current_image is None or self._current_image.isNull():
            painter.setPen(QColor("#8e8e93"))
            painter.drawText(self.rect(), Qt.AlignmentFlag.AlignCenter, self._placeholder)
            painter.end()
            return

        vw, vh = float(self.width()), float(self.height())
        iw, ih = float(self._current_image.width()), float(self._current_image.height())
        if vw <= 0 or vh <= 0 or iw <= 0 or ih <= 0:
            painter.end()
            return

        if self._original_size_mode:
            self._clamp_pan(vw, vh, iw, ih)
            dx = (vw - iw) / 2.0 + self._pan_offset_x
            dy = (vh - ih) / 2.0 + self._pan_offset_y
            painter.drawImage(QRectF(dx, dy, iw, ih), self._current_image)
        else:
            scale = min(vw / iw, vh / ih)
            dw, dh = iw * scale, ih * scale
            dx, dy = (vw - dw) / 2.0, (vh - dh) / 2.0
            painter.drawImage(QRectF(dx, dy, dw, dh), self._current_image)
        painter.end()


class PeerSearchDialog(QDialog):
    """Modal dialog for discovering and connecting to nearby Wi-Fi sender devices."""

    peer_selected = Signal(object)
    search_requested = Signal()

    def __init__(self, parent: QWidget | None = None) -> None:
        super().__init__(parent)
        self.setWindowTitle("주변 송신 기기 검색")
        self.setModal(True)
        self.resize(500, 380)
        self.setStyleSheet(
            """
            QDialog { background-color: #161618; color: #f4f4f5; }
            QLabel#status { color: #a0a0a8; font-size: 12px; }
            QListWidget {
                background-color: #111114;
                border: 1px solid #2e2e33;
                border-radius: 10px;
                padding: 4px;
            }
            QListWidget::item { border-radius: 8px; padding: 2px; }
            QListWidget::item:selected { background-color: #263b59; }
            QListWidget::item:hover { background-color: #222226; }
            """
        )

        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 16, 18, 16)
        layout.setSpacing(10)

        header = QHBoxLayout()
        title = QLabel("주변 송신 기기 검색")
        title.setStyleSheet("font-size: 15px; font-weight: bold; color: #ffffff;")
        header.addWidget(title, 1)

        self._search_btn = QPushButton("검색 시작")
        self._search_btn.setObjectName("primaryBlue")
        self._search_btn.clicked.connect(self._on_search_clicked)
        header.addWidget(self._search_btn)
        layout.addLayout(header)

        self._status_lbl = QLabel("같은 Wi-Fi의 Mac 송신 기기를 검색합니다. (Bonjour + LAN)")
        self._status_lbl.setObjectName("status")
        layout.addWidget(self._status_lbl)

        self._list = QListWidget()
        self._list.itemDoubleClicked.connect(self._connect_selected)
        layout.addWidget(self._list, 1)

        footer = QHBoxLayout()
        self._count_lbl = QLabel("발견된 기기: 0대")
        self._count_lbl.setObjectName("status")
        footer.addWidget(self._count_lbl, 1)

        self._connect_btn = QPushButton("선택한 기기 연결")
        self._connect_btn.setObjectName("primaryBlue")
        self._connect_btn.setEnabled(False)
        self._connect_btn.clicked.connect(self._connect_selected)
        footer.addWidget(self._connect_btn)

        close_btn = QPushButton("닫기")
        close_btn.clicked.connect(self.reject)
        footer.addWidget(close_btn)
        layout.addLayout(footer)

        self._list.currentItemChanged.connect(lambda cur, _prev: self._connect_btn.setEnabled(cur is not None))

    def _on_search_clicked(self) -> None:
        self._search_btn.setEnabled(False)
        self._search_btn.setText("검색 중...")
        self._status_lbl.setText("주변 기기 검색 중... (Bonjour + LAN)")
        self.search_requested.emit()

    def set_search_finished(self, total: int) -> None:
        self._search_btn.setEnabled(True)
        self._search_btn.setText("다시 검색")
        if total > 0:
            self._status_lbl.setText(f"검색 완료: {total}대 발견 · 기기를 선택해 [연결]을 누르세요.")
        else:
            self._status_lbl.setText("찾은 기기가 없습니다. Mac 송신 모드 실행 여부와 같은 Wi-Fi를 확인하세요.")

    def update_peers(self, peers: list[PeerEntry]) -> None:
        self._count_lbl.setText(f"발견된 기기: {len(peers)}대")
        self._list.clear()
        for peer in peers:
            item = QListWidgetItem(self._list)
            item.setData(Qt.ItemDataRole.UserRole, peer)

            row = QWidget()
            row_layout = QHBoxLayout(row)
            row_layout.setContentsMargins(10, 6, 10, 6)
            row_layout.setSpacing(10)

            text_col = QVBoxLayout()
            text_col.setSpacing(1)
            name_lbl = QLabel(peer.title)
            name_lbl.setStyleSheet("font-size: 13px; font-weight: bold; color: #f4f4f5;")
            sub_lbl = QLabel(peer.subtitle)
            sub_lbl.setStyleSheet("font-size: 11px; color: #a0a0a8;")
            text_col.addWidget(name_lbl)
            text_col.addWidget(sub_lbl)
            row_layout.addLayout(text_col, 1)

            btn = QPushButton("연결")
            btn.setObjectName("primaryBlue")
            btn.setFixedWidth(68)
            btn.clicked.connect(lambda _=False, p=peer: self._emit_and_close(p))
            row_layout.addWidget(btn)

            item.setSizeHint(row.sizeHint())
            self._list.addItem(item)
            self._list.setItemWidget(item, row)

        if peers and self._list.currentRow() < 0:
            self._list.setCurrentRow(0)
        self._connect_btn.setEnabled(bool(peers))

    def _connect_selected(self) -> None:
        item = self._list.currentItem()
        if item is None:
            return
        peer = item.data(Qt.ItemDataRole.UserRole)
        if isinstance(peer, PeerEntry):
            self._emit_and_close(peer)

    def _emit_and_close(self, peer: PeerEntry) -> None:
        self.peer_selected.emit(peer)
        self.accept()


class MainWindow(QMainWindow):
    def __init__(self) -> None:
        super().__init__()
        self.setWindowTitle("이음 (ieum)")
        icon = load_app_icon()
        if not icon.isNull():
            self.setWindowIcon(icon)
        self.resize(1280, 760)
        self.setStyleSheet(APP_STYLESHEET)

        self._signals = ReceiverSignals()
        self._audio = AudioPlayer()
        self._worker = IeumReceiverWorker(self._signals, self._audio)
        self._scanner = BonjourScanner(self._signals)
        self._sender = IeumSenderServer(
            on_state=lambda running, msg: self._signals.sender_state_changed.emit(running, msg),
            on_clients=lambda count: self._signals.sender_clients_changed.emit(count),
        )
        self._connected = False
        self._fill_mode = False
        self._cached_peers: list[PeerEntry] = []
        self._search_dialog: Optional[PeerSearchDialog] = None
        self._menu_bar_height = 38
        self._footer_height = 24
        self._top_bar_visible = True
        self._bottom_bar_visible = True
        self._top_hide_deadline = 0.0
        self._bottom_hide_deadline = 0.0

        self._build_menu()
        self._build_pages()
        self._setup_fullscreen_animations()
        self._wire_signals()
        self._scanner.start()
        self._switch_page(0)

    # --- Menu Bar (mirrors macOS main menu) ---
    def _build_menu(self) -> None:
        menubar = self.menuBar()

        app_menu = menubar.addMenu("이음")
        app_menu.addAction("이음 소개", self._show_about)
        app_menu.addSeparator()
        app_menu.addAction("개발자 블로그", lambda: webbrowser.open(BLOG_URL))
        app_menu.addAction("개발자 GitHub 저장소", lambda: webbrowser.open(GITHUB_URL))
        app_menu.addAction("개발자 후원하기", lambda: webbrowser.open(PAYPAL_URL))
        app_menu.addSeparator()
        quit_action = app_menu.addAction("이음(ieum) 종료", self.close)
        quit_action.setShortcut(QKeySequence("Ctrl+Q"))

        view_menu = menubar.addMenu("보기")
        fs_action = view_menu.addAction("전체 화면 전환", self._toggle_fullscreen)
        fs_action.setShortcut(QKeySequence("F11"))
        mode_action = view_menu.addAction("모드 선택 화면", lambda: self._switch_page(0))
        mode_action.setShortcut(QKeySequence("Ctrl+Shift+M"))

        ctrl_menu = menubar.addMenu("제어")
        ctrl_menu.addAction("연결 대상 검색", self._open_search_from_menu)
        ctrl_menu.addAction("수신/송신모드 전환", self._toggle_receiver_sender)
        ctrl_menu.addSeparator()
        shot_action = ctrl_menu.addAction("화면 캡처", self._save_screenshot)
        shot_action.setShortcut(QKeySequence("Ctrl+S"))

        esc_action = QAction(self)
        esc_action.setShortcut(QKeySequence("Escape"))
        esc_action.triggered.connect(lambda: self.showNormal() if self.isFullScreen() else None)
        self.addAction(esc_action)

        # Receiver controls placed in the empty right side of the menu bar
        self._receiver_corner = QWidget()
        bar = QHBoxLayout(self._receiver_corner)
        bar.setContentsMargins(6, 2, 6, 2)
        bar.setSpacing(6)

        mode_btn = QPushButton("모드 선택")
        mode_btn.clicked.connect(lambda: self._switch_page(0))
        bar.addWidget(mode_btn)

        self._search_btn = QPushButton("주변 기기 검색")
        self._search_btn.setObjectName("primaryBlue")
        self._search_btn.clicked.connect(self._open_peer_search_modal)
        bar.addWidget(self._search_btn)

        self._host_input = QLineEdit()
        self._host_input.setPlaceholderText(f"Mac IP (예: 192.168.0.10:{DEFAULT_PORT})")
        self._host_input.setFixedWidth(210)
        self._host_input.returnPressed.connect(self._connect_from_input)
        bar.addWidget(self._host_input)

        self._connect_btn = QPushButton("연결")
        self._connect_btn.clicked.connect(self._toggle_connection)
        bar.addWidget(self._connect_btn)

        self._fit_btn = QPushButton("창에 맞추기")
        self._fit_btn.clicked.connect(self._toggle_fill_mode)
        bar.addWidget(self._fit_btn)

        shot_btn = QPushButton("캡처")
        shot_btn.clicked.connect(self._save_screenshot)
        bar.addWidget(shot_btn)

        self._mute_check = QCheckBox("음소거")
        self._mute_check.toggled.connect(self._audio.set_muted)
        bar.addWidget(self._mute_check)

        self._volume_slider = QSlider(Qt.Orientation.Horizontal)
        self._volume_slider.setRange(0, 100)
        self._volume_slider.setValue(70)
        self._volume_slider.setFixedWidth(74)
        self._volume_slider.valueChanged.connect(lambda v: self._audio.set_volume(v / 100.0))
        bar.addWidget(self._volume_slider)

        fs_btn = QPushButton("전체화면")
        fs_btn.clicked.connect(self._toggle_fullscreen)
        bar.addWidget(fs_btn)

        menubar.setCornerWidget(self._receiver_corner, Qt.Corner.TopRightCorner)
        self._receiver_corner.setVisible(False)

    # --- Pages (Mode Selection / Receiver / Sender) ---
    def _build_pages(self) -> None:
        self._stack = QStackedWidget()
        self._stack.addWidget(self._build_mode_selection_page())
        self._stack.addWidget(self._build_receiver_page())
        self._stack.addWidget(self._build_sender_page())
        self.setCentralWidget(self._stack)

    def _build_mode_selection_page(self) -> QWidget:
        page = QWidget()
        page.setObjectName("page")
        outer = QVBoxLayout(page)
        outer.setAlignment(Qt.AlignmentFlag.AlignCenter)
        outer.setSpacing(14)

        icon_label = QLabel()
        icon_label.setAlignment(Qt.AlignmentFlag.AlignCenter)
        icon_pix = load_app_icon().pixmap(56, 56)
        if not icon_pix.isNull():
            icon_label.setPixmap(icon_pix)
        outer.addWidget(icon_label)

        title = QLabel("이음(ieum)")
        title.setAlignment(Qt.AlignmentFlag.AlignCenter)
        title.setStyleSheet("font-size: 26px; font-weight: bold; color: #ffffff;")
        outer.addWidget(title)

        subtitle = QLabel("사용할 모드를 선택하세요. 상단 버튼이나 Ctrl+Shift+M으로 언제든 전환할 수 있습니다.")
        subtitle.setAlignment(Qt.AlignmentFlag.AlignCenter)
        subtitle.setStyleSheet("font-size: 13px; color: #a8a8b0;")
        outer.addWidget(subtitle)

        cards = QHBoxLayout()
        cards.setSpacing(24)
        cards.setAlignment(Qt.AlignmentFlag.AlignCenter)

        cards.addWidget(
            self._make_mode_card(
                title="수신 모드",
                subtitle="모니터로 보기",
                description="같은 Wi-Fi의 Mac 화면과 소리를\n이 Windows PC에서\n실시간으로 봅니다.",
                button_text="수신 모드 시작",
                button_object="primaryBlue",
                on_click=lambda: self._switch_page(1),
            )
        )
        cards.addWidget(
            self._make_mode_card(
                title="송신 모드",
                subtitle="내 화면 공유하기",
                description="이 Windows PC의 화면과 오디오를\n같은 Wi-Fi의 Mac(이음)으로\n저지연 실시간 전송합니다.",
                button_text="송신 모드 시작",
                button_object="primaryTeal",
                on_click=lambda: self._switch_page(2),
            )
        )
        outer.addSpacing(8)
        outer.addLayout(cards)
        return page

    def _make_mode_card(
        self,
        title: str,
        subtitle: str,
        description: str,
        button_text: str,
        button_object: str,
        on_click,
    ) -> QFrame:
        card = QFrame()
        card.setObjectName("card")
        card.setFixedSize(310, 236)
        layout = QVBoxLayout(card)
        layout.setContentsMargins(24, 24, 24, 22)
        layout.setSpacing(8)

        lbl_title = QLabel(title)
        lbl_title.setAlignment(Qt.AlignmentFlag.AlignCenter)
        lbl_title.setStyleSheet("font-size: 20px; font-weight: bold; color: #ffffff;")
        layout.addWidget(lbl_title)

        lbl_sub = QLabel(subtitle)
        lbl_sub.setAlignment(Qt.AlignmentFlag.AlignCenter)
        lbl_sub.setStyleSheet("font-size: 12.5px; color: #a0a0a8;")
        layout.addWidget(lbl_sub)

        layout.addSpacing(6)
        lbl_desc = QLabel(description)
        lbl_desc.setAlignment(Qt.AlignmentFlag.AlignCenter)
        lbl_desc.setStyleSheet("font-size: 12.5px; color: #c4c4cc; line-height: 1.4;")
        layout.addWidget(lbl_desc)

        layout.addStretch(1)
        btn = QPushButton(button_text)
        btn.setObjectName(button_object)
        btn.setFixedHeight(38)
        btn.clicked.connect(on_click)
        layout.addWidget(btn)
        return card

    def _build_receiver_page(self) -> QWidget:
        page = QWidget()
        page.setObjectName("page")
        content = QVBoxLayout(page)
        content.setContentsMargins(6, 4, 6, 4)
        content.setSpacing(4)
        self._receiver_content_layout = content

        self._video_label = VideoLabel()
        self._video_label.double_clicked.connect(self._toggle_fullscreen)
        content.addWidget(self._video_label, 1)

        self._footer_widget = QWidget()
        footer = QHBoxLayout(self._footer_widget)
        footer.setContentsMargins(4, 2, 4, 2)
        self._status_label = QLabel("대기 중")
        self._status_label.setObjectName("muted")
        self._stats_label = QLabel("")
        self._stats_label.setObjectName("muted")
        footer.addWidget(self._status_label, 1)
        footer.addWidget(self._stats_label)
        content.addWidget(self._footer_widget)
        return page

    def _setup_fullscreen_animations(self) -> None:
        self._top_anim = QPropertyAnimation(self.menuBar(), b"maximumHeight", self)
        self._top_anim.setDuration(220)
        self._top_anim.setEasingCurve(QEasingCurve.Type.OutCubic)
        self._top_anim.finished.connect(self._on_top_anim_finished)

        self._bottom_anim = QPropertyAnimation(self._footer_widget, b"maximumHeight", self)
        self._bottom_anim.setDuration(220)
        self._bottom_anim.setEasingCurve(QEasingCurve.Type.OutCubic)
        self._bottom_anim.finished.connect(self._on_bottom_anim_finished)

        self._edge_timer = QTimer(self)
        self._edge_timer.setInterval(60)
        self._edge_timer.timeout.connect(self._poll_fullscreen_edges)

    def _animate_top_bar(self, show: bool) -> None:
        if show == self._top_bar_visible:
            return
        self._top_bar_visible = show
        bar = self.menuBar()
        self._top_anim.stop()
        if show:
            bar.setVisible(True)
            self._top_anim.setEasingCurve(QEasingCurve.Type.OutCubic)
            self._top_anim.setStartValue(max(0, bar.height()))
            self._top_anim.setEndValue(self._menu_bar_height)
        else:
            self._menu_bar_height = max(28, bar.sizeHint().height(), bar.height())
            self._top_anim.setEasingCurve(QEasingCurve.Type.InCubic)
            self._top_anim.setStartValue(bar.height())
            self._top_anim.setEndValue(0)
        self._top_anim.start()

    def _on_top_anim_finished(self) -> None:
        if not self._top_bar_visible and self.isFullScreen():
            self.menuBar().setMaximumHeight(0)
        elif not self.isFullScreen():
            self.menuBar().setMaximumHeight(16_777_215)

    def _animate_bottom_bar(self, show: bool) -> None:
        if show == self._bottom_bar_visible:
            return
        self._bottom_bar_visible = show
        footer = self._footer_widget
        self._bottom_anim.stop()
        if show:
            footer.setVisible(True)
            self._bottom_anim.setEasingCurve(QEasingCurve.Type.OutCubic)
            self._bottom_anim.setStartValue(max(0, footer.height()))
            self._bottom_anim.setEndValue(self._footer_height)
        else:
            self._footer_height = max(20, footer.sizeHint().height(), footer.height())
            self._bottom_anim.setEasingCurve(QEasingCurve.Type.InCubic)
            self._bottom_anim.setStartValue(footer.height())
            self._bottom_anim.setEndValue(0)
        self._bottom_anim.start()

    def _on_bottom_anim_finished(self) -> None:
        if not self._bottom_bar_visible and self.isFullScreen():
            self._footer_widget.setMaximumHeight(0)
        elif not self.isFullScreen():
            self._footer_widget.setMaximumHeight(16_777_215)

    def _poll_fullscreen_edges(self) -> None:
        if not self.isFullScreen():
            self._edge_timer.stop()
            return
        pos = self.mapFromGlobal(QCursor.pos())
        now = time.monotonic()
        h = self.height()

        # Top edge reveal / hide
        if pos.y() <= 14 or (self._top_bar_visible and pos.y() <= self._menu_bar_height + 24):
            self._top_hide_deadline = now + 0.45
            self._animate_top_bar(True)
        elif self._top_bar_visible and now >= self._top_hide_deadline:
            self._animate_top_bar(False)

        # Bottom edge reveal / hide
        if pos.y() >= h - 14 or (self._bottom_bar_visible and pos.y() >= h - (self._footer_height + 24)):
            self._bottom_hide_deadline = now + 0.45
            self._animate_bottom_bar(True)
        elif self._bottom_bar_visible and now >= self._bottom_hide_deadline:
            self._animate_bottom_bar(False)

    def _enter_fullscreen_ui(self) -> None:
        self._menu_bar_height = max(28, self.menuBar().sizeHint().height(), self.menuBar().height())
        self._footer_height = max(20, self._footer_widget.sizeHint().height(), self._footer_widget.height())
        self._receiver_content_layout.setContentsMargins(0, 0, 0, 0)
        self._receiver_content_layout.setSpacing(0)
        self._top_hide_deadline = 0.0
        self._bottom_hide_deadline = 0.0
        self._animate_top_bar(False)
        self._animate_bottom_bar(False)
        self._edge_timer.start()

    def _exit_fullscreen_ui(self) -> None:
        self._edge_timer.stop()
        self._receiver_content_layout.setContentsMargins(6, 4, 6, 4)
        self._receiver_content_layout.setSpacing(4)
        self._top_anim.stop()
        self._bottom_anim.stop()
        self._top_bar_visible = True
        self._bottom_bar_visible = True
        self.menuBar().setMaximumHeight(16_777_215)
        self.menuBar().setVisible(True)
        self._footer_widget.setMaximumHeight(16_777_215)
        self._footer_widget.setVisible(True)

    def changeEvent(self, event) -> None:
        super().changeEvent(event)
        if event.type() == event.Type.WindowStateChange:
            if self.isFullScreen():
                self._enter_fullscreen_ui()
            else:
                self._exit_fullscreen_ui()

    def _build_sender_page(self) -> QWidget:
        page = QWidget()
        page.setObjectName("page")
        outer = QVBoxLayout(page)
        outer.setAlignment(Qt.AlignmentFlag.AlignCenter)

        card = QFrame()
        card.setObjectName("card")
        card.setFixedWidth(520)
        layout = QVBoxLayout(card)
        layout.setContentsMargins(32, 28, 32, 28)
        layout.setSpacing(12)

        # Status row with colored dot matching macOS WiFiSenderView
        status_row = QHBoxLayout()
        self._sender_dot = QLabel("●")
        self._sender_dot.setStyleSheet("color: #8e8e93; font-size: 13px;")
        self._sender_status_label = QLabel("공유 대기 중")
        self._sender_status_label.setStyleSheet("font-size: 14px; font-weight: bold; color: #f4f4f5;")
        status_row.addWidget(self._sender_dot)
        status_row.addWidget(self._sender_status_label, 1)
        layout.addLayout(status_row)

        desc = QLabel(
            "공유 시작을 누르면 같은 Wi-Fi의 Mac(이음) 수신 모드 장치 목록에 자동으로 표시됩니다."
        )
        desc.setWordWrap(True)
        desc.setObjectName("muted")
        layout.addWidget(desc)

        layout.addWidget(QLabel("공유할 모니터"))
        disp_row = QHBoxLayout()
        self._monitor_combo = QComboBox()
        self._refresh_monitors()
        disp_row.addWidget(self._monitor_combo, 1)
        refresh_btn = QPushButton("새로고침")
        refresh_btn.clicked.connect(self._refresh_monitors)
        disp_row.addWidget(refresh_btn)
        layout.addLayout(disp_row)

        layout.addWidget(QLabel("화질 프리셋"))
        self._preset_combo = QComboBox()
        for preset in SENDER_PRESETS:
            self._preset_combo.addItem(preset.title, preset)
        layout.addWidget(self._preset_combo)

        self._sender_audio_check = QCheckBox("오디오 입력 함께 공유 (48kHz 스테레오)")
        layout.addWidget(self._sender_audio_check)

        self._sender_toggle_btn = QPushButton("화면 공유 시작")
        self._sender_toggle_btn.setObjectName("primaryTeal")
        self._sender_toggle_btn.setFixedHeight(40)
        self._sender_toggle_btn.clicked.connect(self._toggle_sender)
        layout.addWidget(self._sender_toggle_btn)

        self._sender_clients_label = QLabel("연결된 수신 기기: 0대")
        self._sender_clients_label.setObjectName("muted")
        layout.addWidget(self._sender_clients_label)

        nav = QHBoxLayout()
        to_recv = QPushButton("수신 모드로 전환")
        to_recv.clicked.connect(lambda: self._switch_page(1))
        to_mode = QPushButton("모드 선택 화면")
        to_mode.clicked.connect(lambda: self._switch_page(0))
        nav.addWidget(to_recv)
        nav.addWidget(to_mode)
        layout.addLayout(nav)

        outer.addWidget(card)
        return page

    def _refresh_monitors(self) -> None:
        self._monitor_combo.clear()
        monitors = list_monitors()
        if monitors:
            for idx, label in monitors:
                self._monitor_combo.addItem(label, idx)
        else:
            self._monitor_combo.addItem("모니터 1", 1)

    def _switch_page(self, index: int) -> None:
        if index != 2 and self._sender.is_running:
            self._sender.stop()
        if index != 1 and self._connected:
            self._disconnect_receiver()
        self._receiver_corner.setVisible(index == 1)
        self._stack.setCurrentIndex(index)

    def _toggle_receiver_sender(self) -> None:
        if self._stack.currentIndex() == 1:
            self._switch_page(2)
        else:
            self._switch_page(1)

    def _open_search_from_menu(self) -> None:
        self._switch_page(1)
        self._open_peer_search_modal()

    def _open_peer_search_modal(self) -> None:
        dialog = PeerSearchDialog(self)
        self._search_dialog = dialog
        dialog.search_requested.connect(self._start_peer_search)
        dialog.peer_selected.connect(self._connect_peer)
        dialog.update_peers(self._cached_peers)
        dialog._on_search_clicked()
        try:
            dialog.exec()
        finally:
            self._search_dialog = None

    def _wire_signals(self) -> None:
        self._signals.status_changed.connect(self._status_label.setText)
        self._signals.stats_updated.connect(self._stats_label.setText)
        self._signals.frame_ready.connect(
            lambda img: self._video_label.update_frame(self._worker.consume_latest_frame(img))
        )
        self._signals.metadata_received.connect(self._on_metadata)
        self._signals.disconnected.connect(self._on_disconnected)
        self._signals.peers_updated.connect(self._on_peers_updated)
        self._signals.sender_state_changed.connect(self._on_sender_state_changed)
        self._signals.sender_clients_changed.connect(
            lambda count: self._sender_clients_label.setText(f"연결된 수신 기기: {count}대")
        )
        self._signals.lan_search_finished.connect(self._on_lan_search_finished)

    def _start_peer_search(self) -> None:
        self._status_label.setText("주변 Mac 송신 기기 검색 중... (Bonjour + LAN)")
        self._scanner.restart()
        self._scanner.scan_lan_async(DEFAULT_PORT)

    def _on_lan_search_finished(self, total: int) -> None:
        if self._search_dialog is not None:
            self._search_dialog.set_search_finished(total)
        if total > 0:
            self._status_label.setText(f"검색 완료: {total}대 발견")
        else:
            self._status_label.setText("검색 완료: 찾은 기기가 없습니다.")

    def _on_peers_updated(self, peers: list[PeerEntry]) -> None:
        self._cached_peers = list(peers)
        if self._search_dialog is not None:
            self._search_dialog.update_peers(self._cached_peers)

    def _connect_peer(self, peer: PeerEntry) -> None:
        self._host_input.setText(f"{peer.host}:{peer.port}")
        self._start_connection(peer.host, peer.port)

    def _connect_from_input(self) -> None:
        raw = self._host_input.text().strip()
        if not raw:
            return
        if ":" in raw:
            host, port_str = raw.rsplit(":", 1)
            try:
                port = int(port_str)
            except ValueError:
                self._status_label.setText("포트 번호가 올바르지 않습니다.")
                return
        else:
            host, port = raw, DEFAULT_PORT
        self._start_connection(host.strip(), port)

    def _toggle_connection(self) -> None:
        if self._connected:
            self._disconnect_receiver()
        else:
            self._connect_from_input()

    def _disconnect_receiver(self) -> None:
        self._worker.disconnect()
        self._connected = False
        self._connect_btn.setText("연결")
        self._status_label.setText("연결 해제됨")
        self._stats_label.setText("")
        self._video_label.clear_frame("연결이 해제되었습니다.")

    def _start_connection(self, host: str, port: int) -> None:
        self._connected = True
        self._connect_btn.setText("연결 해제")
        self._stats_label.setText("")
        self._worker.connect(host, port)

    def _on_metadata(self, hello: HelloPayload) -> None:
        audio_text = "소리 ON" if hello.audio_enabled else "소리 OFF"
        self._status_label.setText(
            f"{hello.host_name} · {hello.display_name} ({hello.width}×{hello.height} {hello.fps}fps, {audio_text})"
        )

    def _on_disconnected(self, reason: str) -> None:
        self._connected = False
        self._connect_btn.setText("연결")
        self._status_label.setText(f"연결 종료: {reason}")
        self._stats_label.setText("")
        self._video_label.clear_frame(f"연결이 종료되었습니다.\n{reason}")

    def _toggle_sender(self) -> None:
        if self._sender.is_running:
            self._sender.stop()
        else:
            monitor_index = int(self._monitor_combo.currentData() or 1)
            preset = self._preset_combo.currentData() or SENDER_PRESETS[0]
            audio_enabled = self._sender_audio_check.isChecked()
            self._sender.start(
                monitor_index=monitor_index,
                preset=preset,
                audio_enabled=audio_enabled,
                port=DEFAULT_PORT,
            )

    def _on_sender_state_changed(self, running: bool, message: str) -> None:
        self._sender_status_label.setText(message)
        if running:
            self._sender_dot.setStyleSheet("color: #34c759; font-size: 13px;")
            self._sender_toggle_btn.setText("화면 공유 중단")
            self._sender_toggle_btn.setObjectName("danger")
        else:
            self._sender_dot.setStyleSheet("color: #8e8e93; font-size: 13px;")
            self._sender_toggle_btn.setText("화면 공유 시작")
            self._sender_toggle_btn.setObjectName("primaryTeal")
        self._sender_toggle_btn.style().unpolish(self._sender_toggle_btn)
        self._sender_toggle_btn.style().polish(self._sender_toggle_btn)

    def _toggle_fill_mode(self) -> None:
        self._fill_mode = not self._fill_mode
        self._video_label.set_original_size_mode(self._fill_mode)
        self._fit_btn.setText("원본 크기 보기" if self._fill_mode else "창에 맞추기")

    def _toggle_fullscreen(self) -> None:
        if self.isFullScreen():
            self.showNormal()
        else:
            self.showFullScreen()

    def _save_screenshot(self) -> None:
        image = self._video_label.current_image()
        if image is None:
            return
        out_dir = Path.home() / "Pictures" / "ieum"
        out_dir.mkdir(parents=True, exist_ok=True)
        path = out_dir / f"ieum_{datetime.now().strftime('%Y%m%d_%H%M%S')}.png"
        if image.save(str(path), "PNG"):
            self._status_label.setText(f"캡처 저장: {path}")

    def _show_about(self) -> None:
        QMessageBox.about(
            self,
            "이음 소개",
            f"<b>이음 (ieum)</b><br>버전 {APP_VERSION}<br><br>"
            "macOS 전용으로 개발되었으나, Windows용 뷰어를 추가 제공하여<br>"
            "기본적인 Wi-Fi 화면·소리 송/수신이 가능합니다.<br><br>"
            "© creatorjosephkr",
        )

    def closeEvent(self, event) -> None:
        self._sender.stop()
        self._worker.disconnect()
        self._scanner.stop()
        super().closeEvent(event)


def main() -> int:
    if sys.platform == "win32":
        try:
            ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("creatorjosephkr.ieum.viewer")
        except Exception:
            pass
    app = QApplication(sys.argv)
    icon = load_app_icon()
    if not icon.isNull():
        app.setWindowIcon(icon)
    window = MainWindow()
    window.show()
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
