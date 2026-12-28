from django.urls import path

from . import views

urlpatterns = [
    path("login/", views.login),
    path("videos/", views.upload),
    path("projects/", views.project),
    path("projects/<int:pk>/", views.project),
    path("music/", views.music_list),
    path("music/<int:pk>/download/", views.music_download),
]
