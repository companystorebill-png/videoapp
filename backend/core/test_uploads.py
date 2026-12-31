from django.core.exceptions import ValidationError
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import SimpleTestCase

from .models import Music, VideoTemplate


class UploadCheckTests(SimpleTestCase):
    def test_admin_uploads(self):
        VideoTemplate(title="t", file=SimpleUploadedFile("a.mp4", b"\x00\x00\x00\x18ftypmp42")).clean()
        Music(title="m", file=SimpleUploadedFile("a.mp3", b"ID3\x04data")).clean()
        for item in (VideoTemplate(title="t", file=SimpleUploadedFile("a.mp4", b"virus")),
                     Music(title="m", file=SimpleUploadedFile("a.mp3", b"virus"))):
            with self.assertRaises(ValidationError):
                item.clean()
