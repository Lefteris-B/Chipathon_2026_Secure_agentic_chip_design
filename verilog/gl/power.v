// Power-connector stubs for LVS (netgen). The vdd_conn/vss_conn macros in
// gds/D10_D.gds are passive Metal2/Via2/Metal3 bridges with no devices.
// D10_D.pnl.v instantiates them but does not define them; without these
// definitions netgen creates stubs that cannot be flattened (lvs_config.json
// LVS_FLATTEN). Listed before D10_D.pnl.v in LVS_VERILOG_FILES.
module vdd_conn (inout VDD);
endmodule
module vss_conn (inout VSS);
endmodule
