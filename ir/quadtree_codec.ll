; IronAV2 — Pure LLVM 23 IR AV2 Superblock Quadtree (256x256..4x4) I+P Codec
; Supports arbitrary native resolutions (1920x1080, 1080x1920, 3840x2160 4K+)
; across 5 kbit/s .. 5000 kbit/s with ZERO resolution downscaling.
;
; Wire format per frame (single 15-bit MSAC stream for Y, U, V):
;   [u8 flags (0=Key I, 1=Inter P)][u8 base_q][15-bit MSAC payload]
;   - Key I:  recursive quadtree (root 256 for Y, 128 for U/V) down to 4x4:
;             split=1 -> 4 quadrants; split=0 -> DC fill (S>4 or edge) or 4x4 DCT/TXB
;   - Inter P: 3-way mode per node (0=SKIP, 1=LEAF_UPDATE, 2=SPLIT):
;             mode=0 -> keep ref_u8 untouched (0 writes)
;             mode=1 -> add quantized DC delta (S>4 or edge) or 4x4 DCT/TXB residual
;             mode=2 -> recurse 4 quadrants
; Updates ref_y/ref_u/ref_v (tight u8 planes) in-place -> 100% drift-free!
; 100% pure LLVM 23 IR.

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%Av2MsacEnc = type { i64, i32, i32, ptr, i64, i64, i32 }
%Av2TxbCdfs = type { [3 x i16], [6 x i16], [4 x i16], [5 x i16], [5 x i16], [3 x i16] }
%Av2FrameContext = type {
  [4 x [9 x i16]], [7 x i16], [5 x i16], [3 x i16],
  [5 x i16], [5 x i16], [3 x i16], [9 x i16], [3 x i16], %Av2TxbCdfs
}

; Adaptive CDF bank for quadtree coding:
;   0: [7 x [2 x i16]] split_cdf (binary per depth 0..6)
;   1: [7 x [3 x i16]] pmode_cdf (3-ary SKIP/LEAF/SPLIT per depth 0..6)
;   2: [2 x i16] nz_cdf (is delta non-zero)
;   3: [2 x i16] sign_cdf (sign bit)
;   4: [2 x i16] mag_cdf (unary magnitude continuation)
%QtCdfBank = type { [7 x [3 x i16]], [7 x [4 x i16]], [3 x i16], [3 x i16], [3 x i16] }

declare void @av2_msac_enc_init(ptr, ptr, i64, i32)
declare void @av2_msac_encode_symbol_adapt(ptr, i32, ptr, i32)
declare void @av2_msac_encode_bool_equi(ptr, i32)
declare i64 @av2_msac_enc_finish(ptr)

declare void @av2_msac_init(ptr, ptr, i64, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)
declare i32 @av2_msac_decode_bool_equi(ptr)

declare void @av2_cdf_ctx_init_default(ptr, i32)
declare void @av2_txb_msac_encode_4x4(ptr, ptr, ptr)
declare void @av2_txb_msac_decode_4x4(ptr, ptr, ptr)

declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_idct4x4(ptr, ptr)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)
declare i32 @av2_qindex_to_step(i32)

define internal i32 @qt_clamp255(i32 %v) alwaysinline {
entry:
  %lt = icmp slt i32 %v, 0
  %v1 = select i1 %lt, i32 0, i32 %v
  %gt = icmp sgt i32 %v1, 255
  %v2 = select i1 %gt, i32 255, i32 %v1
  ret i32 %v2
}

define internal i32 @qt_min(i32 %a, i32 %b) alwaysinline {
entry:
  %lt = icmp slt i32 %a, %b
  %r = select i1 %lt, i32 %a, i32 %b
  ret i32 %r
}

define internal i32 @qt_dc_qstep(i32 %qstep) alwaysinline {
entry:
  %d = lshr i32 %qstep, 3
  %lt1 = icmp slt i32 %d, 1
  %r = select i1 %lt1, i32 1, i32 %d
  ret i32 %r
}

define internal i32 @qt_abs(i32 %v) alwaysinline {
entry:
  %neg = icmp slt i32 %v, 0
  %nv = sub i32 0, %v
  %r = select i1 %neg, i32 %nv, i32 %v
  ret i32 %r
}

define internal void @qt_cdf_init(ptr %bank) {
entry:
  br label %dl
dl:
  %d = phi i32 [ 0, %entry ], [ %dn, %dl ]
  %ps0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %d, i32 0
  %ps1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %d, i32 1
  %ps2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %d, i32 2
  store i16 16384, ptr %ps0, align 2
  store i16 0, ptr %ps1, align 2
  store i16 0, ptr %ps2, align 2

  %pm0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 0
  %pm1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 1
  %pm2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 2
  %pm3 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %d, i32 3
  %is_leaf_d = icmp eq i32 %d, 6
  %pm1_v = select i1 %is_leaf_d, i16 0, i16 8192
  store i16 24576, ptr %pm0, align 2
  store i16 %pm1_v, ptr %pm1, align 2
  store i16 0, ptr %pm2, align 2
  store i16 0, ptr %pm3, align 2

  %dn = add i32 %d, 1
  %dc = icmp slt i32 %dn, 7
  br i1 %dc, label %dl, label %rest
rest:
  %nz0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2, i32 0
  %nz1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2, i32 1
  %nz2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2, i32 2
  store i16 16384, ptr %nz0, align 2
  store i16 0, ptr %nz1, align 2
  store i16 0, ptr %nz2, align 2

  %sg0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3, i32 0
  %sg1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3, i32 1
  %sg2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3, i32 2
  store i16 16384, ptr %sg0, align 2
  store i16 0, ptr %sg1, align 2
  store i16 0, ptr %sg2, align 2

  %mg0 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4, i32 0
  %mg1 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4, i32 1
  %mg2 = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4, i32 2
  store i16 16384, ptr %mg0, align 2
  store i16 0, ptr %mg1, align 2
  store i16 0, ptr %mg2, align 2
  ret void
}

; Encode signed integer via MSAC (zero flag + sign + unary/8-bit tail)
define internal void @qt_enc_sint(ptr %enc, ptr %bank, i32 %val) {
entry:
  %p_nz = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2
  %is_z = icmp eq i32 %val, 0
  br i1 %is_z, label %emit_z, label %emit_nz
emit_z:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_nz, i32 1)
  ret void
emit_nz:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_nz, i32 1)
  %p_sg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3
  %is_neg = icmp slt i32 %val, 0
  %sg = zext i1 %is_neg to i32
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %sg, ptr %p_sg, i32 1)
  %av = call i32 @qt_abs(i32 %val)
  %m0 = sub i32 %av, 1
  %p_mg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4
  br label %ul
