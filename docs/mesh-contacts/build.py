"""Write the two PlantGeom iframes and optional standalone French versions."""
import argparse
import json
from pathlib import Path

import build_tips
import build_view


def build(organs, runs, output, french=None):
    canopy = runs / "canopy.json"
    data = build_view.build_data(json.loads(canopy.read_text()), organs)
    renderer = build_view.add_canopy(data, organs, canopy)
    tips = json.loads((runs / "tips.json").read_text())
    output.mkdir(exist_ok=True, parents=True)
    (output / "pivots.html").write_text(build_view.page(data, "en", renderer), encoding="utf-8")
    (output / "index.html").write_text(build_tips.render(tips, "en", False), encoding="utf-8")
    if french:
        french.mkdir(exist_ok=True, parents=True)
        (french / "Rubi-Compromis-3D.html").write_text(
            build_view.page(data, "fr", renderer), encoding="utf-8")
        (french / "Rubi-Flexion-Reglages-3D.html").write_text(
            build_tips.render(tips, "fr", True), encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("organs", type=Path)
    parser.add_argument("runs", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--french", type=Path)
    args = parser.parse_args()
    build(args.organs, args.runs, args.output, args.french)
