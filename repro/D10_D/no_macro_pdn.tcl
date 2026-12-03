# Copyright 2025 LibreLane Contributors
#
# Adapted from OpenLane
#
# Copyright 2020-2022 Efabless Corporation
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

source $::env(SCRIPTS_DIR)/openroad/common/io.tcl
source $::env(SCRIPTS_DIR)/openroad/common/set_global_connections.tcl
set_global_connections

# Tie the passive power-connector macro pins directly to the SPECIAL power
# nets (they are unconnected in RTL to avoid a competing regular net). This
# is what lets the net-aware macro-grid via actually form (fixes LVS VSS_uq0).
add_global_connection -net $::env(GND_NET) -inst_pattern {vss_conn_0} -pin_pattern {VSS} -ground
add_global_connection -net $::env(VDD_NET) -inst_pattern {vdd_conn_0} -pin_pattern {VDD} -power

set secondary []
foreach vdd $::env(VDD_NETS) gnd $::env(GND_NETS) {
    if { $vdd != $::env(VDD_NET)} {
        lappend secondary $vdd

        set db_net [[ord::get_db_block] findNet $vdd]
        if {$db_net == "NULL"} {
            set net [odb::dbNet_create [ord::get_db_block] $vdd]
            $net setSpecial
            $net setSigType "POWER"
        }
    }

    if { $gnd != $::env(GND_NET)} {
        lappend secondary $gnd

        set db_net [[ord::get_db_block] findNet $gnd]
        if {$db_net == "NULL"} {
            set net [odb::dbNet_create [ord::get_db_block] $gnd]
            $net setSpecial
            $net setSigType "GROUND"
        }
    }
}

set_voltage_domain -name CORE -power $::env(VDD_NET) -ground $::env(GND_NET) \
    -secondary_power $secondary



if { $::env(PDN_MULTILAYER) == 1 } {

    set arg_list [list]
    if { $::env(PDN_ENABLE_PINS) } {
        lappend arg_list -pins "$::env(PDN_VERTICAL_LAYER) $::env(PDN_HORIZONTAL_LAYER)"
    }

    define_pdn_grid \
        -name stdcell_grid \
        -starts_with POWER \
        -voltage_domain CORE \
        {*}$arg_list

    set arg_list [list]
    append_if_equals arg_list PDN_EXTEND_TO "core_ring" -extend_to_core_ring
    append_if_equals arg_list PDN_EXTEND_TO "boundary" -extend_to_boundary

    add_pdn_stripe \
        -grid stdcell_grid \
        -layer $::env(PDN_VERTICAL_LAYER) \
        -width $::env(PDN_VWIDTH) \
        -pitch $::env(PDN_VPITCH) \
        -offset $::env(PDN_VOFFSET) \
        -spacing $::env(PDN_VSPACING) \
        -starts_with POWER \
        {*}$arg_list

    add_pdn_stripe \
        -grid stdcell_grid \
        -layer $::env(PDN_HORIZONTAL_LAYER) \
        -width $::env(PDN_HWIDTH) \
        -pitch $::env(PDN_HPITCH) \
        -offset $::env(PDN_HOFFSET) \
        -spacing $::env(PDN_HSPACING) \
        -starts_with POWER \
        {*}$arg_list

    add_pdn_connect \
        -grid stdcell_grid \
        -layers "$::env(PDN_VERTICAL_LAYER) $::env(PDN_HORIZONTAL_LAYER)"
} else {

    set arg_list [list]
    if { $::env(PDN_ENABLE_PINS) } {
        lappend arg_list -pins "$::env(PDN_VERTICAL_LAYER)"
    }

    define_pdn_grid \
        -name stdcell_grid \
        -starts_with POWER \
        -voltage_domain CORE \
        {*}$arg_list

    set arg_list [list]
    append_if_equals arg_list PDN_EXTEND_TO "core_ring" -extend_to_core_ring
    append_if_equals arg_list PDN_EXTEND_TO "boundary" -extend_to_boundary

    add_pdn_stripe \
        -grid stdcell_grid \
        -layer $::env(PDN_VERTICAL_LAYER) \
        -width $::env(PDN_VWIDTH) \
        -pitch $::env(PDN_VPITCH) \
        -offset $::env(PDN_VOFFSET) \
        -spacing $::env(PDN_VSPACING) \
        -starts_with POWER \
        {*}$arg_list
}

# Adds the standard cell rails if enabled.
if { $::env(PDN_ENABLE_RAILS) == 1 } {
    add_pdn_stripe \
        -grid stdcell_grid \
        -layer $::env(PDN_RAIL_LAYER) \
        -width $::env(PDN_RAIL_WIDTH) \
        -followpins

    add_pdn_connect \
        -grid stdcell_grid \
        -layers "$::env(PDN_RAIL_LAYER) $::env(PDN_VERTICAL_LAYER)"
}


