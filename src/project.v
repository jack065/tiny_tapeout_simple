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

    // -------------------------------------------------------------------------
    // DIP Switch Controls & Animation Phase Counter
    // -------------------------------------------------------------------------
    wire [1:0] wind_mode = ui_in[1:0]; // 00=Off, 01=Light, 10=Med, 11=Strong
    wire       enable_3d = ui_in[2];   // 1=3D wave & fold lighting
    wire       show_pole = ui_in[3];   // 1=Show flagpole

    reg [7:0]  phase1;
    reg [7:0]  phase2;
    reg [15:0] lfsr;
    reg [4:0]  gust_amp;
    reg [1:0]  gust_timer;
    wire frame_tick = (h_count == 10'd0) && (v_count == 10'd480);

    always @(posedge clk) begin
        if (!rst_n) begin
            phase1     <= 8'd0;
            phase2     <= 8'd0;
            lfsr       <= 16'hACE1;
            gust_amp   <= 5'd16;
            gust_timer <= 2'd0;
        end else if (frame_tick && (wind_mode != 2'b00)) begin
            lfsr       <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
            gust_timer <= gust_timer + 2'd1;
            if (gust_timer == 2'd3) begin
                if (lfsr[0] && (gust_amp != 5'd31))
                    gust_amp <= gust_amp + 5'd1;
                else if (!lfsr[0] && (gust_amp != 5'd4))
                    gust_amp <= gust_amp - 5'd1;
            end
            case (wind_mode)
                2'b01: begin
                    phase1 <= phase1 + 8'd1 + {7'd0, gust_amp[4]};
                    phase2 <= phase2 + 8'd2 + {7'd0, lfsr[1]};
                end
                2'b10: begin
                    phase1 <= phase1 + 8'd4 + {6'd0, gust_amp[4:3]};
                    phase2 <= phase2 + 8'd6 + {6'd0, lfsr[2:1]};
                end
                default: begin
                    phase1 <= phase1 + 8'd7 + {6'd0, gust_amp[4:3]};
                    phase2 <= phase2 + 8'd11 + {5'd0, lfsr[3:1]};
                end
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Dual-Wave Sine LUT, Gust Envelope & Sync Generation
    // -------------------------------------------------------------------------
    function [4:0] sin5;
        input [4:0] idx;
        begin
            case (idx)
                5'd0:  sin5 = 5'd0;  5'd1:  sin5 = 5'd2;  5'd2:  sin5 = 5'd3;  5'd3:  sin5 = 5'd5;
                5'd4:  sin5 = 5'd6;  5'd5:  sin5 = 5'd8;  5'd6:  sin5 = 5'd9;  5'd7:  sin5 = 5'd10;
                5'd8:  sin5 = 5'd12; 5'd9:  sin5 = 5'd13; 5'd10: sin5 = 5'd15; 5'd11: sin5 = 5'd16;
                5'd12: sin5 = 5'd17; 5'd13: sin5 = 5'd18; 5'd14: sin5 = 5'd20; 5'd15: sin5 = 5'd21;
                5'd16: sin5 = 5'd22; 5'd17: sin5 = 5'd23; 5'd18: sin5 = 5'd24; 5'd19: sin5 = 5'd25;
                5'd20: sin5 = 5'd26; 5'd21: sin5 = 5'd27; 5'd22: sin5 = 5'd27; 5'd23: sin5 = 5'd28;
                5'd24: sin5 = 5'd29; 5'd25: sin5 = 5'd29; 5'd26: sin5 = 5'd30; 5'd27: sin5 = 5'd30;
                5'd28: sin5 = 5'd30; 5'd29: sin5 = 5'd31; 5'd30: sin5 = 5'd31; 5'd31: sin5 = 5'd31;
            endcase
        end
    endfunction

    wire       in_u_c = !h_count[9] && (h_count[8] || h_count[7]);
    wire [1:0] u_hi_c = h_count[8:7] - 2'd1;
    wire [8:0] u_c    = {u_hi_c, h_count[6:0]};

    wire [7:0] wave_angle1_c = u_c[7:0] - phase1;
    wire [4:0] sin_idx1_c    = wave_angle1_c[6] ? ~wave_angle1_c[5:1] : wave_angle1_c[5:1];
    wire [4:0] sin_mag1_c    = sin5(sin_idx1_c);
    wire signed [5:0] sin1_s = wave_angle1_c[7] ? -$signed({1'b0, sin_mag1_c}) : $signed({1'b0, sin_mag1_c});

    wire [7:0] wave_angle2_c = {u_c[6:0], 1'b0} + {2'b00, v_count[8:3]} - phase2;
    wire [4:0] sin_idx2_c    = wave_angle2_c[6] ? ~wave_angle2_c[5:1] : wave_angle2_c[5:1];
    wire [4:0] sin_mag2_c    = sin5(sin_idx2_c);
    wire signed [5:0] sin2_s = wave_angle2_c[7] ? -$signed({1'b0, sin_mag2_c}) : $signed({1'b0, sin_mag2_c});

    wire signed [6:0] wave_sum_s = {sin1_s[5], sin1_s} + {{2{sin2_s[5]}}, sin2_s[5:1]};
    wire signed [6:0] wave_s_c   = (gust_amp[4:3] == 2'b00) ? {{1{wave_sum_s[6]}}, wave_sum_s[6:1]} :
                                   (gust_amp[4:3] == 2'b01) ? ({{1{wave_sum_s[6]}}, wave_sum_s[6:1]} + {{2{wave_sum_s[6]}}, wave_sum_s[6:2]}) :
                                   (gust_amp[4:3] == 2'b10) ? wave_sum_s :
                                                              (wave_sum_s + {{2{wave_sum_s[6]}}, wave_sum_s[6:2]});

    wire [8:0]  u_minus_48 = u_c - 9'd48;
    wire [6:0]  env_u_c    = (u_c < 9'd48) ? {1'b0, u_c[5:0]} : (7'd48 + {1'b0, u_minus_48[8:3]});
    wire [7:0] cos_angle1_c = wave_angle1_c + 8'd64;
    wire [4:0] cos_idx1_c   = cos_angle1_c[6] ? ~cos_angle1_c[5:1] : cos_angle1_c[5:1];
    wire [4:0] cos_mag1_c   = sin5(cos_idx1_c);
    wire signed [5:0] cos1_s = cos_angle1_c[7] ? -$signed({1'b0, cos_mag1_c}) : $signed({1'b0, cos_mag1_c});

    wire [7:0] cos_angle2_c = wave_angle2_c + 8'd64;
    wire [4:0] cos_idx2_c   = cos_angle2_c[6] ? ~cos_angle2_c[5:1] : cos_angle2_c[5:1];
    wire [4:0] cos_mag2_c   = sin5(cos_idx2_c);
    wire signed [5:0] cos2_s = cos_angle2_c[7] ? -$signed({1'b0, cos_mag2_c}) : $signed({1'b0, cos_mag2_c});

    wire signed [6:0] slope_raw_s = {cos1_s[5], cos1_s} + {{2{cos2_s[5]}}, cos2_s[5:1]};
    wire signed [6:0] slope_att_s = (env_u_c < 7'd4)  ? {{2{slope_raw_s[6]}}, slope_raw_s[6:2]} :
                                    (env_u_c < 7'd12) ? {{1{slope_raw_s[6]}}, slope_raw_s[6:1]} :
                                                        slope_raw_s;

    wire signed [6:0] shade_raw_s = (!enable_3d || (wind_mode == 2'b00)) ? 7'sd31 :
                                    (7'sd24 + {{1{slope_att_s[6]}}, slope_att_s[6:1]});
    wire [4:0] shade_base_c = (shade_raw_s < 7'sd16) ? 5'd16 :
                              (shade_raw_s > 7'sd31) ? 5'd31 : shade_raw_s[4:0];

    wire [4:0] pole_shadow_sub = (show_pole && enable_3d) ?
                                 ((u_c < 9'd4) ? 5'd6 : ((u_c < 9'd10) ? 5'd3 : 5'd0)) : 5'd0;
    wire [4:0] shade_c  = (shade_base_c > (5'd12 + pole_shadow_sub)) ? (shade_base_c - pole_shadow_sub) : 5'd12;
    wire [1:0] bxy      = h_count[1:0] ^ v_count[1:0];
    wire [3:0] bayer4_c = {bxy[0], v_count[0], bxy[1], v_count[1]};

    wire       pole_finial_c = show_pole && (h_count >= 10'd117) && (h_count <= 10'd128) && (v_count >= 10'd32) && (v_count < 10'd42);
    wire       hit_pole_c    = (show_pole && (h_count >= 10'd118) && (h_count < 10'd128) && (v_count >= 10'd40) && (v_count <= 10'd436)) || pole_finial_c;
    wire [1:0] pole_shade_c  = ((h_count == 10'd121) || (h_count == 10'd122)) ? 2'b11 :
                               ((h_count == 10'd120) || (h_count == 10'd123) || (h_count == 10'd124)) ? 2'b10 : 2'b01;
    wire is_ground_c = (v_count >= 10'd380);
    wire hsync_c     = ~((h_count >= 10'd656) && (h_count < 10'd752));
    wire vsync_c     = ~((v_count >= 10'd490) && (v_count < 10'd492));
    wire visible_c   = (h_count < 10'd640) && (v_count < 10'd480);

    reg signed [6:0] wave_s1;
    reg [6:0]  env_u_s1;
    reg [9:0]  v_count_s1;
    reg [8:0]  u_s1;
    reg [1:0]  wind_mode_s1, pole_shade_s1;
    reg [3:0]  bayer4_s1;
    reg [4:0]  shade_s1;
    reg        enable_3d_s1, in_u_s1, hit_pole_s1, pole_finial_s1, v_bottom_s1, is_ground_s1;
    reg        hsync_s1, vsync_s1, visible_s1;

    always @(posedge clk) begin
        if (!rst_n) begin
            wave_s1        <= 7'sd0;
            env_u_s1       <= 7'd0;
            v_count_s1     <= 10'd0;
            u_s1           <= 9'd0;
            wind_mode_s1   <= 2'd0;
            enable_3d_s1   <= 1'b0;
            in_u_s1        <= 1'b0;
            hit_pole_s1    <= 1'b0;
            pole_finial_s1 <= 1'b0;
            pole_shade_s1  <= 2'd0;
            v_bottom_s1    <= 1'b0;
            is_ground_s1   <= 1'b0;
            shade_s1       <= 5'd31;
            bayer4_s1      <= 4'd0;
            hsync_s1       <= 1'b1;
            vsync_s1       <= 1'b1;
            visible_s1     <= 1'b0;
        end else begin
            wave_s1        <= wave_s_c;
            env_u_s1       <= env_u_c;
            v_count_s1     <= v_count;
            u_s1           <= u_c;
            wind_mode_s1   <= wind_mode;
            enable_3d_s1   <= enable_3d;
            in_u_s1        <= in_u_c;
            hit_pole_s1    <= hit_pole_c;
            pole_finial_s1 <= pole_finial_c;
            pole_shade_s1  <= pole_shade_c;
            v_bottom_s1    <= (v_count >= 10'd240);
            is_ground_s1   <= is_ground_c;
            shade_s1       <= shade_c;
            bayer4_s1      <= bayer4_c;
            hsync_s1       <= hsync_c;
            vsync_s1       <= vsync_c;
            visible_s1     <= visible_c;
        end
    end

    // -------------------------------------------------------------------------
    // Signed Wave x Pivot-Distance Multiplier
    // -------------------------------------------------------------------------
    wire signed [13:0] prod_s_c = wave_s1 * $signed({1'b0, env_u_s1});

    reg signed [13:0] prod_s2;
    reg [9:0]  v_count_s2;
    reg [8:0]  u_s2;
    reg [1:0]  wind_mode_s2, pole_shade_s2;
    reg [3:0]  bayer4_s2;
    reg [4:0]  shade_s2;
    reg        enable_3d_s2, in_u_s2, hit_pole_s2, pole_finial_s2, v_bottom_s2, is_ground_s2;
    reg        hsync_s2, vsync_s2, visible_s2;

    always @(posedge clk) begin
        if (!rst_n) begin
            prod_s2        <= 14'sd0;
            v_count_s2     <= 10'd0;
            u_s2           <= 9'd0;
            wind_mode_s2   <= 2'd0;
            enable_3d_s2   <= 1'b0;
            in_u_s2        <= 1'b0;
            hit_pole_s2    <= 1'b0;
            pole_finial_s2 <= 1'b0;
            pole_shade_s2  <= 2'd0;
            v_bottom_s2    <= 1'b0;
            is_ground_s2   <= 1'b0;
            shade_s2       <= 5'd31;
            bayer4_s2      <= 4'd0;
            hsync_s2       <= 1'b1;
            vsync_s2       <= 1'b1;
            visible_s2     <= 1'b0;
        end else begin
            prod_s2        <= prod_s_c;
            v_count_s2     <= v_count_s1;
            u_s2           <= u_s1;
            wind_mode_s2   <= wind_mode_s1;
            enable_3d_s2   <= enable_3d_s1;
            in_u_s2        <= in_u_s1;
            hit_pole_s2    <= hit_pole_s1;
            pole_finial_s2 <= pole_finial_s1;
            pole_shade_s2  <= pole_shade_s1;
            v_bottom_s2    <= v_bottom_s1;
            is_ground_s2   <= is_ground_s1;
            shade_s2       <= shade_s1;
            bayer4_s2      <= bayer4_s1;
            hsync_s2       <= hsync_s1;
            vsync_s2       <= vsync_s1;
            visible_s2     <= visible_s1;
        end
    end

    // -------------------------------------------------------------------------
    // Vertical Wave Displacement & Flag Bounds (Anchored at u=0)
    // -------------------------------------------------------------------------
    wire signed [7:0] disp_s = (!enable_3d_s2 || wind_mode_s2 == 2'b00) ? 8'sd0 :
                               (wind_mode_s2 == 2'b01) ? {{3{prod_s2[13]}}, prod_s2[13:9]} :
                               (wind_mode_s2 == 2'b10) ? {{2{prod_s2[13]}}, prod_s2[13:8]} :
                                                         {{1{prod_s2[13]}}, prod_s2[13:7]};

    wire signed [10:0] v_raw_s    = $signed({1'b0, v_count_s2}) - 11'sd48 + {{3{disp_s[7]}}, disp_s};
    wire               in_v       = (v_raw_s >= 11'sd0) && (v_raw_s < 11'sd256);
    wire               hit_flag_c = in_u_s2 && in_v;

    wire signed [10:0] sh_v_s          = $signed({1'b0, v_count_s2}) - 11'sd406 + {{5{disp_s[7]}}, disp_s[7:2]};
    wire               in_flag_shad    = enable_3d_s2 && in_u_s2 && (sh_v_s >= 11'sd0) && (sh_v_s < 11'sd34);
    wire               in_pole_shad    = hit_pole_s2 ? 1'b0 : (enable_3d_s2 && in_u_s2 && (u_s2 < 9'd36) && (v_count_s2 >= 10'd431) && (v_count_s2 <= 10'd437));
    wire               in_ground_shad_c = in_flag_shad || in_pole_shad;

    wire signed [9:0]  u_warp_s   = $signed({1'b0, u_s2}) + {{5{disp_s[7]}}, disp_s[7:3]};
    wire        [8:0]  u_warp_c   = u_warp_s[9] ? 9'd0 : u_warp_s[8:0];

    reg [8:0] u_s3;
    reg [7:0] v_s3;
    reg [4:0] shade_s3;
    reg [3:0] bayer4_s3;
    reg [1:0] pole_shade_s3;
    reg       hit_flag_s3, hit_pole_s3, pole_finial_s3, v_bottom_s3, is_ground_s3, in_ground_shad_s3;
    reg       hsync_s3, vsync_s3, visible_s3;

    always @(posedge clk) begin
        if (!rst_n) begin
            u_s3              <= 9'd0;
            v_s3              <= 8'd0;
            hit_flag_s3       <= 1'b0;
            hit_pole_s3       <= 1'b0;
            pole_finial_s3    <= 1'b0;
            pole_shade_s3     <= 2'd0;
            v_bottom_s3       <= 1'b0;
            is_ground_s3      <= 1'b0;
            in_ground_shad_s3 <= 1'b0;
            shade_s3          <= 5'd31;
            bayer4_s3         <= 4'd0;
            hsync_s3          <= 1'b1;
            vsync_s3          <= 1'b1;
            visible_s3        <= 1'b0;
        end else begin
            u_s3              <= u_warp_c;
            v_s3              <= v_raw_s[7:0];
            hit_flag_s3       <= hit_flag_c;
            hit_pole_s3       <= hit_pole_s2;
            pole_finial_s3    <= pole_finial_s2;
            pole_shade_s3     <= pole_shade_s2;
            v_bottom_s3       <= v_bottom_s2;
            is_ground_s3      <= is_ground_s2;
            in_ground_shad_s3 <= in_ground_shad_c;
            shade_s3          <= shade_s2;
            bayer4_s3         <= bayer4_s2;
            hsync_s3          <= hsync_s2;
            vsync_s3          <= vsync_s2;
            visible_s3        <= visible_s2;
        end
    end

    // -------------------------------------------------------------------------
    // Crescent Moon & 5-Star Emblem Evaluation
    // -------------------------------------------------------------------------
    wire       is_top_half_c = (v_s3 < 8'd128);
    wire [7:0] ady           = (v_s3 >= 8'd64) ? (v_s3 - 8'd64) : (8'd64 - v_s3);
    wire       ady_in_range  = (ady < 8'd46);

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

    wire in_crescent_c = is_top_half_c && ady_in_range && (u_s3[8:7] == 2'b00) &&
                         (u_s3[6:0] >= cres_min) && (u_s3[6:0] <= cres_max);

    reg [8:0] star_cx;
    reg [7:0] star_cy;
    always @(*) begin
        if (v_s3 < 8'd48) begin
            star_cx = 9'd116; star_cy = 8'd38; // S0 (Top)
        end else if (v_s3 < 8'd72) begin
            if (u_s3 < 9'd116) begin
                star_cx = 9'd91;  star_cy = 8'd56; // S4 (Upper Left)
            end else begin
                star_cx = 9'd141; star_cy = 8'd56; // S1 (Upper Right)
            end
        end else begin
            if (u_s3 < 9'd116) begin
                star_cx = 9'd101; star_cy = 8'd85; // S3 (Lower Left)
            end else begin
                star_cx = 9'd131; star_cy = 8'd85; // S2 (Lower Right)
            end
        end
    end

    wire in_any_star_c;
    sg_star_eval star_shared (
        .u   (u_s3),
        .v   (v_s3),
        .cx  (star_cx),
        .cy  (star_cy),
        .hit (in_any_star_c)
    );

    wire is_white_emblem_c = in_crescent_c || (is_top_half_c && in_any_star_c);

    reg       is_top_half_s4, is_white_emblem_s4;
    reg [4:0] shade_s4;
    reg [3:0] bayer4_s4;
    reg [1:0] pole_shade_s4;
    reg       hit_flag_s4, hit_pole_s4, pole_finial_s4, v_bottom_s4, is_ground_s4, in_ground_shad_s4;
    reg       hsync_s4, vsync_s4, visible_s4;

    always @(posedge clk) begin
        if (!rst_n) begin
            is_top_half_s4     <= 1'b0;
            is_white_emblem_s4 <= 1'b0;
            hit_flag_s4        <= 1'b0;
            hit_pole_s4        <= 1'b0;
            pole_finial_s4     <= 1'b0;
            pole_shade_s4      <= 2'd0;
            v_bottom_s4        <= 1'b0;
            is_ground_s4       <= 1'b0;
            in_ground_shad_s4  <= 1'b0;
            shade_s4           <= 5'd31;
            bayer4_s4          <= 4'd0;
            hsync_s4           <= 1'b1;
            vsync_s4           <= 1'b1;
            visible_s4         <= 1'b0;
        end else begin
            is_top_half_s4     <= is_top_half_c;
            is_white_emblem_s4 <= is_white_emblem_c;
            hit_flag_s4        <= hit_flag_s3;
            hit_pole_s4        <= hit_pole_s3;
            pole_finial_s4     <= pole_finial_s3;
            pole_shade_s4      <= pole_shade_s3;
            v_bottom_s4        <= v_bottom_s3;
            is_ground_s4       <= is_ground_s3;
            in_ground_shad_s4  <= in_ground_shad_s3;
            shade_s4           <= shade_s3;
            bayer4_s4          <= bayer4_s3;
            hsync_s4           <= hsync_s3;
            vsync_s4           <= vsync_s3;
            visible_s4         <= visible_s3;
        end
    end

    // -------------------------------------------------------------------------
    // 4x4 Bayer-Dithered RGB222 Output & Ground Shadow
    // -------------------------------------------------------------------------
    wire [1:0] dith_val = (shade_s4 == 5'd31) ? 2'b11 :
                          (shade_s4[4]) ? (2'b10 + {1'b0, (shade_s4[3:0] > bayer4_s4)}) :
                                          (2'b01 + {1'b0, (shade_s4[3:0] > bayer4_s4)});

    reg [1:0] r, g, b;
    always @(*) begin
        if (!visible_s4) begin
            r = 2'b00; g = 2'b00; b = 2'b00;
        end else if (hit_flag_s4) begin
            if (!is_top_half_s4 || is_white_emblem_s4) begin
                r = dith_val;
                g = dith_val;
                b = dith_val;
            end else begin
                r = dith_val;
                g = 2'b00;
                b = 2'b00;
            end
        end else if (hit_pole_s4) begin
            if (pole_finial_s4) begin
                r = 2'b11;
                g = (pole_shade_s4 == 2'b11) ? 2'b11 : 2'b10;
                b = (pole_shade_s4 == 2'b11) ? 2'b01 : 2'b00;
            end else begin
                r = pole_shade_s4;
                g = pole_shade_s4;
                b = pole_shade_s4;
            end
        end else if (is_ground_s4) begin
            if (in_ground_shad_s4) begin
                r = 2'b00; g = 2'b01; b = 2'b00;
            end else begin
                r = 2'b01; g = 2'b10; b = 2'b00;
            end
        end else begin
            r = 2'b01;
            g = v_bottom_s4 ? 2'b11 : 2'b10;
            b = 2'b11;
        end
    end

    reg [7:0] uo_out_reg;
    always @(posedge clk) begin
        if (!rst_n) begin
            uo_out_reg <= 8'b1000_1000;
        end else begin
            uo_out_reg <= {hsync_s4, b[0], g[0], r[0], vsync_s4, b[1], g[1], r[1]};
        end
    end

    assign uo_out = uo_out_reg;

    // Sink unused bits to satisfy Verilator UNUSEDSIGNAL
    wire _unused = &{ena, ui_in[7:4], uio_in, wave_angle1_c[0], wave_angle2_c[0], cos_angle1_c[0], cos_angle2_c[0], slope_att_s[0], prod_s2[6:0], v_raw_s[10:8], sh_v_s[10:0], v_count[9], v_count[2], gust_amp[2:0], lfsr[15:4], u_minus_48[2:0], 1'b0};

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
