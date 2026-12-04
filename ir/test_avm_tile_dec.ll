; IronAV2 — Pure LLVM IR Unit Test for AV2 Neighbor-Context Tile Symbol Codec
; Encodes & decodes a 4x4 grid (16 blocks) using real AVM v15.0.0 Q15 CDFs and
; causal left/above neighbor context derivation (skip, intra mode, dc_sign, br_tok).

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%Av2MsacEnc = type { i64, i32, i32, ptr, i64, i64, i32 }
%Av2TileCtx = type {
  [64 x i8], [64 x i8], [64 x i8], [64 x i8],
  [64 x i8], [64 x i8], [64 x i8], [64 x i8],
  [3 x [3 x i16]], [3 x [9 x i16]], [3 x [3 x i16]], [7 x [5 x i16]]
}

declare i32 @puts(ptr)
declare void @av2_msac_enc_init(ptr, ptr, i64, i32)
declare i64 @av2_msac_enc_finish(ptr)
declare void @av2_msac_init(ptr, ptr, i64, i32)
declare void @avm_tile_ctx_init(ptr)
declare void @avm_tile_encode_block_ctx(ptr, ptr, i32, i32, i32, i32, i32, i32)
declare void @avm_tile_decode_block_ctx(ptr, ptr, i32, i32, ptr)

@.str.pass = private unnamed_addr constant [76 x i8] c"[PASS] test_avm_tile_dec: AV2 causal neighbor-context tile codec (16 blks)!\00"
@.str.fail = private unnamed_addr constant [42 x i8] c"[FAIL] test_avm_tile_dec: symbol mismatch\00"

define i32 @main() {
entry:
  %enc = alloca %Av2MsacEnc, align 8
  %dec = alloca %Av2Msac, align 8
  %te = alloca %Av2TileCtx, align 8
  %td = alloca %Av2TileCtx, align 8
  %buf = alloca [256 x i8], align 16
  %out = alloca [4 x i32], align 16

  call void @avm_tile_ctx_init(ptr %te)
  call void @avm_tile_ctx_init(ptr %td)
  call void @av2_msac_enc_init(ptr %enc, ptr %buf, i64 256, i32 0)
  br label %el

el:
  %i = phi i32 [ 0, %entry ], [ %in, %el ]
  %bx = and i32 %i, 3
  %by = lshr i32 %i, 2
  %sk = urem i32 %i, 3
  %is_sk = icmp eq i32 %sk, 2
  %skip = zext i1 %is_sk to i32
  %mode = and i32 %i, 7
  %dcs = and i32 %by, 1
  %brt = and i32 %i, 3
  call void @avm_tile_encode_block_ctx(ptr %enc, ptr %te, i32 %bx, i32 %by, i32 %skip, i32 %mode, i32 %dcs, i32 %brt)
  %in = add i32 %i, 1
  %ec = icmp slt i32 %in, 16
  br i1 %ec, label %el, label %d_init

d_init:
  %len = call i64 @av2_msac_enc_finish(ptr %enc)
  call void @av2_msac_init(ptr %dec, ptr %buf, i64 %len, i32 0)
  br label %dl

dl:
  %j = phi i32 [ 0, %d_init ], [ %jn, %d_ok ]
  %dbx = and i32 %j, 3
  %dby = lshr i32 %j, 2
  %dsk = urem i32 %j, 3
  %dis_sk = icmp eq i32 %dsk, 2
  %exp_sk = zext i1 %dis_sk to i32
  %exp_m = and i32 %j, 7
  %exp_d = select i1 %dis_sk, i32 0, i32 1
  %dby1 = and i32 %dby, 1
  %exp_dc = select i1 %dis_sk, i32 0, i32 %dby1
  %j3 = and i32 %j, 3
  %exp_br = select i1 %dis_sk, i32 0, i32 %j3

  call void @avm_tile_decode_block_ctx(ptr %dec, ptr %td, i32 %dbx, i32 %dby, ptr %out)
  %p0 = getelementptr inbounds [4 x i32], ptr %out, i32 0, i32 0
  %p1 = getelementptr inbounds [4 x i32], ptr %out, i32 0, i32 1
  %p2 = getelementptr inbounds [4 x i32], ptr %out, i32 0, i32 2
  %p3 = getelementptr inbounds [4 x i32], ptr %out, i32 0, i32 3
  %g0 = load i32, ptr %p0, align 4
  %g1 = load i32, ptr %p1, align 4
  %g2 = load i32, ptr %p2, align 4
  %g3 = load i32, ptr %p3, align 4
  %m0 = icmp eq i32 %g0, %exp_sk
  %m1 = icmp eq i32 %g1, %exp_m
  %m2 = icmp eq i32 %g2, %exp_dc
  %m3 = icmp eq i32 %g3, %exp_br
  %m01 = and i1 %m0, %m1
  %m23 = and i1 %m2, %m3
  %mall = and i1 %m01, %m23
  br i1 %mall, label %d_ok, label %fail

d_ok:
  %jn = add i32 %j, 1
  %dc = icmp slt i32 %jn, 16
  br i1 %dc, label %dl, label %pass

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
