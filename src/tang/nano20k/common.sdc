create_clock -name clk_spi -period 10 -waveform {0 5} [get_pins {clks/pll_flash/rpll_inst/CLKOUTP}] -add
create_clock -name clk_osc -period 37 -waveform {0 18} [get_ports {clk}] -add

// the flash controller's clock (27 MHz * 26 / 7). clk_spi above is only the
// clock output to the flash. The flash controller and the system cross between
// the two clocks by design (see flash_dspi.v and atarist.v).
create_generated_clock -name clk_flash -source [get_ports {clk}] -master_clock clk_osc -multiply_by 26 -divide_by 7 [get_pins {clks/pll_flash/rpll_inst/CLKOUT}]
set_clock_groups -asynchronous -group [get_clocks {clk_flash}] -group [get_clocks {clk_32}]

// The SPI interface to the companion hands bytes over with a toggle that is
// synchronized into the system clock. The data is stable by then (see mcu_spi.v).
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_data_in_readyD*}]
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_target*}]
set_false_path -from [get_regs {misterynano/mcu/spi_data_in*}] -to [get_regs {misterynano/mcu/spi_in_data*}]
set_false_path -from [get_clocks {clk_32}] -to [get_regs {misterynano/mcu/spi_io_dout*}]

// The keyboard cpu runs at 2 MHz. Its sequencer and microcode rom are updated with EN, the execution
// unit takes the results over with EN2 16 clocks later (see ikbd.sv).
// (in get_pins * only matches within one level of the hierarchy)
set_multicycle_path -from [get_pins {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcr/*/CLK}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_pins {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcr/r*/*/CLK}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcside*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcode*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/opcode*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -setup -end 4
set_multicycle_path -from [get_pins {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcr/*/CLK}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
set_multicycle_path -from [get_pins {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcr/r*/*/CLK}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcside*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/mcode*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
set_multicycle_path -from [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/SEQ/opcode*}] -to [get_regs {misterynano/atarist/ikbd/HD63701V0_M6/core/EXEC/*}] -hold -end 3
