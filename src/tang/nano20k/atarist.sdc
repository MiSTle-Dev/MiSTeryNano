//Copyright (C)2014-2023 GOWIN Semiconductor Corporation.
//All rights reserved.
//File Title: Timing Constraints file
//GOWIN Version: 1.9.9 Beta-4
//Created Time: 2023-09-22 09:53:28
create_clock -name clk_hdmi -period 6.25 -waveform {0 3.125} [get_nets {video2hdmi/clk_pixel_x5}] -add
create_clock -name clk_spi -period 10 -waveform {0 5} [get_ports {mspi_clk}] -add
create_clock -name clk_osc -period 37 -waveform {0 18} [get_ports {clk}] -add
// the 32 MHz system clock is the HDMI clock divided by 5 (clk_div_5). It used to be
// declared on the output port O_sdram_clk, which left the real clock to an
// auto-generated one and produced bogus 0.25 ns crossings between the two.
create_generated_clock -name clk_32 -source [get_nets {video2hdmi/clk_pixel_x5}] -divide_by 5 [get_pins {clk_div_5/clkdiv_inst/CLKOUT}]
// the inverted system clock (sdram clock output, also used by falling edge registers)
create_generated_clock -name clk_32n -source [get_pins {clk_div_5/clkdiv_inst/CLKOUT}] -master_clock clk_32 -divide_by 1 -invert [get_pins {misterynano/sdram/O_sdram_clk_d_s0/F}]
// the flash controller's clock (27 MHz * 26 / 7). clk_spi above is only the
// clock output to the flash. The flash controller and the system cross between
// the two clocks by design (see flash_dspi.v and atarist.v).
create_generated_clock -name clk_flash -source [get_ports {clk}] -master_clock clk_osc -multiply_by 26 -divide_by 7 [get_pins {pll_flash/rpll_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_flash}] -group [get_clocks {clk_32 clk_32n}]