# Adds the core ring if enabled.
if { $::env(PDN_CORE_RING) == 1 } {
    if { $::env(PDN_MULTILAYER) == 1 } {
        set arg_list [list]
        append_if_flag arg_list PDN_CORE_RING_ALLOW_OUT_OF_DIE -allow_out_of_die
        append_if_flag arg_list PDN_CORE_RING_CONNECT_TO_PADS -connect_to_pads
        append_if_equals arg_list PDN_EXTEND_TO "boundary" -extend_to_boundary

        set pdn_core_vertical_layer $::env(PDN_VERTICAL_LAYER)
        set pdn_core_horizontal_layer $::env(PDN_HORIZONTAL_LAYER)

        if { [info exists ::env(PDN_CORE_VERTICAL_LAYER)] } {
            set pdn_core_vertical_layer $::env(PDN_CORE_VERTICAL_LAYER)
        }

        if { [info exists ::env(PDN_CORE_HORIZONTAL_LAYER)] } {
            set pdn_core_horizontal_layer $::env(PDN_CORE_HORIZONTAL_LAYER)
        }

        add_pdn_ring \
            -grid stdcell_grid \
            -layers "$pdn_core_vertical_layer $pdn_core_horizontal_layer" \
            -widths "$::env(PDN_CORE_RING_VWIDTH) $::env(PDN_CORE_RING_HWIDTH)" \
            -spacings "$::env(PDN_CORE_RING_VSPACING) $::env(PDN_CORE_RING_HSPACING)" \
            -core_offset "$::env(PDN_CORE_RING_VOFFSET) $::env(PDN_CORE_RING_HOFFSET)" \
            {*}$arg_list

        if { [info exists ::env(PDN_CORE_VERTICAL_LAYER)] } {
            add_pdn_connect \
                -grid stdcell_grid \
                -layers "$::env(PDN_CORE_VERTICAL_LAYER) $::env(PDN_HORIZONTAL_LAYER)"
        }

        if { [info exists ::env(PDN_CORE_HORIZONTAL_LAYER)] } {
            add_pdn_connect \
                -grid stdcell_grid \
                -layers "$::env(PDN_CORE_HORIZONTAL_LAYER) $::env(PDN_VERTICAL_LAYER)"
        }

        if { [info exists ::env(PDN_CORE_VERTICAL_LAYER)] && [info exists ::env(PDN_CORE_HORIZONTAL_LAYER)] } {
            add_pdn_connect \
                -grid stdcell_grid \
                -layers "$::env(PDN_CORE_VERTICAL_LAYER) $::env(PDN_CORE_HORIZONTAL_LAYER)"
        }

    } else {
        throw APPLICATION "PDN_CORE_RING cannot be used when PDN_MULTILAYER is set to false."
    }
}
# Power-connector bridge grids.
#
# The connectors are passive Metal2->Via2->Metal3 bridges: the padframe drives
# VDD/VSS onto Metal2 at the macro west edge, and the core PDN carries power on
# vertical Metal4 straps. All that is needed is a Metal3->Metal4 via where a
# core strap crosses the connector's Metal3 pin.
#
# Two earlier attempts failed, both leaving the connector + its power pin as an
# ISLAND geometrically separate from the whole core PDN (PSM-0069; the metric
# design__power_grid_violation__count then flags every core rail, strap and tap
# cell):
#
#   1. A macro grid that GENERATES its own Metal4 stripe. stdcell_grid offsets
#      are measured from the CORE AREA origin, a macro grid's from the MACRO
#      origin, so -offset $PDN_VOFFSET put the macro strap at x=16.32um while
#      the core strap sat at core_llx+16.32 = 23.04um -- they never touched.
#   2. The same, with the offset re-based onto the core origin so the two are
#      collinear. Still open: pdngen CUTS the core strap around a macro with
#      one min-spacing of clearance (0.28um on Metal4), and trims the macro
#      stripe to the macro bbox -- leaving a 0.28um gap at each end. A negative
#      -halo does not reclaim it.
#
# What works: emit NO macro stripe at all. Declare the connectors as obstructing
# only Metal2/Metal3 (which is all they physically occupy), so the CORE Metal4
# straps run uncut straight over them, and let add_pdn_connect drop the
# Metal3->Metal4 vias onto that core strap. Verified: "All shapes on net
# VDD/VSS are connected" (PSM-0040) for both nets.
#
# This requires the connectors to be wide enough to reach the first core strap
# PAIR (VDD x=23.04um, VSS x=26.34um) -- hence WIDTH=30um in build_conn.py.
#
# EV2 (north-edge pins, connectors/EV2/ from build_conn_def.py): the Metal4
# straps are vertical, parallel to the pin strips, so each cell carries ONE
# Metal3 plate spanning all six strips and reaching 13um below the core top.
# The plate is crossed by a strap of its own net (VSS x=26.34, VDD x=176.64).
# The opposite-net strap that also crosses it gets no via (connect is net-aware).
foreach {gname cellname first} [list \
        macro_vdd vdd_conn POWER \
        macro_vss vss_conn GROUND] {
    define_pdn_grid \
        -macro \
        -name $gname \
        -cells $cellname \
        -starts_with $first \
        -halo "0 0" \
        -obstructions "Metal2 Metal3"

    add_pdn_connect -grid $gname -layers "Metal3 $::env(PDN_VERTICAL_LAYER)"
}

# NOTE: no horizontal macro stripe, and Metal3 must NOT be used as a horizontal
# PDN layer here -- the connectors carry a full-width Metal3 pin, so a crossing
# opposite-net Metal3 stripe would short VDD to VSS.
