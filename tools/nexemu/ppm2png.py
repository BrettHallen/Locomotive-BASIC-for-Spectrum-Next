#!/usr/bin/env python3
# Created with Claude Opus 5.5
# Guided by Brett Hallen, Dec 2026
"""Convert nexemu's PPM screenshots to PNG (needs Pillow)."""
import sys
from PIL import Image

for src in sys.argv[1:]:
    dst = src[:-4] + '.png' if src.endswith('.ppm') else src + '.png'
    Image.open(src).save(dst)
    print(dst)