ul:
  %k = phi i32 [ 0, %emit_nz ], [ %kn, %u_cont ]
  %rem = phi i32 [ %m0, %emit_nz ], [ %rem_n, %u_cont ]
  %is_done = icmp eq i32 %rem, 0
  br i1 %is_done, label %u_stop, label %u_more
u_stop:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_mg, i32 1)
  ret void
u_more:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_mg, i32 1)
  %rem_n = sub i32 %rem, 1
  %kn = add i32 %k, 1
  %at_cap = icmp eq i32 %kn, 12
  br i1 %at_cap, label %emit_bits, label %u_cont
u_cont:
  br label %ul
emit_bits:
  ; Encode remaining 8 bits as equiprobable booleans (covers up to 267)
  br label %bl
bl:
  %bi = phi i32 [ 7, %emit_bits ], [ %bin, %bl ]
  %sh = lshr i32 %rem_n, %bi
  %bit = and i32 %sh, 1
  call void @av2_msac_encode_bool_equi(ptr %enc, i32 %bit)
  %bin = sub i32 %bi, 1
  %bc = icmp sge i32 %bin, 0
  br i1 %bc, label %bl, label %done
done:
  ret void
}

define internal i32 @qt_dec_sint(ptr %dec, ptr %bank) {
entry:
  %p_nz = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 2
  %nz = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_nz, i32 1)
  %is_z = icmp eq i32 %nz, 0
  br i1 %is_z, label %ret_z, label %dec_nz
ret_z:
  ret i32 0
dec_nz:
  %p_sg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 3
  %sg = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_sg, i32 1)
  %p_mg = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 4
  br label %ul
ul:
  %k = phi i32 [ 0, %dec_nz ], [ %kn, %u_cont ]
  %sym = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_mg, i32 1)
  %is_stop = icmp eq i32 %sym, 0
  br i1 %is_stop, label %finish_mag, label %u_more
u_more:
  %kn = add i32 %k, 1
  %at_cap = icmp eq i32 %kn, 12
  br i1 %at_cap, label %dec_bits, label %u_cont
u_cont:
  br label %ul
dec_bits:
  br label %bl
bl:
  %bi = phi i32 [ 7, %dec_bits ], [ %bin, %bl ]
  %acc = phi i32 [ 0, %dec_bits ], [ %acc_n, %bl ]
  %bit = call i32 @av2_msac_decode_bool_equi(ptr %dec)
  %acc_s = shl i32 %acc, 1
  %acc_n = or i32 %acc_s, %bit
  %bin = sub i32 %bi, 1
  %bc = icmp sge i32 %bin, 0
  br i1 %bc, label %bl, label %bits_done
bits_done:
  %mag_b = add i32 12, %acc_n
  br label %finish_mag
finish_mag:
  %m_fin = phi i32 [ %k, %ul ], [ %mag_b, %bits_done ]
  %av = add i32 %m_fin, 1
  %is_neg = icmp ne i32 %sg, 0
  %nv = sub i32 0, %av
  %res = select i1 %is_neg, i32 %nv, i32 %av
  ret i32 %res
}

; Neighbor DC predictor from reconstructed u8 plane (left/top average or 128)
define internal i32 @qt_pred_dc(ptr %rec, i32 %w, i32 %x, i32 %y) alwaysinline {
entry:
  %has_l = icmp sgt i32 %x, 0
  %has_t = icmp sgt i32 %y, 0
  %both = and i1 %has_l, %has_t
  br i1 %both, label %do_both, label %chk_l
do_both:
  %yl = mul i32 %y, %w
  %xl = sub i32 %x, 1
  %il = add i32 %yl, %xl
  %pl = getelementptr inbounds i8, ptr %rec, i32 %il
  %bl = load i8, ptr %pl, align 1
  %vl = zext i8 %bl to i32
  %yt = sub i32 %y, 1
  %ytr = mul i32 %yt, %w
  %it = add i32 %ytr, %x
  %pt = getelementptr inbounds i8, ptr %rec, i32 %it
  %bt = load i8, ptr %pt, align 1
  %vt = zext i8 %bt to i32
  %s = add i32 %vl, %vt
  %s1 = add i32 %s, 1
  %avg = lshr i32 %s1, 1
  ret i32 %avg
chk_l:
  br i1 %has_l, label %do_l, label %chk_t
do_l:
  %yl2 = mul i32 %y, %w
  %xl2 = sub i32 %x, 1
  %il2 = add i32 %yl2, %xl2
  %pl2 = getelementptr inbounds i8, ptr %rec, i32 %il2
  %bl2 = load i8, ptr %pl2, align 1
  %vl2 = zext i8 %bl2 to i32
  ret i32 %vl2
chk_t:
  br i1 %has_t, label %do_t, label %do_def
do_t:
  %yt2 = sub i32 %y, 1
  %ytr2 = mul i32 %yt2, %w
  %it2 = add i32 %ytr2, %x
  %pt2 = getelementptr inbounds i8, ptr %rec, i32 %it2
  %bt2 = load i8, ptr %pt2, align 1
  %vt2 = zext i8 %bt2 to i32
  ret i32 %vt2
do_def:
  ret i32 128
}

declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)
declare <8 x i16> @llvm.abs.v8i16(<8 x i16>, i1 immarg)
declare i16 @llvm.vector.reduce.add.v8i16(<8 x i16>)

; Fill rectangle [x..x+bw, y..y+bh) in u8 plane with constant val using fast llvm.memset
define internal void @qt_fill_rect(ptr %dst, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %val) {
entry:
  %bval = trunc i32 %val to i8
  %bw64 = zext i32 %bw to i64
  %w64 = zext i32 %w to i64
  %y64 = zext i32 %y to i64
  %x64 = zext i32 %x to i64
  %r0 = mul i64 %y64, %w64
  %b0 = add i64 %r0, %x64
  %p0 = getelementptr inbounds i8, ptr %dst, i64 %b0
  br label %ry
ry:
  %j = phi i32 [ 0, %entry ], [ %jn, %ry ]
  %p = phi ptr [ %p0, %entry ], [ %pn, %ry ]
  call void @llvm.memset.p0.i64(ptr align 1 %p, i8 %bval, i64 %bw64, i1 false)
  %pn = getelementptr inbounds i8, ptr %p, i64 %w64
  %jn = add nuw nsw i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %ry, label %done
done:
  ret void
}

