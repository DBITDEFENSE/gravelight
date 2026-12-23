"""build/icon.icns, the launcher's (and the game's) icon on a Mac.

    python -I launcher/tools/mac_icon.py <artwork.png> [launcher/build/icon.icns]

The artwork is a square picture of at least 824 px with its corners already rounded: the game's vector icon
(gravelight/ui/wordmark/claude_zombies_icon.svg, corner radius 115 of 512) rendered large. Apple's grid puts the
artwork at 824 of 1024 px, so the icon has the size of its neighbours in the Dock.
"""
import io
import struct
import sys

from PIL import Image

# the block types every macOS since 10.7 reads: (type, pixels). Names with @2x are the same pictures for Retina screens.
BLOCKS = [("icp4", 16), ("ic11", 32), ("icp5", 32), ("ic12", 64), ("ic07", 128), ("ic13", 256), ("ic08", 256), ("ic14", 512), ("ic09", 512), ("ic10", 1024)]


def main():
    art = Image.open(sys.argv[1]).convert("RGBA")
    out = sys.argv[2] if len(sys.argv) > 2 else "launcher/build/icon.icns"
    if art.width != art.height or art.width < 824:
        sys.exit("the artwork must be square and at least 824 px, not %dx%d" % art.size)
    master = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    master.paste(art.resize((824, 824), Image.LANCZOS), (100, 100))
    pngs = {}
    for _, px in BLOCKS:
        if px not in pngs:
            b = io.BytesIO()
            (master if px == 1024 else master.resize((px, px), Image.LANCZOS)).save(b, "PNG", optimize=True)
            pngs[px] = b.getvalue()
    body = b"".join(t.encode() + struct.pack(">I", 8 + len(pngs[px])) + pngs[px] for t, px in BLOCKS)
    with open(out, "wb") as f:
        f.write(b"icns" + struct.pack(">I", 8 + len(body)) + body)
    print("%s: %d bytes, %d pictures" % (out, 8 + len(body), len(BLOCKS)))


if __name__ == "__main__":
    main()
