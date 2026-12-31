from django.conf import settings
from django.core.validators import FileExtensionValidator
from django.db import models
from django.db.models.signals import post_delete
from django.dispatch import receiver

from .validators import MAX_MUSIC_SIZE, MAX_TEMPLATE_SIZE, check, is_audio, is_video

class Project(models.Model):
    owner = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    title = models.CharField(max_length=120)
    edit_data = models.JSONField(default=dict, blank=True)  # trim, text, music
    updated_at = models.DateTimeField(auto_now=True)

class Video(models.Model):
    owner = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
    file = models.FileField(upload_to="videos/%Y/%m/")
    original_name = models.CharField(max_length=255)
    size = models.PositiveBigIntegerField()
    created_at = models.DateTimeField(auto_now_add=True)

class Music(models.Model):
    title = models.CharField(max_length=120)
    artist = models.CharField(max_length=120, blank=True)
    file = models.FileField(
        upload_to="music/",
        validators=[FileExtensionValidator(["mp3", "m4a", "aac", "wav", "ogg"])],
    )
    created_at = models.DateTimeField(auto_now_add=True)

    def clean(self):
        if self.file and not self.file._committed:  # sirf nayi upload
            check(self.file, MAX_MUSIC_SIZE, is_audio, "Audio")

    def __str__(self):
        return self.title

class VideoTemplate(models.Model):
    """Hari (green) jagah wali video jis mein user ki picture lagti hai."""
    title = models.CharField(max_length=120)
    file = models.FileField(upload_to="templates/", validators=[FileExtensionValidator(["mp4"])])
    created_at = models.DateTimeField(auto_now_add=True)

    def clean(self):
        if self.file and not self.file._committed:
            check(self.file, MAX_TEMPLATE_SIZE, is_video, "Video")

    def __str__(self):
        return self.title

@receiver(post_delete, sender=VideoTemplate)
@receiver(post_delete, sender=Music)
def delete_music_file(sender, instance, **kwargs):
    instance.file.delete(save=False)
