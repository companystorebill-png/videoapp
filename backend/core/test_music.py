import shutil
import tempfile

from django.contrib.auth.models import User
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import override_settings
from rest_framework.test import APITestCase

from .models import Music

MEDIA = tempfile.mkdtemp()


@override_settings(MEDIA_ROOT=MEDIA)
class MusicTests(APITestCase):
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(MEDIA, ignore_errors=True)
        super().tearDownClass()

    def setUp(self):
        self.user = User.objects.create_user("ali", password="x-test-pass-1")
        self.music = Music.objects.create(
            title="Dhun", file=SimpleUploadedFile("d.mp3", b"abc"))
        self.url = f"/api/music/{self.music.pk}/download/"

    def test_list_and_download(self):
        self.client.force_authenticate(self.user)
        self.assertEqual(self.client.get("/api/music/").data[0]["title"], "Dhun")
        r = self.client.get(self.url)
        self.assertEqual(b"".join(r.streaming_content), b"abc")
        self.assertIn("Dhun.mp3", r["Content-Disposition"])

    def test_login_required(self):
        self.assertEqual(self.client.get("/api/music/").status_code, 401)
        self.assertEqual(self.client.get(self.url).status_code, 401)

    def test_admin_add_page(self):
        User.objects.create_superuser("boss", password="x-test-pass-3")
        self.client.login(username="boss", password="x-test-pass-3")
        self.assertEqual(self.client.get("/admin/core/music/add/").status_code, 200)

    def test_delete_removes_file(self):
        storage, name = self.music.file.storage, self.music.file.name
        self.music.delete()
        self.assertFalse(storage.exists(name))
