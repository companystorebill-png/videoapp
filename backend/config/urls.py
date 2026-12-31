from django.contrib import admin
from django.urls import include, path
from rest_framework.routers import DefaultRouter
from core.captions import Captions
from core.api import Login, MusicDownload, MusicList, Projects, Register, VideoDelete, VideoDownload, Videos, VideoTemplateDownload, VideoTemplateList

router = DefaultRouter()
router.register("projects", Projects, basename="project")
urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/music/", MusicList.as_view()),
    path("api/music/<int:pk>/download/", MusicDownload.as_view()),
    path("api/templates/", VideoTemplateList.as_view()),
    path("api/templates/<int:pk>/download/", VideoTemplateDownload.as_view()),
    path("api/register/", Register.as_view()),
    path("api/login/", Login.as_view()),
    path("api/videos/", Videos.as_view()),
    path("api/videos/<int:pk>/", VideoDelete.as_view()),
    path("api/videos/<int:pk>/download/", VideoDownload.as_view()),
    path("api/videos/<int:pk>/captions/", Captions.as_view()),
    path("api/", include(router.urls)),
]
