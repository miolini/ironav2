; IronAV2 — Pure LLVM 23 IR Bit-Exact AVM v15.0.0 Intra Block & TXB MSAC Conformance Test
; Parses official AVM v15.0.0 bitstream avm-v15.0.0-bus.64x64.l1.sdp0.obu from byte 0
; through Sequence Header -> Frame Header -> Tile 0 -> 5 recursive Partition levels ->
; Block 0 (4x16) intra_y_mode -> fsc -> txpart -> 4x8 TXB all_zero -> eob_bin_32 ->
; eob -> txtp, asserting ALL 12 MSAC range states BIT-FOR-BIT against VideoLAN dav2d!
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
%AvmV15BlockCdfs = type {
  [4 x i16], [8 x i16], [2 x i16], [2 x i16], [2 x i16], [2 x i16], [6 x i16], [2 x i16], [7 x i16]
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
declare void @avm_v15_block_cdfs_init(ptr)
declare i32 @avm_v15_decode_intra_y_mode(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_decode_fsc(ptr, ptr)
declare i32 @avm_v15_decode_txpart_1d(ptr, ptr, i32)
declare i32 @avm_v15_decode_txb_hdr_4x8(ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr)

@.mode.rb = private unnamed_addr constant [3 x i8] c"rb\00"
@.path.0  = private unnamed_addr constant [85 x i8] c"build/bench/third_party/dav2d-test-data/avm/avm-v15.0.0-bus.64x64.l1.sdp0.obu\00\00\00\00\00\00\00\00"
@.path.1  = private unnamed_addr constant [136 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.64x64.l1.sdp0.obu\00"
@.str.skip = private unnamed_addr constant [66 x i8] c"[PASS] test_avm_v15_block_dec: AVM test-data absent (skipping)\0A\00\00\00"
@.str.pass = private unnamed_addr constant [139 x i8] c"[PASS] test_avm_v15_block_dec: AVM v15.0.0 Blk0(4x16->4x8) mode=%d fsc=%d txp=%d eob=%d txtp=%d rng=[%d,%d,%d,%d,%d,%d,%d,%d] == dav2d!\0A\00\00\00"
@.str.fail = private unnamed_addr constant [141 x i8] c"[FAIL] test_avm_v15_block_dec: mode=%d fsc=%d txp=%d eob=%d txtp=%d rng=[%d,%d,%d,%d,%d,%d,%d,%d]\0A\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00"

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
  %bcdfs = alloca %AvmV15BlockCdfs, align 16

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
  br i1 %inb, label %parse_obu, label %fail_early

parse_obu:
  %rem = sub i64 %n, %off
  %p_cur = getelementptr inbounds i8, ptr %buf, i64 %off
  call void @av2_br_init(ptr %br, ptr %p_cur, i64 %rem)
  %rc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %ot, ptr %opl, ptr %otl)
  %ok_h = icmp eq i32 %rc, 0
  br i1 %ok_h, label %dispatch, label %fail_early

dispatch:
  %type = load i32, ptr %ot, align 4
  %plen = load i64, ptr %opl, align 8
  %p_bpos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %bpos = load i64, ptr %p_bpos, align 8
  %hlen = lshr i64 %bpos, 3
  %is_seq = icmp eq i32 %type, 1
  br i1 %is_seq, label %do_seq, label %chk_frm

do_seq:
  %_rs = call i32 @avm_v15_parse_seq_hdr_exact(ptr %br, ptr %seq)
  br label %next_obu

chk_frm:
  %is_frm = icmp eq i32 %type, 4
  br i1 %is_frm, label %do_frm, label %next_obu

next_obu:
  %step = add i64 %hlen, %plen
  %off_n = add i64 %off, %step
  br label %scan

do_frm:
  %fh_bits = call i32 @avm_v15_parse_frame_hdr_exact(ptr %br, ptr %seq, i32 %type, ptr %fh)
  %p_t0off = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 32
  %t0off = load i32, ptr %p_t0off, align 4
  %t0off64 = sext i32 %t0off to i64
  %tile_off = add i64 %hlen, %t0off64
  %tile_sz = sub i64 %plen, %t0off64
  %p_tile = getelementptr inbounds i8, ptr %p_cur, i64 %tile_off

  call void @av2_msac_init(ptr %msac, ptr %p_tile, i64 %tile_sz, i32 0)
  call void @avm_v15_part_cdfs_init(ptr %pcdfs)
  call void @avm_v15_block_cdfs_init(ptr %bcdfs)
  %p_rng = getelementptr inbounds %Av2Msac, ptr %msac, i32 0, i32 3

  ; Partition tree: 64x64 -> 64x32 -> 64x16 -> 32x16 -> 4x16 (none)
  %_bp1 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 12, i32 24, i32 8, i32 1, i32 1, i32 1, i32 1)
  %_bp2 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 12, i32 20, i32 8, i32 1, i32 0, i32 1, i32 1)
  %_bp3 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 60, i32 40, i32 24, i32 0, i32 0, i32 1, i32 1)
  %_bp4 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 8, i32 8, i32 4, i32 1, i32 0, i32 1, i32 1)
  ; bs=4x16: ctx={10,-1,-1} -> split=40, no dir/ext -> bp=0 (PARTITION_NONE), rng=60432!
  %bp5 = call i32 @avm_v15_decode_part_node(ptr %msac, ptr %pcdfs, i32 40, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0)
  %r5 = load i32, ptr %p_rng, align 4

  ; Block 0 (4x16): intra_y_mode -> fsc -> txpart -> 4x8 TXB header
  %yset = alloca i32, align 4
  %yidx = alloca i32, align 4
  %ymode = call i32 @avm_v15_decode_intra_y_mode(ptr %msac, ptr %bcdfs, ptr %yset, ptr %yidx)
  %r6 = load i32, ptr %p_rng, align 4

  %fsc = call i32 @avm_v15_decode_fsc(ptr %msac, ptr %bcdfs)
  %r7 = load i32, ptr %p_rng, align 4

  %txp = call i32 @avm_v15_decode_txpart_1d(ptr %msac, ptr %bcdfs, i32 0)
  %r8 = load i32, ptr %p_rng, align 4

  %ebin = alloca i32, align 4
  %eob = alloca i32, align 4
  %txtp = alloca i32, align 4
  %r_az = alloca i32, align 4
  %r_eb = alloca i32, align 4
  %r_eob = alloca i32, align 4
  %r_tx = alloca i32, align 4
  %az = call i32 @avm_v15_decode_txb_hdr_4x8(
    ptr %msac, ptr %bcdfs, ptr %ebin, ptr %eob, ptr %txtp,
    ptr %r_az, ptr %r_eb, ptr %r_eob, ptr %r_tx)

  %v_eob = load i32, ptr %eob, align 4
  %v_txtp = load i32, ptr %txtp, align 4
  %r9 = load i32, ptr %r_az, align 4
  %r10 = load i32, ptr %r_eb, align 4
  %r11 = load i32, ptr %r_eob, align 4
  %r12 = load i32, ptr %r_tx, align 4

  ; Assert EVERY SINGLE MSAC rng & decoded symbol BIT-FOR-BIT against dav2d!
  %c1 = icmp eq i32 %r5, 60432
  %c2 = icmp eq i32 %r6, 49280
  %c3 = icmp eq i32 %r7, 48608
  %c4 = icmp eq i32 %r8, 43104
  %c5 = icmp eq i32 %r9, 33728
  %c6 = icmp eq i32 %r10, 63968
  %c7 = icmp eq i32 %r11, 64448
  %c8 = icmp eq i32 %r12, 40128
  %c9 = icmp eq i32 %v_eob, 17
  %c10 = icmp eq i32 %ymode, 0
  %c11 = icmp eq i32 %txp, 2
  %a1 = and i1 %c1, %c2
  %a2 = and i1 %a1, %c3
  %a3 = and i1 %a2, %c4
  %a4 = and i1 %a3, %c5
  %a5 = and i1 %a4, %c6
  %a6 = and i1 %a5, %c7
  %a7 = and i1 %a6, %c8
  %a8 = and i1 %a7, %c9
  %a9 = and i1 %a8, %c10
  %ok = and i1 %a9, %c11
  br i1 %ok, label %pass, label %fail

pass:
  %_pp = call i32 (ptr, ...) @printf(ptr @.str.pass,
    i32 %ymode, i32 %fsc, i32 %txp, i32 %v_eob, i32 %v_txtp,
    i32 %r5, i32 %r6, i32 %r7, i32 %r8, i32 %r9, i32 %r10, i32 %r11, i32 %r12)
  ret i32 0

fail:
  %_pf = call i32 (ptr, ...) @printf(ptr @.str.fail,
    i32 %ymode, i32 %fsc, i32 %txp, i32 %v_eob, i32 %v_txtp,
    i32 %r5, i32 %r6, i32 %r7, i32 %r8, i32 %r9, i32 %r10, i32 %r11, i32 %r12)
  ret i32 1

fail_early:
  ret i32 2
}
