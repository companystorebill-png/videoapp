"""Template video ki purani pic ko har frame mein hare rang se bharta hai.

    python manage.py green_template input.mp4 output.mp4 --corners "x,y x,y x,y x,y"

Kone pehle frame ki pic ke: upar-baen, upar-daen, neeche-daen, neeche-baen (pixels).
Kone maloom karne ke liye:  --save-frame frame.jpg
Ya Gemini se khud dhoondwayen (GEMINI_API_KEY environment mein):  --auto
"""
import base64
import json
import os
import shutil
import subprocess
import tempfile
import urllib.error
import urllib.request

from django.core.management.base import BaseCommand, CommandError


def gemini_corners(jpeg, width, height):
    """Gemini se pehle frame ki pic ke char kone (pixels mein) poochta hai."""
    key = os.environ.get("GEMINI_API_KEY")
    if not key:
        raise CommandError('Pehle key lagayein: export GEMINI_API_KEY="..."')
    model = os.environ.get("GEMINI_MODEL", "gemini-3.8-flash")
    prompt = ("This is a frame of a video template. Find the single inserted photograph that a user "
              "would replace with their own picture. Reply only with JSON "
              '{"corners": [[y,x],[y,x],[y,x],[y,x]]} in the order top-left, top-right, bottom-right, '
              "bottom-left of the photo, each value normalized 0-1000.")
    body = {"contents": [{"parts": [
                {"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(jpeg).decode()}},
                {"text": prompt}]}],
            "generationConfig": {"responseMimeType": "application/json"}}
    request = urllib.request.Request(
        f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "x-goog-api-key": key})
    try:
        with urllib.request.urlopen(request, timeout=90) as response:
            reply = json.load(response)
    except urllib.error.HTTPError as error:
        raise CommandError(f"Gemini error {error.code}: {error.read().decode(errors='replace')[:400]}")
    except urllib.error.URLError as error:
        raise CommandError(f"Gemini tak nahi pahunche: {error.reason}")
    try:
        parts = reply["candidates"][0]["content"]["parts"]
        found = json.loads("".join(p.get("text", "") for p in parts))["corners"]
        corners = [(float(x) * width / 1000, float(y) * height / 1000) for y, x in found]
        assert len(corners) == 4
    except (KeyError, IndexError, TypeError, ValueError, AssertionError):
        raise CommandError("Gemini se kone samajh nahi aaye. --corners khud dein")
    return corners


class Command(BaseCommand):
    help = "Template ki pic wali jagah ko hara karta hai"

    def add_arguments(self, parser):
        parser.add_argument("input")
        parser.add_argument("output", nargs="?")
        parser.add_argument("--corners")
        parser.add_argument("--auto", action="store_true", help="kone Gemini se")
        parser.add_argument("--start", type=float, default=0, help="second jahan pic poori nazar aati hai")
        parser.add_argument("--save-frame")

    def handle(self, *args, **o):
        try:
            import cv2
            import numpy as np
        except ImportError:
            raise CommandError("OpenCV nahi mila: pip install opencv-python-headless numpy")

        video = cv2.VideoCapture(o["input"])
        fps = video.get(cv2.CAP_PROP_FPS) or 25
        first_at = int(o["start"] * fps)
        video.set(cv2.CAP_PROP_POS_FRAMES, first_at)
        ok, first = video.read()
        if not ok:
            raise CommandError("Video nahi khuli ya --start video se bahar hai")
        if o["save_frame"]:
            cv2.imwrite(o["save_frame"], first)
            self.stdout.write(f"Frame save: {o['save_frame']} ({first.shape[1]}x{first.shape[0]})")
            return
        if not o["output"] or not (o["corners"] or o["auto"]):
            raise CommandError("output ke saath --auto ya --corners dein")
        if o["auto"] and not o["corners"]:
            jpeg = cv2.imencode(".jpg", first)[1].tobytes()
            auto = gemini_corners(jpeg, first.shape[1], first.shape[0])
            o["corners"] = " ".join(f"{x:.0f},{y:.0f}" for x, y in auto)
            self.stdout.write(f'Gemini ke kone: --corners "{o["corners"]}"')
        try:
            quad = np.float32([[float(v) for v in p.split(",")] for p in o["corners"].split()]).reshape(4, 1, 2)
        except ValueError:
            raise CommandError('--corners aise dein: "100,200 500,200 500,800 100,800"')

        # sirf purani pic ke andar ke nishan pehchan ke liye
        sift = cv2.SIFT_create(nfeatures=2000, contrastThreshold=0.01)
        mask = np.zeros(first.shape[:2], np.uint8)
        cv2.fillConvexPoly(mask, quad.astype(np.int32), 255)
        points, marks = sift.detectAndCompute(cv2.cvtColor(first, cv2.COLOR_BGR2GRAY), mask)
        if marks is None or len(points) < 12:
            raise CommandError("Is pic mein pehchanne layak tafseel bohat kam hai")

        matcher = cv2.BFMatcher()
        silent = tempfile.NamedTemporaryFile(suffix=".mp4", delete=False).name
        size = (first.shape[1], first.shape[0])
        out = cv2.VideoWriter(silent, cv2.VideoWriter_fourcc(*"mp4v"), fps, size)
        video = cv2.VideoCapture(o["input"])
        total = found = 0
        while True:
            ok, frame = video.read()
            if not ok:
                break
            total += 1
            here, here_marks = sift.detectAndCompute(cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY), None)
            if here_marks is not None and len(here) >= 12:
                pairs = matcher.knnMatch(marks, here_marks, k=2)
                good = [a for a, b in (p for p in pairs if len(p) == 2) if a.distance < 0.75 * b.distance]
                if len(good) >= 12:
                    src = np.float32([points[m.queryIdx].pt for m in good])
                    dst = np.float32([here[m.trainIdx].pt for m in good])
                    matrix, inliers = cv2.findHomography(src, dst, cv2.RANSAC, 3)
                    if matrix is not None and inliers.sum() >= 10:
                        moved = cv2.perspectiveTransform(quad, matrix)
                        if cv2.isContourConvex(moved.astype(np.int32)):
                            cv2.fillConvexPoly(frame, moved.astype(np.int32), (0, 255, 0))
                            found += 1
            out.write(frame)
        out.release()

        # asal awaz wapas lagayein aur H.264 mp4 banayein
        if shutil.which("ffmpeg"):
            done = subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", silent, "-i", o["input"],
                                   "-map", "0:v", "-map", "1:a?", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                                   "-c:a", "aac", "-shortest", o["output"]])
            os.remove(silent)
            if done.returncode:
                raise CommandError("ffmpeg se video nahi bani")
        else:
            shutil.move(silent, o["output"])
            self.stdout.write("ffmpeg nahi mila: video bina awaz ke bani hai")
        self.stdout.write(f"{found}/{total} frames mein pic mili. Output: {o['output']}")
