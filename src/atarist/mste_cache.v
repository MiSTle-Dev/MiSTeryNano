//
// mste_cache.v
//
// Mega STE 16 KB CPU cache
//
// The Mega STE has an external cache in front of the 68000: two 8Kx8 tag
// RAMs (MK48S74, cache tag RAMs with a flash clear) and two 8Kx8 data RAMs,
// one per byte lane. It is direct mapped with 8192 lines of one 16 bit word:
// the line is A13..A1, the tag A23..A14. It caches ST-RAM below 4 MB and the
// ROM at $E00000-$EFFFFF (reads only), and it only works at 16 MHz.
//
// - read hit: the cycle never reaches the GSTMCU, DTACK comes at once
//   (a zero wait state 16 MHz bus cycle)
// - read miss: the GSTMCU does the access, the word is stored when the CPU
//   latches it (byte reads store the whole word that is on the bus)
// - writes always go to RAM (write-through); word writes store the word,
//   byte writes only update a line that already holds this address
// - the whole cache is cleared on reset, bus error, when another bus master
//   takes the bus (BGACK, i.e. DMA or Blitter) and when it is disabled
//
// The flash clear is done with an epoch number that is stored with each tag:
// a line is only valid if its epoch is the current one, so a clear is just
// epoch+1. A scrubber walks over all lines and moves lines of old epochs to
// current-1, so an old line can't become valid again when the epoch number
// wraps. It uses the tag RAM while the CPU is in a bus cycle (the lookup is
// done with the address the CPU puts out before it asserts AS). Should there
// be so many clears that the scrubber can't keep up (e.g. a long blitter run
// in shared bus mode, which takes the bus again and again), the cache stops
// using its contents until the scrubber has invalidated every line.
//

module mste_cache (
	input             clk,
	input             enable,      // cache on (16 MHz and $FF8E21 bit 0)
	input             flush,       // level: RESET, BGACK or BERR asserted (clears on the rising edge)

	// CPU bus
	input      [23:1] addr,
	input             as_n,
	input             rw,
	input             uds_n,
	input             lds_n,
	input             supervisor,  // supervisor access (FC2)
	input      [15:0] din,         // data the CPU writes
	input      [15:0] bus_din,     // data the CPU reads
	input             bus_latch,   // the CPU latches the read data / ends the write cycle now

	output            hit,         // valid while as_n is low
	output     [15:0] dout
);

localparam EPOCH_BITS = 6;

// ------------------------------- storage --------------------------------

reg [9+EPOCH_BITS:0] tag_ram [0:8191];
reg [7:0]            data_hi [0:8191];
reg [7:0]            data_lo [0:8191];

wire [12:0] idx = addr[13:1];
wire [9:0]  tag = addr[23:14];

reg  [9+EPOCH_BITS:0] tag_q;
reg  [7:0]            hi_q, lo_q;
reg  [12:0]           idx_q;

reg                   tag_we;
reg  [9+EPOCH_BITS:0] tag_wd;
reg                   hi_we, lo_we;
reg  [7:0]            hi_wd, lo_wd;

// the tag RAM is shared by the lookup/fills and the scrubber
reg  [12:0]           scr_idx = 13'd0;
reg  [12:0]           scr_widx;
reg  [9:0]            scr_tag;
wire [9+EPOCH_BITS:0] scr_wd;
reg                   scr_rd, scr_we;
wire [12:0]           tag_a  = (scr_rd || scr_we) ? (scr_rd ? scr_idx : scr_widx) : idx;
wire                  tag_wr = tag_we || scr_we;
wire [9+EPOCH_BITS:0] tag_d  = tag_we ? tag_wd : scr_wd;

// Block RAMs in write-through mode (GW5A has no read-first mode). The
// outputs are only used after clocks without a write: the lookup is done
// while AS is high, and fills and the scrubber only write while it is low.
always @(posedge clk) begin
	if (tag_wr) begin
		tag_ram[tag_a] <= tag_d;
		tag_q <= tag_d;
	end else
		tag_q <= tag_ram[tag_a];
end

always @(posedge clk) begin
	if (hi_we) begin
		data_hi[idx] <= hi_wd;
		hi_q <= hi_wd;
	end else
		hi_q <= data_hi[idx];
end

always @(posedge clk) begin
	if (lo_we) begin
		data_lo[idx] <= lo_wd;
		lo_q <= lo_wd;
	end else
		lo_q <= data_lo[idx];
end

always @(posedge clk)
	idx_q <= idx;

// ------------------------------- epochs ---------------------------------

// the RAMs come up all zero, so epoch 0 is never valid at power up
reg [EPOCH_BITS-1:0] epoch = 1;
reg                  flush_d = 1'b0, enable_d = 1'b0;
wire                 clear = (flush && !flush_d) || (!enable && enable_d);