; Add constant delta to rectangle [x..x+bw, y..y+bh) in u8 plane (clamped 0..255)
define internal void @qt_add_rect(ptr %dst, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %delta) {
entry:
  %is_z = icmp eq i32 %delta, 0
  br i1 %is_z, label %done, label %ry
ry:
  %j = phi i32 [ 0, %entry ], [ %jn, %ry_e ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  br label %rx
rx:
  %i = phi i32 [ 0, %ry ], [ %in, %rx ]
  %idx = add i32 %base, %i
  %p = getelementptr inbounds i8, ptr %dst, i32 %idx
  %old8 = load i8, ptr %p, align 1
  %old = zext i8 %old8 to i32
  %sum = add i32 %old, %delta
  %cl = call i32 @qt_clamp255(i32 %sum)
  %b = trunc i32 %cl to i8
  store i8 %b, ptr %p, align 1
  %in = add i32 %i, 1
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %rx, label %ry_e
ry_e:
  %jn = add i32 %j, 1
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %ry, label %done
done:
  ret void
}

; ============================================================================
; Keyframe (I-Frame) Quadtree Encoder & Decoder
; ============================================================================
define internal void @qt_enc_i_node(
    ptr %enc, ptr %bank, ptr %txb_cdf,
    ptr %src, ptr %rec, i32 %w, i32 %h,
    i32 %x, i32 %y, i32 %sz, i32 %depth,
    i32 %qstep, i32 %split_th) {
entry:
  %rx_rem = sub i32 %w, %x
  %ry_rem = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rx_rem)
  %bh = call i32 @qt_min(i32 %sz, i32 %ry_rem)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %calc_mean, label %ret_now
ret_now:
  ret void

calc_mean:
  ; Sampled mean & MAD (stride=2 for sz>=32 for 4x faster encoding)
  %big = icmp sge i32 %sz, 32
  %step = select i1 %big, i32 2, i32 1
  br label %my
my:
  %j = phi i32 [ 0, %calc_mean ], [ %jn, %my_e ]
  %sum_y = phi i32 [ 0, %calc_mean ], [ %sum_x, %my_e ]
  %cnt_y = phi i32 [ 0, %calc_mean ], [ %cnt_x, %my_e ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  br label %mx
mx:
  %i = phi i32 [ 0, %my ], [ %in, %mx ]
  %sum_c = phi i32 [ %sum_y, %my ], [ %sum_x, %mx ]
  %cnt_c = phi i32 [ %cnt_y, %my ], [ %cnt_x, %mx ]
  %idx = add i32 %base, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %idx
  %bv = load i8, ptr %ps, align 1
  %vv = zext i8 %bv to i32
  %sum_x = add i32 %sum_c, %vv
  %cnt_x = add i32 %cnt_c, 1
  %in = add i32 %i, %step
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %mx, label %my_e
my_e:
  %jn = add i32 %j, %step
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %my, label %got_mean

got_mean:
  %mean = sdiv i32 %sum_x, %cnt_x
  %can_split = icmp sgt i32 %sz, 4
  br i1 %can_split, label %calc_mad, label %do_leaf

calc_mad:
  br label %dy
dy:
  %dj = phi i32 [ 0, %calc_mad ], [ %djn, %dy_e ]
  %mad_y = phi i32 [ 0, %calc_mad ], [ %mad_x, %dy_e ]
  %dyy = add i32 %y, %dj
  %drow = mul i32 %dyy, %w
  %dbase = add i32 %drow, %x
  br label %dx
dx:
  %di = phi i32 [ 0, %dy ], [ %din, %dx ]
  %mad_c = phi i32 [ %mad_y, %dy ], [ %mad_x, %dx ]
  %didx = add i32 %dbase, %di
  %dps = getelementptr inbounds i8, ptr %src, i32 %didx
  %dbv = load i8, ptr %dps, align 1
  %dvv = zext i8 %dbv to i32
  %df = sub i32 %dvv, %mean
  %adf = call i32 @qt_abs(i32 %df)
  %mad_x = add i32 %mad_c, %adf
  %din = add i32 %di, %step
  %dxc = icmp slt i32 %din, %bw
  br i1 %dxc, label %dx, label %dy_e
dy_e:
  %djn = add i32 %dj, %step
  %dyc = icmp slt i32 %djn, %bh
  br i1 %dyc, label %dy, label %decide_split

decide_split:
  %mad = sdiv i32 %mad_x, %cnt_x
  %do_sp = icmp sgt i32 %mad, %split_th
  %p_sp = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %depth
  br i1 %do_sp, label %emit_split, label %emit_nosplit

emit_split:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_sp, i32 1)
  %hsz = lshr i32 %sz, 1
  %nd = add i32 %depth, 1
  %xh = add i32 %x, %hsz
  %yh = add i32 %y, %hsz
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %rec, i32 %w, i32 %h, i32 %x,  i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th)
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %rec, i32 %w, i32 %h, i32 %xh, i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th)
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %rec, i32 %w, i32 %h, i32 %x,  i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th)
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %rec, i32 %w, i32 %h, i32 %xh, i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th)
  ret void

emit_nosplit:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_sp, i32 1)
  br label %do_leaf

do_leaf:
  %is_4x4 = icmp eq i32 %sz, 4
  %full_w = icmp eq i32 %bw, 4
  %full_h = icmp eq i32 %bh, 4
  %f4 = and i1 %full_w, %full_h
  %use_tx = and i1 %is_4x4, %f4
  br i1 %use_tx, label %leaf_tx4, label %leaf_dc

leaf_dc:
  %dc_q = call i32 @qt_dc_qstep(i32 %qstep)
  %pred = call i32 @qt_pred_dc(ptr %rec, i32 %w, i32 %x, i32 %y)
  %diff = sub i32 %mean, %pred
  %hq = lshr i32 %dc_q, 1
  %neg = icmp slt i32 %diff, 0
  %d_p = add i32 %diff, %hq
  %d_n = sub i32 %diff, %hq
  %d_r = select i1 %neg, i32 %d_n, i32 %d_p
  %qval = sdiv i32 %d_r, %dc_q
  call void @qt_enc_sint(ptr %enc, ptr %bank, i32 %qval)
  %dq = mul i32 %qval, %dc_q
  %rv0 = add i32 %pred, %dq
  %rv = call i32 @qt_clamp255(i32 %rv0)
  call void @qt_fill_rect(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %rv)
  ret void

leaf_tx4:
  %pred4 = call i32 @qt_pred_dc(ptr %rec, i32 %w, i32 %x, i32 %y)
  %res_blk = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  br label %l4y
