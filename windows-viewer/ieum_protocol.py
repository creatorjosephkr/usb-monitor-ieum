"""Wire protocol implementation matching Sources/ieum/WiFi/WiFiCastProtocol.swift."""

from __future__ import annotations

import json
import struct
from dataclasses import dataclass
from enum import IntEnum
from typing import List, Optional, Tuple

SERVICE_TYPE = "_ieum-cast._tcp.local."
DEFAULT_PORT = 52525
MAGIC = 0x4945554D  # "IEUM"
HEADER_STRUCT = struct.Struct(">IBBHqI")
HEADER_SIZE = HEADER_STRUCT.size  # 20 bytes
MAX_PAYLOAD_SIZE = 16 * 1024 * 1024
AUDIO_SAMPLE_RATE = 48_000
AUDIO_CHANNELS = 2
FLAG_KEYFRAME = 0x0001
ANNEX_B_START_CODE = b"\x00\x00\x00\x01"


class PacketType(IntEnum):
    HELLO = 1
    VIDEO_CONFIG = 2
    VIDEO_FRAME = 3
    AUDIO_FRAME = 4
    KEYFRAME_REQUEST = 5
    INPUT_EVENT = 6
    PING = 7
    PONG = 8


@dataclass(frozen=True)
class PacketHeader:
    magic: int
    packet_type: PacketType
    reserved: int
    flags: int
    timestamp_us: int
    payload_length: int

    @property
    def is_keyframe(self) -> bool:
        return (self.flags & FLAG_KEYFRAME) != 0


@dataclass(frozen=True)
class HelloPayload:
    protocol_version: int
    host_name: str
    display_name: str
    width: int
    height: int
    fps: int
    audio_enabled: bool
    audio_sample_rate: int
    audio_channels: int

    @classmethod
    def from_json_bytes(cls, data: bytes) -> Optional["HelloPayload"]:
        try:
            obj = json.loads(data.decode("utf-8"))
            return cls(
                protocol_version=int(obj.get("protocolVersion", 1)),
                host_name=str(obj.get("hostName", "Mac")),
                display_name=str(obj.get("displayName", "Display")),
                width=int(obj.get("width", 0)),
                height=int(obj.get("height", 0)),
                fps=int(obj.get("fps", 0)),
                audio_enabled=bool(obj.get("audioEnabled", False)),
                audio_sample_rate=int(obj.get("audioSampleRate", AUDIO_SAMPLE_RATE)),
                audio_channels=int(obj.get("audioChannels", AUDIO_CHANNELS)),
            )
        except Exception:
            return None

    def to_json_bytes(self) -> bytes:
        return json.dumps(
            {
                "protocolVersion": self.protocol_version,
                "hostName": self.host_name,
                "displayName": self.display_name,
                "width": self.width,
                "height": self.height,
                "fps": self.fps,
                "audioEnabled": self.audio_enabled,
                "audioSampleRate": self.audio_sample_rate,
                "audioChannels": self.audio_channels,
            },
            ensure_ascii=False,
        ).encode("utf-8")


def encode_packet(
    packet_type: PacketType,
    flags: int = 0,
    timestamp_us: int = 0,
    payload: bytes = b"",
) -> bytes:
    header = HEADER_STRUCT.pack(
        MAGIC,
        int(packet_type),
        0,
        flags & 0xFFFF,
        int(timestamp_us),
        len(payload),
    )
    return header + payload


def decode_header(data: bytes | bytearray | memoryview) -> Optional[PacketHeader]:
    if len(data) != HEADER_SIZE:
        return None
    magic, raw_type, reserved, flags, timestamp_us, payload_length = HEADER_STRUCT.unpack(data)
    if magic != MAGIC or payload_length > MAX_PAYLOAD_SIZE:
        return None
    try:
        packet_type = PacketType(raw_type)
    except ValueError:
        return None
    return PacketHeader(
        magic=magic,
        packet_type=packet_type,
        reserved=reserved,
        flags=flags,
        timestamp_us=timestamp_us,
        payload_length=payload_length,
    )


def _read_u32_be(data: bytes, offset: int) -> Tuple[Optional[int], int]:
    if offset + 4 > len(data):
        return None, offset
    value = struct.unpack_from(">I", data, offset)[0]
    return value, offset + 4


def _read_data_list(data: bytes, offset: int) -> Tuple[Optional[List[bytes]], int]:
    count, offset = _read_u32_be(data, offset)
    if count is None or count > 32:
        return None, offset
    items: List[bytes] = []
    for _ in range(count):
        length, offset = _read_u32_be(data, offset)
        if length is None or length <= 0 or offset + length > len(data):
            return None, offset
        items.append(data[offset : offset + length])
        offset += length
    return items, offset


