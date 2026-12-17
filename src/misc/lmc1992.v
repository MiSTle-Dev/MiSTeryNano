/*
 lmc1992.v

 Implementation of the National Semiconductor LMC1992 "Digitally-Controlled
 Stereo Tone and Volume Circuit with Four-Channel Input-Selector" as used in
 the Atari STE / Mega STE.

 Control interface (MicroWire, as described in the LMC1992 data sheet):
  - mw_en_n low:      a transfer is in progress
  - mw_clk rising:    mw_data is shifted into an 11 bit shift register (MSB first)
  - mw_en_n rising:   the last 11 bits received are decoded

 Command word (last 11 bits received):
  [10:9]  device address, must be 2'b10
  [8:6]   function
  [5:0]   data

  function  data      meaning
  000       ----xx    input select / mixing (STE wiring):
                        00 = DMA + YM2149 at -12dB
                        01 = DMA + YM2149
                        10 = DMA only
                        11 = reserved (input 4, unconnected on the STE). Treated
                             as DMA only
  001       --xxxx    bass,   0 = -12dB, 6 = 0dB (flat), 12 = +12dB, 2dB steps
  010       --xxxx    treble, 0 = -12dB, 6 = 0dB (flat), 12 = +12dB, 2dB steps
  011       xxxxxx    master volume, 0 = -80dB, 40 = 0dB, 2dB steps
  100       -xxxxx    right fader, 0 = -40dB, 20 = 0dB, 2dB steps
  101       -xxxxx    left fader,  0 = -40dB, 20 = 0dB, 2dB steps
  110/111             rear faders, not connected on the STE, ignored

  Out of range values are clamped to the maximum.

 Audio processing:
  All audio inputs are signed 16 bit, full scale each. The output is signed
  16 bit with both sources at half scale, so DMA and YM at full scale and 0dB
  settings exactly fill the output range without clipping. Boosting bass or
  treble may clip, which is done by saturation like the real chip.

  Tone controls are implemented as first order shelving filters
  (the real chip uses external capacitors resulting in first order
  responses as well):
    bass:   corner at ~117Hz
    treble: corner at ~9kHz
  Boost adds a low/high passed copy of the signal: y = x + (G-1)*filt(x).
  Cut uses the exact inverse filter, with the filter in the feedback path,
  so cut and boost responses mirror each other in dB like on the real chip.

  The audio is processed at CLK_HZ / CLK_DIV. The filter coefficients are
  fixed for a 250kHz processing rate, which is the default for a 32MHz clock.
  The processing rate is deliberately well above the audio range to keep
  aliasing of the YM2149 square waves low. All arithmetic shares a single
  18x18 multiplier and needs 16 clocks per sample, so CLK_DIV must be >= 16.
*/

module lmc1992 #(
	parameter CLK_DIV = 128          // 32MHz / 128 = 250kHz processing rate
) (
	input                    clk,
	input                    reset,

	// MicroWire control interface
	input                    mw_clk,
	input                    mw_data,
	input                    mw_en_n,

	// audio inputs
	input  signed [15:0]     dma_l,
	input  signed [15:0]     dma_r,
	input  signed [15:0]     ym_l,
	input  signed [15:0]     ym_r,

	// audio outputs
	output reg signed [15:0] audio_l,
	output reg signed [15:0] audio_r
);

// ---------------------------------------------------------------------------
// --------------------------- MicroWire receiver ----------------------------
// ---------------------------------------------------------------------------

reg [1:0] mixing;
reg [3:0] bass;
reg [3:0] treble;
reg [5:0] master;
reg [4:0] left;
reg [4:0] right;

reg [10:0] mw_sr;
reg        mw_clk_d, mw_en_n_d;