l4y:
  %lj = phi i32 [ 0, %leaf_tx4 ], [ %ljn, %l4y_e ]
  %lyy = add i32 %y, %lj
  %lrow = mul i32 %lyy, %w
  %lbase = add i32 %lrow, %x
  %lb4 = shl i32 %lj, 2
  br label %l4x
l4x:
  %li = phi i32 [ 0, %l4y ], [ %lin, %l4x ]
  %lidx = add i32 %lbase, %li
  %lps = getelementptr inbounds i8, ptr %src, i32 %lidx
  %lbv = load i8, ptr %lps, align 1
  %lvv = zext i8 %lbv to i32
  %lrf = sub i32 %lvv, %pred4
  %lbi = add i32 %lb4, %li
  %lpr = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %lbi
  store i32 %lrf, ptr %lpr, align 4
  %lin = add i32 %li, 1
  %lxc = icmp slt i32 %lin, 4
  br i1 %lxc, label %l4x, label %l4y_e
l4y_e:
  %ljn = add i32 %lj, 1
  %lyc = icmp slt i32 %ljn, 4
  br i1 %lyc, label %l4y, label %l4_tx
l4_tx:
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_txb_msac_encode_4x4(ptr %enc, ptr %qcoeff, ptr %txb_cdf)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %s4y
s4y:
  %sj = phi i32 [ 0, %l4_tx ], [ %sjn, %s4y_e ]
  %syy = add i32 %y, %sj
  %srow = mul i32 %syy, %w
  %sbase = add i32 %srow, %x
  %sb4 = shl i32 %sj, 2
  br label %s4x
s4x:
  %si = phi i32 [ 0, %s4y ], [ %sin, %s4x ]
  %sbi = add i32 %sb4, %si
  %spi = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %sbi
  %svr = load i32, ptr %spi, align 4
  %sv0 = add i32 %pred4, %svr
  %sv = call i32 @qt_clamp255(i32 %sv0)
  %sb = trunc i32 %sv to i8
  %sidx = add i32 %sbase, %si
  %spo = getelementptr inbounds i8, ptr %rec, i32 %sidx
  store i8 %sb, ptr %spo, align 1
  %sin = add i32 %si, 1
  %sxc = icmp slt i32 %sin, 4
  br i1 %sxc, label %s4x, label %s4y_e
s4y_e:
  %sjn = add i32 %sj, 1
  %syc = icmp slt i32 %sjn, 4
  br i1 %syc, label %s4y, label %l4_done
l4_done:
  ret void
}

define internal void @qt_dec_i_node(
    ptr %dec, ptr %bank, ptr %txb_cdf,
    ptr %rec, i32 %w, i32 %h,
    i32 %x, i32 %y, i32 %sz, i32 %depth, i32 %qstep) {
entry:
  %rx_rem = sub i32 %w, %x
  %ry_rem = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rx_rem)
  %bh = call i32 @qt_min(i32 %sz, i32 %ry_rem)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %chk_sp, label %ret_now
ret_now:
  ret void

chk_sp:
  %can_split = icmp sgt i32 %sz, 4
  br i1 %can_split, label %dec_sp, label %do_leaf

dec_sp:
  %p_sp = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 0, i32 %depth
  %sp = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_sp, i32 1)
  %is_sp = icmp ne i32 %sp, 0
  br i1 %is_sp, label %recurse, label %do_leaf

recurse:
  %hsz = lshr i32 %sz, 1
  %nd = add i32 %depth, 1
  %xh = add i32 %x, %hsz
  %yh = add i32 %y, %hsz
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %h, i32 %x,  i32 %y,  i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %h, i32 %xh, i32 %y,  i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %h, i32 %x,  i32 %yh, i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %rec, i32 %w, i32 %h, i32 %xh, i32 %yh, i32 %hsz, i32 %nd, i32 %qstep)
  ret void

do_leaf:
  %is_4x4 = icmp eq i32 %sz, 4
  %full_w = icmp eq i32 %bw, 4
  %full_h = icmp eq i32 %bh, 4
  %f4 = and i1 %full_w, %full_h
  %use_tx = and i1 %is_4x4, %f4
  br i1 %use_tx, label %leaf_tx4, label %leaf_dc

leaf_dc:
  %dc_q = call i32 @qt_dc_qstep(i32 %qstep)
  %pred = call i32 @qt_pred_dc(ptr %rec, i32 %w, i32 %x, i32 %y)
  %qval = call i32 @qt_dec_sint(ptr %dec, ptr %bank)
  %dq = mul i32 %qval, %dc_q
  %rv0 = add i32 %pred, %dq
  %rv = call i32 @qt_clamp255(i32 %rv0)
  call void @qt_fill_rect(ptr %rec, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %rv)
  ret void

leaf_tx4:
  %pred4 = call i32 @qt_pred_dc(ptr %rec, i32 %w, i32 %x, i32 %y)
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  call void @av2_txb_msac_decode_4x4(ptr %dec, ptr %qcoeff, ptr %txb_cdf)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %s4y
s4y:
  %sj = phi i32 [ 0, %leaf_tx4 ], [ %sjn, %s4y_e ]
  %syy = add i32 %y, %sj
  %srow = mul i32 %syy, %w
  %sbase = add i32 %srow, %x
  %sb4 = shl i32 %sj, 2
  br label %s4x
s4x:
  %si = phi i32 [ 0, %s4y ], [ %sin, %s4x ]
  %sbi = add i32 %sb4, %si
  %spi = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %sbi
  %svr = load i32, ptr %spi, align 4
  %sv0 = add i32 %pred4, %svr
  %sv = call i32 @qt_clamp255(i32 %sv0)
  %sb = trunc i32 %sv to i8
  %sidx = add i32 %sbase, %si
  %spo = getelementptr inbounds i8, ptr %rec, i32 %sidx
  store i8 %sb, ptr %spo, align 1
  %sin = add i32 %si, 1
  %sxc = icmp slt i32 %sin, 4
  br i1 %sxc, label %s4x, label %s4y_e
s4y_e:
  %sjn = add i32 %sj, 1
  %syc = icmp slt i32 %sjn, 4
  br i1 %syc, label %s4y, label %l4_done
l4_done:
  ret void
}

; ============================================================================
; Inter P-Frame Quadtree Encoder & Decoder (updates ref_io in-place)
; ============================================================================
define internal void @qt_enc_p_node(
    ptr %enc, ptr %bank, ptr %txb_cdf,
    ptr %src, ptr %ref_io, i32 %w, i32 %h,
    i32 %x, i32 %y, i32 %sz, i32 %depth,
    i32 %qstep, i32 %split_th, i32 %skip_th) {
entry:
  %rx_rem = sub i32 %w, %x
  %ry_rem = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rx_rem)
  %bh = call i32 @qt_min(i32 %sz, i32 %ry_rem)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %calc_sad, label %ret_now
