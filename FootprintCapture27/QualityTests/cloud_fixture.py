"""Synthetic capture for testing source selection. No actual field data."""
import math
import pathlib
import sys
import zipfile


def write_cloud(path, width, height, include_cost):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w") as output:
        print("ply", "format ascii 1.0", f"element vertex {width * height}",
              "property float x", "property float y", "property float z",
              "property uchar red", "property uchar green", "property uchar blue",
              sep="\n", file=output)
        if include_cost:
            print("property float cost", file=output)
        print("end_header", file=output)
        for x in range(width):
            for y in range(height):
                z = math.sin(8 * x / width) * math.cos(8 * y / height)
                # A nearly horizontal scan must open from above, not edge-on.
                xyz = (x / width, z / 50, y / width) if include_cost else (x / width, y / width, z / 10)
                print(f"{xyz[0]:.5f} {xyz[1]:.6f} {xyz[2]:.5f} "
                      f"{40 + 160*x//width} {180 + int(50*z)} 240"
                      + (" 1" if include_cost else ""), file=output)


folder = pathlib.Path(sys.argv[1])
write_cloud(folder / "ultra_high_density_pointcloud.ply", 80, 80, False)
run = folder / "Checkpoint" / "1234abcd-1111-2222-3333-444444444444"
write_cloud(run / "point_cloud.ply", 800, 500, True)
# Only the archive header is consumed in this test. This is not a renderable model.
(folder / "Models").mkdir(exist_ok=True)
with zipfile.ZipFile(folder / "Models" / "model-mobile.usdz", "w") as archive:
    archive.writestr("baked_mesh_1234abcd.usdc", b"test fixture")
