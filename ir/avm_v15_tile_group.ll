; IronAV2 — Pure LLVM 23 IR AVM v15.0.0 Tile Group & Binary Partition MSAC Decoder
; Embeds the exact AVM v15.0.0 trained Q15 CDF tables (part_split[64], part_dir[44],
; part_ext[28], part_4way[28]) from VideoLAN dav2d/src/cdf.c and implements
; dav2d_msac_decode_bool_adapt_c + AV2 binary partition tree decoding bit-for-bit.
; 100% pure LLVM 23 IR.

%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }

%AvmV15PartCdfs = type {
  [64 x [2 x i16]], ; 0: part_split[64]
  [44 x [2 x i16]], ; 1: part_dir[44]
  [28 x [2 x i16]], ; 2: part_ext[28]
  [28 x [2 x i16]]  ; 3: part_4way[28]
}

declare i32 @av2_msac_decode_bool(ptr, i32)
declare i32 @av2_msac_decode_bools_bypass(ptr, i32)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

@avm_v15_cdf_part_split = private unnamed_addr constant [64 x [2 x i16]] [
  [2 x i16] [i16 4684, i16 -25344],
  [2 x i16] [i16 9013, i16 -6912],
  [2 x i16] [i16 9134, i16 -6912],
  [2 x i16] [i16 13400, i16 -25344],
  [2 x i16] [i16 7807, i16 -25600],
  [2 x i16] [i16 17827, i16 -25856],
  [2 x i16] [i16 16614, i16 -25856],
  [2 x i16] [i16 26863, i16 -25600],
  [2 x i16] [i16 10834, i16 -25600],
  [2 x i16] [i16 22328, i16 23296],
  [2 x i16] [i16 20784, i16 21248],
  [2 x i16] [i16 29294, i16 -25600],
  [2 x i16] [i16 12276, i16 -23808],
  [2 x i16] [i16 25805, i16 -27904],
  [2 x i16] [i16 24669, i16 23296],
  [2 x i16] [i16 31239, i16 -25600],
  [2 x i16] [i16 8651, i16 -7680],
  [2 x i16] [i16 24897, i16 -29696],
  [2 x i16] [i16 9164, i16 -26112],
  [2 x i16] [i16 24339, i16 21504],
  [2 x i16] [i16 5412, i16 -26112],
  [2 x i16] [i16 10327, i16 -28160],
  [2 x i16] [i16 23871, i16 21248],
  [2 x i16] [i16 25957, i16 2816],
  [2 x i16] [i16 15176, i16 -23808],
  [2 x i16] [i16 27120, i16 20992],
  [2 x i16] [i16 27429, i16 23296],
  [2 x i16] [i16 31686, i16 23296],
  [2 x i16] [i16 6625, i16 -9728],
  [2 x i16] [i16 21389, i16 -13312],
  [2 x i16] [i16 12626, i16 -6912],
  [2 x i16] [i16 25367, i16 -27392],
  [2 x i16] [i16 6533, i16 -11776],
  [2 x i16] [i16 9094, i16 -8960],
  [2 x i16] [i16 20327, i16 -9728],
  [2 x i16] [i16 22286, i16 -9216],
  [2 x i16] [i16 12105, i16 -25600],
  [2 x i16] [i16 28576, i16 23040],
  [2 x i16] [i16 27494, i16 21760],
  [2 x i16] [i16 32055, i16 -25856],
  [2 x i16] [i16 4513, i16 -9216],
  [2 x i16] [i16 5398, i16 -9216],
  [2 x i16] [i16 9241, i16 -25600],
  [2 x i16] [i16 11778, i16 -25856],
  [2 x i16] [i16 6041, i16 -25600],
  [2 x i16] [i16 11581, i16 -25600],
  [2 x i16] [i16 7444, i16 -25600],
  [2 x i16] [i16 14930, i16 -25600],
  [2 x i16] [i16 6632, i16 -25600],
  [2 x i16] [i16 16177, i16 -27904],
  [2 x i16] [i16 12930, i16 -25856],
  [2 x i16] [i16 22163, i16 21248],
  [2 x i16] [i16 9854, i16 -25856],
  [2 x i16] [i16 20159, i16 21248],
  [2 x i16] [i16 21427, i16 -25600],
  [2 x i16] [i16 28212, i16 -25600],
  [2 x i16] [i16 8550, i16 -25856],
  [2 x i16] [i16 19709, i16 -28160],
  [2 x i16] [i16 17390, i16 20992],
  [2 x i16] [i16 26910, i16 20992],
  [2 x i16] [i16 11124, i16 20992],
  [2 x i16] [i16 25001, i16 21248],
  [2 x i16] [i16 24459, i16 -27904],
  [2 x i16] [i16 31081, i16 -25600]
], align 16