ret_now:
  ret void

calc_sad:
  %big = icmp sge i32 %sz, 32
  %step = select i1 %big, i32 2, i32 1
  ; Fast <8 x i8> SIMD SAD+Sdiff path when bw >= 8 and step == 1 (8x8, 16x16) or bw >= 16 (32..256)
  %bw_ge8 = icmp sge i32 %bw, 8
  %bw_m8 = and i32 %bw, 7
  %bw_ok8 = icmp eq i32 %bw_m8, 0
  %use_simd = and i1 %bw_ge8, %bw_ok8
  br i1 %use_simd, label %sy_v, label %sy

sy_v:
  %jv = phi i32 [ 0, %calc_sad ], [ %jvn, %sy_ve ]
  %sadv_y = phi i32 [ 0, %calc_sad ], [ %sadv_x, %sy_ve ]
  %sdiffv_y = phi i32 [ 0, %calc_sad ], [ %sdiffv_x, %sy_ve ]
  %cntv_y = phi i32 [ 0, %calc_sad ], [ %cntv_x, %sy_ve ]
  %yyv = add i32 %y, %jv
  %rowv = mul i32 %yyv, %w
  %basev = add i32 %rowv, %x
  br label %sx_v
sx_v:
  %iv = phi i32 [ 0, %sy_v ], [ %ivn, %sx_v ]
  %sadv_c = phi i32 [ %sadv_y, %sy_v ], [ %sadv_x, %sx_v ]
  %sdiffv_c = phi i32 [ %sdiffv_y, %sy_v ], [ %sdiffv_x, %sx_v ]
  %cntv_c = phi i32 [ %cntv_y, %sy_v ], [ %cntv_x, %sx_v ]
  %idxv = add i32 %basev, %iv
  %psv = getelementptr inbounds i8, ptr %src, i32 %idxv
  %prv = getelementptr inbounds i8, ptr %ref_io, i32 %idxv
  %vs8 = load <8 x i8>, ptr %psv, align 1
  %vr8 = load <8 x i8>, ptr %prv, align 1
  %vs16 = zext <8 x i8> %vs8 to <8 x i16>
  %vr16 = zext <8 x i8> %vr8 to <8 x i16>
  %df16 = sub nsw <8 x i16> %vs16, %vr16
  %adf16 = call <8 x i16> @llvm.abs.v8i16(<8 x i16> %df16, i1 false)
  %r_sad16 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %adf16)
  %r_df16 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %df16)
  %r_sad = zext i16 %r_sad16 to i32
  %r_df = sext i16 %r_df16 to i32
  %sadv_x = add i32 %sadv_c, %r_sad
  %sdiffv_x = add i32 %sdiffv_c, %r_df
  %cntv_x = add i32 %cntv_c, 8
  %ivn = add nuw nsw i32 %iv, 8
  %xcv = icmp slt i32 %ivn, %bw
  br i1 %xcv, label %sx_v, label %sy_ve
sy_ve:
  %jvn = add i32 %jv, %step
  %ycv = icmp slt i32 %jvn, %bh
  br i1 %ycv, label %sy_v, label %decide

sy:
  %j = phi i32 [ 0, %calc_sad ], [ %jn, %sy_e ]
  %sad_y = phi i32 [ 0, %calc_sad ], [ %sad_x, %sy_e ]
  %sdiff_y = phi i32 [ 0, %calc_sad ], [ %sdiff_x, %sy_e ]
  %cnt_y = phi i32 [ 0, %calc_sad ], [ %cnt_x, %sy_e ]
  %yy = add i32 %y, %j
  %row = mul i32 %yy, %w
  %base = add i32 %row, %x
  br label %sx
sx:
  %i = phi i32 [ 0, %sy ], [ %in, %sx ]
  %sad_c = phi i32 [ %sad_y, %sy ], [ %sad_x, %sx ]
  %sdiff_c = phi i32 [ %sdiff_y, %sy ], [ %sdiff_x, %sx ]
  %cnt_c = phi i32 [ %cnt_y, %sy ], [ %cnt_x, %sx ]
  %idx = add i32 %base, %i
  %ps = getelementptr inbounds i8, ptr %src, i32 %idx
  %pr = getelementptr inbounds i8, ptr %ref_io, i32 %idx
  %bs = load i8, ptr %ps, align 1
  %br = load i8, ptr %pr, align 1
  %vs = zext i8 %bs to i32
  %vr = zext i8 %br to i32
  %df = sub i32 %vs, %vr
  %adf = call i32 @qt_abs(i32 %df)
  %sad_x = add i32 %sad_c, %adf
  %sdiff_x = add i32 %sdiff_c, %df
  %cnt_x = add i32 %cnt_c, 1
  %in = add i32 %i, %step
  %xc = icmp slt i32 %in, %bw
  br i1 %xc, label %sx, label %sy_e
sy_e:
  %jn = add i32 %j, %step
  %yc = icmp slt i32 %jn, %bh
  br i1 %yc, label %sy, label %decide

decide:
  %sad_f = phi i32 [ %sadv_x, %sy_ve ], [ %sad_x, %sy_e ]
  %sdiff_f = phi i32 [ %sdiffv_x, %sy_ve ], [ %sdiff_x, %sy_e ]
  %cnt_f = phi i32 [ %cntv_x, %sy_ve ], [ %cnt_x, %sy_e ]
  %mean_sad = sdiv i32 %sad_f, %cnt_f
  %mean_diff = sdiv i32 %sdiff_f, %cnt_f
  %p_pm = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %depth
  %can_split = icmp sgt i32 %sz, 4
  %nsyms = select i1 %can_split, i32 2, i32 1
  %do_skip = icmp sle i32 %mean_sad, %skip_th
  br i1 %do_skip, label %emit_skip, label %chk_split

emit_skip:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %p_pm, i32 %nsyms)
  ret void

chk_split:
  br i1 %can_split, label %calc_rmad, label %emit_leaf

calc_rmad:
  br i1 %use_simd, label %ry2_v_init, label %ry2

ry2_v_init:
  %md16 = trunc i32 %mean_diff to i16
  %vmd_i = insertelement <8 x i16> poison, i16 %md16, i64 0
  %vmd = shufflevector <8 x i16> %vmd_i, <8 x i16> poison, <8 x i32> zeroinitializer
  br label %ry2_v
