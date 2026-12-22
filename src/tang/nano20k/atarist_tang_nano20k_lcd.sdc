// do not edit, auto generated from:
// tang/nano20k/common.sdc
// tang/nano20k/lcd.sdc

create_clock -name clk_spi -period 10 -waveform {0 5} [get_pins {clks/pll_flash/rpll_inst/CLKOUTP}] -add
create_clock -name clk_osc -period 37 -waveform {0 18} [get_ports {clk}] -add

// the flash controller's clock (27 MHz * 26 / 7). clk_spi above is only the
// clock output to the flash. The flash controller and the system cross between
// the two clocks by design (see flash_dspi.v and atarist.v).
create_generated_clock -name clk_flash -source [get_ports {clk}] -master_clock clk_osc -multiply_by 26 -divide_by 7 [get_pins {clks/pll_flash/rpll_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_flash}] -group [get_clocks {clk_32 clk_32n}]
// the 32 MHz system clock is generated directly for the lcd version
// create_generated_clock -name clk_32 -source [get_pins {clks/pll_32m/rpll_inst/CLKOUT}] -divide_by 5 [get_pins {clks/clk_div_5/clkdiv_inst/CLKOUT}]
create_clock -name clk_32 -period 31.25 -waveform {0 15.625} [get_pins {clks/pll_32m/rpll_inst/CLKOUT}] -add

// the inverted system clock (sdram clock output, also used by falling edge registers)
create_generated_clock -name clk_32n -source [get_pins {clks/pll_32m/rpll_inst/CLKOUT}] -master_clock clk_32 -divide_by 1 -invert [get_ports {O_sdram_clk}]