def decode_parameter_sets(payload: bytes) -> Optional[Tuple[List[bytes], List[bytes]]]:
    sps, offset = _read_data_list(payload, 0)
    if not sps:
        return None
    pps, _ = _read_data_list(payload, offset)
    if not pps:
        return None
    return sps, pps


def parameter_sets_to_annexb(sps_list: List[bytes], pps_list: List[bytes]) -> bytes:
    parts: List[bytes] = []
    for nal in sps_list:
        parts.append(ANNEX_B_START_CODE)
        parts.append(nal)
    for nal in pps_list:
        parts.append(ANNEX_B_START_CODE)
        parts.append(nal)
    return b"".join(parts)


def encode_parameter_sets(sps_list: List[bytes], pps_list: List[bytes]) -> bytes:
    """Encode SPS and PPS NAL units matching WiFiCastParameterSets.encode."""
    out = bytearray()
    for group in (sps_list, pps_list):
        out.extend(struct.pack(">I", len(group)))
        for nal in group:
            out.extend(struct.pack(">I", len(nal)))
            out.extend(nal)
    return bytes(out)


def split_annexb_nals(data: bytes) -> List[bytes]:
    """Split an Annex-B H.264 byte stream into raw NAL units (without start codes)."""
    nals: List[bytes] = []
    n = len(data)
    i = 0
    start = -1

    while i < n:
        sc_len = 0
        if i + 3 < n and data[i] == 0 and data[i + 1] == 0 and data[i + 2] == 0 and data[i + 3] == 1:
            sc_len = 4
        elif i + 2 < n and data[i] == 0 and data[i + 1] == 0 and data[i + 2] == 1:
            sc_len = 3

        if sc_len > 0:
            if start >= 0 and i > start:
                nals.append(data[start:i])
            i += sc_len
            start = i
        else:
            i += 1

    if start >= 0 and start < n:
        nals.append(data[start:n])
    return nals


def annexb_to_avcc(data: bytes) -> Tuple[List[bytes], List[bytes], bytes, bool]:
    """Convert Annex-B H.264 bytes to (sps_list, pps_list, avcc_payload, is_keyframe)."""
    sps_list: List[bytes] = []
    pps_list: List[bytes] = []
    avcc = bytearray()
    is_keyframe = False

    for nal in split_annexb_nals(data):
        if not nal:
            continue
        nal_type = nal[0] & 0x1F
        if nal_type == 7:
            sps_list.append(nal)
        elif nal_type == 8:
            pps_list.append(nal)
        elif nal_type == 9:
            # Skip Access Unit Delimiter for compact streaming
            continue
        else:
            if nal_type == 5:
                is_keyframe = True
            avcc.extend(struct.pack(">I", len(nal)))
            avcc.extend(nal)

    return sps_list, pps_list, bytes(avcc), is_keyframe


def avcc_to_annexb(payload: bytes) -> bytes:
    """Convert 4-byte length-prefixed AVCC H.264 NAL units to Annex-B byte stream."""
    out = bytearray()
    offset = 0
    total = len(payload)
    while offset + 4 <= total:
        nal_len = struct.unpack_from(">I", payload, offset)[0]
        offset += 4
        if nal_len == 0 or offset + nal_len > total:
            break
        out.extend(ANNEX_B_START_CODE)
        out.extend(payload[offset : offset + nal_len])
        offset += nal_len
    return bytes(out)


class PacketStreamParser:
    """Incremental TCP stream parser for IEUM packets."""

    def __init__(self) -> None:
        self._buffer = bytearray()

    def feed(self, chunk: bytes) -> Tuple[List[Tuple[PacketHeader, bytes]], bool]:
        """Append incoming bytes and return (packets, ok). ok=False means invalid header."""
        self._buffer.extend(chunk)
        packets: List[Tuple[PacketHeader, bytes]] = []

        while len(self._buffer) >= HEADER_SIZE:
            header = decode_header(memoryview(self._buffer)[:HEADER_SIZE])
            if header is None:
                return packets, False
            total_size = HEADER_SIZE + header.payload_length
            if len(self._buffer) < total_size:
                break
            payload = bytes(self._buffer[HEADER_SIZE:total_size]) if header.payload_length > 0 else b""
            del self._buffer[:total_size]
            packets.append((header, payload))

        return packets, True