// The scrubber visits each line once per pass and leaves it at epoch-1 or the
// current epoch, so an old line could only become valid again after 63 clears
// between two visits, i.e. within this and the last pass. Before that can
// happen the cache goes into wipe mode: it is neither used nor written, and
// the scrubber invalidates every line. Wipe mode ends after a whole pass
// without a clear, which leaves all lines invalid.
reg [EPOCH_BITS:0]   clr_this = 0, clr_last = 0;  // clears in this and the last scrubber pass
reg                  wipe = 1'b0;
reg                  wipe_pass = 1'b0;             // this pass was done in wipe mode without clears
wire                 wipe_start = (clr_this + clr_last) >= ((1 << EPOCH_BITS) - 2);
wire                 wiping = wipe || wipe_start;

// ---------------------------- address check -----------------------------

wire ram_area = addr[23:22] == 2'b00;
wire rom_area = addr[23:20] == 4'he;
// accesses that end in a bus error are never cached (user mode below $800,
// writes to $0-$7)
wire bad_area = (!supervisor && addr[23:11] == 13'd0) || (!rw && addr[23:3] == 21'd0);
wire cacheable = enable && !wiping && !bad_area && (ram_area || (rom_area && rw));

wire tag_valid = tag_q[9+EPOCH_BITS:10] == epoch && idx_q == idx;
wire match = tag_valid && tag_q[9:0] == tag;

// the decision is taken in the first cycle of AS and then kept
reg  as_n_d, hit_l, match_l;
wire as_first = !as_n && as_n_d;
wire hit_now = cacheable && rw && match;
// (the write half of a read-modify-write cycle (TAS) goes to the bus)
assign hit  = !as_n && rw && (as_first ? hit_now : hit_l);
assign dout = { hi_q, lo_q };

always @(posedge clk) begin
	as_n_d <= as_n;
	if (as_first) begin
		hit_l   <= hit_now;
		match_l <= cacheable && match;
	end
	if (as_n || !rw) hit_l <= 1'b0;
	// a read fill makes the line match, so the write half of a TAS updates it
	if (tag_we && rw) match_l <= 1'b1;
end

// --------------------------- fills and updates --------------------------

always @(*) begin
	tag_we = 1'b0; hi_we = 1'b0; lo_we = 1'b0;
	tag_wd = { epoch, tag };
	hi_wd  = rw ? bus_din[15:8] : din[15:8];
	lo_wd  = rw ? bus_din[7:0]  : din[7:0];

	if (bus_latch && !as_n && !hit_l && cacheable) begin
		if (rw) begin
			// read miss: store the whole word that is on the bus
			tag_we = 1'b1; hi_we = 1'b1; lo_we = 1'b1;
		end else if (!uds_n && !lds_n) begin
			// word write: store it
			tag_we = 1'b1; hi_we = 1'b1; lo_we = 1'b1;
		end else if (match_l) begin
			// byte write to a cached word: update that byte
			hi_we = !uds_n;
			lo_we = !lds_n;
		end
	end
end

// -------------------------------- scrubber ------------------------------

// The tag RAM is free for the scrubber while AS is asserted (the lookup has
// already been done) unless a fill writes it.
wire scr_slot = !as_n && !tag_we;

reg [1:0] scr_state = 2'd0;   // 0: read, 1: check, 2: write back
always @(*) begin
	scr_rd = scr_slot && scr_state == 2'd0;
	scr_we = scr_slot && scr_state == 2'd2;
end

// a line is invalidated by moving it to the epoch before the current one
assign scr_wd = { epoch - 1'd1, scr_tag };

always @(posedge clk) begin
	flush_d  <= flush;
	enable_d <= enable;

	if (clear) begin
		epoch <= epoch + 1'd1;
		if (!clr_this[EPOCH_BITS]) clr_this <= clr_this + 1'd1;
		wipe_pass <= 1'b0;
	end
	if (wipe_start) wipe <= 1'b1;

	case (scr_state)
		2'd0: if (scr_rd) begin
			scr_state <= 2'd1;
			if (scr_idx == 13'd0) begin
				// a new pass starts: the last one is complete, write-backs included
				clr_last  <= clr_this;
				clr_this  <= { {EPOCH_BITS{1'b0}}, clear };
				wipe_pass <= wipe && !clear;
				if (wipe_pass && !clear && !wipe_start) wipe <= 1'b0;
			end
		end
		2'd1: begin
			// lines of old epochs are invalidated, in wipe mode all lines
			// (should a fill write the line before that, it just gets invalidated)
			scr_widx  <= scr_idx;
			scr_tag   <= tag_q[9:0];
			scr_state <= (wipe || (tag_q[9+EPOCH_BITS:10] != epoch &&
			                       tag_q[9+EPOCH_BITS:10] != epoch - 1'd1)) ? 2'd2 : 2'd0;
			scr_idx   <= scr_idx + 1'd1;
		end
		2'd2: if (scr_we) scr_state <= 2'd0;
		default: scr_state <= 2'd0;
	endcase
end

endmodule
