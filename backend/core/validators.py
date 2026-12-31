"""Upload hone wali file ka size aur andar ka data check karta hai (sirf naam par bharosa nahi)."""
from django.core.exceptions import ValidationError

MB = 1024 * 1024
MAX_TEMPLATE_SIZE = 100 * MB
MAX_MUSIC_SIZE = 20 * MB


def _head(f):
    f.seek(0)
    head = f.read(16)
    f.seek(0)
    return head


def is_video(f):
    head = _head(f)
    # mp4 / mov / 3gp mein "ftyp" (purani mov mein moov/mdat), mkv / webm EBML se shuru hoti hain
    return head[4:8] in (b"ftyp", b"moov", b"mdat", b"wide", b"free") or head[:4] == b"\x1a\x45\xdf\xa3"


def is_audio(f):
    head = _head(f)
    return (head[:3] == b"ID3"                      # mp3
            or (len(head) > 1 and head[0] == 0xFF and head[1] & 0xE0 == 0xE0)  # mp3 / aac
            or head[4:8] == b"ftyp"                 # m4a
            or (head[:4] == b"RIFF" and head[8:12] == b"WAVE")
            or head[:4] == b"OggS")


def check(f, limit, looks_right, what):
    if f.size > limit:
        raise ValidationError({"file": f"{what} {limit // MB} MB se bari hai."})
    if not looks_right(f):
        raise ValidationError({"file": f"Ye asli {what.lower()} file nahi hai."})
