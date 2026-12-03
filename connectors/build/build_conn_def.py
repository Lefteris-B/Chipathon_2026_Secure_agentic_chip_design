"""Build gf180 power-connector cells (vdd_conn / vss_conn) from a padframe DEF template.

Template-driven variant of ``build_conn.py``. That script hard-codes the D
variant's west-edge bands; this one reads the VDD/VSS Metal2 pin rects from the
organizer's ``FP_DEF_TEMPLATE`` DEF and works for any edge. It was written for
the D10 **EV2** block (1005 x 605 um), where both power pins sit on the north
edge.

Geometry, per power net (cell-local coordinates, um):

* **Metal2:** one strip per template rect, at the rect's along-edge span,
  running ``DEPTH`` um inward from the die edge. The outer edge touches the die
  boundary, so it abuts the pad's Metal2.
* **Metal3:** ONE continuous plate across the full along-edge span, set back
  ``M3_SETBACK`` um from the die edge. The template rects have gaps (on EV2 the
  first VSS Metal4 core strap, x=26.34-27.94, sits exactly in the 25.86-28.76 gap),
  so per-rect Metal3 could miss every core strap. The plate guarantees that any
  core Metal4 strap crossing the cell lands on Metal3. The setback keeps our
  Metal3 off the die edge, away from the pad's own metal.
* **Via2:** arrays (0.26 um, 0.62 um pitch) wherever a Metal2 strip overlaps the
  plate.

Nothing above Metal3. The custom PDN (``no_macro_pdn.tcl``) declares the cells
as obstructing only Metal2/Metal3, so the core Metal4 straps run uncut over
them, and ``add_pdn_connect Metal3 Metal4`` drops the vias (net-aware).

``DEPTH`` must reach past the core edge far enough to give the Metal4 straps room
for vias. On EV2 the core top is at y=588.0, so DEPTH=30 puts the cell at
y 575..605 and gives a 13 um overlap.

Outputs into ``--out``: ``{vss,vdd}_conn.{gds,lef,v}`` + ``placement.json``
(the instance location of each cell, read by ``repro_present80_physical.py``).
Then run ``add_bbox.tcl`` (magic, FIXED_BBOX) and ``drc_conn.tcl`` in that dir.

Usage:
    python scripts/repro/connectors/build_conn_def.py \\
        --def D10/project_defs/EV2/D10_EV2.def --out scripts/repro/connectors/EV2
"""
from __future__ import annotations

import argparse
import json
import re
from dataclasses import dataclass
from pathlib import Path

import pya  # klayout python module

DBU = 0.001
DEPTH = 30.0        # inward extent from the die edge (um)
M3_SETBACK = 1.0    # Metal3 plate pulled back from the die edge (um)
VIA = 0.26          # Via2 square (um)
INSET = 0.42        # via inset from metal edge (enclosure + margin)
VIA2_PITCH = 0.62
GRID = 0.005        # gf180 manufacturing grid (um)
LYR = {"Metal2": (36, 0), "Via2": (38, 0), "Metal3": (42, 0)}
NETS = {"VSS": ("vss_conn", "GROUND"), "VDD": ("vdd_conn", "POWER")}


@dataclass(frozen=True)
class Rect:
    x1: float
    y1: float
    x2: float
    y2: float


def snap(v: float) -> float:
    return round(round(v / GRID) * GRID, 3)


def parse_def(path: Path) -> tuple[Rect, dict[str, list[Rect]]]:
    """Return (die, {net: [Metal2 rects]}) for the VDD/VSS pins (um)."""
    text = path.read_text()
    units = float(re.search(r"UNITS DISTANCE MICRONS (\d+)", text).group(1))
    d = re.search(r"DIEAREA \( (-?\d+) (-?\d+) \) \( (-?\d+) (-?\d+) \)", text)
    die = Rect(*(int(g) / units for g in d.groups()))
    pins: dict[str, list[Rect]] = {}
    for net in NETS:
        m = re.search(rf"^- {net} \+ NET {net} (.*?);\s*$", text, re.M | re.S)
        if m is None:
            raise SystemExit(f"{path}: no {net} pin")
        body = m.group(1)
        if "FIXED ( 0 0 ) N" not in body:
            raise SystemExit(f"{net}: expected FIXED ( 0 0 ) N pin placement")
        rects = [Rect(*(int(v) / units for v in r)) for r in re.findall(
            r"LAYER Metal2 \( (-?\d+) (-?\d+) \) \( (-?\d+) (-?\d+) \)", body)]
        if not rects:
            raise SystemExit(f"{net}: no Metal2 rects")
        pins[net] = rects
    return die, pins


def edge_of(die: Rect, rects: list[Rect]) -> str:
    """Which die edge all rects touch: N/S/E/W."""
    for name, hit in (("N", lambda r: r.y2 == die.y2), ("S", lambda r: r.y1 == die.y1),
                      ("E", lambda r: r.x2 == die.x2), ("W", lambda r: r.x1 == die.x1)):
        if all(hit(r) for r in rects):
            return name
    raise SystemExit("power rects do not share one die edge")