@avm_v15_cdf_part_dir = private unnamed_addr constant [44 x [2 x i16]] [
  [2 x i16] [i16 18124, i16 -25600],
  [2 x i16] [i16 22595, i16 -9216],
  [2 x i16] [i16 14239, i16 -25600],
  [2 x i16] [i16 16697, i16 -7168],
  [2 x i16] [i16 12505, i16 -25856],
  [2 x i16] [i16 19955, i16 -25856],
  [2 x i16] [i16 6156, i16 -25600],
  [2 x i16] [i16 9491, i16 -25856],
  [2 x i16] [i16 22174, i16 -9472],
  [2 x i16] [i16 25768, i16 -9216],
  [2 x i16] [i16 12766, i16 -25856],
  [2 x i16] [i16 19879, i16 -26112],
  [2 x i16] [i16 18914, i16 -9472],
  [2 x i16] [i16 22018, i16 -25856],
  [2 x i16] [i16 14388, i16 -25856],
  [2 x i16] [i16 15263, i16 -27904],
  [2 x i16] [i16 18338, i16 -28160],
  [2 x i16] [i16 21214, i16 -26112],
  [2 x i16] [i16 12690, i16 -25856],
  [2 x i16] [i16 13671, i16 -9472],
  [2 x i16] [i16 17490, i16 -26112],
  [2 x i16] [i16 22631, i16 -25856],
  [2 x i16] [i16 10847, i16 -28160],
  [2 x i16] [i16 18147, i16 -27904],
  [2 x i16] [i16 13438, i16 -26112],
  [2 x i16] [i16 16847, i16 -25856],
  [2 x i16] [i16 6550, i16 -25856],
  [2 x i16] [i16 8450, i16 -25856],
  [2 x i16] [i16 16702, i16 -8960],
  [2 x i16] [i16 23543, i16 -26112],
  [2 x i16] [i16 9919, i16 21248],
  [2 x i16] [i16 17951, i16 -29952],
  [2 x i16] [i16 14225, i16 -9216],
  [2 x i16] [i16 19558, i16 -29696],
  [2 x i16] [i16 8401, i16 20992],
  [2 x i16] [i16 14351, i16 23552],
  [2 x i16] [i16 8067, i16 -27904],
  [2 x i16] [i16 13857, i16 -28160],
  [2 x i16] [i16 3178, i16 -25856],
  [2 x i16] [i16 4990, i16 -28160],
  [2 x i16] [i16 29368, i16 -25856],
  [2 x i16] [i16 31833, i16 -7168],
  [2 x i16] [i16 22403, i16 20992],
  [2 x i16] [i16 31045, i16 -25856]
], align 16

@avm_v15_cdf_part_ext = private unnamed_addr constant [28 x [2 x i16]] [
  [2 x i16] [i16 1677, i16 -25344],
  [2 x i16] [i16 3130, i16 -25600],
  [2 x i16] [i16 3844, i16 -25600],
  [2 x i16] [i16 4115, i16 -25600],
  [2 x i16] [i16 2419, i16 -6912],
  [2 x i16] [i16 4503, i16 -9216],
  [2 x i16] [i16 5481, i16 -25600],
  [2 x i16] [i16 5047, i16 -25600],
  [2 x i16] [i16 2808, i16 -6912],
  [2 x i16] [i16 4423, i16 -7168],
  [2 x i16] [i16 5466, i16 -7168],
  [2 x i16] [i16 5516, i16 -9216],
  [2 x i16] [i16 2426, i16 -25856],
  [2 x i16] [i16 5205, i16 -27904],
  [2 x i16] [i16 6600, i16 -27904],
  [2 x i16] [i16 9679, i16 20992],
  [2 x i16] [i16 2125, i16 -25600],
  [2 x i16] [i16 4085, i16 -25856],
  [2 x i16] [i16 4759, i16 -25600],
  [2 x i16] [i16 6582, i16 -25600],
  [2 x i16] [i16 3546, i16 -25856],
  [2 x i16] [i16 7028, i16 -25600],
  [2 x i16] [i16 8689, i16 -27904],
  [2 x i16] [i16 12962, i16 -9472],
  [2 x i16] [i16 3359, i16 -7168],
  [2 x i16] [i16 5943, i16 -6912],
  [2 x i16] [i16 6849, i16 -6912],
  [2 x i16] [i16 8351, i16 -6912]
], align 16

