; IronAV2 — Pure LLVM IR Unit Test for AV2 SEG_ID, Delta-Q/LF, and OBU_METADATA/TILE_LIST

%BitWriter = type { ptr, i64, i64, i64, i32 }
%BitReader = type { ptr, i64, i64, i64, i32 }
%Av2SegParams = type { i32, i32, [8 x i8], [8 x [8 x i16]] }
%Av2DeltaState = type { i32, i32, i32, i32, i32, i32, i32 }

declare i32 @puts(ptr)
declare void @av2_bw_init(ptr, ptr, i64)
declare i64 @av2_bw_bytes_written(ptr)
declare void @av2_br_init(ptr, ptr, i64)
declare void @av2_seg_init(ptr)
declare void @av2_seg_set_feature(ptr, i32, i32, i32)
declare i32 @av2_seg_get_qindex(ptr, i32, i32)
declare void @av2_delta_init(ptr, i32, i32, i32, i32)
declare i32 @av2_delta_apply_sb_q(ptr, i32)
declare i32 @av2_delta_apply_sb_lf(ptr, i32)
declare void @av2_write_metadata_hdr_cll_obu(ptr, i32, i32)
declare i32 @av2_read_metadata_hdr_cll_obu(ptr, ptr, ptr)
declare void @av2_write_tile_list_obu(ptr, i32, i32, i32)
declare i32 @av2_read_tile_list_obu(ptr, ptr, ptr, ptr)

@.str.pass = private unnamed_addr constant [75 x i8] c"[PASS] test_segmentation: AV2 SEG_ID, Delta-Q/LF, Metadata & TileList OBU!\00"
@.str.fail = private unnamed_addr constant [40 x i8] c"[FAIL] test_segmentation: check failed!\00"

define i32 @main() {
entry:
  %seg = alloca %Av2SegParams, align 4
  %dst = alloca %Av2DeltaState, align 4
  %bw = alloca %BitWriter, align 8
  %br = alloca %BitReader, align 8
  %buf = alloca [128 x i8], align 16

  ; 1. SEG_ID: segment 3 has ALT_Q = -12 -> base_q=100 => 88
  call void @av2_seg_init(ptr %seg)
  call void @av2_seg_set_feature(ptr %seg, i32 3, i32 0, i32 -12)
  %q3 = call i32 @av2_seg_get_qindex(ptr %seg, i32 3, i32 100)
  %q0 = call i32 @av2_seg_get_qindex(ptr %seg, i32 0, i32 100)
  %ok1 = icmp eq i32 %q3, 88
  %ok2 = icmp eq i32 %q0, 100

  ; 2. Per-SB Delta-Q / Delta-LF: q_res=2 (step=4), base_q=88, delta=+3 -> 100; lf_res=1 (step=2), base_lf=16, delta=-2 -> 12
  call void @av2_delta_init(ptr %dst, i32 88, i32 16, i32 2, i32 1)
  %dq = call i32 @av2_delta_apply_sb_q(ptr %dst, i32 3)
  %dl = call i32 @av2_delta_apply_sb_lf(ptr %dst, i32 -2)
  %ok3 = icmp eq i32 %dq, 100
  %ok4 = icmp eq i32 %dl, 12

  ; 3. OBU_METADATA (HDR_CLL: 1000 nits / 400 nits) + OBU_TILE_LIST (4x2 tiles, 8 entries)
  call void @av2_bw_init(ptr %bw, ptr %buf, i64 128)
  call void @av2_write_metadata_hdr_cll_obu(ptr %bw, i32 1000, i32 400)
  call void @av2_write_tile_list_obu(ptr %bw, i32 4, i32 2, i32 8)
  %len = call i64 @av2_bw_bytes_written(ptr %bw)

  call void @av2_br_init(ptr %br, ptr %buf, i64 %len)
  %cll = alloca i32, align 4
  %fall = alloca i32, align 4
  %tw = alloca i32, align 4
  %th = alloca i32, align 4
  %tc = alloca i32, align 4
  %rc1 = call i32 @av2_read_metadata_hdr_cll_obu(ptr %br, ptr %cll, ptr %fall)
  %rc2 = call i32 @av2_read_tile_list_obu(ptr %br, ptr %tw, ptr %th, ptr %tc)
  %vcll = load i32, ptr %cll, align 4
  %vfall = load i32, ptr %fall, align 4
  %vtw = load i32, ptr %tw, align 4
  %vth = load i32, ptr %th, align 4
  %vtc = load i32, ptr %tc, align 4

  %ok5 = icmp eq i32 %rc1, 0
  %ok6 = icmp eq i32 %rc2, 0
  %ok7 = icmp eq i32 %vcll, 1000
  %ok8 = icmp eq i32 %vfall, 400
  %ok9 = icmp eq i32 %vtw, 4
  %ok10 = icmp eq i32 %vth, 2
  %ok11 = icmp eq i32 %vtc, 8

  %a0 = and i1 %ok1, %ok2
  %a1 = and i1 %ok3, %ok4
  %a2 = and i1 %ok5, %ok6
  %a3 = and i1 %ok7, %ok8
  %a4 = and i1 %ok9, %ok10
  %a01 = and i1 %a0, %a1
  %a23 = and i1 %a2, %a3
  %a4b = and i1 %a4, %ok11
  %all1 = and i1 %a01, %a23
  %all = and i1 %all1, %a4b
  br i1 %all, label %pass, label %fail

pass:
  %_p = call i32 @puts(ptr @.str.pass)
  ret i32 0

fail:
  %_f = call i32 @puts(ptr @.str.fail)
  ret i32 1
}
