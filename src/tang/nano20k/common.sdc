create_clock -name clk_spi -period 10 -waveform {0 5} [get_pins {clks/pll_flash/rpll_inst/CLKOUTP}] -add
create_clock -name clk_osc -period 37 -waveform {0 18} [get_ports {clk}] -add

// the flash controller's clock (27 MHz * 26 / 7). clk_spi above is only the
// clock output to the flash. The flash controller and the system cross between
// the two clocks by design (see flash_dspi.v and atarist.v).
create_generated_clock -name clk_flash -source [get_ports {clk}] -master_clock clk_osc -multiply_by 26 -divide_by 7 [get_pins {clks/pll_flash/rpll_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_flash}] -group [get_clocks {clk_32 clk_32n}]
