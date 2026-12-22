// the 32 MHz system clock is generated directly for the lcd version
// create_generated_clock -name clk_32 -source [get_pins {clks/pll_32m/rpll_inst/CLKOUT}] -divide_by 5 [get_pins {clks/clk_div_5/clkdiv_inst/CLKOUT}]
create_clock -name clk_32 -period 31.25 -waveform {0 15.625} [get_pins {clks/pll_32m/rpll_inst/CLKOUT}] -add

// The falling edge registers use the inverted clock input on clk_32. The inverted sdram
// clock has its own inverter (see atariclks.v) and doesn't clock any registers.

// i2s bit clock, generated from the system clock. The audio is held stable
// around its rising edge (see top.sv)
create_clock -name clk_audio -period 1250 -waveform {0 625} [get_pins {clk_audio_s0/Q}] -add
set_false_path -from [get_regs {audio_mixed*}] -to [get_regs {audio_signed*}]
