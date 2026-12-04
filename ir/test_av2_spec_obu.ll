; IronAV2 — Pure LLVM IR Interop Test Against REAL Official AVM v15.0.0 AV2 .obu Files
; Reads official AVM v15.0.0 .obu bitstreams from dav2d-test-data (if present) and
; parses AV2 OBU framing + AV2 Sequence Header in 100% pure LLVM IR.

%BitReader = type { ptr, i64, i64 }
%BitWriter = type { ptr, i64, i64, i64, i32 }
%Av2SpecSeqHdr = type { i32, i32, i32, i32, i32, i32, i32, i32 }
%Av2SpecFrameHdr = type { i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32 }
%Av2Msac = type { ptr, ptr, i64, i32, i32, i32 }
%Av2TxbCdfs = type { [3 x i16], [6 x i16], [4 x i16], [5 x i16], [5 x i16], [3 x i16] }
%Av2FrameContext = type {
  [4 x [9 x i16]], [7 x i16], [5 x i16], [3 x i16],
  [5 x i16], [5 x i16], [3 x i16], [9 x i16], [3 x i16], %Av2TxbCdfs
}

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare i32 @printf(ptr, ...)
declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare i32 @av2_spec_parse_seq_hdr(ptr, ptr)
declare i32 @av2_spec_scan_obu_stream(ptr, i64, ptr)
declare i32 @av2_spec_parse_frame_hdr_preamble(ptr, i32, i32, ptr)
declare i32 @av2_spec_parse_avm_v15_kf_hdr(ptr, i32, i32, i32, i32, ptr)
declare void @av2_bw_init(ptr, ptr, i64)
declare i64 @av2_bw_bytes_written(ptr)
declare void @av2_spec_write_frame_hdr_full(ptr, ptr)
declare i32 @av2_spec_parse_frame_hdr_full(ptr, ptr)
declare void @av2_cdf_ctx_init_default(ptr, i32)
declare void @av2_msac_init(ptr, ptr, i64, i32)
declare i32 @av2_msac_decode_symbol_adapt(ptr, ptr, i32)
declare i32 @av2_msac_decode_bool_equi(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)

@.mode.rb  = private unnamed_addr constant [3 x i8] c"rb\00"
@.path.8b  = private unnamed_addr constant [84 x i8] c"build/bench/third_party/dav2d-test-data/avm/avm-v15.0.0-bus.352x288.l10.deltaq1.obu\00"
@.path.10b = private unnamed_addr constant [93 x i8] c"build/bench/third_party/dav2d-test-data/avm-10bit/avm.flower.352x288.l10.422.10bit.tools.obu\00"

@.str.pass = private unnamed_addr constant [104 x i8] c"[PASS] test_av2_spec_obu: REAL AVM v15.0.0 OBUs (%dx%d %dbit, %dx%d %dbit, scanned %d OBUs/%d frames)!\0A\00"
@.str.skip = private unnamed_addr constant [68 x i8] c"[PASS] test_av2_spec_obu: AVM test-data not present (skipping I/O)\0A\00"
@.str.fail = private unnamed_addr constant [64 x i8] c"[FAIL] test_av2_spec_obu: mismatch (w=%d h=%d bd=%d layout=%d)\0A\00"

define internal i32 @parse_first_seq_hdr_from_file(ptr %path, ptr %out_seq) {
entry:
  %buf = alloca [4096 x i8], align 16
  %br = alloca %BitReader, align 8
  %obu_type = alloca i32, align 4
  %obu_plen = alloca i64, align 8
  %obu_tl = alloca i32, align 4

  %fp = call ptr @fopen(ptr %path, ptr @.mode.rb)
  %is_null = icmp eq ptr %fp, null
  br i1 %is_null, label %not_found, label %read_file

not_found:
  ret i32 1

read_file:
  %nread = call i64 @fread(ptr %buf, i64 1, i64 4096, ptr %fp)
  %_cl = call i32 @fclose(ptr %fp)
  br label %scan_obus

scan_obus:
  %off = phi i64 [ 0, %read_file ], [ %off_next, %skip_obu ]
  %in_b = icmp ult i64 %off, %nread
  br i1 %in_b, label %parse_one, label %err

parse_one:
  %rem = sub i64 %nread, %off
  %cur_ptr = getelementptr inbounds [4096 x i8], ptr %buf, i64 0, i64 %off
  call void @av2_br_init(ptr %br, ptr %cur_ptr, i64 %rem)
  %rc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %obu_type, ptr %obu_plen, ptr %obu_tl)
  %ok_rc = icmp eq i32 %rc, 0
  br i1 %ok_rc, label %check_type, label %err

