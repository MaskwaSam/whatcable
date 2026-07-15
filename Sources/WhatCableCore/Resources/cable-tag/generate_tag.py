#!/usr/bin/env python3
"""Generate an editable FreeCAD cable-speed tag from parameters.json.

Run with FreeCAD 1.1+ (not the system Python):
  /Applications/FreeCAD.app/Contents/Resources/bin/freecadcmd generate_tag.py
"""

import json
import os
import sys
import traceback

import FreeCAD as App
import Draft
import MeshPart
import Part


JOB_DIR = os.path.dirname(os.path.realpath(__file__))
PARAMETERS_PATH = os.path.join(JOB_DIR, "parameters.json")
RESULT_PATH = os.path.join(JOB_DIR, "result.json")


def load_parameters():
    with open(PARAMETERS_PATH, "r", encoding="utf-8") as handle:
        params = json.load(handle)
    if params.get("schema") != 1:
        raise ValueError("Unsupported parameters.json schema")
    return params


def speed_badge(speed_mbps):
    if speed_mbps < 1000:
        return "%dM" % speed_mbps
    if speed_mbps % 1000 == 0:
        return "%dG" % (speed_mbps // 1000)
    return ("%.1fG" % (speed_mbps / 1000.0)).replace(".", "p")


def output_stem(params):
    suffix = "Rated" if params["evidence"] == "advertised_maximum" else "Tested"
    return "Cable-%s-%s" % (speed_badge(int(params["speed_mbps"])), suffix)


def find_font():
    override = os.environ.get("CORDREADER_TAG_FONT")
    candidates = [
        override,
        os.path.join(JOB_DIR, "assets", "TagFont.ttf"),
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/Library/Fonts/Arial Bold.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "C:/Windows/Fonts/arialbd.ttf",
    ]

    resource_dir = App.getResourceDir()
    candidates.extend([
        os.path.join(resource_dir, "Mod", "TechDraw", "Resources", "fonts", "osifont-lgpl3fe.ttf"),
        os.path.join(resource_dir, "Mod", "Draft", "Resources", "fonts", "osifont-lgpl3fe.ttf"),
    ])

    for candidate in candidates:
        if candidate and os.path.isfile(candidate):
            return candidate

    # FreeCAD distributions do not all put their bundled font in the same
    # subdirectory. Search only its Mod folder and stop at the first outline
    # font so the generator remains self-contained across official packages.
    mod_dir = os.path.join(resource_dir, "Mod")
    for root, _, files in os.walk(mod_dir):
        for filename in sorted(files):
            if filename.lower().endswith((".ttf", ".otf")):
                return os.path.join(root, filename)

    raise RuntimeError(
        "No outline font was found. Set CORDREADER_TAG_FONT to a .ttf or .otf file."
    )


def make_shape_string(doc, label, font_path, size):
    legacy = getattr(Draft, "makeShapeString", None)
    if legacy is not None:
        return legacy(String=label, FontFile=font_path, Size=size, Tracking=0)

    modern = getattr(Draft, "make_shapestring", None)
    if modern is None:
        raise RuntimeError("This FreeCAD build has no Draft ShapeString function")
    return modern(label, font_path, size, 0)


def add_parameter_sheet(doc, params):
    sheet = doc.addObject("Spreadsheet::Sheet", "Parameters")
    sheet.Label = "Cable tag parameters (mm)"
    rows = [
        ("Label", params["label"]),
        ("Evidence", params["evidence"]),
        ("Length", params["length_mm"]),
        ("Width", params["width_mm"]),
        ("Thickness", params["thickness_mm"]),
        ("Hole diameter", params["hole_diameter_mm"]),
        ("Text height", params["text_height_mm"]),
        ("Emboss depth", params["emboss_depth_mm"]),
    ]
    sheet.set("A1", "Parameter")
    sheet.set("B1", "Value")
    for index, (name, value) in enumerate(rows, start=2):
        sheet.set("A%d" % index, str(name))
        sheet.set("B%d" % index, str(value))
    return sheet


def build_tag(doc, params):
    label = str(params["label"]).strip()
    length = float(params["length_mm"])
    width = float(params["width_mm"])
    thickness = float(params["thickness_mm"])
    hole_diameter = float(params["hole_diameter_mm"])
    text_height = float(params["text_height_mm"])
    emboss = float(params["emboss_depth_mm"])

    if not label or len(label) > 24:
        raise ValueError("Label must contain 1-24 characters")
    if not (14 <= width <= 40 and 40 <= length <= 120 and length >= width + 22):
        raise ValueError("Plate dimensions are outside the supported range")
    if not (1.5 <= thickness <= 8):
        raise ValueError("Plate thickness is outside the supported range")
    if not (2 <= hole_diameter <= min(12, width - 4)):
        raise ValueError("String-hole diameter is outside the supported range")
    if not (3 <= text_height <= width - 5):
        raise ValueError("Text height does not fit inside the plate")
    if not (0.2 <= emboss <= 2):
        raise ValueError("Emboss depth is outside the supported range")

    add_parameter_sheet(doc, params)

    # Stadium-shaped blank: a rectangular bridge and two round ends.
    center = doc.addObject("Part::Box", "PlateCenter")
    center.Label = "Plate center"
    center.Length = length - width
    center.Width = width
    center.Height = thickness
    center.Placement.Base = App.Vector(width / 2.0, 0, 0)

    left = doc.addObject("Part::Cylinder", "PlateLeftEnd")
    left.Label = "Rounded left end"
    left.Radius = width / 2.0
    left.Height = thickness
    left.Placement.Base = App.Vector(width / 2.0, width / 2.0, 0)

    right = doc.addObject("Part::Cylinder", "PlateRightEnd")
    right.Label = "Rounded right end"
    right.Radius = width / 2.0
    right.Height = thickness
    right.Placement.Base = App.Vector(length - width / 2.0, width / 2.0, 0)

    blank = doc.addObject("Part::MultiFuse", "PlateBlank")
    blank.Label = "Rounded plate blank"
    blank.Shapes = [center, left, right]

    hole = doc.addObject("Part::Cylinder", "StringHole")
    hole.Label = "String hole"
    hole.Radius = hole_diameter / 2.0
    hole.Height = thickness + 0.4
    hole.Placement.Base = App.Vector(width / 2.0, width / 2.0, -0.2)

    pierced = doc.addObject("Part::Cut", "PiercedPlate")
    pierced.Label = "Plate with through-hole"
    pierced.Base = blank
    pierced.Tool = hole
    if hasattr(pierced, "Refine"):
        pierced.Refine = True

    font_path = find_font()
    text = make_shape_string(doc, label, font_path, text_height)
    text.Label = "Raised label: %s" % label
    doc.recompute()

    if text.Shape.isNull():
        raise RuntimeError("FreeCAD could not outline the label with %s" % font_path)

    # Fit long labels into the usable area while preserving their aspect ratio.
    available_width = length - width - 5.0
    available_height = width - 5.0
    bounds = text.Shape.BoundBox
    if bounds.XLength <= 0 or bounds.YLength <= 0:
        raise RuntimeError("The label produced empty font geometry")
    scale = min(1.0, available_width / bounds.XLength, available_height / bounds.YLength)
    if scale < 1.0:
        text.Size = max(3.0, text_height * scale)
        doc.recompute()
        bounds = text.Shape.BoundBox

    text_left = width + 1.5
    x = text_left - bounds.XMin
    y = ((width - bounds.YLength) / 2.0) - bounds.YMin
    text.Placement = App.Placement(
        App.Vector(x, y, thickness - 0.05),
        App.Rotation(),
    )
    doc.recompute()

    placed_bounds = text.Shape.BoundBox
    if placed_bounds.XMin < width - 0.01 or placed_bounds.XMax > length - 1.0 + 0.01:
        raise RuntimeError("The label does not fit between the hole and plate edge")

    raised = doc.addObject("Part::Extrusion", "RaisedText")
    raised.Label = "Raised speed text"
    raised.Base = text
    raised.Dir = App.Vector(0, 0, emboss + 0.05)
    raised.Solid = True

    fused = doc.addObject("Part::MultiFuse", "TagWithText")
    fused.Label = "Plate and raised text"
    fused.Shapes = [pierced, raised]
    doc.recompute()

    result = doc.addObject("Part::Feature", "PrintableTag")
    result.Label = "PRINT THIS - %s" % label
    result.Shape = fused.Shape.removeSplitter()
    result.addProperty("App::PropertyString", "PrintedLabel", "Cable Tag")
    result.PrintedLabel = label
    result.addProperty("App::PropertyString", "SpeedEvidence", "Cable Tag")
    result.SpeedEvidence = params["evidence"]
    result.addProperty("App::PropertyLength", "StringHoleDiameter", "Cable Tag")
    result.StringHoleDiameter = hole_diameter
    doc.recompute()

    for obj in [center, left, right, blank, hole, pierced, text, raised, fused]:
        if hasattr(obj, "ViewObject"):
            obj.ViewObject.Visibility = False

    return result, font_path, {
        "length_mm": length,
        "width_mm": width,
        "thickness_mm": thickness,
        "hole_diameter_mm": hole_diameter,
        "text_height_mm": float(text.Size),
        "emboss_depth_mm": emboss,
    }


def write_json(path, value):
    temporary = path + ".tmp"
    with open(temporary, "w", encoding="utf-8") as handle:
        json.dump(value, handle, indent=2, sort_keys=True)
        handle.write("\n")
    os.replace(temporary, path)


def main():
    params = load_parameters()
    stem = output_stem(params)
    output_base = os.environ.get("CORDREADER_OUTPUT_BASE", os.path.join(JOB_DIR, stem))
    fcstd_path = output_base + ".FCStd"
    step_path = output_base + ".step"
    stl_path = output_base + ".stl"

    doc = App.newDocument("CableSpeedTag")
    result, font_path, dimensions = build_tag(doc, params)

    shape = result.Shape
    if shape.isNull() or not shape.isValid():
        raise RuntimeError("Final tag shape is invalid")
    if len(shape.Solids) != 1:
        raise RuntimeError("Final tag must contain exactly one printable solid")

    # The centre of the string hole must remain outside the finished solid.
    hole_center = App.Vector(
        dimensions["width_mm"] / 2.0,
        dimensions["width_mm"] / 2.0,
        dimensions["thickness_mm"] / 2.0,
    )
    if shape.isInside(hole_center, 0.01, True):
        raise RuntimeError("The string hole is not fully cut through")

    doc.recompute()
    doc.saveAs(fcstd_path)
    Part.export([result], step_path)
    mesh = MeshPart.meshFromShape(
        Shape=shape,
        LinearDeflection=0.08,
        AngularDeflection=0.35,
        Relative=False,
    )
    mesh.write(stl_path)

    version = ".".join(str(part) for part in App.Version()[:3])
    report = {
        "status": "ok",
        "generator": "CordReader cable tag schema 1",
        "freecad_version": version,
        "font": font_path,
        "label": params["label"],
        "evidence": params["evidence"],
        "dimensions": dimensions,
        "valid_shape": True,
        "solid_count": len(shape.Solids),
        "outputs": {
            "freecad": os.path.basename(fcstd_path),
            "step": os.path.basename(step_path),
            "stl": os.path.basename(stl_path),
        },
    }
    write_json(RESULT_PATH, report)
    print("Generated %s" % fcstd_path)
    print("Generated %s" % step_path)
    print("Generated %s" % stl_path)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        write_json(RESULT_PATH, {
            "status": "error",
            "message": str(error),
            "traceback": traceback.format_exc(),
        })
        print("Cable tag generation failed: %s" % error, file=sys.stderr)
        raise
