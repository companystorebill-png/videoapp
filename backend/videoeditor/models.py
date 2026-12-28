import os
import uuid

from django.conf import settings
from django.core.validators import FileExtensionValidator
from django.db import models


def _random_name(folder, filename):
    # /media/ khula hai, is liye file ka naam andaze se na mile
    return f"{folder}/{uuid.uuid4().hex}{os.path.splitext(filename)[1].lower()}"


def video_path(instance, filename):
    return _random_name("videoeditor/videos", filename)


def music_path(instance, filename):
    return _random_name("videoeditor/music", filename)


class VideoUpload(models.Model):
    owner = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+")
    file = models.FileField(upload_to=video_path)
    created_at = models.DateTimeField(auto_now_add=True)


class VideoProject(models.Model):
    owner = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+")
    title = models.CharField(max_length=120)
    edit_data = models.JSONField(default=dict, blank=True)
    updated_at = models.DateTimeField(auto_now=True)


class MusicTrack(models.Model):
    title = models.CharField(max_length=120)
    file = models.FileField(
        upload_to=music_path,
        validators=[FileExtensionValidator(["mp3", "m4a", "aac", "wav", "ogg"])],
    )

    def __str__(self):
        return self.title
