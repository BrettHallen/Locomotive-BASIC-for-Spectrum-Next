#!/usr/bin/env python3
"""Convert nexemu's PPM screenshots to PNG (needs Pillow)."""
import sys
from PIL import Image

for src in sys.argv[1:]:
    dst = src[:-4] + '.png' if src.endswith('.ppm') else src + '.png'
    Image.open(src).save(dst)
    print(dst)
