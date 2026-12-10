`default_nettype none

module tt_um_jack065_sg_flag (
    input  wire [7:0] ui_in,    // (DIP switches)
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,   
    output wire [7:0] uio_out,  
    output wire [7:0] uio_oe, 
    input  wire       ena,  
    input  wire       clk,      
    input  wire       rst_n    
);

    assign uio_out = 8'b0;
    assign uio_oe  = 8'b0;

    reg [9:0] h_count;
    reg [9:0] v_count;

    wire h_end = (h_count == 10'd799);
    wire v_end = (v_count == 10'd524);

    always @(posedge clk) begin
        if (!rst_n) begin
            h_count <= 10'd0;
            v_count <= 10'd0;
        end else begin
            if (h_end) begin
                h_count <= 10'd0;
                if (v_end)
                    v_count <= 10'd0;
                else
                    v_count <= v_count + 10'd1;
            end else begin
                h_count <= h_count + 10'd1;
            end
        end
    end

    wire hsync_c   = ~((h_count >= 10'd656) && (h_count < 10'd752));
    wire vsync_c   = ~((v_count >= 10'd490) && (v_count < 10'd492));
    wire visible_c = (h_count < 10'd640) && (v_count < 10'd480);

    // -------------------------------------------------------------------------
    // DIP Switch Controls & Animation Phase Counter
    // -------------------------------------------------------------------------
    wire [1:0] wind_mode = ui_in[1:0]; // 00=Off, 01=Light, 10=Med, 11=Strong
    wire       enable_3d = ui_in[2];   // 1=3D wave & fold lighting
    wire       show_pole = ui_in[3];   // 1=Show flagpole

    reg [7:0] phase;
    wire frame_tick = (h_count == 10'd0) && (v_count == 10'd480);

    always @(posedge clk) begin
        if (!rst_n) begin
            phase <= 8'd0;
        end else if (frame_tick) begin
            case (wind_mode)
                2'b00: phase <= phase;            // No wind: freeze phase
                2'b01: phase <= phase + 8'd2;     // Light breeze
                2'b10: phase <= phase + 8'd5;     // Moderate wind
                2'b11: phase <= phase + 8'd9;     // Strong wind
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Stage 1: 3D Smooth Sine Cloth Wave & Coordinate Mapping
    // -------------------------------------------------------------------------
    wire       in_u = !h_count[9] && (h_count[8] || h_count[7]);
    wire [1:0] u_hi = h_count[8:7] - 2'd1;
    wire [8:0] u    = {u_hi, h_count[6:0]};

    wire [7:0] wave_angle = u[7:0] - phase;
    wire [4:0] sin_idx    = wave_angle[6] ? ~wave_angle[5:1] : wave_angle[5:1];

    reg [4:0] sin_mag;
    always @(*) begin
        case (sin_idx)
            5'd0:  sin_mag = 5'd0;  5'd1:  sin_mag = 5'd2;  5'd2:  sin_mag = 5'd3;  5'd3:  sin_mag = 5'd5;
            5'd4:  sin_mag = 5'd6;  5'd5:  sin_mag = 5'd8;  5'd6:  sin_mag = 5'd9;  5'd7:  sin_mag = 5'd10;
            5'd8:  sin_mag = 5'd12; 5'd9:  sin_mag = 5'd13; 5'd10: sin_mag = 5'd15; 5'd11: sin_mag = 5'd16;
            5'd12: sin_mag = 5'd17; 5'd13: sin_mag = 5'd18; 5'd14: sin_mag = 5'd20; 5'd15: sin_mag = 5'd21;
            5'd16: sin_mag = 5'd22; 5'd17: sin_mag = 5'd23; 5'd18: sin_mag = 5'd24; 5'd19: sin_mag = 5'd25;
            5'd20: sin_mag = 5'd26; 5'd21: sin_mag = 5'd27; 5'd22: sin_mag = 5'd27; 5'd23: sin_mag = 5'd28;
            5'd24: sin_mag = 5'd29; 5'd25: sin_mag = 5'd29; 5'd26: sin_mag = 5'd30; 5'd27: sin_mag = 5'd30;
            5'd28: sin_mag = 5'd30; 5'd29: sin_mag = 5'd31; 5'd30: sin_mag = 5'd31; 5'd31: sin_mag = 5'd31;
        endcase
    end

    wire [5:0]  wave_u = wave_angle[7] ? (6'd31 - {1'b0, sin_mag}) : (6'd31 + {1'b0, sin_mag});
    wire [5:0]  env_u  = u[8:3];

    wire [11:0] prod_u = {6'd0, wave_u} * {6'd0, env_u};
    wire [11:0] zero_u = {1'b0, env_u, 5'd0} - {6'd0, env_u};

    wire [6:0] wave_mag_s = (!enable_3d || wind_mode == 2'b00) ? 7'd0 :
                            (wind_mode == 2'b01) ? {2'd0, prod_u[11:7]} :
                            (wind_mode == 2'b10) ? {1'd0, prod_u[11:6]} :
                                                   prod_u[11:5];

    wire [6:0] zero_mag_s = (!enable_3d || wind_mode == 2'b00) ? 7'd0 :
                            (wind_mode == 2'b01) ? {2'd0, zero_u[11:7]} :
                            (wind_mode == 2'b10) ? {1'd0, zero_u[11:6]} :
                                                   zero_u[11:5];

    wire [10:0] v_lhs = {1'b0, v_count} + {4'd0, wave_mag_s};
    wire [10:0] v_rhs = 11'd112         + {4'd0, zero_mag_s};
    wire [10:0] v_raw = v_lhs - v_rhs;
    wire        in_v  = (v_lhs >= v_rhs) && (v_raw < 11'd256);

    wire hit_flag_c = in_u && in_v;
    wire hit_pole_c = show_pole && (h_count >= 10'd118) && (h_count < 10'd128) && (v_count >= 10'd92);
    wire pole_hi_c  = (h_count >= 10'd121) && (h_count <= 10'd123);
    wire fold_lit_c = (!enable_3d) || (wind_mode == 2'b00) || (env_u < 6'd3) || ~(wave_angle[7] ^ wave_angle[6]);

    // -------------------------------------------------------------------------
    // Pipeline Register (Keeps hsync/vsync locked with pixel coordinates)
    // -------------------------------------------------------------------------
    reg       hsync_d, vsync_d, visible_d;
    reg       hit_flag_d, hit_pole_d, pole_hi_d, v_bottom_d, fold_lit_d;
    reg [8:0] u_d;
    reg [7:0] v_d;

    always @(posedge clk) begin
        if (!rst_n) begin
            hsync_d    <= 1'b1;
            vsync_d    <= 1'b1;
            visible_d  <= 1'b0;
            hit_flag_d <= 1'b0;
            hit_pole_d <= 1'b0;
            pole_hi_d  <= 1'b0;
            v_bottom_d <= 1'b0;
            fold_lit_d <= 1'b1;
            u_d        <= 9'd0;
            v_d        <= 8'd0;
        end else begin
            hsync_d    <= hsync_c;
            vsync_d    <= vsync_c;
            visible_d  <= visible_c;
            hit_flag_d <= hit_flag_c;
            hit_pole_d <= hit_pole_c;
            pole_hi_d  <= pole_hi_c;
            v_bottom_d <= (v_count >= 10'd240);
            fold_lit_d <= fold_lit_c;
            u_d        <= u;
            v_d        <= v_raw[7:0];
        end
    end

    // -------------------------------------------------------------------------
    // Stage 2: Crescent Moon, Stars & RGB Color Generation
    // -------------------------------------------------------------------------
    wire is_top_half = (v_d < 8'd128);

    wire [7:0] ady          = (v_d >= 8'd64) ? (v_d - 8'd64) : (8'd64 - v_d);
    wire       ady_in_range = (ady < 8'd46);

    reg [6:0] cres_min;
    reg [6:0] cres_max;
    always @(*) begin
        case (ady[5:0])
            6'd0,  6'd1,  6'd2,  6'd3,  6'd4,
            6'd5,  6'd6,  6'd7,  6'd8,  6'd9:  begin cres_min = 7'd29; cres_max = 7'd48; end
            6'd10, 6'd11, 6'd12:               begin cres_min = 7'd30; cres_max = 7'd49; end
            6'd13:                             begin cres_min = 7'd30; cres_max = 7'd50; end
            6'd14, 6'd15:                      begin cres_min = 7'd31; cres_max = 7'd50; end
            6'd16:                             begin cres_min = 7'd31; cres_max = 7'd51; end
            6'd17:                             begin cres_min = 7'd32; cres_max = 7'd51; end
            6'd18:                             begin cres_min = 7'd32; cres_max = 7'd52; end
            6'd19:                             begin cres_min = 7'd33; cres_max = 7'd52; end
            6'd20:                             begin cres_min = 7'd33; cres_max = 7'd53; end
            6'd21:                             begin cres_min = 7'd34; cres_max = 7'd53; end
            6'd22:                             begin cres_min = 7'd34; cres_max = 7'd54; end
            6'd23:                             begin cres_min = 7'd35; cres_max = 7'd54; end
            6'd24:                             begin cres_min = 7'd35; cres_max = 7'd55; end
            6'd25:                             begin cres_min = 7'd36; cres_max = 7'd56; end
            6'd26, 6'd27:                      begin cres_min = 7'd37; cres_max = 7'd57; end
            6'd28:                             begin cres_min = 7'd38; cres_max = 7'd58; end
            6'd29:                             begin cres_min = 7'd39; cres_max = 7'd59; end
            6'd30:                             begin cres_min = 7'd40; cres_max = 7'd60; end
            6'd31:                             begin cres_min = 7'd41; cres_max = 7'd61; end
            6'd32:                             begin cres_min = 7'd41; cres_max = 7'd62; end
            6'd33:                             begin cres_min = 7'd42; cres_max = 7'd64; end
            6'd34:                             begin cres_min = 7'd44; cres_max = 7'd65; end
            6'd35:                             begin cres_min = 7'd45; cres_max = 7'd66; end
            6'd36:                             begin cres_min = 7'd46; cres_max = 7'd68; end
            6'd37:                             begin cres_min = 7'd47; cres_max = 7'd70; end
            6'd38:                             begin cres_min = 7'd49; cres_max = 7'd72; end
            6'd39:                             begin cres_min = 7'd50; cres_max = 7'd74; end
            6'd40:                             begin cres_min = 7'd52; cres_max = 7'd77; end
            6'd41:                             begin cres_min = 7'd54; cres_max = 7'd80; end
            6'd42:                             begin cres_min = 7'd56; cres_max = 7'd92; end
            6'd43:                             begin cres_min = 7'd58; cres_max = 7'd90; end
            6'd44:                             begin cres_min = 7'd61; cres_max = 7'd87; end
            6'd45:                             begin cres_min = 7'd65; cres_max = 7'd83; end
            default:                           begin cres_min = 7'd127; cres_max = 7'd0; end
        endcase
    end

    wire in_crescent = is_top_half && ady_in_range && (u_d[8:7] == 2'b00) &&
                       (u_d[6:0] >= cres_min) && (u_d[6:0] <= cres_max);

    reg [8:0] star_cx;
    reg [7:0] star_cy;
    always @(*) begin
        if (v_d < 8'd48) begin
            star_cx = 9'd116; star_cy = 8'd38; // S0 (Top)
        end else if (v_d < 8'd72) begin
            if (u_d < 9'd116) begin
                star_cx = 9'd91;  star_cy = 8'd56; // S4 (Upper Left)
            end else begin
                star_cx = 9'd141; star_cy = 8'd56; // S1 (Upper Right)
            end
        end else begin
            if (u_d < 9'd116) begin
                star_cx = 9'd101; star_cy = 8'd85; // S3 (Lower Left)
            end else begin
                star_cx = 9'd131; star_cy = 8'd85; // S2 (Lower Right)
            end
        end
    end

    wire in_any_star;
    sg_star_eval star_shared (
        .u   (u_d),
        .v   (v_d),
        .cx  (star_cx),
        .cy  (star_cy),
        .hit (in_any_star)
    );

    wire is_white_emblem = in_crescent || (is_top_half && in_any_star);

    reg [1:0] r, g, b;
    always @(*) begin
        if (!visible_d) begin
            r = 2'b00; g = 2'b00; b = 2'b00;
        end else if (hit_flag_d) begin
            if (!is_top_half || is_white_emblem) begin
                r = fold_lit_d ? 2'b11 : 2'b10;
                g = fold_lit_d ? 2'b11 : 2'b10;
                b = fold_lit_d ? 2'b11 : 2'b10;
            end else begin
                r = fold_lit_d ? 2'b11 : 2'b10;
                g = 2'b00;
                b = 2'b00;
            end
        end else if (hit_pole_d) begin
            if (pole_hi_d) begin
                r = 2'b11; g = 2'b11; b = 2'b11;
            end else begin
                r = 2'b01; g = 2'b01; b = 2'b01;
            end
        end else begin
            r = 2'b01;
            g = v_bottom_d ? 2'b11 : 2'b10;
            b = 2'b11;
        end
    end

    // -------------------------------------------------------------------------
    // Registered TinyVGA Pmod Output (Eliminates Output Delay & DAC Skew)
    // -------------------------------------------------------------------------
    reg [7:0] uo_out_reg;
    always @(posedge clk) begin
        if (!rst_n) begin
            uo_out_reg <= 8'b1000_1000; // hsync=1, vsync=1 (inactive), RGB=0
        end else begin
            uo_out_reg <= {hsync_d, b[0], g[0], r[0], vsync_d, b[1], g[1], r[1]};
        end
    end

    assign uo_out = uo_out_reg;

    // Sink unused bits to satisfy Verilator UNUSEDSIGNAL
    wire _unused = &{ena, ui_in[7:4], uio_in, wave_angle[0], prod_u[4:0], zero_u[4:0], 1'b0};

endmodule

// =============================================================================
// Compact Horizontally-Symmetric 5-Pointed Star Evaluator (15x15 -> 15x8 ROM)
// =============================================================================
module sg_star_eval (
    input  wire [8:0] u,
    input  wire [7:0] v,
    input  wire [8:0] cx,
    input  wire [7:0] cy,
    output reg        hit
);
    wire [9:0] u_off = {1'b0, u} + 10'd7;
    wire [8:0] v_off = {1'b0, v} + 9'd7;

    wire in_box = (u_off >= {1'b0, cx}) && (u_off <= {1'b0, cx} + 10'd14) &&
                  (v_off >= {1'b0, cy}) && (v_off <= {1'b0, cy} + 9'd14);

    wire [9:0] col_full = u_off - {1'b0, cx};
    wire [8:0] row_full = v_off - {1'b0, cy};

    wire [3:0] col = col_full[3:0];
    wire [3:0] row = row_full[3:0];

    // Fold horizontally around center column (col == 7 -> dist_c == 0)
    wire [3:0] dist_c_full = (col >= 4'd7) ? (col - 4'd7) : (4'd7 - col);
    wire [2:0] dist_c      = dist_c_full[2:0];

    wire _unused_star = &{col_full[9:4], row_full[8:4], dist_c_full[3], 1'b0};

    reg [7:0] star_half_row;
    always @(*) begin
        case (row)
            4'd0:  star_half_row = 8'b00000001;
            4'd1:  star_half_row = 8'b00000001;
            4'd2:  star_half_row = 8'b00000011;
            4'd3:  star_half_row = 8'b00000011;
            4'd4:  star_half_row = 8'b00000111;
            4'd5:  star_half_row = 8'b11111111;
            4'd6:  star_half_row = 8'b01111111;
            4'd7:  star_half_row = 8'b00111111;
            4'd8:  star_half_row = 8'b00011111;
            4'd9:  star_half_row = 8'b00011111;
            4'd10: star_half_row = 8'b00111110;
            4'd11: star_half_row = 8'b00111000;
            4'd12: star_half_row = 8'b01100000;
            4'd13: star_half_row = 8'b01000000;
            default: star_half_row = 8'b00000000;
        endcase

        hit = in_box ? star_half_row[dist_c] : 1'b0;
    end
endmodule
