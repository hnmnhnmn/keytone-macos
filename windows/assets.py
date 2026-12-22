"""Makes the icon and the JPEG previews (Windows has no built-in WebP decoder). Needs Pillow."""
import glob, os
from PIL import Image

here = os.path.dirname(os.path.abspath(__file__))
out = f"{here}/obj/assets"
os.makedirs(f"{out}/previews", exist_ok=True)
for p in glob.glob(f"{here}/../Resources/previews/*.webp"):
    name = os.path.splitext(os.path.basename(p))[0]
    Image.open(p).convert("RGB").save(f"{out}/previews/{name}.jpg", quality=90)
Image.open(f"{here}/../Resources/AppIcon.icns").convert("RGBA").save(
    f"{out}/Keytone.ico", sizes=[(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 128, 256)])
print(len(os.listdir(f"{out}/previews")), "previews")
