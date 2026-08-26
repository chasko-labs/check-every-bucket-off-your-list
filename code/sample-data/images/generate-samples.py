#!/usr/bin/env python3
"""
Generate 10 sample PNG images for the Check Every Bucket Off Your List workshop.

Each image is a 64x48 pixel gradient with a distinct color palette, making them
visually distinguishable while keeping file sizes small (2-5KB each).

Usage:
    python3 generate-samples.py [output_directory]

If no output directory is specified, images are written to the current directory.
"""
import struct
import zlib
import os
import sys


# Image specifications — each maps to a manifest entry
IMAGE_SPECS = [
    {"id": "001", "name": "Golden sunset over mountain lake",       "r": 218, "g": 165, "b": 32},
    {"id": "002", "name": "Dense forest canopy from below",         "r": 34,  "g": 139, "b": 34},
    {"id": "003", "name": "Ocean waves crashing on rocky shore",    "r": 70,  "g": 130, "b": 180},
    {"id": "004", "name": "Lavender field at twilight",             "r": 178, "g": 102, "b": 178},
    {"id": "005", "name": "Urban skyline at dusk",                  "r": 210, "g": 105, "b": 30},
    {"id": "006", "name": "Tropical reef underwater",               "r": 64,  "g": 224, "b": 208},
    {"id": "007", "name": "Abstract red geometric pattern",         "r": 255, "g": 99,  "b": 71},
    {"id": "008", "name": "Misty mountain morning",                 "r": 119, "g": 136, "b": 153},
    {"id": "009", "name": "Sunflower field in full bloom",          "r": 255, "g": 215, "b": 0},
    {"id": "010", "name": "Night sky with aurora borealis",         "r": 75,  "g": 0,   "b": 130},
]

WIDTH = 64
HEIGHT = 48


def make_png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    """Create a properly formatted PNG chunk with CRC."""
    chunk = chunk_type + data
    crc = zlib.crc32(chunk) & 0xFFFFFFFF
    return struct.pack('>I', len(data)) + chunk + struct.pack('>I', crc)


def create_gradient_png(width: int, height: int, r: int, g: int, b: int, filepath: str):
    """
    Create a valid PNG file with a diagonal gradient effect.
    
    The gradient blends the base color from dark (top-left) to bright (bottom-right),
    creating a visually interesting pattern unique to each color.
    """
    # PNG file signature
    signature = b'\x89PNG\r\n\x1a\n'

    # IHDR: width, height, bit depth=8, color type=2 (RGB), compression=0, filter=0, interlace=0
    ihdr_data = struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)
    ihdr = make_png_chunk(b'IHDR', ihdr_data)

    # Generate pixel data with gradient
    raw_data = bytearray()
    for y in range(height):
        raw_data.append(0)  # Filter type: None (for each scanline)
        for x in range(width):
            # Diagonal gradient factor (0.0 at top-left, 1.0 at bottom-right)
            factor = ((x / width) + (y / height)) / 2.0
            
            # Apply gradient with slight color channel variation for visual interest
            px_r = int(r * (0.2 + 0.8 * factor))
            px_g = int(g * (0.15 + 0.85 * (1.0 - abs(factor - 0.5) * 2)))
            px_b = int(b * (0.3 + 0.7 * (1.0 - factor)))
            
            # Clamp to valid range
            raw_data.extend([
                min(255, max(0, px_r)),
                min(255, max(0, px_g)),
                min(255, max(0, px_b))
            ])

    # Compress and create IDAT chunk
    compressed = zlib.compress(bytes(raw_data), 9)
    idat = make_png_chunk(b'IDAT', compressed)

    # IEND chunk (empty)
    iend = make_png_chunk(b'IEND', b'')

    # Write the complete PNG file
    with open(filepath, 'wb') as f:
        f.write(signature + ihdr + idat + iend)


def main():
    # Determine output directory
    if len(sys.argv) > 1:
        output_dir = sys.argv[1]
    else:
        output_dir = os.getcwd()

    os.makedirs(output_dir, exist_ok=True)
    
    print(f"Generating {len(IMAGE_SPECS)} sample images in: {output_dir}")
    print("-" * 60)

    total_bytes = 0
    for spec in IMAGE_SPECS:
        filename = f"medialens-{spec['id']}.png"
        filepath = os.path.join(output_dir, filename)
        
        create_gradient_png(WIDTH, HEIGHT, spec['r'], spec['g'], spec['b'], filepath)
        
        size = os.path.getsize(filepath)
        total_bytes += size
        print(f"  ✓ {filename:24s} ({size:>5,} bytes) — {spec['name']}")

    print("-" * 60)
    print(f"  Total: {len(IMAGE_SPECS)} files, {total_bytes:,} bytes")
    print("  Done! ✓")


if __name__ == "__main__":
    main()