@avm_v15_cdf_part_4way = private unnamed_addr constant [28 x [2 x i16]] [
  [2 x i16] [i16 16384, i16 -25600],
  [2 x i16] [i16 16384, i16 -25600],
  [2 x i16] [i16 16384, i16 -25600],
  [2 x i16] [i16 16384, i16 -25600],
  [2 x i16] [i16 6979, i16 21248],
  [2 x i16] [i16 7478, i16 20992],
  [2 x i16] [i16 8498, i16 21248],
  [2 x i16] [i16 9774, i16 21248],
  [2 x i16] [i16 6967, i16 -25856],
  [2 x i16] [i16 7508, i16 -28160],
  [2 x i16] [i16 8727, i16 -25856],
  [2 x i16] [i16 8487, i16 -25856],
  [2 x i16] [i16 9730, i16 -27904],
  [2 x i16] [i16 12796, i16 25600],
  [2 x i16] [i16 13045, i16 -27392],
  [2 x i16] [i16 14829, i16 -25600],
  [2 x i16] [i16 17194, i16 -27904],
  [2 x i16] [i16 19007, i16 -9472],
  [2 x i16] [i16 19851, i16 -7424],
  [2 x i16] [i16 21440, i16 -9216],
  [2 x i16] [i16 15473, i16 20992],
  [2 x i16] [i16 18305, i16 19712],
  [2 x i16] [i16 18044, i16 -27904],
  [2 x i16] [i16 21115, i16 -25856],
  [2 x i16] [i16 19566, i16 20992],
  [2 x i16] [i16 21839, i16 -28160],
  [2 x i16] [i16 22420, i16 -28160],
  [2 x i16] [i16 24492, i16 -25856]
], align 16

define void @avm_v15_part_cdfs_init(ptr %dst) {
entry:
  %p0 = getelementptr inbounds %AvmV15PartCdfs, ptr %dst, i32 0, i32 0
  %p1 = getelementptr inbounds %AvmV15PartCdfs, ptr %dst, i32 0, i32 1
  %p2 = getelementptr inbounds %AvmV15PartCdfs, ptr %dst, i32 0, i32 2
  %p3 = getelementptr inbounds %AvmV15PartCdfs, ptr %dst, i32 0, i32 3
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %p0, ptr align 16 @avm_v15_cdf_part_split, i64 256, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %p1, ptr align 16 @avm_v15_cdf_part_dir,   i64 176, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %p2, ptr align 16 @avm_v15_cdf_part_ext,   i64 112, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %p3, ptr align 16 @avm_v15_cdf_part_4way,  i64 112, i1 false)
  ret void
}

