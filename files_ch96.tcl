source files.qip
set_global_assignment -name SEARCH_PATH ./rtl
set_global_assignment -name SDC_FILE ao486_ch96.sdc
set_global_assignment -name QIP_FILE template/sys/psram/psram.qip
set_global_assignment -name SYSTEMVERILOG_FILE rtl/ch96/gus_psram.sv

source template/sys/psram/psram_place.tcl
set pair_path "sys_top:sys_top|emu:emu|gus_psram:samples"
psram_place -neg_launch "$pair_path|psram:psram1" "$pair_path|psram:psram2"
