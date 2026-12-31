"""Windows screen & audio sender compatible with Mac ieum receiver (IEUM TCP protocol)."""

from __future__ import annotations

import platform
import socket
import threading
import time
from dataclasses import dataclass
from typing import Callable, List, Optional, Tuple

import av
import numpy as np

from ieum_protocol import (
    AUDIO_CHANNELS,
    AUDIO_SAMPLE_RATE,
    DEFAULT_PORT,
    FLAG_KEYFRAME,
    SERVICE_TYPE,
    HelloPayload,
    PacketStreamParser,
    PacketType,
    annexb_to_avcc,
    encode_packet,
    encode_parameter_sets,
)

try:
    import mss
except Exception:  # pragma: no cover
    mss = None

try:
    import sounddevice as sd
except Exception:  # pragma: no cover
    sd = None

try:
    from zeroconf import ServiceInfo, Zeroconf
except Exception:  # pragma: no cover
    ServiceInfo = None
    Zeroconf = None


@dataclass(frozen=True)
class SenderPreset:
    id: str
    title: str
    width: int
    height: int
    fps: int
    bitrate_bps: int


SENDER_PRESETS: List[SenderPreset] = [
    SenderPreset("1080p60", "1080p 60fps (권장 · 15 Mbps)", 1920, 1080, 60, 15_000_000),
    SenderPreset("1080p30", "1080p 30fps (안정 · 8 Mbps)", 1920, 1080, 30, 8_000_000),
    SenderPreset("720p60", "720p 60fps (저지연 · 8 Mbps)", 1280, 720, 60, 8_000_000),
]


def get_local_ipv4() -> Optional[str]:
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(("8.8.8.8", 80))
            return s.getsockname()[0]
    except Exception:
        try:
            return socket.gethostbyname(socket.gethostname())
        except Exception:
            return None


def list_monitors() -> List[Tuple[int, str]]:
    if mss is None:
        return []
    try:
        with mss.mss() as sct:
            items: List[Tuple[int, str]] = []
            for idx in range(1, len(sct.monitors)):
                m = sct.monitors[idx]
                items.append((idx, f"모니터 {idx} ({m['width']}×{m['height']})"))
            return items
    except Exception:
        return []


class _ClientConnection:
    def __init__(self, sock: socket.socket) -> None:
        self.sock = sock
        self.lock = threading.Lock()
        self.alive = True

    def send(self, data: bytes) -> bool:
        if not self.alive:
            return False
        try:
            with self.lock:
                self.sock.sendall(data)
            return True
        except Exception:
            self.alive = False
            return False

    def close(self) -> None:
        self.alive = False
        try:
            self.sock.shutdown(socket.SHUT_RDWR)
        except Exception:
            pass
        try:
            self.sock.close()
        except Exception:
            pass