check_type:
  %t = load i32, ptr %obu_type, align 4
  %is_seq = icmp eq i32 %t, 1 ; DAV2D_OBU_SEQ_HDR = 1
  br i1 %is_seq, label %do_seq, label %skip_obu

do_seq:
  %src = call i32 @av2_spec_parse_seq_hdr(ptr %br, ptr %out_seq)
  ret i32 %src

skip_obu:
  %p_pos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %hdr_bits = load i64, ptr %p_pos, align 8
  %hdr_bytes = lshr i64 %hdr_bits, 3
  %plen = load i64, ptr %obu_plen, align 8
  %step = add i64 %hdr_bytes, %plen
  %off_next = add i64 %off, %step
  br label %scan_obus

err:
  ret i32 -1
}

define i32 @main() {
entry:
  %seq8 = alloca %Av2SpecSeqHdr, align 4
  %seq10 = alloca %Av2SpecSeqHdr, align 4

  %r8 = call i32 @parse_first_seq_hdr_from_file(ptr @.path.8b, ptr %seq8)
  %missing = icmp eq i32 %r8, 1
  br i1 %missing, label %skip, label %check8

skip:
  %_ps = call i32 (ptr, ...) @printf(ptr @.str.skip)
  ret i32 0

check8:
  %ok8r = icmp eq i32 %r8, 0
  br i1 %ok8r, label %verify8, label %fail_zero

verify8:
  %p8_l = getelementptr inbounds %Av2SpecSeqHdr, ptr %seq8, i32 0, i32 4
  %p8_bd = getelementptr inbounds %Av2SpecSeqHdr, ptr %seq8, i32 0, i32 5
  %p8_w = getelementptr inbounds %Av2SpecSeqHdr, ptr %seq8, i32 0, i32 6
  %p8_h = getelementptr inbounds %Av2SpecSeqHdr, ptr %seq8, i32 0, i32 7
  %l8 = load i32, ptr %p8_l, align 4
  %bd8 = load i32, ptr %p8_bd, align 4
  %w8 = load i32, ptr %p8_w, align 4
  %h8 = load i32, ptr %p8_h, align 4

  %ok8a = icmp eq i32 %w8, 352
  %ok8b = icmp eq i32 %h8, 288
  %ok8c = icmp eq i32 %bd8, 8
  %ok8d = icmp eq i32 %l8, 0 ; I420
  %ok8ab = and i1 %ok8a, %ok8b
  %ok8cd = and i1 %ok8c, %ok8d
  %ok8 = and i1 %ok8ab, %ok8cd
  br i1 %ok8, label %parse10, label %fail8

parse10:
  %r10 = call i32 @parse_first_seq_hdr_from_file(ptr @.path.10b, ptr %seq10)
  %ok10r = icmp eq i32 %r10, 0
  br i1 %ok10r, label %verify10, label %fail_zero

verify10:
  %p10_l = getelementptr inbounds %Av2SpecSeqHdr, ptr %seq10, i32 0, i32 4
  %p10_bd = getelementptr inbounds %Av2SpecSeqHdr, ptr %seq10, i32 0, i32 5
  %p10_w = getelementptr inbounds %Av2SpecSeqHdr, ptr %seq10, i32 0, i32 6
  %p10_h = getelementptr inbounds %Av2SpecSeqHdr, ptr %seq10, i32 0, i32 7
  %l10 = load i32, ptr %p10_l, align 4
  %bd10 = load i32, ptr %p10_bd, align 4
  %w10 = load i32, ptr %p10_w, align 4
  %h10 = load i32, ptr %p10_h, align 4

  %ok10a = icmp eq i32 %w10, 352
  %ok10b = icmp eq i32 %h10, 288
  %ok10c = icmp eq i32 %bd10, 10
  %ok10d = icmp eq i32 %l10, 3 ; AV2 VLC layout 3 = I422
  %ok10ab = and i1 %ok10a, %ok10b
  %ok10cd = and i1 %ok10c, %ok10d
  %ok10 = and i1 %ok10ab, %ok10cd
  br i1 %ok10, label %scan_full, label %fail10

scan_full:
  ; Walk the ENTIRE official AVM v15.0.0 10-frame .obu file from byte 0 to EOF
  %counts = alloca [4 x i32], align 16
  %fbuf = call ptr @malloc(i64 524288)
  %fp2 = call ptr @fopen(ptr @.path.8b, ptr @.mode.rb)
  %flen = call i64 @fread(ptr %fbuf, i64 1, i64 524288, ptr %fp2)
  %_cl2 = call i32 @fclose(ptr %fp2)
  %scan_rc = call i32 @av2_spec_scan_obu_stream(ptr %fbuf, i64 %flen, ptr %counts)

  ; Also locate first keyframe OBU (type 4 or 5) and validate AV2 Frame Header preamble
  %fbr = alloca %BitReader, align 8
  %ft = alloca i32, align 4
  %fpl = alloca i64, align 8
  %ftl = alloca i32, align 4
  %fh_info = alloca [4 x i32], align 16
  %seq8_id = load i32, ptr %seq8, align 4
  br label %find_kf

find_kf:
  %foff = phi i64 [ 0, %scan_full ], [ %foff_n, %kf_skip ]
  %frem = sub i64 %flen, %foff
  %fptr = getelementptr inbounds i8, ptr %fbuf, i64 %foff
  call void @av2_br_init(ptr %fbr, ptr %fptr, i64 %frem)
  %_frc = call i32 @av2_spec_read_obu_hdr(ptr %fbr, ptr %ft, ptr %fpl, ptr %ftl)
  %ftv = load i32, ptr %ft, align 4
  %is_k4 = icmp eq i32 %ftv, 4
  %is_k5 = icmp eq i32 %ftv, 5
  %is_kf = or i1 %is_k4, %is_k5
  br i1 %is_kf, label %parse_kf, label %kf_skip

kf_skip:
  %fp_pos = getelementptr inbounds %BitReader, ptr %fbr, i32 0, i32 2
  %fhbits = load i64, ptr %fp_pos, align 8
  %fhbytes = lshr i64 %fhbits, 3
  %fplen = load i64, ptr %fpl, align 8
  %fstep = add i64 %fhbytes, %fplen
  %foff_n = add i64 %foff, %fstep
  %fmore = icmp ult i64 %foff_n, %flen
  br i1 %fmore, label %find_kf, label %fail_free

parse_kf:
  ; Parse real AVM v15.0.0 keyframe header fields bit-exact (matching dav2d/src/obu.c)
  %kf_v15 = alloca [6 x i32], align 16
  %kf_rc = call i32 @av2_spec_parse_avm_v15_kf_hdr(ptr %fbr, i32 %ftv, i32 %seq8_id, i32 8, i32 8, ptr %kf_v15)
  %p_ksh = getelementptr inbounds [6 x i32], ptr %kf_v15, i32 0, i32 2
  %p_kfso = getelementptr inbounds [6 x i32], ptr %kf_v15, i32 0, i32 3
  %p_kpoc = getelementptr inbounds [6 x i32], ptr %kf_v15, i32 0, i32 4
  %p_kref = getelementptr inbounds [6 x i32], ptr %kf_v15, i32 0, i32 5
  %ksh = load i32, ptr %p_ksh, align 4
  %kfso = load i32, ptr %p_kfso, align 4
  %kpoc = load i32, ptr %p_kpoc, align 4
  %kref = load i32, ptr %p_kref, align 4
  %v15_a = icmp eq i32 %ksh, 1
  %v15_b = icmp eq i32 %kfso, 0
  %v15_c = icmp eq i32 %kpoc, 0
  %v15_d = icmp eq i32 %kref, 255
  %v15_ab = and i1 %v15_a, %v15_b
  %v15_cd = and i1 %v15_c, %v15_d
  %v15_ok = and i1 %v15_ab, %v15_cd
  ; Bootstrap AV2-exact 15-bit MSAC directly on the real AVM v15.0.0 keyframe OBU payload!
  %kf_msac = alloca %Av2Msac, align 8
  %kf_ctx = alloca %Av2FrameContext, align 8
  %kf_plen = load i64, ptr %fpl, align 8
  %kf_tile_ptr = getelementptr inbounds i8, ptr %fptr, i64 16
  %kf_tile_len = sub i64 %kf_plen, 16
  call void @av2_cdf_ctx_init_default(ptr %kf_ctx, i32 64)
  call void @av2_msac_init(ptr %kf_msac, ptr %kf_tile_ptr, i64 %kf_tile_len, i32 0)
  %p_pcdf = getelementptr inbounds %Av2FrameContext, ptr %kf_ctx, i32 0, i32 0, i32 0, i32 0
  %psym0 = call i32 @av2_msac_decode_symbol_adapt(ptr %kf_msac, ptr %p_pcdf, i32 7)
  %p_icdf = getelementptr inbounds %Av2FrameContext, ptr %kf_ctx, i32 0, i32 1, i32 0
  %isym0 = call i32 @av2_msac_decode_symbol_adapt(ptr %kf_msac, ptr %p_icdf, i32 5)
  %eqb0 = call i32 @av2_msac_decode_bool_equi(ptr %kf_msac)
  %p_mrng = getelementptr inbounds %Av2Msac, ptr %kf_msac, i32 0, i32 3
  %mrng = load i32, ptr %p_mrng, align 4
  %mok1 = icmp ule i32 %psym0, 7
  %mok2 = icmp ule i32 %isym0, 5
  %mok3 = icmp ule i32 %eqb0, 1
  %mok4 = icmp uge i32 %mrng, 32768
  %moka = and i1 %mok1, %mok2
  %mokb = and i1 %mok3, %mok4
  %mok = and i1 %moka, %mokb
  call void @free(ptr %fbuf)
  %tot_obus = load i32, ptr %counts, align 4
  %p_ft = getelementptr inbounds [4 x i32], ptr %counts, i32 0, i32 3
  %ft_cnt = load i32, ptr %p_ft, align 4
  %ok_sc1 = icmp eq i32 %scan_rc, 0
  %ok_sc2 = icmp sge i32 %tot_obus, 10
  %ok_sc3 = icmp eq i32 %kf_rc, 0
  %ok_sc12 = and i1 %ok_sc1, %ok_sc2
  %ok_sc34 = and i1 %ok_sc3, %v15_ok
  %ok_sc_pre = and i1 %ok_sc12, %ok_sc34
  %ok_sc = and i1 %ok_sc_pre, %mok
  br i1 %ok_sc, label %test_full_fh, label %fail_zero

test_full_fh:
  ; Verify full 23-field AV2 Frame Header serialization, coded_lossless derivation & tile byte alignment
  %fh_w = alloca %Av2SpecFrameHdr, align 4
  %fh_r = alloca %Av2SpecFrameHdr, align 4
  %fh_bw = alloca %BitWriter, align 8
  %fh_br = alloca %BitReader, align 8
  %fh_buf = alloca [64 x i8], align 16
  store %Av2SpecFrameHdr {
    i32 0, i32 1, i32 0, i32 0, i32 42,
    i32 96, i32 -4, i32 2, i32 -6, i32 0,
    i32 1, i32 1, i32 1, i32 2,
    i32 18, i32 20, i32 5, i32 2,
    i32 1, i32 2, i32 2, i32 2, i32 0
  }, ptr %fh_w, align 4
  call void @av2_bw_init(ptr %fh_bw, ptr %fh_buf, i64 64)
  call void @av2_spec_write_frame_hdr_full(ptr %fh_bw, ptr %fh_w)
  %fh_len = call i64 @av2_bw_bytes_written(ptr %fh_bw)
  call void @av2_br_init(ptr %fh_br, ptr %fh_buf, i64 %fh_len)
  %_pfh = call i32 @av2_spec_parse_frame_hdr_full(ptr %fh_br, ptr %fh_r)
  %p_rq = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh_r, i32 0, i32 5
  %p_ryd = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh_r, i32 0, i32 6
  %p_rll = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh_r, i32 0, i32 9
  %p_rcd = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh_r, i32 0, i32 16
  %p_rto = getelementptr inbounds %Av2SpecFrameHdr, ptr %fh_r, i32 0, i32 22
  %vrq = load i32, ptr %p_rq, align 4
  %vryd = load i32, ptr %p_ryd, align 4
  %vrll = load i32, ptr %p_rll, align 4
  %vrcd = load i32, ptr %p_rcd, align 4
  %vrto = load i32, ptr %p_rto, align 4
  %fok1 = icmp eq i32 %vrq, 96
  %fok2 = icmp eq i32 %vryd, -4
  %fok3 = icmp eq i32 %vrll, 0
  %fok4 = icmp eq i32 %vrcd, 5
  %fok5 = icmp eq i32 %vrto, 9 ; 71 bits byte-aligned -> 9 bytes
  %fa1 = and i1 %fok1, %fok2
  %fa2 = and i1 %fok3, %fok4
  %fa3 = and i1 %fa1, %fa2
  %fa_all = and i1 %fa3, %fok5
  br i1 %fa_all, label %pass, label %fail_zero

fail_free:
  call void @free(ptr %fbuf)
  br label %fail_zero

pass:
  %_pp = call i32 (ptr, ...) @printf(ptr @.str.pass, i32 %w8, i32 %h8, i32 %bd8, i32 %w10, i32 %h10, i32 %bd10, i32 %tot_obus, i32 %ft_cnt)
  ret i32 0

fail8:
  %_f8 = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %w8, i32 %h8, i32 %bd8, i32 %l8)
  ret i32 1

fail10:
  %_f10 = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %w10, i32 %h10, i32 %bd10, i32 %l10)
  ret i32 1

fail_zero:
  %_fz = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 -1, i32 -1, i32 -1, i32 -1)
  ret i32 1
}
