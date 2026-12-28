from django.contrib import admin

from .models import Music


@admin.register(Music)
class MusicAdmin(admin.ModelAdmin):
    list_display = ["title", "artist", "created_at"]
    search_fields = ["title", "artist"]
