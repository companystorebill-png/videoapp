"""Video ki awaaz se captions (Whisper). Library sirf zaroorat par load hoti hai."""
import os
from functools import lru_cache

from rest_framework.response import Response

from .api import OwnVideo

LANGUAGES = {"ur", "hi", "en"}

@lru_cache(maxsize=1)
def model():
    from faster_whisper import WhisperModel
    return WhisperModel(os.environ.get("CAPTION_MODEL", "small"), compute_type="int8")

def lines(segments, limit=6):
    """Lambe jumle chhoti captions mein: har caption mein zyada se zyada 6 lafz."""
    result = []
    for segment in segments:
        words = segment.words or []
        for i in range(0, len(words), limit):
            part = words[i:i + limit]
            text = "".join(w.word for w in part).strip()
            if text:
                result.append({"s": int(part[0].start * 1000), "e": int(part[-1].end * 1000), "t": text,
                               "w": [int(w.start * 1000) for w in part]})
    return result

class Captions(OwnVideo):
    def post(self, request, pk):
        video = self.get_object()
        language = request.data.get("language")
        try:
            segments, _ = model().transcribe(
                video.file.path,
                language=language if language in LANGUAGES else None,
                word_timestamps=True,
                vad_filter=True,
            )
            return Response({"captions": lines(segments)})
        except ImportError:
            return Response({"detail": "Server par faster-whisper install nahi hai."}, status=503)
        except Exception:
            return Response({"detail": "Is video ki awaaz se captions nahi ban sake."}, status=422)