class IeumSenderServer:
    """Captures screen (+ optional audio), encodes H.264, and serves IEUM TCP clients."""

    def __init__(
        self,
        on_state: Callable[[bool, str], None],
        on_clients: Callable[[int], None],
    ) -> None:
        self._on_state = on_state
        self._on_clients = on_clients
        self._stop_event = threading.Event()
        self._force_keyframe = threading.Event()
        self._clients: List[_ClientConnection] = []
        self._clients_lock = threading.Lock()
        self._server_sock: Optional[socket.socket] = None
        self._zeroconf = None
        self._service_info = None
        self._capture_thread: Optional[threading.Thread] = None
        self._accept_thread: Optional[threading.Thread] = None
        self._audio_stream = None
        self._latest_config_packet: Optional[bytes] = None
        self._latest_hello_packet: Optional[bytes] = None
        self._running = False
        self._host_name = platform.node() or "Windows-PC"
        self._preset = SENDER_PRESETS[0]
        self._audio_enabled = False

    @property
    def is_running(self) -> bool:
        return self._running

    @property
    def mss_available(self) -> bool:
        return mss is not None

    def start(
        self,
        monitor_index: int = 1,
        preset: SenderPreset = SENDER_PRESETS[0],
        audio_enabled: bool = False,
        port: int = DEFAULT_PORT,
    ) -> None:
        self.stop()
        if mss is None:
            self._on_state(False, "mss 패키지가 설치되지 않았습니다.")
            return

        self._preset = preset
        self._audio_enabled = audio_enabled and sd is not None
        self._stop_event = threading.Event()
        self._force_keyframe = threading.Event()
        self._latest_config_packet = None

        width = preset.width - (preset.width % 2)
        height = preset.height - (preset.height % 2)

        hello = HelloPayload(
            protocol_version=1,
            host_name=self._host_name,
            display_name=f"Windows Monitor {monitor_index}",
            width=width,
            height=height,
            fps=preset.fps,
            audio_enabled=self._audio_enabled,
            audio_sample_rate=AUDIO_SAMPLE_RATE,
            audio_channels=AUDIO_CHANNELS,
        )
        self._latest_hello_packet = encode_packet(PacketType.HELLO, payload=hello.to_json_bytes())

        try:
            server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            server.bind(("0.0.0.0", port))
            server.listen(8)
            server.settimeout(0.5)
            actual_port = server.getsockname()[1]
            self._server_sock = server
        except Exception as exc:
            self._on_state(False, f"송신 서버 시작 실패: {exc}")
            return

        self._running = True
        local_ip = get_local_ipv4()
        self._register_bonjour(local_ip, actual_port, width, height, preset.fps)

        if self._audio_enabled:
            self._start_audio()

        self._accept_thread = threading.Thread(
            target=self._accept_loop,
            args=(server, self._stop_event),
            daemon=True,
        )
        self._accept_thread.start()

        self._capture_thread = threading.Thread(
            target=self._capture_loop,
            args=(monitor_index, width, height, preset, self._stop_event),
            daemon=True,
        )
        self._capture_thread.start()

        addr = f"{local_ip}:{actual_port}" if local_ip else f":{actual_port}"
        self._on_state(True, f"송신 중 ({width}×{height} {preset.fps}fps · {addr})")

    def stop(self) -> None:
        self._stop_event.set()
        self._running = False

        if self._audio_stream is not None:
            try:
                self._audio_stream.stop()
                self._audio_stream.close()
            except Exception:
                pass
            self._audio_stream = None

        self._unregister_bonjour()

        if self._server_sock is not None:
            try:
                self._server_sock.close()
            except Exception:
                pass
            self._server_sock = None

        with self._clients_lock:
            for c in self._clients:
                c.close()
            self._clients.clear()
        self._on_clients(0)

        for t in (self._accept_thread, self._capture_thread):
            if t is not None and t.is_alive():
                t.join(timeout=1.5)
        self._accept_thread = None
        self._capture_thread = None
        self._on_state(False, "송신 대기 중")

    def _register_bonjour(
        self, local_ip: Optional[str], port: int, width: int, height: int, fps: int
    ) -> None:
        if Zeroconf is None or ServiceInfo is None or not local_ip:
            return
        try:
            zc = Zeroconf()
            props = {
                "host": self._host_name,
                "res": f"{width}x{height}",
                "fps": str(fps),
                "ver": "1",
                "port": str(port),
                "ip": local_ip,
            }
            info = ServiceInfo(
                type_=SERVICE_TYPE,
                name=f"{self._host_name}.{SERVICE_TYPE}",
                addresses=[socket.inet_aton(local_ip)],
                port=port,
                properties=props,
            )
            zc.register_service(info)
            self._zeroconf = zc
            self._service_info = info
        except Exception:
            self._unregister_bonjour()

    def _unregister_bonjour(self) -> None:
        if self._zeroconf is not None:
            try:
                if self._service_info is not None:
                    self._zeroconf.unregister_service(self._service_info)
            except Exception:
                pass
            try:
                self._zeroconf.close()
            except Exception:
                pass
        self._zeroconf = None
        self._service_info = None

    def _start_audio(self) -> None:
        if sd is None:
            return
        try:
            def callback(indata, frames, time_info, status):
                if self._stop_event.is_set():
                    return
                with self._clients_lock:
                    has_clients = bool(self._clients)
                if not has_clients:
                    return
                ts_us = int(time.monotonic() * 1_000_000)
                pkt = encode_packet(PacketType.AUDIO_FRAME, timestamp_us=ts_us, payload=bytes(indata))
                self._broadcast(pkt)

            self._audio_stream = sd.RawInputStream(
                samplerate=AUDIO_SAMPLE_RATE,
                channels=AUDIO_CHANNELS,
                dtype="int16",
                callback=callback,
            )
            self._audio_stream.start()
        except Exception:
            self._audio_stream = None

    def _accept_loop(self, server: socket.socket, stop_event: threading.Event) -> None:
        while not stop_event.is_set():
            try:
                conn, _ = server.accept()
            except socket.timeout:
                continue
            except OSError:
                break

            try:
                conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                conn.settimeout(1.0)
            except Exception:
                pass

            client = _ClientConnection(conn)
            with self._clients_lock:
                self._clients.append(client)
                count = len(self._clients)
            self._on_clients(count)

            if self._latest_hello_packet:
                client.send(self._latest_hello_packet)
            if self._latest_config_packet:
                client.send(self._latest_config_packet)
            self._force_keyframe.set()

            threading.Thread(
                target=self._client_read_loop,
                args=(client, stop_event),
                daemon=True,
            ).start()

    def _client_read_loop(self, client: _ClientConnection, stop_event: threading.Event) -> None:
        parser = PacketStreamParser()
        try:
            while not stop_event.is_set() and client.alive:
                try:
                    data = client.sock.recv(16_384)
                except socket.timeout:
                    continue
                if not data:
                    break
                packets, ok = parser.feed(data)
                if not ok:
                    break
                for header, _ in packets:
                    if header.packet_type == PacketType.KEYFRAME_REQUEST:
                        self._force_keyframe.set()
                    elif header.packet_type == PacketType.PING:
                        client.send(encode_packet(PacketType.PONG, timestamp_us=header.timestamp_us))
        except Exception:
            pass
        finally:
            client.close()
            with self._clients_lock:
                self._clients = [c for c in self._clients if c is not client]
                count = len(self._clients)
            self._on_clients(count)

    def _broadcast(self, packet: bytes) -> None:
        dead: List[_ClientConnection] = []
        with self._clients_lock:
            clients = list(self._clients)
        for client in clients:
            if not client.send(packet):
                dead.append(client)
        if dead:
            with self._clients_lock:
                for c in dead:
                    c.close()
                self._clients = [c for c in self._clients if c not in dead]
                count = len(self._clients)
            self._on_clients(count)

    @staticmethod
    def _create_h264_encoder(width: int, height: int, preset: SenderPreset):
        """Try hardware H.264 encoders (NVENC/QSV/AMF) first, falling back to libx264."""
        candidates = [
            ("h264_nvenc", {"preset": "p1", "tune": "ull", "zerolatency": "1"}),
            ("h264_qsv", {"preset": "veryfast", "low_power": "1"}),
            ("h264_amf", {"usage": "ultralowlatency", "quality": "speed"}),
            ("libx264", {"preset": "ultrafast", "tune": "zerolatency", "repeat-headers": "1"}),
        ]
        last_err: Optional[Exception] = None
        for codec_name, opts in candidates:
            try:
                enc = av.CodecContext.create(codec_name, "w")
                enc.width = width
                enc.height = height
                enc.pix_fmt = "yuv420p"
                enc.time_base = av.Rational(1, preset.fps)
                enc.bit_rate = preset.bitrate_bps
                enc.gop_size = preset.fps * 2
                enc.max_b_frames = 0
                enc.options = opts
                enc.open()
                return enc, codec_name
            except Exception as exc:
                last_err = exc
                continue
        raise RuntimeError(f"H.264 인코더 초기화 실패: {last_err}")

    def _capture_loop(
        self,
        monitor_index: int,
        width: int,
        height: int,
        preset: SenderPreset,
        stop_event: threading.Event,
    ) -> None:
        try:
            encoder, encoder_name = self._create_h264_encoder(width, height, preset)
        except Exception as exc:
            self._on_state(False, f"H.264 인코더 초기화 실패: {exc}")
            return

        frame_interval = 1.0 / preset.fps
        start_time = time.monotonic()
        pts = 0
        last_sps: List[bytes] = []
        last_pps: List[bytes] = []

        try:
            with mss.mss() as sct:
                idx = min(max(1, monitor_index), len(sct.monitors) - 1)
                monitor = sct.monitors[idx]

                while not stop_event.is_set():
                    tick = time.monotonic()
                    with self._clients_lock:
                        has_clients = bool(self._clients)

                    if not has_clients:
                        time.sleep(0.05)
                        continue

                    shot = sct.grab(monitor)
                    bgra = np.frombuffer(shot.bgra, dtype=np.uint8).reshape((shot.height, shot.width, 4))
                    frame = av.VideoFrame.from_ndarray(bgra, format="bgra")
                    if frame.width != width or frame.height != height:
                        frame = frame.reformat(width=width, height=height, format="yuv420p")
                    else:
                        frame = frame.reformat(format="yuv420p")

                    frame.pts = pts
                    pts += 1
                    if self._force_keyframe.is_set():
                        self._force_keyframe.clear()
                        frame.pict_type = "I"

                    ts_us = int((time.monotonic() - start_time) * 1_000_000)
                    for packet in encoder.encode(frame):
                        raw = bytes(packet)
                        sps, pps, avcc, is_keyframe = annexb_to_avcc(raw)

                        if sps and pps and (sps != last_sps or pps != last_pps):
                            last_sps, last_pps = sps, pps
                            cfg = encode_parameter_sets(sps, pps)
                            cfg_pkt = encode_packet(PacketType.VIDEO_CONFIG, payload=cfg)
                            self._latest_config_packet = cfg_pkt
                            self._broadcast(cfg_pkt)

                        if avcc:
                            flags = FLAG_KEYFRAME if is_keyframe else 0
                            video_pkt = encode_packet(
                                PacketType.VIDEO_FRAME,
                                flags=flags,
                                timestamp_us=ts_us,
                                payload=avcc,
                            )
                            self._broadcast(video_pkt)

                    elapsed = time.monotonic() - tick
                    remaining = frame_interval - elapsed
                    if remaining > 0:
                        time.sleep(remaining)
        except Exception as exc:
            if not stop_event.is_set():
                self._on_state(False, f"화면 캡처 오류: {exc}")
