# Linux firmware sets PL0 to 100 MHz. The PS IP's default PLL calculation
# produces 96.969 MHz from a requested 100 MHz; it does not initialize the live
# PS at runtime. Override that generated timing assumption with the measured
# board clock. This repository-owned constraint is read after the IP XDC.
set pl0_pin [get_pins -hierarchical -filter {REF_PIN_NAME == PLCLK[0]}]
create_clock -name clk_pl_0 -period 10.000 $pl0_pin
