; IronAV2 — Pure LLVM IR AV2 Causal Neighbor-Context Tile Symbol Codec
; Implements AV2 left/above neighbor context derivation (Spec Sections 5.11.4, 5.11.39):
;   - skip_ctx    = above_skip[bx] + left_skip[by]         in {0, 1, 2}
;   - intra_ctx   = (above_mode==left_mode ? 2 : (==0 ? 1 : 0)) in {0, 1, 2}
;   - dc_sign_ctx = sign_balance(above_dc_sign, left_dc_sign)   in {0, 1, 2}
;   - br_ctx      = min(above_cul + left_cul, 6)                in {0..6}
; Driven by real AVM v15.0.0 trained Q15 CDF tables (ir/avm_cdf_v15.ll) + 15-bit MSAC.
; 100% pure LLVM 23 IR.

%Av2TileCtx = type {
  [64 x i8],       ; 0: above_skip
  [64 x i8],       ; 1: left_skip
  [64 x i8],       ; 2: above_mode
  [64 x i8],       ; 3: left_mode
  [64 x i8],       ; 4: above_dc_sign (0=zero, 1=pos, 2=neg)
  [64 x i8],       ; 5: left_dc_sign
  [64 x i8],       ; 6: above_cul
  [64 x i8],       ; 7: left_cul
  [3 x [3 x i16]], ; 8: skip_cdf[3]
  [3 x [9 x i16]], ; 9: intra_idx0_cdf[3]
  [3 x [3 x i16]], ; 10: dc_sign_cdf[3]
  [7 x [5 x i16]]  ; 11: br_lf_cdf[7]
}

declare void @avm_v15_copy_skip_cdf(i32, ptr)
declare void @avm_v15_copy_intra_idx0_cdf(i32, ptr)
declare void @avm_v15_copy_dc_sign_cdf(i32, ptr)
declare void @avm_v15_copy_br_lf_cdf(i32, ptr)
declare void @av2_msac_encode_symbol_adapt(ptr, i32, ptr, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)

define void @avm_tile_ctx_init(ptr %t) {
entry:
  br label %z_l
z_l:
  %i = phi i32 [ 0, %entry ], [ %in, %z_l ]
  %p0 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 0, i32 %i
  %p1 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 1, i32 %i
  %p2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 2, i32 %i
  %p3 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 3, i32 %i
  %p4 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 4, i32 %i
  %p5 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 5, i32 %i
  %p6 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 6, i32 %i
  %p7 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 7, i32 %i
  store i8 0, ptr %p0, align 1
  store i8 0, ptr %p1, align 1
  store i8 0, ptr %p2, align 1
  store i8 0, ptr %p3, align 1
  store i8 0, ptr %p4, align 1
  store i8 0, ptr %p5, align 1
  store i8 0, ptr %p6, align 1
  store i8 0, ptr %p7, align 1
  %in = add i32 %i, 1
  %zc = icmp slt i32 %in, 64
  br i1 %zc, label %z_l, label %c3_l

c3_l:
  %j = phi i32 [ 0, %z_l ], [ %jn, %c3_l ]
  %ps = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 8, i32 %j
  %pi = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 9, i32 %j
  %pd = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 10, i32 %j
  call void @avm_v15_copy_skip_cdf(i32 %j, ptr %ps)
  call void @avm_v15_copy_intra_idx0_cdf(i32 %j, ptr %pi)
  call void @avm_v15_copy_dc_sign_cdf(i32 %j, ptr %pd)
  %jn = add i32 %j, 1
  %c3 = icmp slt i32 %jn, 3
  br i1 %c3, label %c3_l, label %c7_l

c7_l:
  %k = phi i32 [ 0, %c3_l ], [ %kn, %c7_l ]
  %pb = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 11, i32 %k
  call void @avm_v15_copy_br_lf_cdf(i32 %k, ptr %pb)
  %kn = add i32 %k, 1
  %c7 = icmp slt i32 %kn, 7
  br i1 %c7, label %c7_l, label %done

done:
  ret void
}