; Bit-exact dav2d_msac_decode_bool_adapt_c(s, cdf)
define i32 @avm_v15_msac_decode_bool_adapt(ptr %s, ptr %cdf) {
entry:
  %c0_16 = load i16, ptr %cdf, align 2
  %c0 = zext i16 %c0_16 to i32
  %bit = call i32 @av2_msac_decode_bool(ptr %s, i32 %c0)

  %p_upd = getelementptr inbounds %Av2Msac, ptr %s, i32 0, i32 5
  %allow = load i32, ptr %p_upd, align 4
  %do_upd = icmp ne i32 %allow, 0
  br i1 %do_upd, label %adapt, label %done

adapt:
  %p_pc = getelementptr inbounds i16, ptr %cdf, i32 1
  %pc16 = load i16, ptr %p_pc, align 2
  %pc = zext i16 %pc16 to i32
  %count = and i32 %pc, 255
  %idx = lshr i32 %count, 4
  %sh = mul i32 %idx, 3
  %p1 = shl i32 %pc, %sh
  %p2 = lshr i32 %p1, 14
  %p3 = and i32 %p2, 7
  %rate = add i32 %p3, 2

  %is1 = icmp ne i32 %bit, 0
  %d_up = sub i32 32768, %c0
  %s_up = lshr i32 %d_up, %rate
  %v_up = add i32 %c0, %s_up
  %s_dn = lshr i32 %c0, %rate
  %v_dn = sub i32 %c0, %s_dn
  %v_new = select i1 %is1, i32 %v_up, i32 %v_dn
  %v_new16 = trunc i32 %v_new to i16
  store i16 %v_new16, ptr %cdf, align 2

  %lt32 = icmp ult i32 %count, 32
  %inc = zext i1 %lt32 to i32
  %pc_new = add i32 %pc, %inc
  %pc_new16 = trunc i32 %pc_new to i16
  store i16 %pc_new16, ptr %p_pc, align 2
  br label %done

done:
  ret i32 %bit
}

; Decode one AV2 binary partition node from real AVM v15.0.0 Tile 0 MSAC stream:
; Returns: 0=NONE, 1=H, 2=V, 3=H3, 4=V3, 5=H4A, 6=H4B, 7=V4A, 8=V4B
define i32 @avm_v15_decode_part_node(
    ptr %msac, ptr %pcdfs,
    i32 %ctx_split, i32 %ctx_dir, i32 %ctx_ext,
    i32 %has_hv3_h, i32 %has_hv4_h, i32 %has_hv3_v, i32 %has_hv4_v) {
entry:
  %p_sp = getelementptr inbounds %AvmV15PartCdfs, ptr %pcdfs, i32 0, i32 0, i32 %ctx_split, i32 0
  %is_split = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_sp)
  %sp_nz = icmp ne i32 %is_split, 0
  br i1 %sp_nz, label %dec_dir, label %ret_none

ret_none:
  ret i32 0

dec_dir:
  %p_dr = getelementptr inbounds %AvmV15PartCdfs, ptr %pcdfs, i32 0, i32 1, i32 %ctx_dir, i32 0
  %dir = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_dr)
  %is_v = icmp ne i32 %dir, 0
  %hv3 = select i1 %is_v, i32 %has_hv3_v, i32 %has_hv3_h
  %hv4 = select i1 %is_v, i32 %has_hv4_v, i32 %has_hv4_h
  %any_ext = or i32 %hv3, %hv4
  %do_ext = icmp ne i32 %any_ext, 0
  br i1 %do_ext, label %dec_ext, label %ret_hv

ret_hv:
  %bp_hv = add i32 1, %dir
  ret i32 %bp_hv

dec_ext:
  %p_ex = getelementptr inbounds %AvmV15PartCdfs, ptr %pcdfs, i32 0, i32 2, i32 %ctx_ext, i32 0
  %is_ext = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_ex)
  %ex_nz = icmp ne i32 %is_ext, 0
  br i1 %ex_nz, label %chk_4way, label %ret_hv

chk_4way:
  %has4 = icmp ne i32 %hv4, 0
  br i1 %has4, label %dec_4way, label %ret_hv3

ret_hv3:
  %bp_3 = add i32 3, %dir
  ret i32 %bp_3

dec_4way:
  %has3 = icmp ne i32 %hv3, 0
  br i1 %has3, label %rd_4way, label %dec_ab

rd_4way:
  %p_4w = getelementptr inbounds %AvmV15PartCdfs, ptr %pcdfs, i32 0, i32 3, i32 %ctx_ext, i32 0
  %is_4w = call i32 @avm_v15_msac_decode_bool_adapt(ptr %msac, ptr %p_4w)
  %w4_nz = icmp ne i32 %is_4w, 0
  br i1 %w4_nz, label %dec_ab, label %ret_hv3

dec_ab:
  %ab = call i32 @av2_msac_decode_bools_bypass(ptr %msac, i32 1)
  %d2 = shl i32 %dir, 1
  %b0 = add i32 5, %d2
  %bp_4 = add i32 %b0, %ab
  ret i32 %bp_4
}
