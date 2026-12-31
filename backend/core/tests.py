import shutil
import tempfile
from unittest.mock import patch

from django.contrib.auth.models import User
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import override_settings
from rest_framework.test import APITestCase

from .models import Video

MEDIA = tempfile.mkdtemp()
DATA = b"\x00\x00\x00\x18ftypmp42"  # mp4 ka shuru


@override_settings(MEDIA_ROOT=MEDIA)
class VideoTests(APITestCase):
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(MEDIA, ignore_errors=True)
        super().tearDownClass()

    def setUp(self):
        self.ali = User.objects.create_user("ali", password="x-test-pass-1")
        self.sara = User.objects.create_user("sara", password="x-test-pass-2")
        self.client.force_authenticate(self.ali)

    def upload(self, name="a.mp4", data=DATA):
        f = SimpleUploadedFile(name, data, content_type="video/mp4")
        return self.client.post("/api/videos/", {"file": f}, format="multipart")

    def test_upload_and_list(self):
        r = self.upload()
        self.assertEqual(r.status_code, 201)
        self.assertEqual(r.data["size"], len(DATA))
        self.assertEqual(len(self.client.get("/api/videos/").data), 1)

    def test_owner_only(self):
        self.upload()
        self.client.force_authenticate(self.sara)
        self.assertEqual(self.client.get("/api/videos/").data, [])

    def test_login_required(self):
        self.client = self.client_class()  # bina login wala client
        self.assertEqual(self.client.get("/api/videos/").status_code, 401)
        self.assertEqual(self.upload().status_code, 401)

    def test_wrong_type(self):
        self.assertEqual(self.upload("a.txt").status_code, 400)

    def test_fake_video(self):
        self.assertEqual(self.upload(data=b"ye video nahi hai").status_code, 400)

    def test_too_big(self):
        with patch("core.api.MAX_VIDEO_SIZE", 4):
            self.assertEqual(self.upload().status_code, 400)

    def test_download(self):
        pk = self.upload().data["id"]
        r = self.client.get(f"/api/videos/{pk}/download/")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(b"".join(r.streaming_content), DATA)
        self.assertIn("a.mp4", r["Content-Disposition"])

    def test_delete_removes_file(self):
        pk = self.upload().data["id"]
        video = Video.objects.get(pk=pk)
        storage, name = video.file.storage, video.file.name
        self.assertEqual(self.client.delete(f"/api/videos/{pk}/").status_code, 204)
        self.assertFalse(Video.objects.filter(pk=pk).exists())
        self.assertFalse(storage.exists(name))

    def test_other_user_blocked(self):
        pk = self.upload().data["id"]
        self.client.force_authenticate(self.sara)
        self.assertEqual(self.client.get(f"/api/videos/{pk}/download/").status_code, 404)
        self.assertEqual(self.client.delete(f"/api/videos/{pk}/").status_code, 404)
        self.assertTrue(Video.objects.filter(pk=pk).exists())