define internal i32 @derive_dc_sign_ctx(i8 %a, i8 %l) {
entry:
  %ap = icmp eq i8 %a, 1
  %an = icmp eq i8 %a, 2
  %lp = icmp eq i8 %l, 1
  %ln = icmp eq i8 %l, 2
  %va1 = select i1 %ap, i32 1, i32 0
  %va = select i1 %an, i32 -1, i32 %va1
  %vl1 = select i1 %lp, i32 1, i32 0
  %vl = select i1 %ln, i32 -1, i32 %vl1
  %s = add i32 %va, %vl
  %neg = icmp slt i32 %s, 0
  %pos = icmp sgt i32 %s, 0
  %r1 = select i1 %neg, i32 1, i32 0
  %r2 = select i1 %pos, i32 2, i32 %r1
  ret i32 %r2
}

; Encode block (bx, by) symbols: skip(0/1), intra_mode(0..7), dc_sign(0/1), br_tok(0..3)
define void @avm_tile_encode_block_ctx(
    ptr %enc, ptr %t, i32 %bx, i32 %by,
    i32 %skip, i32 %mode, i32 %dc_sign, i32 %br_tok) {
entry:
  %pas = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 0, i32 %bx
  %pls = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 1, i32 %by
  %as8 = load i8, ptr %pas, align 1
  %ls8 = load i8, ptr %pls, align 1
  %as = zext i8 %as8 to i32
  %ls = zext i8 %ls8 to i32
  %sctx = add i32 %as, %ls
  %ps_cdf = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 8, i32 %sctx, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %skip, ptr %ps_cdf, i32 1)

  ; Intra mode context
  %pam = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 2, i32 %bx
  %plm = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 3, i32 %by
  %am = load i8, ptr %pam, align 1
  %lm = load i8, ptr %plm, align 1
  %eq_m = icmp eq i8 %am, %lm
  %am0 = icmp eq i8 %am, 0
  %mctx1 = select i1 %am0, i32 1, i32 0
  %mctx = select i1 %eq_m, i32 2, i32 %mctx1
  %pm_cdf = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 9, i32 %mctx, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %mode, ptr %pm_cdf, i32 7)

  %is_sk = icmp ne i32 %skip, 0
  br i1 %is_sk, label %upd_skip, label %enc_res

enc_res:
  %pad = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 4, i32 %bx
  %pld = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 5, i32 %by
  %ad = load i8, ptr %pad, align 1
  %ld = load i8, ptr %pld, align 1
  %dctx = call i32 @derive_dc_sign_ctx(i8 %ad, i8 %ld)
  %pd_cdf = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 10, i32 %dctx, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %dc_sign, ptr %pd_cdf, i32 1)

  %pac = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 6, i32 %bx
  %plc = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 7, i32 %by
  %ac8 = load i8, ptr %pac, align 1
  %lc8 = load i8, ptr %plc, align 1
  %ac32 = zext i8 %ac8 to i32
  %lc32 = zext i8 %lc8 to i32
  %csum = add i32 %ac32, %lc32
  %cgt = icmp sgt i32 %csum, 6
  %bctx = select i1 %cgt, i32 6, i32 %csum
  %pb_cdf = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 11, i32 %bctx, i32 0
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 %br_tok, ptr %pb_cdf, i32 3)

  ; Update causal neighbor arrays
  %m8 = trunc i32 %mode to i8
  %ds_enc = add i32 %dc_sign, 1
  %ds8 = trunc i32 %ds_enc to i8
  %br8 = trunc i32 %br_tok to i8
  store i8 0, ptr %pas, align 1
  store i8 0, ptr %pls, align 1
  store i8 %m8, ptr %pam, align 1
  store i8 %m8, ptr %plm, align 1
  store i8 %ds8, ptr %pad, align 1
  store i8 %ds8, ptr %pld, align 1
  store i8 %br8, ptr %pac, align 1
  store i8 %br8, ptr %plc, align 1
  ret void

upd_skip:
  %ms8 = trunc i32 %mode to i8
  %pad2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 4, i32 %bx
  %pld2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 5, i32 %by
  %pac2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 6, i32 %bx
  %plc2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 7, i32 %by
  store i8 1, ptr %pas, align 1
  store i8 1, ptr %pls, align 1
  store i8 %ms8, ptr %pam, align 1
  store i8 %ms8, ptr %plm, align 1
  store i8 0, ptr %pad2, align 1
  store i8 0, ptr %pld2, align 1
  store i8 0, ptr %pac2, align 1
  store i8 0, ptr %plc2, align 1
  ret void
}

