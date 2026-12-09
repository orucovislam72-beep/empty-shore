#!/usr/bin/env python3
"""Переводит модели Kenney Survival Kit (CC0) с текстуры-палитры colormap.png на цвета материалов.

Каждый треугольник попадает в материал по клетке палитры, на которую указывает его UV
(«wood», «steel», «cloth»...). Текстура и UV из файла убираются: в игре модели сводятся в одну
поверхность с цветами вершин (WorldMeshes.add_model), а цвет берётся из палитры игры по имени материала.

    python3 tools/assets/bake_colormap.py <colormap.png> <out_dir> <model.glb>...

Нужен Pillow. Запускать только при обновлении моделей; результат лежит в assets/models/survival.
"""
import json
import struct
import sys
from pathlib import Path

from PIL import Image

# Полосы палитры Kenney: две колонки по 32 px на цвет, верхний ряд y 256..383, нижний 384..511.
TOP = ["green", "yellow", "orange", "red", "blue", "sky", "purple", "black"]
BOTTOM = ["dark", "grey", "steel", "white", "clay", "wood", "tan", "cream"]


def category(img: Image.Image, u: float, v: float) -> str:
    x = min(max(int(u * img.width), 0), img.width - 1)
    y = min(max(int(v * img.height), 0), img.height - 1)
    col = x * 16 // img.width // 2
    if y < img.height // 2:
        return "black"
    return (TOP if y < img.height * 3 // 4 else BOTTOM)[col]


def read_glb(path: Path):
    b = path.read_bytes()
    jlen = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + jlen])
    rest = b[20 + jlen:]
    blen = struct.unpack("<I", rest[0:4])[0]
    return j, bytearray(rest[8:8 + blen])


def acc_data(j, binc, ai, comps, fmt):
    a = j["accessors"][ai]
    bv = j["bufferViews"][a["bufferView"]]
    off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    size = struct.calcsize("<" + fmt)
    stride = bv.get("byteStride", size * comps)
    out = []
    for i in range(a["count"]):
        out.append(struct.unpack_from("<" + fmt * comps, binc, off + i * stride))
    return out


def index_fmt(j, ai):
    return {5121: "B", 5123: "H", 5125: "I"}[j["accessors"][ai]["componentType"]]


def bake(img: Image.Image, src: Path, dst: Path) -> None:
    j, binc = read_glb(src)
    rgb = img.convert("RGB")
    sums: dict = {}
    for mesh in j["meshes"]:
        prims = []
        for p in mesh["primitives"]:
            uv = acc_data(j, binc, p["attributes"]["TEXCOORD_0"], 2, "f")
            idx = [t[0] for t in acc_data(j, binc, p["indices"], 1, index_fmt(j, p["indices"]))]
            groups: dict = {}
            for t in range(0, len(idx), 3):
                tri = idx[t:t + 3]
                u = sum(uv[k][0] for k in tri) / 3.0
                v = sum(uv[k][1] for k in tri) / 3.0
                cat = category(img, u, v)
                groups.setdefault(cat, []).extend(tri)
                px = rgb.getpixel((min(int(u * img.width), img.width - 1), min(int(v * img.height), img.height - 1)))
                s = sums.setdefault(cat, [0, 0, 0, 0])
                for c in range(3):
                    s[c] += px[c]
                s[3] += 1
            attrs = {k: v for k, v in p["attributes"].items() if k in ("POSITION", "NORMAL")}
            for cat, tris in sorted(groups.items()):
                while len(binc) % 4:
                    binc.append(0)
                off = len(binc)
                binc.extend(struct.pack("<%dI" % len(tris), *tris))
                j["bufferViews"].append({"buffer": 0, "byteOffset": off, "byteLength": len(tris) * 4, "target": 34963})
                j["accessors"].append({"bufferView": len(j["bufferViews"]) - 1, "componentType": 5125, "count": len(tris), "type": "SCALAR"})
                prims.append({"attributes": attrs, "indices": len(j["accessors"]) - 1, "material": cat})
        mesh["primitives"] = prims
    cats = sorted(sums)
    j["materials"] = []
    for cat in cats:
        s = sums[cat]
        color = [round((s[c] / s[3] / 255.0) ** 2.2, 4) for c in range(3)] + [1.0]
        j["materials"].append({"name": cat, "pbrMetallicRoughness": {"baseColorFactor": color, "metallicFactor": 0.0, "roughnessFactor": 1.0}})
    for mesh in j["meshes"]:
        for p in mesh["primitives"]:
            p["material"] = cats.index(p["material"])
    for k in ("images", "textures", "samplers"):
        j.pop(k, None)
    j.pop("extensionsUsed", None)
    j.pop("extensionsRequired", None)
    j["buffers"] = [{"byteLength": len(binc)}]
    while len(binc) % 4:
        binc.append(0)
    js = json.dumps(j, separators=(",", ":")).encode()
    js += b" " * ((4 - len(js) % 4) % 4)
    total = 12 + 8 + len(js) + 8 + len(binc)
    out = struct.pack("<III", 0x46546C67, 2, total) + struct.pack("<II", len(js), 0x4E4F534A) + js
    out += struct.pack("<II", len(binc), 0x004E4942) + bytes(binc)
    dst.write_bytes(out)
    print(dst.name, {c: sums[c][3] for c in cats})


def main() -> None:
    img = Image.open(sys.argv[1])
    out = Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    for f in sys.argv[3:]:
        bake(img, Path(f), out / Path(f).name)


if __name__ == "__main__":
    main()