ry2_v:
  %rjv = phi i32 [ 0, %ry2_v_init ], [ %rjvn, %ry2_ve ]
  %rmv_y = phi i32 [ 0, %ry2_v_init ], [ %rmv_x, %ry2_ve ]
  %ryyv = add i32 %y, %rjv
  %rrowv = mul i32 %ryyv, %w
  %rbasev = add i32 %rrowv, %x
  br label %rx2_v
rx2_v:
  %riv = phi i32 [ 0, %ry2_v ], [ %rivn, %rx2_v ]
  %rmv_c = phi i32 [ %rmv_y, %ry2_v ], [ %rmv_x, %rx2_v ]
  %ridxv = add i32 %rbasev, %riv
  %rpsv = getelementptr inbounds i8, ptr %src, i32 %ridxv
  %rprv = getelementptr inbounds i8, ptr %ref_io, i32 %ridxv
  %rvs8 = load <8 x i8>, ptr %rpsv, align 1
  %rvr8 = load <8 x i8>, ptr %rprv, align 1
  %rvs16 = zext <8 x i8> %rvs8 to <8 x i16>
  %rvr16 = zext <8 x i8> %rvr8 to <8 x i16>
  %rdf16 = sub nsw <8 x i16> %rvs16, %rvr16
  %rd2_16 = sub nsw <8 x i16> %rdf16, %vmd
  %ard2_16 = call <8 x i16> @llvm.abs.v8i16(<8 x i16> %rd2_16, i1 false)
  %r_rm16 = call i16 @llvm.vector.reduce.add.v8i16(<8 x i16> %ard2_16)
  %r_rm = zext i16 %r_rm16 to i32
  %rmv_x = add i32 %rmv_c, %r_rm
  %rivn = add nuw nsw i32 %riv, 8
  %rxcv = icmp slt i32 %rivn, %bw
  br i1 %rxcv, label %rx2_v, label %ry2_ve
ry2_ve:
  %rjvn = add i32 %rjv, %step
  %rycv = icmp slt i32 %rjvn, %bh
  br i1 %rycv, label %ry2_v, label %dec_sp

ry2:
  %rj = phi i32 [ 0, %calc_rmad ], [ %rjn, %ry2_e ]
  %rm_y = phi i32 [ 0, %calc_rmad ], [ %rm_x, %ry2_e ]
  %ryy = add i32 %y, %rj
  %rrow = mul i32 %ryy, %w
  %rbase = add i32 %rrow, %x
  br label %rx2
rx2:
  %ri = phi i32 [ 0, %ry2 ], [ %rin, %rx2 ]
  %rm_c = phi i32 [ %rm_y, %ry2 ], [ %rm_x, %rx2 ]
  %ridx = add i32 %rbase, %ri
  %rps = getelementptr inbounds i8, ptr %src, i32 %ridx
  %rpr = getelementptr inbounds i8, ptr %ref_io, i32 %ridx
  %rbs = load i8, ptr %rps, align 1
  %rbr = load i8, ptr %rpr, align 1
  %rvs = zext i8 %rbs to i32
  %rvr = zext i8 %rbr to i32
  %rdf = sub i32 %rvs, %rvr
  %rd2 = sub i32 %rdf, %mean_diff
  %ard2 = call i32 @qt_abs(i32 %rd2)
  %rm_x = add i32 %rm_c, %ard2
  %rin = add i32 %ri, %step
  %rxc = icmp slt i32 %rin, %bw
  br i1 %rxc, label %rx2, label %ry2_e
ry2_e:
  %rjn = add i32 %rj, %step
  %ryc = icmp slt i32 %rjn, %bh
  br i1 %ryc, label %ry2, label %dec_sp

dec_sp:
  %rm_f = phi i32 [ %rmv_x, %ry2_ve ], [ %rm_x, %ry2_e ]
  %rmad = sdiv i32 %rm_f, %cnt_f
  %do_sp = icmp sgt i32 %rmad, %split_th
  br i1 %do_sp, label %emit_split, label %emit_leaf

emit_split:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 2, ptr %p_pm, i32 2) ; ternary
  %hsz = lshr i32 %sz, 1
  %nd = add i32 %depth, 1
  %xh = add i32 %x, %hsz
  %yh = add i32 %y, %hsz
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %x,  i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th, i32 %skip_th)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %xh, i32 %y,  i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th, i32 %skip_th)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %x,  i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th, i32 %skip_th)
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %xh, i32 %yh, i32 %hsz, i32 %nd, i32 %qstep, i32 %split_th, i32 %skip_th)
  ret void

emit_leaf:
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %p_pm, i32 %nsyms)
  %is_4x4 = icmp eq i32 %sz, 4
  %full_w = icmp eq i32 %bw, 4
  %full_h = icmp eq i32 %bh, 4
  %f4 = and i1 %full_w, %full_h
  %use_tx = and i1 %is_4x4, %f4
  br i1 %use_tx, label %leaf_tx4, label %leaf_dc

leaf_dc:
  %dc_q = call i32 @qt_dc_qstep(i32 %qstep)
  %hq = lshr i32 %dc_q, 1
  %neg = icmp slt i32 %mean_diff, 0
  %d_p = add i32 %mean_diff, %hq
  %d_n = sub i32 %mean_diff, %hq
  %d_r = select i1 %neg, i32 %d_n, i32 %d_p
  %qval = sdiv i32 %d_r, %dc_q
  call void @qt_enc_sint(ptr %enc, ptr %bank, i32 %qval)
  %dq = mul i32 %qval, %dc_q
  call void @qt_add_rect(ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dq)
  ret void

leaf_tx4:
  %res_blk = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  br label %l4y
l4y:
  %lj = phi i32 [ 0, %leaf_tx4 ], [ %ljn, %l4y_e ]
  %lyy = add i32 %y, %lj
  %lrow = mul i32 %lyy, %w
  %lbase = add i32 %lrow, %x
  %lb4 = shl i32 %lj, 2
  br label %l4x
l4x:
  %li = phi i32 [ 0, %l4y ], [ %lin, %l4x ]
  %lidx = add i32 %lbase, %li
  %lps = getelementptr inbounds i8, ptr %src, i32 %lidx
  %lpr0 = getelementptr inbounds i8, ptr %ref_io, i32 %lidx
  %lbs = load i8, ptr %lps, align 1
  %lbr = load i8, ptr %lpr0, align 1
  %lvs = zext i8 %lbs to i32
  %lvr = zext i8 %lbr to i32
  %lrf = sub i32 %lvs, %lvr
  %lbi = add i32 %lb4, %li
  %lpr = getelementptr inbounds [16 x i32], ptr %res_blk, i32 0, i32 %lbi
  store i32 %lrf, ptr %lpr, align 4
  %lin = add i32 %li, 1
  %lxc = icmp slt i32 %lin, 4
  br i1 %lxc, label %l4x, label %l4y_e
