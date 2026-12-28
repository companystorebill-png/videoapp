from django.contrib.auth.models import User
from rest_framework.test import APITestCase

from .models import Project


class ProjectUpdateDeleteTests(APITestCase):
    def setUp(self):
        self.ali = User.objects.create_user("ali", password="x-test-pass-1")
        self.sara = User.objects.create_user("sara", password="x-test-pass-2")
        self.project = Project.objects.create(owner=self.ali, title="Purana")
        self.url = f"/api/projects/{self.project.pk}/"
        self.client.force_authenticate(self.ali)

    def test_update(self):
        data = {"title": "Naya", "edit_data": {"trim": [0, 5]}}
        r = self.client.patch(self.url, data, format="json")
        self.assertEqual(r.status_code, 200)
        self.project.refresh_from_db()
        self.assertEqual(self.project.title, "Naya")
        self.assertEqual(self.project.edit_data, {"trim": [0, 5]})

    def test_full_update(self):
        r = self.client.put(self.url, {"title": "PUT wala"}, format="json")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.data["title"], "PUT wala")

    def test_delete(self):
        self.assertEqual(self.client.delete(self.url).status_code, 204)
        self.assertFalse(Project.objects.filter(pk=self.project.pk).exists())

    def test_other_user_blocked(self):
        self.client.force_authenticate(self.sara)
        self.assertEqual(self.client.get(self.url).status_code, 404)
        r = self.client.patch(self.url, {"title": "Hack"}, format="json")
        self.assertEqual(r.status_code, 404)
        r = self.client.put(self.url, {"title": "Hack"}, format="json")
        self.assertEqual(r.status_code, 404)
        self.assertEqual(self.client.delete(self.url).status_code, 404)
        self.project.refresh_from_db()
        self.assertEqual(self.project.title, "Purana")

    def test_login_required(self):
        client = self.client_class()
        self.assertEqual(client.delete(self.url).status_code, 401)
        self.assertTrue(Project.objects.filter(pk=self.project.pk).exists())
