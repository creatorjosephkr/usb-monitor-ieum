"""Windows receiver (viewer) app for Mac ieum Wi-Fi screen & audio casting."""

from __future__ import annotations

import collections
import socket
import sys
import threading
import time
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Dict, Optional

import av
import numpy as np
from PySide6.QtCore import Qt, QObject, Signal
from PySide6.QtGui import QAction, QImage, QKeySequence, QPixmap
from PySide6.QtWidgets import (
    QApplication,
    QCheckBox,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QListWidget,
    QListWidgetItem,
    QMainWindow,
    QPushButton,
    QSlider,
    QSizePolicy,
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


@dataclass(frozen=True)
class PeerEntry:
    service_name: str
    display_name: str
    host: str
    port: int
    resolution: str = ""
    fps: str = ""

    @property
    def label(self) -> str:
        details = " ".join(p for p in (self.resolution, f"{self.fps}fps" if self.fps else "") if p)
        if details:
            return f"{self.display_name} ({details}) — {self.host}:{self.port}"
        return f"{self.display_name} — {self.host}:{self.port}"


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


class ReceiverSignals(QObject):
    status_changed = Signal(str)
    metadata_received = Signal(object)
    frame_ready = Signal(QImage)
    stats_updated = Signal(str)
    disconnected = Signal(str)
    peers_updated = Signal(list)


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

        display_name = props.get("name") or name.replace(f".{SERVICE_TYPE}", "").strip(".")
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
        parameter_sets_annexb = b""
        awaiting_keyframe = True
        frame_count = 0
        last_stats_time = time.monotonic()
        last_width = 0
        last_height = 0

        try:
            sock = socket.create_connection((host, port), timeout=5.0)
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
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
                            decoder = av.CodecContext.create("h264", "r")
                            decoder.thread_type = "SLICE"
                            decoder.flags |= getattr(getattr(av.codec.context, "Flags", None), "LOW_DELAY", 0x00080000)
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
                        except Exception:
                            awaiting_keyframe = True
                            self._request_keyframe(sock)
                            continue

                        for frame in frames:
                            rgb = frame.to_ndarray(format="rgb24")
                            h, w, _ = rgb.shape
                            last_width, last_height = w, h
                            image = QImage(rgb.data, w, h, w * 3, QImage.Format.Format_RGB888).copy()
                            self._signals.frame_ready.emit(image)
                            frame_count += 1

                        now = time.monotonic()
                        elapsed = now - last_stats_time
                        if elapsed >= 1.0 and last_width > 0:
                            fps = frame_count / elapsed
                            self._signals.stats_updated.emit(f"{last_width}×{last_height} · {fps:.1f} fps")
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


class VideoLabel(QLabel):
    double_clicked = Signal()

    def __init__(self) -> None:
        super().__init__("Mac 송신 기기를 선택하거나 IP를 입력해 연결하세요.")
        self.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.setSizePolicy(QSizePolicy.Policy.Ignored, QSizePolicy.Policy.Ignored)
        self.setStyleSheet("background-color: #111113; color: #9a9aa3; font-size: 14px;")
        self._current_image: Optional[QImage] = None
        self._fill_mode = False

    def set_fill_mode(self, fill: bool) -> None:
        self._fill_mode = fill
        self._render()

    def update_frame(self, image: QImage) -> None:
        self._current_image = image
        self._render()

    def clear_frame(self, message: str = "연결 대기 중...") -> None:
        self._current_image = None
        self.clear()
        self.setText(message)

    def current_image(self) -> Optional[QImage]:
        return self._current_image

    def resizeEvent(self, event) -> None:
        super().resizeEvent(event)
        self._render()

    def mouseDoubleClickEvent(self, event) -> None:
        self.double_clicked.emit()
        super().mouseDoubleClickEvent(event)

    def _render(self) -> None:
        if self._current_image is None:
            return
        mode = (
            Qt.AspectRatioMode.KeepAspectRatioByExpanding
            if self._fill_mode
            else Qt.AspectRatioMode.KeepAspectRatio
        )
        pixmap = QPixmap.fromImage(self._current_image).scaled(
            self.size(), mode, Qt.TransformationMode.SmoothTransformation
        )
        self.setPixmap(pixmap)


class MainWindow(QMainWindow):
    def __init__(self) -> None:
        super().__init__()
        self.setWindowTitle("이음 (ieum) Windows 뷰어")
        self.resize(1280, 760)
        self.setStyleSheet(
            """
            QMainWindow, QWidget { background-color: #18181b; color: #f4f4f5; }
            QLineEdit, QListWidget { background-color: #27272a; border: 1px solid #3f3f46; border-radius: 6px; padding: 5px; }
            QPushButton { background-color: #3f3f46; border: none; border-radius: 6px; padding: 6px 12px; color: #f4f4f5; }
            QPushButton:hover { background-color: #52525b; }
            QPushButton#primary { background-color: #2563eb; }
            QPushButton#primary:hover { background-color: #1d4ed8; }
            QLabel#status { color: #a1a1aa; font-size: 12px; }
            """
        )

        self._signals = ReceiverSignals()
        self._audio = AudioPlayer()
        self._worker = IeumReceiverWorker(self._signals, self._audio)
        self._scanner = BonjourScanner(self._signals)
        self._connected = False
        self._fill_mode = False

        self._build_ui()
        self._wire_signals()
        self._scanner.start()

    def _build_ui(self) -> None:
        root = QWidget()
        layout = QVBoxLayout(root)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(8)

        # Top connection bar
        bar = QHBoxLayout()
        bar.setSpacing(8)

        self._host_input = QLineEdit()
        self._host_input.setPlaceholderText(f"Mac IP 주소 (예: 192.168.0.10:{DEFAULT_PORT})")
        self._host_input.returnPressed.connect(self._connect_from_input)
        bar.addWidget(self._host_input, 2)

        self._connect_btn = QPushButton("연결")
        self._connect_btn.setObjectName("primary")
        self._connect_btn.clicked.connect(self._toggle_connection)
        bar.addWidget(self._connect_btn)

        self._fit_btn = QPushButton("Fit")
        self._fit_btn.clicked.connect(self._toggle_fill_mode)
        bar.addWidget(self._fit_btn)

        self._shot_btn = QPushButton("캡처")
        self._shot_btn.clicked.connect(self._save_screenshot)
        bar.addWidget(self._shot_btn)

        self._mute_check = QCheckBox("음소거")
        self._mute_check.toggled.connect(self._audio.set_muted)
        bar.addWidget(self._mute_check)

        self._volume_slider = QSlider(Qt.Orientation.Horizontal)
        self._volume_slider.setRange(0, 100)
        self._volume_slider.setValue(70)
        self._volume_slider.setFixedWidth(90)
        self._volume_slider.valueChanged.connect(lambda v: self._audio.set_volume(v / 100.0))
        bar.addWidget(self._volume_slider)

        self._fs_btn = QPushButton("전체화면")
        self._fs_btn.clicked.connect(self._toggle_fullscreen)
        bar.addWidget(self._fs_btn)

        layout.addLayout(bar)

        # Peer list (Bonjour discovery)
        self._peer_list = QListWidget()
        self._peer_list.setMaximumHeight(92)
        self._peer_list.itemDoubleClicked.connect(self._connect_from_peer_item)
        if not self._scanner.available:
            self._peer_list.addItem("자동 검색 비활성화 (zeroconf 미설치) — 위 입력란에 Mac IP를 직접 입력하세요.")
        layout.addWidget(self._peer_list)

        # Video canvas
        self._video_label = VideoLabel()
        self._video_label.double_clicked.connect(self._toggle_fullscreen)
        layout.addWidget(self._video_label, 1)

        # Bottom status bar
        footer = QHBoxLayout()
        self._status_label = QLabel("대기 중")
        self._status_label.setObjectName("status")
        self._stats_label = QLabel("")
        self._stats_label.setObjectName("status")
        footer.addWidget(self._status_label, 1)
        footer.addWidget(self._stats_label)
        layout.addLayout(footer)

        self.setCentralWidget(root)

        # Keyboard shortcuts
        fs_action = QAction(self)
        fs_action.setShortcut(QKeySequence("F11"))
        fs_action.triggered.connect(self._toggle_fullscreen)
        self.addAction(fs_action)

        esc_action = QAction(self)
        esc_action.setShortcut(QKeySequence("Escape"))
        esc_action.triggered.connect(lambda: self.showNormal() if self.isFullScreen() else None)
        self.addAction(esc_action)

        shot_action = QAction(self)
        shot_action.setShortcut(QKeySequence("Ctrl+S"))
        shot_action.triggered.connect(self._save_screenshot)
        self.addAction(shot_action)

    def _wire_signals(self) -> None:
        self._signals.status_changed.connect(self._status_label.setText)
        self._signals.stats_updated.connect(self._stats_label.setText)
        self._signals.frame_ready.connect(self._video_label.update_frame)
        self._signals.metadata_received.connect(self._on_metadata)
        self._signals.disconnected.connect(self._on_disconnected)
        self._signals.peers_updated.connect(self._on_peers_updated)

    def _on_metadata(self, hello: HelloPayload) -> None:
        audio_text = "소리 ON" if hello.audio_enabled else "소리 OFF"
        self._status_label.setText(
            f"{hello.host_name} · {hello.display_name} ({hello.width}×{hello.height} {hello.fps}fps, {audio_text})"
        )

    def _on_peers_updated(self, peers: list[PeerEntry]) -> None:
        self._peer_list.clear()
        for peer in peers:
            item = QListWidgetItem(peer.label)
            item.setData(Qt.ItemDataRole.UserRole, peer)
            self._peer_list.addItem(item)

    def _connect_from_peer_item(self, item: QListWidgetItem) -> None:
        peer = item.data(Qt.ItemDataRole.UserRole)
        if isinstance(peer, PeerEntry):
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
            self._worker.disconnect()
            self._connected = False
            self._connect_btn.setText("연결")
            self._status_label.setText("연결 해제됨")
            self._stats_label.setText("")
            self._video_label.clear_frame("연결이 해제되었습니다.")
        else:
            self._connect_from_input()

    def _start_connection(self, host: str, port: int) -> None:
        self._connected = True
        self._connect_btn.setText("연결 해제")
        self._stats_label.setText("")
        self._worker.connect(host, port)

    def _on_disconnected(self, reason: str) -> None:
        self._connected = False
        self._connect_btn.setText("연결")
        self._status_label.setText(f"연결 종료: {reason}")
        self._stats_label.setText("")
        self._video_label.clear_frame(f"연결이 종료되었습니다.\n{reason}")

    def _toggle_fill_mode(self) -> None:
        self._fill_mode = not self._fill_mode
        self._video_label.set_fill_mode(self._fill_mode)
        self._fit_btn.setText("Fill" if self._fill_mode else "Fit")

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

    def closeEvent(self, event) -> None:
        self._worker.disconnect()
        self._scanner.stop()
        super().closeEvent(event)


def main() -> int:
    app = QApplication(sys.argv)
    window = MainWindow()
    window.show()
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
