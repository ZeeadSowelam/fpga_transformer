# Out-of-context synthesis of a single module against a chosen part.
#
# Reads only from rtl/ and tests/, writes only to build/probe/. It creates no
# project, instantiates no block design, and does not touch any build directory
# the board flow uses. Safe to run while other work is in progress.
#
# Usage:
#   vivado -mode batch -source scripts/probe_part.tcl -tclargs <part> <top> <src.sv> [src.sv ...]
#
# Examples:
#   vivado -mode batch -source scripts/probe_part.tcl -tclargs \
#       xck26-sfvc784-2LV-c radix3_decode radix3_decode.sv
#   vivado -mode batch -source scripts/probe_part.tcl -tclargs \
#       xcu55c-fsvh2892-2L-e radix3_decode radix3_decode.sv
#
# Environment overrides:
#   PROBE_PERIOD_NS  target clock period, default 4.082 (245 MHz, the KV260 clock)
#   PROBE_CLK_PORT   name of the clock port, default clk
#   PROBE_THREADS    synthesis threads, default 4
#   PROBE_GENERICS   top-level parameter overrides, e.g. "PORTS=4 SHARED_QUANT=1"
#   PROBE_TAG        suffix for report names, to keep variant runs apart

set root [file normalize [file join [file dirname [info script]] ..]]

if {[llength $argv] < 3} {
    puts "ERROR: need <part> <top> <source.sv> \[more sources...\]"
    exit 1
}
set part    [lindex $argv 0]
set top     [lindex $argv 1]
set sources [lrange $argv 2 end]

set period   [expr {[info exists ::env(PROBE_PERIOD_NS)] ? $::env(PROBE_PERIOD_NS) : 4.082}]
set clk_port [expr {[info exists ::env(PROBE_CLK_PORT)]  ? $::env(PROBE_CLK_PORT)  : "clk"}]
set threads  [expr {[info exists ::env(PROBE_THREADS)]   ? $::env(PROBE_THREADS)   : 4}]
set generics [expr {[info exists ::env(PROBE_GENERICS)]  ? $::env(PROBE_GENERICS)  : ""}]

set outdir [file join $root build probe]
file mkdir $outdir

set_param general.maxThreads $threads
set_param synth.maxThreads   $threads

puts "============================================================"
puts "PROBE part=$part top=$top period=${period}ns ([format %.1f [expr {1000.0/$period}]] MHz)"
if {$generics ne ""} { puts "PROBE generics: $generics" }
puts "============================================================"

if {[catch {create_project -in_memory -part $part} err]} {
    puts "PROBE FAIL: cannot target part $part"
    puts "  $err"
    puts "  If the part is unknown, the device family is not installed."
    puts "  If this is a licensing error, the part needs an Alveo/Enterprise license."
    exit 1
}

# $readmemh paths are resolved against the working directory, so .mem sources
# are copied into build/probe/ and synthesis runs from there (same approach as
# scripts/synth_matvec_parallel.tcl).
cd $outdir
foreach src $sources {
    # An absolute path is used as given (e.g. a patched out-of-tree copy);
    # bare names are looked up in rtl/ then tests/.
    if {[file pathtype $src] eq "absolute"} {
        set path $src
    } else {
        set path [file join $root rtl $src]
        if {![file exists $path]} { set path [file join $root tests $src] }
    }
    if {![file exists $path]} {
        puts "PROBE FAIL: source not found in rtl/ or tests/: $src"
        exit 1
    }
    if {[file extension $src] eq ".mem"} {
        file copy -force $path [file join $outdir [file tail $src]]
    } else {
        read_verilog -sv $path
    }
}

set start [clock seconds]
set generic_args {}
if {$generics ne ""} { set generic_args [list -generic $generics] }
if {[catch {synth_design -top $top -mode out_of_context -flatten_hierarchy rebuilt {*}$generic_args} err]} {
    puts "PROBE FAIL: synthesis of $top errored on $part"
    puts "  $err"
    exit 1
}
set elapsed [expr {[clock seconds] - $start}]

set tag "${top}-[string map {: _ / _} $part]"
if {$generics ne ""} { append tag "-[string map {{ } _ = {} \" {}} $generics]" }
if {[info exists ::env(PROBE_TAG)] && $::env(PROBE_TAG) ne ""} { append tag "-$::env(PROBE_TAG)" }
report_utilization -hierarchical -file [file join $outdir "util-$tag.rpt"]

# Top-level resource counts, parsed from Vivado's own utilization summary.
# Counting netlist cells directly is wrong: after synthesis each DSP48E2 is
# expanded into 9 sub-primitives (DSP_ALU, DSP_M_DATA, ...), LUT6_2 halves are
# counted separately, and RAMB36/RAMB18 get lumped together.
# BRAM is reported in RAMB36-equivalent tiles (a RAMB18 counts as 0.5).
set util [report_utilization -return_string]
proc probe_util {util label} {
    if {[regexp -line "^\\|\\s*${label}\\s*\\|\\s*(\[0-9.\]+)" $util -> value]} { return $value }
    return "?"
}
set luts  [probe_util $util {CLB LUTs\*?}]
set regs  [probe_util $util {CLB Registers}]
set brams [probe_util $util {Block RAM Tile}]
set urams [probe_util $util {URAM}]
set dsps  [probe_util $util {DSPs}]

set wns "n/a"
if {[llength [get_ports -quiet $clk_port]] == 1} {
    create_clock -period $period -name probe [get_ports $clk_port]
    # Unconstrained I/O in OOC: cut port paths. Naming only the ports (not
    # all_registers) keeps the object count small on large designs.
    set_false_path -from [get_ports -filter "DIRECTION == IN && NAME != $clk_port"]
    set_false_path -to [all_outputs]
    report_timing_summary -max_paths 1 -file [file join $outdir "timing-$tag.rpt"]
    # Worst 20 endpoints, one path each, so path families can be tracked
    # across parameter sweeps even when they are not the single worst path.
    report_timing -max_paths 20 -nworst 1 -path_type summary -file [file join $outdir "paths-$tag.rpt"]
    set paths [get_timing_paths -quiet -max_paths 1 -setup]
    if {[llength $paths] == 1} { set wns [get_property SLACK $paths] }
} else {
    puts "NOTE: no port named '$clk_port'; skipping timing. Set PROBE_CLK_PORT to override."
}

puts "============================================================"
puts "PROBE RESULT"
puts "  part     $part"
puts "  top      $top"
puts "  LUT      $luts"
puts "  FF       $regs"
puts "  BRAM     $brams (RAMB36 tiles)"
puts "  URAM     $urams"
puts "  DSP      $dsps"
puts "  WNS      $wns ns at ${period}ns"
puts "  synth    ${elapsed}s"
puts "  reports  [file join $outdir util-$tag.rpt]"
puts "============================================================"
