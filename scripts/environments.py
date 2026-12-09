# يحمّل صور 360 حقيقية (CC0) من polyhaven.com أثناء البناء
import json, subprocess, urllib.request, os

SCENES = {
    "beach": "ballito_rocky_beach",
    "sunrise": "salt_rock_beach_sunrise",
    "lake": "lake_pier",
    "stars": "qwantani_night",
    "hall": "ballroom",
}

def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "azawy-vision-build"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()

for name, asset in SCENES.items():
    path = f"Environments/{name}.jpg"
    if os.path.exists(path):  # صورتك الخاصة لها الأولوية
        continue
    info = json.loads(get(f"https://api.polyhaven.com/files/{asset}"))
    with open(path, "wb") as f:
        f.write(get(info["tonemapped"]["url"]))
    subprocess.run(["sips", "-z", "2048", "4096", "-s", "formatOptions", "80", path], check=True)
    print("OK", name, asset)
