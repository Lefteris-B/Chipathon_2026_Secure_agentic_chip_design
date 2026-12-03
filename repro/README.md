# Reproducing `gds/D10_D.gds`

Everything needed to regenerate the submitted `D10_D` macro from source,
using plain LibreLane in the pinned IIC-OSIC-TOOLS image. No agent, no model,
and no network. The agentic flow that originally produced this RTL is
documented in the top-level [`Readme.md`](../Readme.md). This directory is the
deterministic physical spine on its own.

## Environment

| | |
|---|---|
| Image | `hpretl/iic-osic-tools:chipathon26` |
| Image ID | `sha256:b3a754709b6d71bf11ce9357c07d2d63b6a4562c2a36b20c1dde33dd0079a9b4` |
| LibreLane | 3.0.2 (bundled) |
| PDK / cells | `gf180mcuD` / `gf180mcu_fd_sc_mcu7t5v0` |
| Sandbox | `docker run --network=none --cpus=4 --memory=32g` |

## Inputs

| File | What | sha256 (prefix) |
|---|---|---|
| [`D10_D/D10_D.v`](D10_D/D10_D.v) | Top RTL: `D10_D` pad tie-off wrapper + `spi_slave_regs` core + `vss_conn`/`vdd_conn` blackbox stubs. Byte-identical to the RTL staged for the shipped run | `19691594ca14b5ca` |
| [`D10_D/D10_EV2.def`](D10_D/D10_EV2.def) | Organizer padframe DEF template for the **EV2** block (`FP_DEF_TEMPLATE`): 1005×605 µm die, 37 FIXED pins, all on the north edge (slots N07–N15) | `82dda69bac78345f` |
| [`D10_D/no_macro_pdn.tcl`](D10_D/no_macro_pdn.tcl) | Custom `PDN_CFG` (see [PDN](#pdn)) | `38dd8f22b8bc1a31` |
| [`D10_D/config.json`](D10_D/config.json) | LibreLane config | — |
| [`../connectors/`](../connectors/) | `vss_conn`/`vdd_conn` power-bridge cells (GDS + LEF) and their build scripts | — |

## Run

```bash
repro/D10_D/run.sh            # ~2-3 min on 4 cores
```

Outputs land in `repro/D10_D/runs/repro/final/` (`gds/`, `pnl/`, `def/`,
`metrics.json`). The script prints the signoff metrics at the end.

### Result of re-running from this directory (2026-12-03, EV2 block)

| Metric | Shipped `gds/D10_D.gds` | Re-run |
|---|---|---|
| Power-grid unconnected shapes (VDD / VSS) | 0 / 0 | 0 / 0 |
| IR drop worst / avg (nom tt, 5 V) | 0.45 mV / 0.03 mV | 0.45 mV / 0.03 mV |
| Magic DRC | 0 | 0 |
| LVS errors | 0 | 0 |
| Antenna violating nets | 0 | 0 |
| Setup / hold / slew / cap violations | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| Setup WS / hold WS (worst corner) | +2.35 / +0.19 ns | +2.42 / +0.19 ns |
| Instances | 13087 | 13082 |

**What matches exactly:** the DEF `PINS` and `SPECIALNETS` sections (the
entire power grid, connector vias included) are byte-identical to the shipped
NoeSI run's `runs/D10_EV2_a/exports/D10_D.def`. The connector cells inside the
shipped GDS XOR to zero against `connectors/gds/`. Both runs place all 35 signal
pins exactly on the EV2 template, and block Metal2 covers all 6 VSS and 6 VDD
template rectangles.

**What does not:** the shipped GDS came from the NoeSI driver, not this script.
Of the 514 non-filler cells, 23 differ in drive strength and 13 in placement,
with the fill and routing changing around them. Power grid, pins, and every
signoff check agree.

KLayout DRC is skipped by LibreLane for gf180mcuD (`KLAYOUT_DRC_RUNSET`
unset), so layout DRC coverage is Magic only, in both runs.

## PDN

### Problem

The padframe delivers VDD/VSS to the macro as **Metal2** pins on the north
edge: six rectangles each (template pins `VSS` at slot N07, `VDD` at N08). The core power grid
is **Metal4 vertical / Metal5 horizontal** straps over Metal1 rails. Nothing
in a default LibreLane flow connects the Metal2 pins to that grid. An earlier
submission had the pins and the core grid as separate islands (PSM-0069). LVS
still passed, because the DEF pin label merged both islands, so LVS is
**not** a check of PDN continuity. `check_power_grid` is.

(Side note on the organizer-reported "≈1 M power grid violations" for that
earlier GDS: LibreLane 3.0.2's `get_psm_error_count()` counts the characters
of the violation string instead of entries. The real count was 13,165.)

### Fix

1. **Bridge cells.** `vss_conn` and `vdd_conn` (72.28 × 30 µm each) carry one
   Metal2 strip per template rectangle, running 30 µm down from the die edge,
   and a Via2 array (4,048 vias each) up to one continuous Metal3 plate across
   all six strips. They are placed at (16.36, 575.0) and (116.36, 575.0) µm, so the
   Metal2 abuts the pad pins and the plate reaches 13 µm below the core top
   (y = 588.0 µm). Both cells cover all 6 template rectangles. The plate must be
   continuous because the first VSS Metal4 strap (x = 26.34 µm) falls in a gap between
   two template rectangles. Details: [`../connectors/README.md`](../connectors/README.md).
2. **`no_macro_pdn.tcl`** (LibreLane 3.0.2's `pdn_cfg.tcl` with these changes; `diff` it against the image's copy to see exactly what changed):
   - `add_global_connection` ties `vss_conn_0/VSS` and `vdd_conn_0/VDD` to the
     special power nets. The RTL instances are deliberately left unconnected:
     tying them in RTL creates a separate regular net that never merges
     (LVS `VSS_uq0` island).
   - Each bridge gets a macro grid that **emits no stripes** and declares
     `-obstructions "Metal2 Metal3"` only. So the core Metal4 straps are
     *not* cut around the bridge and run straight over it.
   - `add_pdn_connect -layers "Metal3 Metal4"` drops the Via3 stack where a
     same-net strap crosses the plate.
   - The default catch-all macro grid (`-default`, Metal4↔Metal5 connect) is
     removed. Metal3 is never used as a PDN layer, because a crossing
     opposite-net Metal3 stripe would short the bridge plates.
3. **Flow knobs** (`config.json`): `MACROS` places the bridges,
   `SYNTH_KEEP_HIERARCHY_MODULES` keeps the empty blackbox instances through
   synthesis, and `LVS_CONNECT_BY_LABEL` lets extraction merge the bridge into
   the labeled power net. `RUN_IRDROP_REPORT=1` and `ERROR_ON_PDN_VIOLATIONS=1`
   make a disconnected grid fail the run instead of passing quietly.

Approaches that did **not** work, and why: re-basing a macro-grid stripe onto
the core offset leaves a 0.28 µm gap at each end, because pdngen cuts the core
strap around the macro and trims the macro stripe to the macro bbox. The core grid
offset is measured from the core-area origin (6.72 µm), not the die origin, so the
bridge geometry must be checked against where the straps actually land. That is why
the plate is continuous.

### Verify the PDN

After `run.sh`:

```bash
R=repro/D10_D/runs/repro
grep PSM-0040 $R/*-openroad-generatepdn/openroad-generatepdn.log
#   [INFO PSM-0040] All shapes on net VDD are connected.
#   [INFO PSM-0040] All shapes on net VSS are connected.
cat $R/*-openroad-generatepdn/V*-grid-errors.rpt     # both empty
cat $R/*-openroad-irdropreport/irdrop.rpt            # IR-drop summary (net-*.csv: per-node)
```

### Rebuild the bridge cells

From the repository root:

```bash
docker run --rm --network=none -v "$PWD":/work -w /work/connectors/build \
  hpretl/iic-osic-tools:chipathon26 --skip \
  bash -lc 'python3 build_conn_def.py --def ../../repro/D10_D/D10_EV2.def --out . &&
            magic -dnull -noconsole -rcfile $PDK_ROOT/$PDK/libs.tech/magic/$PDK.magicrc add_bbox.tcl &&
            magic -dnull -noconsole -rcfile $PDK_ROOT/$PDK/libs.tech/magic/$PDK.magicrc drc_conn.tcl'
# -> vss_conn.gds / vdd_conn.gds / .lef / placement.json, "DRC_RESULT ...: 0" for both
```

| Script | Does |
|---|---|
| `build_conn_def.py` | KLayout: reads the VSS/VDD Metal2 rectangles from the DEF template and draws the Metal2 + Via2 + Metal3 bridge geometry, LEF, and placement |
| `add_bbox.tcl` | Magic: adds the `FIXED_BBOX` property LibreLane's macro bbox step needs |
| `drc_conn.tcl` | Magic: standalone gf180mcuD DRC on each cell |

Rebuilt cells are geometrically identical to `connectors/gds/` (KLayout XOR,
all layers: 0 differences).