always @(posedge clk) begin
	mw_clk_d  <= mw_clk;
	mw_en_n_d <= mw_en_n;

	if(reset) begin
		// sane defaults: everything flat, 0dB, DMA + YM mixed
		mixing <= 2'd1;
		bass   <= 4'd6;
		treble <= 4'd6;
		master <= 6'd40;
		left   <= 5'd20;
		right  <= 5'd20;
		mw_sr  <= 11'd0;
	end else begin
		// shift data on rising clock edge while enabled
		if(!mw_en_n && mw_clk && !mw_clk_d)
			mw_sr <= { mw_sr[9:0], mw_data };

		// decode on rising edge of enable
		if(mw_en_n && !mw_en_n_d && mw_sr[10:9] == 2'b10) begin
			case(mw_sr[8:6])
				3'd0: mixing <= mw_sr[1:0];
				3'd1: bass   <= (mw_sr[3:0] > 4'd12) ? 4'd12 : mw_sr[3:0];
				3'd2: treble <= (mw_sr[3:0] > 4'd12) ? 4'd12 : mw_sr[3:0];
				3'd3: master <= (mw_sr[5:0] > 6'd40) ? 6'd40 : mw_sr[5:0];
				3'd4: right  <= (mw_sr[4:0] > 5'd20) ? 5'd20 : mw_sr[4:0];
				3'd5: left   <= (mw_sr[4:0] > 5'd20) ? 5'd20 : mw_sr[4:0];
				default: ;
			endcase
		end
	end
end

// ---------------------------------------------------------------------------
// ------------------------------ gain tables --------------------------------
// ---------------------------------------------------------------------------

// all gains are Q2.15 signed, 1.0 = 32768

// attenuation in 2dB steps: 0 = 0dB ... 48 = -96dB, more is mute
function signed [17:0] vol_gain(input [5:0] steps);
	case(steps)
		6'd0 : vol_gain = 18'sd32768;
		6'd1 : vol_gain = 18'sd26029;
		6'd2 : vol_gain = 18'sd20675;
		6'd3 : vol_gain = 18'sd16423;
		6'd4 : vol_gain = 18'sd13045;
		6'd5 : vol_gain = 18'sd10362;
		6'd6 : vol_gain = 18'sd8231;
		6'd7 : vol_gain = 18'sd6538;
		6'd8 : vol_gain = 18'sd5193;
		6'd9 : vol_gain = 18'sd4125;
		6'd10: vol_gain = 18'sd3277;
		6'd11: vol_gain = 18'sd2603;
		6'd12: vol_gain = 18'sd2068;
		6'd13: vol_gain = 18'sd1642;
		6'd14: vol_gain = 18'sd1305;
		6'd15: vol_gain = 18'sd1036;
		6'd16: vol_gain = 18'sd823;
		6'd17: vol_gain = 18'sd654;
		6'd18: vol_gain = 18'sd519;
		6'd19: vol_gain = 18'sd413;
		6'd20: vol_gain = 18'sd328;
		6'd21: vol_gain = 18'sd260;
		6'd22: vol_gain = 18'sd207;
		6'd23: vol_gain = 18'sd164;
		6'd24: vol_gain = 18'sd130;
		6'd25: vol_gain = 18'sd104;
		6'd26: vol_gain = 18'sd82;
		6'd27: vol_gain = 18'sd65;
		6'd28: vol_gain = 18'sd52;
		6'd29: vol_gain = 18'sd41;
		6'd30: vol_gain = 18'sd33;
		6'd31: vol_gain = 18'sd26;
		6'd32: vol_gain = 18'sd21;
		6'd33: vol_gain = 18'sd16;
		6'd34: vol_gain = 18'sd13;
		6'd35: vol_gain = 18'sd10;
		6'd36: vol_gain = 18'sd8;
		6'd37: vol_gain = 18'sd7;
		6'd38: vol_gain = 18'sd5;
		6'd39: vol_gain = 18'sd4;
		6'd40: vol_gain = 18'sd3;
		6'd41: vol_gain = 18'sd3;
		6'd42: vol_gain = 18'sd2;
		6'd43: vol_gain = 18'sd2;
		6'd44: vol_gain = 18'sd1;
		6'd45: vol_gain = 18'sd1;
		6'd46: vol_gain = 18'sd1;
		6'd47: vol_gain = 18'sd1;
		6'd48: vol_gain = 18'sd1;
		default: vol_gain = 18'sd0;
	endcase
endfunction

