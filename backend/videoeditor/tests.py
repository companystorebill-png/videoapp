import shutil
import tempfile

from django.contrib.auth.models import User
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import TestCase, override_settings

MEDIA = tempfile.mkdtemp()


@override_settings(MEDIA_ROOT=MEDIA, SECURE_SSL_REDIRECT=False)
class VideoEditorTests(TestCase):
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(MEDIA, ignore_errors=True)
        super().tearDownClass()

    def setUp(self):
        User.objects.create_user("vidali", password="Test-pass-9182")
        User.objects.create_user("vidsara", password="Test-pass-7364")

    def auth(self, name, password):
        r = self.client.post("/api/video/login/", {"username": name, "password": password},
                             content_type="application/json")
        self.assertEqual(r.status_code, 200, r.content)
        return {"HTTP_AUTHORIZATION": "Token " + r.json()["token"]}

    def test_flow(self):
        ali = self.auth("vidali", "Test-pass-9182")
        f = SimpleUploadedFile("a.mp4", b"123")
        self.assertEqual(self.client.post("/api/video/videos/", {"file": f}, **ali).status_code, 201)
        r = self.client.post("/api/video/projects/", {"title": "A", "edit_data": {}},
                             content_type="application/json", **ali)
        url = f"/api/video/projects/{r.json()['id']}/"
        body = {"title": "B", "edit_data": {}}
        self.assertEqual(self.client.patch(url, body, content_type="application/json", **ali).status_code, 200)
        sara = self.auth("vidsara", "Test-pass-7364")
        self.assertEqual(self.client.patch(url, body, content_type="application/json", **sara).status_code, 404)
        self.assertEqual(self.client.get("/api/video/music/", **ali).json(), [])

    def test_login_required(self):
        self.assertEqual(self.client.get("/api/video/music/").status_code, 401)
