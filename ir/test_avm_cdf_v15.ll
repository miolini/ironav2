; IronAV2 — Pure LLVM IR Unit Test for Real AVM v15.0.0 Trained Q15 Default CDFs

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%Av2MsacEnc = type { i64, i32, i32, ptr, i64, i64, i32 }

declare i32 @puts(ptr)
declare void @avm_v15_copy_skip_cdf(i32, ptr)
declare void @avm_v15_copy_intra_idx0_cdf(i32, ptr)
declare void @avm_v15_copy_dc_sign_cdf(i32, ptr)
declare void @avm_v15_copy_br_lf_cdf(i32, ptr)
declare void @avm_v15_copy_br_hf_cdf(i32, ptr)
declare void @avm_v15_copy_part_split_cdf(i32, ptr)
declare void @avm_v15_copy_eob_bin_16_cdf(i32, ptr)
declare void @avm_v15_copy_eob_bin_64_cdf(i32, ptr)
declare void @av2_msac_enc_init(ptr, ptr, i64, i32)
declare void @av2_msac_encode_symbol_adapt(ptr, i32, ptr, i32)
declare i64 @av2_msac_enc_finish(ptr)
declare void @av2_msac_init(ptr, ptr, i64, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)

@.str.pass = private unnamed_addr constant [77 x i8] c"[PASS] test_avm_cdf_v15: Real AVM v15.0.0 trained Q15 CDFs & MSAC roundtrip!\00"
@.str.fail = private unnamed_addr constant [40 x i8] c"[FAIL] test_avm_cdf_v15: CDF check bad!\00"

define i32 @main() {
entry:
  %enc = alloca %Av2MsacEnc, align 8
  %dec = alloca %Av2Msac, align 8
  %buf = alloca [128 x i8], align 16
  %ce = alloca [9 x i16], align 2
  %cd = alloca [9 x i16], align 2
  %bre = alloca [5 x i16], align 2
  %brd = alloca [5 x i16], align 2

  ; 1. Verify strict descending Q15 monotonicity on real AVM v15.0.0 intra_y_idx0[0]
  call void @avm_v15_copy_intra_idx0_cdf(i32 0, ptr %ce)
  call void @avm_v15_copy_intra_idx0_cdf(i32 0, ptr %cd)
  call void @avm_v15_copy_br_lf_cdf(i32 3, ptr %bre)
  call void @avm_v15_copy_br_lf_cdf(i32 3, ptr %brd)
  br label %mono_l
mono_l:
  %mi = phi i32 [ 0, %entry ], [ %min, %mono_ok ]
  %mi1 = add i32 %mi, 1
  %p0 = getelementptr inbounds [9 x i16], ptr %ce, i32 0, i32 %mi
  %p1 = getelementptr inbounds [9 x i16], ptr %ce, i32 0, i32 %mi1
  %v0 = load i16, ptr %p0, align 2
  %v1 = load i16, ptr %p1, align 2
  %gt = icmp ugt i16 %v0, %v1
  br i1 %gt, label %mono_ok, label %fail
mono_ok:
  %min = add i32 %mi, 1
  %mc = icmp slt i32 %min, 6
  br i1 %mc, label %mono_l, label %msac_rt

msac_rt:
  ; 2. Bit-exact MSAC encode->decode roundtrip using real AVM v15.0.0 trained CDFs
  call void @av2_msac_enc_init(ptr %enc, ptr %buf, i64 128, i32 0)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 0, ptr %ce, i32 7)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 5, ptr %ce, i32 7)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 7, ptr %ce, i32 7)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 2, ptr %bre, i32 3)
  %n = call i64 @av2_msac_enc_finish(ptr %enc)

  call void @av2_msac_init(ptr %dec, ptr %buf, i64 %n, i32 0)
  %s0 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %cd, i32 7)
  %s1 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %cd, i32 7)
  %s2 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %cd, i32 7)
  %s3 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %brd, i32 3)
  %k0 = icmp eq i32 %s0, 0
  %k1 = icmp eq i32 %s1, 5
  %k2 = icmp eq i32 %s2, 7
  %k3 = icmp eq i32 %s3, 2
  %k01 = and i1 %k0, %k1
  %k23 = and i1 %k2, %k3
  %ok_a = and i1 %k01, %k23
  br i1 %ok_a, label %msac_part_eob, label %fail

msac_part_eob:
  ; 3. Verify real AVM v15.0.0 part_split + eob_bin_16 + eob_bin_64 MSAC roundtrip
  %pe = alloca [3 x i16], align 2
  %pd = alloca [3 x i16], align 2
  %e16e = alloca [6 x i16], align 2
  %e16d = alloca [6 x i16], align 2
  %e64e = alloca [8 x i16], align 2
  %e64d = alloca [8 x i16], align 2
  call void @avm_v15_copy_part_split_cdf(i32 0, ptr %pe)
  call void @avm_v15_copy_part_split_cdf(i32 0, ptr %pd)
  call void @avm_v15_copy_eob_bin_16_cdf(i32 0, ptr %e16e)
  call void @avm_v15_copy_eob_bin_16_cdf(i32 0, ptr %e16d)
  call void @avm_v15_copy_eob_bin_64_cdf(i32 2, ptr %e64e)
  call void @avm_v15_copy_eob_bin_64_cdf(i32 2, ptr %e64d)
  call void @av2_msac_enc_init(ptr %enc, ptr %buf, i64 128, i32 0)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 1, ptr %pe, i32 1)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 3, ptr %e16e, i32 4)
  call void @av2_msac_encode_symbol_adapt(ptr %enc, i32 5, ptr %e64e, i32 6)
  %n2 = call i64 @av2_msac_enc_finish(ptr %enc)
  call void @av2_msac_init(ptr %dec, ptr %buf, i64 %n2, i32 0)
  %g0 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %pd, i32 1)
  %g1 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %e16d, i32 4)
  %g2 = call i32 @av2_msac_decode_symbol_adapt(ptr %dec, ptr %e64d, i32 6)
  %m0 = icmp eq i32 %g0, 1
  %m1 = icmp eq i32 %g1, 3
  %m2 = icmp eq i32 %g2, 5
  %m01 = and i1 %m0, %m1
  %ok = and i1 %m01, %m2
  br i1 %ok, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