// tone boost: (G - 1) for 0dB ... +12dB in 2dB steps. A cut uses
// the same magnitude (1/G - 1) for the inverse filter
function signed [17:0] tone_boost(input [2:0] steps);
	case(steps)
		3'd0: tone_boost = 18'sd0;
		3'd1: tone_boost = 18'sd8484;
		3'd2: tone_boost = 18'sd19166;
		3'd3: tone_boost = 18'sd32613;
		3'd4: tone_boost = 18'sd49541;
		3'd5: tone_boost = 18'sd70854;
		3'd6: tone_boost = 18'sd97684;
		default: tone_boost = 18'sd0;
	endcase
endfunction

// treble cut feedback coefficient m/(1+m), m = (1/G - 1)*(1 - a_treble)
// for 0dB ... -12dB in 2dB steps
function signed [17:0] treble_cut(input [2:0] steps);
	case(steps)
		3'd1: treble_cut = 18'sd5605;
		3'd2: treble_cut = 18'sd10417;
		3'd3: treble_cut = 18'sd14493;
		3'd4: treble_cut = 18'sd17906;
		3'd5: treble_cut = 18'sd20735;
		3'd6: treble_cut = 18'sd23061;
		default: treble_cut = 18'sd0;
	endcase
endfunction

// master and fader attenuations add up in dB, so a single table lookup
// gives the total volume gain
wire [5:0] att_l = (6'd40 - master) + (6'd20 - { 1'b0, left  });
wire [5:0] att_r = (6'd40 - master) + (6'd20 - { 1'b0, right });

// register the coefficients to keep the table lookups out of the datapath
// boost uses a positive coefficient, cut a negative one
wire bass_boost   = (bass   >= 4'd6);
wire treble_boost = (treble >= 4'd6);
wire [2:0] bass_steps   = bass_boost   ? bass[2:0]   - 3'd6 : 3'd6 - bass[2:0];    // 0..6
wire [2:0] treble_steps = treble_boost ? treble[2:0] - 3'd6 : 3'd6 - treble[2:0];

reg signed [17:0] gain_bass, gain_treble, gain_vol_l, gain_vol_r;
always @(posedge clk) begin
	gain_bass   <= bass_boost   ?  tone_boost(bass_steps)   : -tone_boost(bass_steps);
	gain_treble <= treble_boost ?  tone_boost(treble_steps) : -treble_cut(treble_steps);
	gain_vol_l  <= vol_gain(att_l);
	gain_vol_r  <= vol_gain(att_r);
end

// ---------------------------------------------------------------------------
// ---------------------------- audio datapath -------------------------------
// ---------------------------------------------------------------------------

function signed [17:0] sat18(input signed [31:0] v);
	if(v > 32'sd131071)       sat18 = 18'sd131071;
	else if(v < -32'sd131072) sat18 = -18'sd131072;
	else                      sat18 = v[17:0];
endfunction

function signed [15:0] sat16(input signed [31:0] v);
	if(v > 32'sd32767)        sat16 = 16'sd32767;
	else if(v < -32'sd32768)  sat16 = -16'sd32768;
	else                      sat16 = v[15:0];
endfunction

// processing rate divider
reg [$clog2(CLK_DIV)-1:0] div;
wire sample_tick = (div == 0);
always @(posedge clk)
	if(reset || div == CLK_DIV-1) div <= 0;
	else                          div <= div + 1'd1;

// sequencer: steps 0..7 left channel, 8..15 right channel
reg       busy;
reg [3:0] step;
wire      ch = step[3];

always @(posedge clk) begin
	if(reset) begin
		busy <= 1'b0;
		step <= 4'd0;
	end else if(sample_tick) begin
		busy <= 1'b1;
		step <= 4'd0;
	end else if(busy) begin
		step <= step + 4'd1;
		if(step == 4'd15) busy <= 1'b0;
	end
end

// shared, pipelined multiplier: result is available two clocks after
// the operands have been set
reg  signed [17:0] mul_a, mul_b;
reg  signed [35:0] mul_p;
always @(posedge clk) mul_p <= mul_a * mul_b;
wire signed [31:0] mul_q15 = $signed(mul_p[35:15]);   // Q2.15 coefficient removed

// input mixer
wire signed [15:0] dma_in = ch ? dma_r : dma_l;
wire signed [15:0] ym_in  = ch ? ym_r  : ym_l;
wire signed [17:0] ym_mix =
		(mixing == 2'd0) ? (ym_in >>> 3) :     // -12dB
		(mixing == 2'd1) ? (ym_in >>> 1) :     // 0dB
		18'sd0;                                // not mixed
wire signed [17:0] mix_in = (dma_in >>> 1) + ym_mix;

// filter states, 18 integer bits and 12 fractional bits
reg signed [29:0] lp_bass_l, lp_bass_r, lp_treble_l, lp_treble_r;
wire signed [29:0] lp_bass   = ch ? lp_bass_r   : lp_bass_l;
wire signed [29:0] lp_treble = ch ? lp_treble_r : lp_treble_l;

reg signed [17:0] x;       // mixer output
reg signed [17:0] b;       // bass filter output

wire signed [17:0] b_n = sat18(x + mul_q15);
wire signed [17:0] t_n = sat18(b + mul_q15);

// Bass low pass: a = 3/1024 -> fc = 250kHz * a / 2pi = ~117Hz
// Boost: filter the input x, y = x + (G-1) * lp(x)
// Cut:   filter the output y, y = x - (1/G-1) * lp(y), using the previous
//        filter state. As a is very small, the one sample delay in the
//        feedback path is negligible. DC and HF gains are exact.
wire signed [17:0] lp_bass_in = bass_boost ? mix_in : b_n;
wire signed [31:0] d_bass     = $signed({ lp_bass_in, 12'd0 }) - lp_bass;
wire signed [29:0] lp_bass_n  = lp_bass + (d_bass >>> 9) + (d_bass >>> 10);

// Treble low pass: a = 1/8+1/16+1/64 = 0.203 -> fc = -ln(1-a)*250kHz/2pi = ~9kHz
// Boost: y = b + (G-1) * (b - lp(b))
// Cut:   y = b - c * (b - lp_prev), with c = m/(1+m), m = (1/G-1)*(1-a), which
//        is the exact solution of b = y + (1/G-1) * (y - lp(y))
wire signed [17:0] lp_treble_in = treble_boost ? b : t_n;
wire signed [31:0] d_treble     = $signed({ lp_treble_in, 12'd0 }) - lp_treble;
wire signed [29:0] lp_treble_n  = lp_treble + (d_treble >>> 3) + (d_treble >>> 4) + (d_treble >>> 6);
wire signed [17:0] hp_treble    = sat18(b - ((treble_boost ? lp_treble_n : lp_treble) >>> 12));

always @(posedge clk) begin
	if(reset) begin
		lp_bass_l   <= 30'sd0;
		lp_bass_r   <= 30'sd0;
		lp_treble_l <= 30'sd0;
		lp_treble_r <= 30'sd0;
		audio_l     <= 16'sd0;
		audio_r     <= 16'sd0;
	end else if(busy) begin
		case(step[2:0])
			// bass
			3'd0: begin
				x     <= mix_in;
				mul_a <= sat18((bass_boost ? lp_bass_n : lp_bass) >>> 12);
				mul_b <= gain_bass;
				// boost: update filter with the input
				if(bass_boost) begin
					if(ch) lp_bass_r <= lp_bass_n;
					else   lp_bass_l <= lp_bass_n;
				end
			end

			3'd2: begin
				b <= b_n;
				// cut: update filter with the output
				if(!bass_boost) begin
					if(ch) lp_bass_r <= lp_bass_n;
					else   lp_bass_l <= lp_bass_n;
				end
			end

			// treble
			3'd3: begin
				mul_a <= hp_treble;
				mul_b <= gain_treble;
				if(treble_boost) begin
					if(ch) lp_treble_r <= lp_treble_n;
					else   lp_treble_l <= lp_treble_n;
				end
			end

			// volume
			3'd5: begin
				mul_a <= t_n;
				mul_b <= ch ? gain_vol_r : gain_vol_l;
				if(!treble_boost) begin
					if(ch) lp_treble_r <= lp_treble_n;
					else   lp_treble_l <= lp_treble_n;
				end
			end

			3'd7:
				if(ch) audio_r <= sat16(mul_q15);
				else   audio_l <= sat16(mul_q15);

			default: ;
		endcase
	end
end

endmodule
