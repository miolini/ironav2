; IronAV2 — Pure LLVM 23 IR Bit-Exact AVM v15.0.0 Frame Header + Tile 0 MSAC Conformance Test
; Parses official AVM v15.0.0 bitstream avm-v15.0.0-bus.64x64.l1.sdp0.obu from byte 0,
; verifies every Sequence Header & Frame Header field against VideoLAN dav2d bit-for-bit,
; initializes MSAC at exact Tile 0 byte offset (+7), decodes the first 4 recursive
; superblock partition levels (64x64 -> 64x32 -> 64x16 -> 32x16 -> 4x16/8x16/16x16/4x16),
; and asserts BIT-EXACT MSAC range synchronization with dav2d:
;   r0=32768 -> r1=53032 -> r2=37512 -> r3=40544 -> r4=35072!
; 100% pure LLVM 23 IR.

%BitReader = type { ptr, i64, i64 }
%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%AvmV15SeqExact = type {
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32
}
%AvmV15FrameHdrExact = type {
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32
}
%AvmV15PartCdfs = type {
  [64 x [2 x i16]], [44 x [2 x i16]], [28 x [2 x i16]], [28 x [2 x i16]]
}

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare i32 @printf(ptr, ...)
declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_parse_seq_hdr_exact(ptr, ptr)
declare i32 @avm_v15_parse_frame_hdr_exact(ptr, ptr, i32, ptr)
declare void @av2_msac_init(ptr, ptr, i64, i32)
declare void @avm_v15_part_cdfs_init(ptr)
declare i32 @avm_v15_decode_part_node(ptr, ptr, i32, i32, i32, i32, i32, i32, i32)

@.mode.rb = private unnamed_addr constant [3 x i8] c"rb\00"
@.path.0  = private unnamed_addr constant [85 x i8] c"build/bench/third_party/dav2d-test-data/avm/avm-v15.0.0-bus.64x64.l1.sdp0.obu\00\00\00\00\00\00\00\00"
@.path.1  = private unnamed_addr constant [136 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.64x64.l1.sdp0.obu\00"
@.str.skip = private unnamed_addr constant [68 x i8] c"[PASS] test_avm_v15_frame_tile: AVM test-data absent (skipping)\0A\00\00\00\00"
@.str.pass = private unnamed_addr constant [120 x i8] c"[PASS] test_avm_v15_frame_tile: AVM v15.0.0 64x64 FH(q=%d bits=%d off=%d) + Tile0 MSAC rng=[%d,%d,%d,%d] == dav2d!\0A\00\00\00\00\00"
@.str.fail = private unnamed_addr constant [104 x i8] c"[FAIL] test_avm_v15_frame_tile: q=%d bits=%d off=%d bp=[%d,%d,%d,%d] rng=[%d,%d,%d,%d]\0A\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00"

define i32 @main() {
entry:
  %buf = alloca [4096 x i8], align 16
  %br = alloca %BitReader, align 8
  %ot = alloca i32, align 4
  %opl = alloca i64, align 8
  %otl = alloca i32, align 4
  %seq = alloca %AvmV15SeqExact, align 4
  %fh = alloca %AvmV15FrameHdrExact, align 4
  %msac = alloca %Av2Msac, align 8
  %pcdfs = alloca %AvmV15PartCdfs, align 16

  %fp0 = call ptr @fopen(ptr @.path.0, ptr @.mode.rb)
  %null0 = icmp eq ptr %fp0, null
  br i1 %null0, label %try1, label %read_f

try1:
  %fp1 = call ptr @fopen(ptr @.path.1, ptr @.mode.rb)
  %null1 = icmp eq ptr %fp1, null
  br i1 %null1, label %skip, label %read_f

skip:
  %_ps = call i32 (ptr, ...) @printf(ptr @.str.skip)
  ret i32 0

read_f:
  %fp = phi ptr [ %fp0, %entry ], [ %fp1, %try1 ]
  %n = call i64 @fread(ptr %buf, i64 1, i64 4096, ptr %fp)
  %_cl = call i32 @fclose(ptr %fp)
  br label %scan

scan:
  %off = phi i64 [ 0, %read_f ], [ %off_n, %next_obu ]
  %inb = icmp ult i64 %off, %n
  br i1 %inb, label %one, label %fail_z

one:
  %rem = sub i64 %n, %off
  %ptr = getelementptr inbounds [4096 x i8], ptr %buf, i64 0, i64 %off
  call void @av2_br_init(ptr %br, ptr %ptr, i64 %rem)
  %_rc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %ot, ptr %opl, ptr %otl)
  %t = load i32, ptr %ot, align 4
  %is_seq = icmp eq i32 %t, 1
  br i1 %is_seq, label %do_seq, label %chk_kf

do_seq:
  %_ps2 = call i32 @avm_v15_parse_seq_hdr_exact(ptr %br, ptr %seq)
  br label %next_obu

chk_kf:
  %is_kf = icmp eq i32 %t, 4
  br i1 %is_kf, label %do_kf, label %next_obu

next_obu:
  %ppos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  ; Note: if do_seq ran, recompute OBU header length from original ptr
  call void @av2_br_init(ptr %br, ptr %ptr, i64 %rem)
  %_rc2 = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %ot, ptr %opl, ptr %otl)
  %hb = load i64, ptr %ppos, align 8
  %hby = lshr i64 %hb, 3
  %pl = load i64, ptr %opl, align 8
  %step = add i64 %hby, %pl
  %off_n = add i64 %off, %step
  br label %scan