l4y_e:
  %ljn = add i32 %lj, 1
  %lyc = icmp slt i32 %ljn, 4
  br i1 %lyc, label %l4y, label %l4_tx
l4_tx:
  call void @av2_fdct4x4(ptr %res_blk, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_txb_msac_encode_4x4(ptr %enc, ptr %qcoeff, ptr %txb_cdf)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %s4y
s4y:
  %sj = phi i32 [ 0, %l4_tx ], [ %sjn, %s4y_e ]
  %syy = add i32 %y, %sj
  %srow = mul i32 %syy, %w
  %sbase = add i32 %srow, %x
  %sb4 = shl i32 %sj, 2
  br label %s4x
s4x:
  %si = phi i32 [ 0, %s4y ], [ %sin, %s4x ]
  %sbi = add i32 %sb4, %si
  %spi = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %sbi
  %svr = load i32, ptr %spi, align 4
  %sidx = add i32 %sbase, %si
  %spo = getelementptr inbounds i8, ptr %ref_io, i32 %sidx
  %old8 = load i8, ptr %spo, align 1
  %old = zext i8 %old8 to i32
  %sv0 = add i32 %old, %svr
  %sv = call i32 @qt_clamp255(i32 %sv0)
  %sb = trunc i32 %sv to i8
  store i8 %sb, ptr %spo, align 1
  %sin = add i32 %si, 1
  %sxc = icmp slt i32 %sin, 4
  br i1 %sxc, label %s4x, label %s4y_e
s4y_e:
  %sjn = add i32 %sj, 1
  %syc = icmp slt i32 %sjn, 4
  br i1 %syc, label %s4y, label %l4_done
l4_done:
  ret void
}

define internal void @qt_dec_p_node(
    ptr %dec, ptr %bank, ptr %txb_cdf,
    ptr %ref_io, i32 %w, i32 %h,
    i32 %x, i32 %y, i32 %sz, i32 %depth, i32 %qstep) {
entry:
  %rx_rem = sub i32 %w, %x
  %ry_rem = sub i32 %h, %y
  %bw = call i32 @qt_min(i32 %sz, i32 %rx_rem)
  %bh = call i32 @qt_min(i32 %sz, i32 %ry_rem)
  %ok_w = icmp sgt i32 %bw, 0
  %ok_h = icmp sgt i32 %bh, 0
  %ok = and i1 %ok_w, %ok_h
  br i1 %ok, label %dec_mode, label %ret_now
ret_now:
  ret void

dec_mode:
  %p_pm = getelementptr inbounds %QtCdfBank, ptr %bank, i32 0, i32 1, i32 %depth
  %can_split = icmp sgt i32 %sz, 4
  %nsyms = select i1 %can_split, i32 2, i32 1
  %mode = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %p_pm, i32 %nsyms)
  %is_skip = icmp eq i32 %mode, 0
  br i1 %is_skip, label %ret_now, label %chk_sp

chk_sp:
  %is_sp = icmp eq i32 %mode, 2
  br i1 %is_sp, label %recurse, label %do_leaf

recurse:
  %hsz = lshr i32 %sz, 1
  %nd = add i32 %depth, 1
  %xh = add i32 %x, %hsz
  %yh = add i32 %y, %hsz
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %h, i32 %x,  i32 %y,  i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %h, i32 %xh, i32 %y,  i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %h, i32 %x,  i32 %yh, i32 %hsz, i32 %nd, i32 %qstep)
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %h, i32 %xh, i32 %yh, i32 %hsz, i32 %nd, i32 %qstep)
  ret void

do_leaf:
  %is_4x4 = icmp eq i32 %sz, 4
  %full_w = icmp eq i32 %bw, 4
  %full_h = icmp eq i32 %bh, 4
  %f4 = and i1 %full_w, %full_h
  %use_tx = and i1 %is_4x4, %f4
  br i1 %use_tx, label %leaf_tx4, label %leaf_dc

leaf_dc:
  %dc_q = call i32 @qt_dc_qstep(i32 %qstep)
  %qval = call i32 @qt_dec_sint(ptr %dec, ptr %bank)
  %dq = mul i32 %qval, %dc_q
  call void @qt_add_rect(ptr %ref_io, i32 %w, i32 %x, i32 %y, i32 %bw, i32 %bh, i32 %dq)
  ret void

leaf_tx4:
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv_res = alloca [16 x i32], align 16
  call void @av2_txb_msac_decode_4x4(ptr %dec, ptr %qcoeff, ptr %txb_cdf)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv_res)
  br label %s4y
s4y:
  %sj = phi i32 [ 0, %leaf_tx4 ], [ %sjn, %s4y_e ]
  %syy = add i32 %y, %sj
  %srow = mul i32 %syy, %w
  %sbase = add i32 %srow, %x
  %sb4 = shl i32 %sj, 2
  br label %s4x
s4x:
  %si = phi i32 [ 0, %s4y ], [ %sin, %s4x ]
  %sbi = add i32 %sb4, %si
  %spi = getelementptr inbounds [16 x i32], ptr %inv_res, i32 0, i32 %sbi
  %svr = load i32, ptr %spi, align 4
  %sidx = add i32 %sbase, %si
  %spo = getelementptr inbounds i8, ptr %ref_io, i32 %sidx
  %old8 = load i8, ptr %spo, align 1
  %old = zext i8 %old8 to i32
  %sv0 = add i32 %old, %svr
  %sv = call i32 @qt_clamp255(i32 %sv0)
  %sb = trunc i32 %sv to i8
  store i8 %sb, ptr %spo, align 1
  %sin = add i32 %si, 1
  %sxc = icmp slt i32 %sin, 4
  br i1 %sxc, label %s4x, label %s4y_e
s4y_e:
  %sjn = add i32 %sj, 1
  %syc = icmp slt i32 %sjn, 4
  br i1 %syc, label %s4y, label %l4_done
l4_done:
  ret void
}

; ============================================================================
; Top-level Plane Grid Drivers (256x256 root for Y, 128x128 root for U/V)
; ============================================================================
define internal void @qt_enc_plane(
    ptr %enc, ptr %bank, ptr %txb_cdf,
    ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %root_sz,
    i32 %is_inter, i32 %qstep, i32 %split_th, i32 %skip_th) {
entry:
  %is128 = icmp eq i32 %root_sz, 128
  %d0 = select i1 %is128, i32 1, i32 0
  br label %yl
yl:
  %y = phi i32 [ 0, %entry ], [ %yn, %ye ]
  br label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xe ]
  %is_p = icmp ne i32 %is_inter, 0
  br i1 %is_p, label %do_p, label %do_i
