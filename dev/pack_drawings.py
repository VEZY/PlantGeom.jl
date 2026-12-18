"""Reproduce the curated archive, keeping only the SMB files named in the catalogue."""
import argparse
import csv
import io
from pathlib import Path
import tarfile


def pack(directory, data):
    with (data / "amapsim.tsv").open(encoding="utf-8", newline="") as src:
        rows = csv.DictReader(src, delimiter="\t")
        names = sorted(r["name"] + ".smb" for r in rows if r["decision"] == "keep")
    if not names or len(set(names)) != len(names):
        raise ValueError("Empty selection or duplicate names")
    # A plain tar allows a direct seek into one drawing without unpacking the collection.
    output = io.BytesIO()
    with tarfile.open(fileobj=output, mode="w", format=tarfile.USTAR_FORMAT) as tar:
        for name in ["AMAPSim-LICENSE.md", *names]:
            if Path(name).name != name:
                raise ValueError(name)
            content = ((directory if name.endswith(".smb") else data) / name).read_bytes()
            entry = tarfile.TarInfo(name)
            entry.size = len(content)
            tar.addfile(entry, io.BytesIO(content))
    (data / "amapsim.tar").write_bytes(output.getvalue())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="directory containing the .smb files")
    pack(parser.parse_args().directory, Path(__file__).resolve().parents[1] / "data")
