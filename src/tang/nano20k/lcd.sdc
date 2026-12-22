// the 32 MHz system clock is generated directly for the lcd version
// create_generated_clock -name clk_32 -source [get_pins {clks/pll_32m/rpll_inst/CLKOUT}] -divide_by 5 [get_pins {clks/clk_div_5/clkdiv_inst/CLKOUT}]
create_clock -name clk_32 -period 31.25 -waveform {0 15.625} [get_pins {clks/pll_32m/rpll_inst/CLKOUT}] -add

// the inverted system clock (sdram clock output, also used by falling edge registers)
create_generated_clock -name clk_32n -source [get_pins {clks/pll_32m/rpll_inst/CLKOUT}] -master_clock clk_32 -divide_by 1 -invert [get_ports {O_sdram_clk}]