do_i:
  call void @qt_enc_i_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %x, i32 %y, i32 %root_sz, i32 %d0, i32 %qstep, i32 %split_th)
  br label %xe
do_p:
  call void @qt_enc_p_node(ptr %enc, ptr %bank, ptr %txb_cdf, ptr %src, ptr %ref_io, i32 %w, i32 %h, i32 %x, i32 %y, i32 %root_sz, i32 %d0, i32 %qstep, i32 %split_th, i32 %skip_th)
  br label %xe
xe:
  %xn = add i32 %x, %root_sz
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add i32 %y, %root_sz
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %yl, label %done
done:
  ret void
}

define internal void @qt_dec_plane(
    ptr %dec, ptr %bank, ptr %txb_cdf,
    ptr %ref_io, i32 %w, i32 %h, i32 %root_sz,
    i32 %is_inter, i32 %qstep) {
entry:
  %is128 = icmp eq i32 %root_sz, 128
  %d0 = select i1 %is128, i32 1, i32 0
  br label %yl
yl:
  %y = phi i32 [ 0, %entry ], [ %yn, %ye ]
  br label %xl
xl:
  %x = phi i32 [ 0, %yl ], [ %xn, %xe ]
  %is_p = icmp ne i32 %is_inter, 0
  br i1 %is_p, label %do_p, label %do_i
do_i:
  call void @qt_dec_i_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %h, i32 %x, i32 %y, i32 %root_sz, i32 %d0, i32 %qstep)
  br label %xe
do_p:
  call void @qt_dec_p_node(ptr %dec, ptr %bank, ptr %txb_cdf, ptr %ref_io, i32 %w, i32 %h, i32 %x, i32 %y, i32 %root_sz, i32 %d0, i32 %qstep)
  br label %xe
xe:
  %xn = add i32 %x, %root_sz
  %xc = icmp slt i32 %xn, %w
  br i1 %xc, label %xl, label %ye
ye:
  %yn = add i32 %y, %root_sz
  %yc = icmp slt i32 %yn, %h
  br i1 %yc, label %yl, label %done
done:
  ret void
}

; ============================================================================
; Public API: Encode & Decode 3-plane YUV 4:2:0 Quadtree Frame (tight u8)
; ============================================================================
define i64 @av2_qt_encode_yuv420_frame(
    ptr %y_src, ptr %u_src, ptr %v_src,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    i32 %w, i32 %h, i32 %is_inter,
    i32 %base_q, i32 %split_th, i32 %skip_th,
    ptr %out_buf, i64 %cap) {
entry:
  %ctx = alloca %Av2FrameContext, align 8
  %bank = alloca %QtCdfBank, align 4
  %enc = alloca %Av2MsacEnc, align 8

  %fl8 = trunc i32 %is_inter to i8
  %q8 = trunc i32 %base_q to i8
  %p0 = getelementptr inbounds i8, ptr %out_buf, i64 0
  %p1 = getelementptr inbounds i8, ptr %out_buf, i64 1
  store i8 %fl8, ptr %p0, align 1
  store i8 %q8, ptr %p1, align 1

  %p_msac = getelementptr inbounds i8, ptr %out_buf, i64 2
  %cap_m = sub i64 %cap, 2
  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q)
  call void @qt_cdf_init(ptr %bank)
  call void @av2_msac_enc_init(ptr %enc, ptr %p_msac, i64 %cap_m, i32 0)
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)

  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1
  %c_split = add i32 %split_th, 4
  %c_skip = add i32 %skip_th, 2

  call void @qt_enc_plane(ptr %enc, ptr %bank, ptr %p_txb, ptr %y_src, ptr %ry_io, i32 %w,  i32 %h,  i32 256, i32 %is_inter, i32 %qstep, i32 %split_th, i32 %skip_th)
  call void @qt_enc_plane(ptr %enc, ptr %bank, ptr %p_txb, ptr %u_src, ptr %ru_io, i32 %cw, i32 %ch, i32 128, i32 %is_inter, i32 %qstep, i32 %c_split,  i32 %c_skip)
  call void @qt_enc_plane(ptr %enc, ptr %bank, ptr %p_txb, ptr %v_src, ptr %rv_io, i32 %cw, i32 %ch, i32 128, i32 %is_inter, i32 %qstep, i32 %c_split,  i32 %c_skip)

  %mb = call i64 @av2_msac_enc_finish(ptr %enc)
  %tot = add i64 %mb, 2
  ret i64 %tot
}

define i32 @av2_qt_decode_yuv420_frame(
    ptr %in_buf, i64 %in_len,
    ptr %ry_io, ptr %ru_io, ptr %rv_io,
    i32 %w, i32 %h) {
entry:
  %ok_len = icmp uge i64 %in_len, 2
  br i1 %ok_len, label %run, label %fail
fail:
  ret i32 -1

run:
  %ctx = alloca %Av2FrameContext, align 8
  %bank = alloca %QtCdfBank, align 4
  %dec = alloca %Av2Msac, align 8

  %p0 = getelementptr inbounds i8, ptr %in_buf, i64 0
  %p1 = getelementptr inbounds i8, ptr %in_buf, i64 1
  %fl8 = load i8, ptr %p0, align 1
  %q8 = load i8, ptr %p1, align 1
  %is_inter = zext i8 %fl8 to i32
  %base_q = zext i8 %q8 to i32

  %p_msac = getelementptr inbounds i8, ptr %in_buf, i64 2
  %mlen = sub i64 %in_len, 2
  call void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q)
  call void @qt_cdf_init(ptr %bank)
  call void @av2_msac_init(ptr %dec, ptr %p_msac, i64 %mlen, i32 0)
  %p_txb = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9
  %qstep = call i32 @av2_qindex_to_step(i32 %base_q)

  %cw = lshr i32 %w, 1
  %ch = lshr i32 %h, 1

  call void @qt_dec_plane(ptr %dec, ptr %bank, ptr %p_txb, ptr %ry_io, i32 %w,  i32 %h,  i32 256, i32 %is_inter, i32 %qstep)
  call void @qt_dec_plane(ptr %dec, ptr %bank, ptr %p_txb, ptr %ru_io, i32 %cw, i32 %ch, i32 128, i32 %is_inter, i32 %qstep)
  call void @qt_dec_plane(ptr %dec, ptr %bank, ptr %p_txb, ptr %rv_io, i32 %cw, i32 %ch, i32 128, i32 %is_inter, i32 %qstep)
  ret i32 0
}
