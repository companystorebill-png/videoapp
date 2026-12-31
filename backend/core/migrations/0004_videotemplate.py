import django.core.validators
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("core", "0003_music")]

    operations = [
        migrations.CreateModel(
            name="VideoTemplate",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("title", models.CharField(max_length=120)),
                ("file", models.FileField(upload_to="templates/", validators=[django.core.validators.FileExtensionValidator(["mp4"])])),
                ("created_at", models.DateTimeField(auto_now_add=True)),
            ],
        ),
    ]
