# D10_D power connectors (VSS/VDD Metal2 → core-grid bridge)

The two passive cells that connect the padframe's Metal2 VSS/VDD pins to the
`D10_D` core power grid. They are **embedded in `gds/D10_D.gds`** (instances
`vss_conn_0`, `vdd_conn_0`). These are the exact views used by the flow, kept
here so the macro can be reproduced ([`../repro/README.md`](../repro/README.md#pdn)).

The macro is built on the organizer's **EV2** block (1005 × 605 µm). All pads,
VSS (slot N07) and VDD (N08) included, are on the north edge.

## Cells

| Cell | Net | Size | Placed at (macro frame, µm) |
|---|---|---|---|
| `vss_conn` | VSS | 72.28 × 30 µm | (16.36, 575.0) N |
| `vdd_conn` | VDD | 72.28 × 30 µm | (116.36, 575.0) N |

Each template power pin is six Metal2 rectangles at the die's top edge
(VSS x 16.36–88.64 µm, VDD x 116.36–188.64 µm). The cell geometry is built from
those rectangles:

- **Metal2:** one strip per template rectangle, running 30 µm down from the die edge
  (so it abuts the pad's Metal2).
- **Metal3:** one continuous plate across all six strips, set back 1 µm from the die
  edge.
- **Via2:** arrays (0.26 µm, 0.62 µm pitch) where the strips overlap the plate,
  4,048 per cell.

The cells stop at Metal3. Why the plate is continuous: the core Metal4 straps are
vertical, parallel to the strips, and the first VSS strap (x = 26.34–27.94 µm) falls
in the 25.86–28.76 µm gap between two template rectangles. Per-rectangle Metal3 would
miss it. The plate reaches 13 µm below the core top (y = 588.0 µm). There the
same-net core strap crosses it (VSS x = 26.34 µm, VDD x = 176.64 µm), and
`no_macro_pdn.tcl` drops the Metal3→Metal4 vias. Both cells cover **all 6** template
rectangles. Standalone Magic DRC: 0.

## Files

| Path | |
|---|---|
| `gds/` | Layout (with the `FIXED_BBOX` property LibreLane needs) |
| `lef/` | Abstract: `CLASS BLOCK`, power pin on Metal2 strips + Metal3 plate |
| `verilog/` | `(* blackbox *)` module stubs (also inlined in `repro/D10_D/D10_D.v`) |
| `build/` | `build_conn_def.py` (KLayout geometry, read from the DEF template), `add_bbox.tcl` (Magic bbox property), `drc_conn.tcl` (Magic DRC). Rebuild steps in [`../repro/README.md`](../repro/README.md#rebuild-the-bridge-cells) |

History: the variant-D submission (605 × 605 µm, west-edge pads) used west-edge
column cells from `build_conn.py`, and VSS covered 5 of 6 rectangles. See git history
before the EV2 switch.