def connector_geometry(die: Rect, rects: list[Rect]) -> tuple[Rect, list[Rect], Rect]:
    """Return (cell bbox, Metal2 strips, Metal3 plate) in DIE coordinates (um)."""
    edge = edge_of(die, rects)
    lo = min(r.x1 if edge in "NS" else r.y1 for r in rects)
    hi = max(r.x2 if edge in "NS" else r.y2 for r in rects)

    def inward(a: float, b: float, d0: float, d1: float) -> Rect:
        """Box spanning along-edge [a,b] and depth [d0,d1] measured from the edge."""
        if edge == "N":
            return Rect(a, die.y2 - d1, b, die.y2 - d0)
        if edge == "S":
            return Rect(a, die.y1 + d0, b, die.y1 + d1)
        if edge == "E":
            return Rect(die.x2 - d1, a, die.x2 - d0, b)
        return Rect(die.x1 + d0, a, die.x1 + d1, b)

    strips = [inward(r.x1, r.x2, 0.0, DEPTH) if edge in "NS"
              else inward(r.y1, r.y2, 0.0, DEPTH) for r in rects]
    plate = inward(lo, hi, M3_SETBACK, DEPTH)
    bbox = inward(lo, hi, 0.0, DEPTH)
    return bbox, strips, plate


def via_array(cell: pya.Cell, layer: int, box: Rect) -> int:
    n = 0
    y = box.y1 + INSET
    while y + VIA <= box.y2 - INSET + 1e-6:
        x = box.x1 + INSET
        while x + VIA <= box.x2 - INSET + 1e-6:
            cell.shapes(layer).insert(pya.DBox(snap(x), snap(y), snap(x + VIA), snap(y + VIA)))
            x += VIA2_PITCH
            n += 1
        y += VIA2_PITCH
    return n


def local(r: Rect, o: Rect) -> Rect:
    return Rect(snap(r.x1 - o.x1), snap(r.y1 - o.y1), snap(r.x2 - o.x1), snap(r.y2 - o.y1))


def intersect(a: Rect, b: Rect) -> Rect | None:
    r = Rect(max(a.x1, b.x1), max(a.y1, b.y1), min(a.x2, b.x2), min(a.y2, b.y2))
    return r if r.x1 < r.x2 and r.y1 < r.y2 else None


def write_lef(path: Path, name: str, net: str, use: str, w: float, h: float,
              m2: list[Rect], m3: Rect) -> None:
    def rect(r: Rect) -> str:
        return f"        RECT {r.x1:.3f} {r.y1:.3f} {r.x2:.3f} {r.y2:.3f} ;"
    lines = [
        "VERSION 5.7 ;", "  NOWIREEXTENSIONATPIN ON ;", '  DIVIDERCHAR "/" ;',
        '  BUSBITCHARS "[]" ;', f"MACRO {name}", "  CLASS BLOCK ;", f"  FOREIGN {name} ;",
        "  ORIGIN 0.000 0.000 ;", f"  SIZE {w:.3f} BY {h:.3f} ;", f"  PIN {net}",
        "    DIRECTION INOUT ;", f"    USE {use} ;", "    PORT", "      LAYER Metal2 ;",
        *(rect(r) for r in m2), "      LAYER Metal3 ;", rect(m3), "    END",
        f"  END {net}", f"END {name}", "END LIBRARY", "",
    ]
    path.write_text("\n".join(lines))


def write_v(path: Path, name: str, net: str) -> None:
    path.write_text(
        f"// {name} -- gf180 power-connector macro (physical bridge; power-only).\n"
        f"// Pad Metal2 -> Via2 -> Metal3 plate; core Metal4 straps via down onto it.\n"
        f"// Generated by build_conn_def.py. See {name}.gds.\n"
        f"(* blackbox *)\nmodule {name} (inout {net});\nendmodule\n")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--def", dest="def_path", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    die, pins = parse_def(args.def_path)
    placement: dict[str, dict[str, object]] = {}
    for net, rects in pins.items():
        name, use = NETS[net]
        bbox, strips, plate = connector_geometry(die, rects)
        m2 = [local(s, bbox) for s in strips]
        m3 = local(plate, bbox)
        w, h = snap(bbox.x2 - bbox.x1), snap(bbox.y2 - bbox.y1)

        ly = pya.Layout()
        ly.dbu = DBU
        cell = ly.create_cell(name)
        L = {k: ly.layer(*v) for k, v in LYR.items()}
        for s in m2:
            cell.shapes(L["Metal2"]).insert(pya.DBox(s.x1, s.y1, s.x2, s.y2))
        cell.shapes(L["Metal3"]).insert(pya.DBox(m3.x1, m3.y1, m3.x2, m3.y2))
        nvia = sum(via_array(cell, L["Via2"], ov) for s in m2
                   if (ov := intersect(s, m3)) is not None)
        ly.write(str(args.out / f"{name}.gds"))
        write_lef(args.out / f"{name}.lef", name, net, use, w, h, m2, m3)
        write_v(args.out / f"{name}.v", name, net)
        placement[name] = {"location": [snap(bbox.x1), snap(bbox.y1)], "orientation": "N",
                           "edge": edge_of(die, rects), "size": [w, h]}
        print(f"{name}: {w:.2f} x {h:.2f} um at ({bbox.x1:.2f}, {bbox.y1:.2f}), "
              f"{len(m2)} Metal2 strips, {nvia} Via2 -> {args.out / (name + '.gds')}")

    (args.out / "placement.json").write_text(json.dumps(
        {"source_def": str(args.def_path), "die": [die.x1, die.y1, die.x2, die.y2],
         "depth_um": DEPTH, "m3_setback_um": M3_SETBACK, "cells": placement}, indent=2) + "\n")


if __name__ == "__main__":
    main()
