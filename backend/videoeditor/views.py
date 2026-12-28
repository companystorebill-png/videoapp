"""Video editor app ki API. Login: shop ke mojooda username/password."""
import json
from functools import wraps

from django.contrib.auth import authenticate, get_user_model
from django.core import signing
from django.http import FileResponse, Http404, JsonResponse
from django.utils.crypto import constant_time_compare
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_http_methods

from .models import MusicTrack, VideoProject, VideoUpload

SALT = "videoeditor.token"
TOKEN_AGE = 30 * 24 * 3600
MAX_VIDEO_SIZE = 200 * 1024 * 1024
VIDEO_TYPES = (".mp4", ".mov", ".mkv", ".webm", ".3gp")


def error(message, status=400):
    return JsonResponse({"message": message}, status=status)


def read_json(request):
    try:
        data = json.loads(request.body or b"{}")
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def token_user(request):
    kind, _, token = request.headers.get("Authorization", "").partition(" ")
    if kind != "Token":
        return None
    try:
        pk, stamp = signing.loads(token, salt=SALT, max_age=TOKEN_AGE)
    except (signing.BadSignature, ValueError, TypeError):
        return None
    user = get_user_model().objects.filter(pk=pk, is_active=True).first()
    # password badalte hi purana token band
    if user and constant_time_compare(stamp, user.get_session_auth_hash()):
        return user
    return None


def token_required(view):
    @wraps(view)
    def wrapper(request, *args, **kwargs):
        request.video_user = token_user(request)
        if request.video_user is None:
            return error("Dobara login karein.", 401)
        return view(request, *args, **kwargs)
    return csrf_exempt(wrapper)


@csrf_exempt
@require_http_methods(["POST"])
def login(request):
    data = read_json(request)
    user = authenticate(request, username=data.get("username"), password=data.get("password"))
    if user is None:
        return error("Username ya password ghalat hai.")
    token = signing.dumps([user.pk, user.get_session_auth_hash()], salt=SALT)
    return JsonResponse({"token": token})


@token_required
@require_http_methods(["POST"])
def upload(request):
    f = request.FILES.get("file")
    if f is None or not f.name.lower().endswith(VIDEO_TYPES):
        return error("Video file bhejein.")
    if f.size > MAX_VIDEO_SIZE:
        return error("Video 200 MB se bari hai.")
    video = VideoUpload.objects.create(owner=request.video_user, file=f)
    return JsonResponse({"id": video.pk}, status=201)


@token_required
@require_http_methods(["POST", "PATCH"])
def project(request, pk=None):
    data = read_json(request)
    title = str(data.get("title") or "").strip()[:120]
    edit_data = data.get("edit_data")
    if not title or not isinstance(edit_data, dict):
        return error("title aur edit_data zaroori hain.")
    if request.method == "POST" and pk is None:
        item = VideoProject(owner=request.video_user)
    elif request.method == "PATCH" and pk is not None:
        item = VideoProject.objects.filter(pk=pk, owner=request.video_user).first()
        if item is None:
            return error("Project nahi mila.", 404)
    else:
        return error("Method ghalat hai.", 405)
    item.title, item.edit_data = title, edit_data
    item.save()
    return JsonResponse({"id": item.pk})


@token_required
@require_http_methods(["GET"])
def music_list(request):
    return JsonResponse(list(MusicTrack.objects.order_by("title").values("id", "title")), safe=False)


@token_required
@require_http_methods(["GET"])
def music_download(request, pk):
    track = MusicTrack.objects.filter(pk=pk).first()
    if track is None:
        raise Http404
    try:
        return FileResponse(track.file.open("rb"), as_attachment=True)
    except FileNotFoundError:
        raise Http404