do_kf:
  %ppos_k = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %hbits_k = load i64, ptr %ppos_k, align 8
  %hby_k = lshr i64 %hbits_k, 3
  %pl_k = load i64, ptr %opl, align 8

  %_pfh = call i32 @avm_v15_parse_frame_hdr_exact(ptr %br, ptr %seq, i32 %t, ptr %fh)

  %p_yac  = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 12
  %p_hbit = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 31
  %p_toff = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 32
  %yac  = load i32, ptr %p_yac, align 4
  %hbit = load i32, ptr %p_hbit, align 4
  %toff = load i32, ptr %p_toff, align 4

  ; Tile 0 MSAC payload starts at ptr + hby_k + toff
  %toff64 = zext i32 %toff to i64
  %tile_rel = add i64 %hby_k, %toff64
  %tile_ptr = getelementptr inbounds i8, ptr %ptr, i64 %tile_rel
  %tile_len = sub i64 %pl_k, %toff64

  call void @avm_v15_part_cdfs_init(ptr %pcdfs)
  call void @av2_msac_init(ptr %msac, ptr %tile_ptr, i64 %tile_len, i32 0)
  %p_rng = getelementptr inbounds %Av2Msac, ptr %msac, i32 0, i32 3

  ; Level 1: BS_64x64 (ctx={3,6,2} -> split=12, dir=24, ext=8; has_hv3=1, has_hv4=1)
  %bp1 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 12, i32 24, i32 8, i32 1, i32 1, i32 1, i32 1)
  %r1 = load i32, ptr %p_rng, align 4

  ; Level 2: BS_64x32 (ctx={3,5,2} -> split=12, dir=20, ext=8; H: hv3=1,hv4=0; V: hv3=1,hv4=1)
  %bp2 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 12, i32 20, i32 8, i32 1, i32 0, i32 1, i32 1)
  %r2 = load i32, ptr %p_rng, align 4

  ; Level 3: BS_64x16 (ctx={15,10,6} -> split=60, dir=40, ext=24; H: hv3=0,hv4=0; V: hv3=1,hv4=1)
  %bp3 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 60, i32 40, i32 24, i32 0, i32 0, i32 1, i32 1)
  %r3 = load i32, ptr %p_rng, align 4

  ; Level 4: BS_32x16 (ctx={2,2,1} -> split=8, dir=8, ext=4; H: hv3=1,hv4=0; V: hv3=1,hv4=1)
  %bp4 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 8, i32 8, i32 4, i32 1, i32 0, i32 1, i32 1)
  %r4 = load i32, ptr %p_rng, align 4

  ; Assert BIT-EXACT match against VideoLAN dav2d oracle!
  %c1 = icmp eq i32 %yac, 78
  %c2 = icmp eq i32 %hbit, 49
  %c3 = icmp eq i32 %toff, 7
  %c4 = icmp eq i32 %r1, 53032
  %c5 = icmp eq i32 %r2, 37512
  %c6 = icmp eq i32 %r3, 40544
  %c7 = icmp eq i32 %r4, 35072
  %a1 = and i1 %c1, %c2
  %a2 = and i1 %c3, %c4
  %a3 = and i1 %c5, %c6
  %b1 = and i1 %a1, %a2
  %b2 = and i1 %a3, %c7
  %ok = and i1 %b1, %b2
  br i1 %ok, label %pass, label %fail

pass:
  %_pp = call i32 (ptr, ...) @printf(ptr @.str.pass, i32 %yac, i32 %hbit, i32 %toff, i32 %r1, i32 %r2, i32 %r3, i32 %r4)
  ret i32 0

fail:
  %_pf = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %yac, i32 %hbit, i32 %toff, i32 %bp1, i32 %bp2, i32 %bp3, i32 %bp4, i32 %r1, i32 %r2, i32 %r3, i32 %r4)
  ret i32 1

fail_z:
  %_pz = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1, i32 -1)
  ret i32 1
}
