import os

from django.contrib.auth.models import User
from django.core.validators import FileExtensionValidator
from django.http import FileResponse, Http404
from django.contrib.auth.password_validation import validate_password
from rest_framework import generics, permissions, serializers, viewsets
from rest_framework.authtoken.views import ObtainAuthToken
from rest_framework.throttling import AnonRateThrottle
from .models import Music, Project, Video, VideoTemplate
from .validators import is_video

class RegisterSerializer(serializers.ModelSerializer):
    password = serializers.CharField(write_only=True, validators=[validate_password])

    class Meta:
        model = User
        fields = ["username", "password"]

    def create(self, data):
        return User.objects.create_user(**data)

class Register(generics.CreateAPIView):
    serializer_class = RegisterSerializer
    authentication_classes = []
    permission_classes = [permissions.AllowAny]
    throttle_classes = [AnonRateThrottle]

class Login(ObtainAuthToken):
    throttle_classes = [AnonRateThrottle]

class ProjectSerializer(serializers.ModelSerializer):
    class Meta:
        model = Project
        fields = ["id", "title", "edit_data", "updated_at"]

class Projects(viewsets.ModelViewSet):
    serializer_class = ProjectSerializer

    def get_queryset(self):
        return Project.objects.filter(owner=self.request.user).order_by("-updated_at")

    def perform_create(self, serializer):
        serializer.save(owner=self.request.user)

MAX_VIDEO_SIZE = 200 * 1024 * 1024  # 200 MB

class VideoSerializer(serializers.ModelSerializer):
    file = serializers.FileField(
        write_only=True,
        validators=[FileExtensionValidator(["mp4", "mov", "mkv", "webm", "3gp"])],
    )

    class Meta:
        model = Video
        fields = ["id", "file", "original_name", "size", "created_at"]
        read_only_fields = ["original_name", "size", "created_at"]

    def validate_file(self, f):
        if f.size > MAX_VIDEO_SIZE:
            raise serializers.ValidationError("Video 200 MB se bari hai.")
        if not is_video(f):
            raise serializers.ValidationError("Ye asli video file nahi hai.")
        return f

class Videos(generics.ListCreateAPIView):
    serializer_class = VideoSerializer

    def get_queryset(self):
        return Video.objects.filter(owner=self.request.user).order_by("-created_at")

    def perform_create(self, serializer):
        f = serializer.validated_data["file"]
        serializer.save(owner=self.request.user, original_name=f.name[-255:], size=f.size)

class OwnVideo(generics.GenericAPIView):
    def get_queryset(self):
        return Video.objects.filter(owner=self.request.user)

class VideoDownload(OwnVideo):
    def get(self, request, pk):
        video = self.get_object()
        try:
            handle = video.file.open("rb")
        except FileNotFoundError:
            raise Http404("File server par mojood nahi.")
        return FileResponse(handle, as_attachment=True, filename=video.original_name)

class VideoDelete(generics.DestroyAPIView, OwnVideo):
    def perform_destroy(self, video):
        name, storage = video.file.name, video.file.storage
        video.delete()
        storage.delete(name)

class MusicSerializer(serializers.ModelSerializer):
    class Meta:
        model = Music
        fields = ["id", "title", "artist", "created_at"]

class MusicList(generics.ListAPIView):
    serializer_class = MusicSerializer
    queryset = Music.objects.order_by("title")

class MusicDownload(generics.GenericAPIView):
    queryset = Music.objects.all()

    def get(self, request, pk):
        music = self.get_object()
        try:
            handle = music.file.open("rb")
        except FileNotFoundError:
            raise Http404("File server par mojood nahi.")
        ext = os.path.splitext(music.file.name)[1]
        return FileResponse(handle, as_attachment=True, filename=music.title + ext)

class VideoTemplateSerializer(serializers.ModelSerializer):
    class Meta:
        model = VideoTemplate
        fields = ["id", "title"]

class VideoTemplateList(generics.ListAPIView):
    serializer_class = VideoTemplateSerializer
    queryset = VideoTemplate.objects.order_by("title")

class VideoTemplateDownload(generics.GenericAPIView):
    queryset = VideoTemplate.objects.all()

    def get(self, request, pk):
        template = self.get_object()
        try:
            handle = template.file.open("rb")
        except FileNotFoundError:
            raise Http404("File server par mojood nahi.")
        return FileResponse(handle, as_attachment=True, filename=f"template_{pk}.mp4")