; Decode block (bx, by) symbols into out[4] = { skip, mode, dc_sign, br_tok }
define void @avm_tile_decode_block_ctx(
    ptr %dec, ptr %t, i32 %bx, i32 %by, ptr %out) {
entry:
  %pas = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 0, i32 %bx
  %pls = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 1, i32 %by
  %as8 = load i8, ptr %pas, align 1
  %ls8 = load i8, ptr %pls, align 1
  %as = zext i8 %as8 to i32
  %ls = zext i8 %ls8 to i32
  %sctx = add i32 %as, %ls
  %ps_cdf = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 8, i32 %sctx, i32 0
  %skip = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %ps_cdf, i32 1)

  %pam = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 2, i32 %bx
  %plm = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 3, i32 %by
  %am = load i8, ptr %pam, align 1
  %lm = load i8, ptr %plm, align 1
  %eq_m = icmp eq i8 %am, %lm
  %am0 = icmp eq i8 %am, 0
  %mctx1 = select i1 %am0, i32 1, i32 0
  %mctx = select i1 %eq_m, i32 2, i32 %mctx1
  %pm_cdf = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 9, i32 %mctx, i32 0
  %mode = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %pm_cdf, i32 7)

  %o0 = getelementptr inbounds i32, ptr %out, i32 0
  %o1 = getelementptr inbounds i32, ptr %out, i32 1
  %o2 = getelementptr inbounds i32, ptr %out, i32 2
  %o3 = getelementptr inbounds i32, ptr %out, i32 3
  store i32 %skip, ptr %o0, align 4
  store i32 %mode, ptr %o1, align 4

  %is_sk = icmp ne i32 %skip, 0
  br i1 %is_sk, label %upd_skip, label %dec_res

dec_res:
  %pad = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 4, i32 %bx
  %pld = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 5, i32 %by
  %ad = load i8, ptr %pad, align 1
  %ld = load i8, ptr %pld, align 1
  %dctx = call i32 @derive_dc_sign_ctx(i8 %ad, i8 %ld)
  %pd_cdf = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 10, i32 %dctx, i32 0
  %dc_sign = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %pd_cdf, i32 1)

  %pac = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 6, i32 %bx
  %plc = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 7, i32 %by
  %ac8 = load i8, ptr %pac, align 1
  %lc8 = load i8, ptr %plc, align 1
  %ac32 = zext i8 %ac8 to i32
  %lc32 = zext i8 %lc8 to i32
  %csum = add i32 %ac32, %lc32
  %cgt = icmp sgt i32 %csum, 6
  %bctx = select i1 %cgt, i32 6, i32 %csum
  %pb_cdf = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 11, i32 %bctx, i32 0
  %br_tok = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %pb_cdf, i32 3)

  store i32 %dc_sign, ptr %o2, align 4
  store i32 %br_tok, ptr %o3, align 4

  %m8 = trunc i32 %mode to i8
  %ds_enc = add i32 %dc_sign, 1
  %ds8 = trunc i32 %ds_enc to i8
  %br8 = trunc i32 %br_tok to i8
  store i8 0, ptr %pas, align 1
  store i8 0, ptr %pls, align 1
  store i8 %m8, ptr %pam, align 1
  store i8 %m8, ptr %plm, align 1
  store i8 %ds8, ptr %pad, align 1
  store i8 %ds8, ptr %pld, align 1
  store i8 %br8, ptr %pac, align 1
  store i8 %br8, ptr %plc, align 1
  ret void

upd_skip:
  store i32 0, ptr %o2, align 4
  store i32 0, ptr %o3, align 4
  %ms8 = trunc i32 %mode to i8
  %pad2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 4, i32 %bx
  %pld2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 5, i32 %by
  %pac2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 6, i32 %bx
  %plc2 = getelementptr inbounds %Av2TileCtx, ptr %t, i32 0, i32 7, i32 %by
  store i8 1, ptr %pas, align 1
  store i8 1, ptr %pls, align 1
  store i8 %ms8, ptr %pam, align 1
  store i8 %ms8, ptr %plm, align 1
  store i8 0, ptr %pad2, align 1
  store i8 0, ptr %pld2, align 1
  store i8 0, ptr %pac2, align 1
  store i8 0, ptr %plc2, align 1
  ret void
}
