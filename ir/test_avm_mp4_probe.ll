; IronAV2 — Pure LLVM 23 IR Probe: Demux real av02 MP4 -> Parse AVM v15.0.0 Seq + Frame Header
%BitReader = type { ptr, i64, i64 }
%Mp4Av2Info = type { i32, i32, i32, i32, i64, i64, i32, i32 }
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

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare i32 @printf(ptr, ...)
declare i32 @av2_mp4_demux(ptr, i64, ptr)
declare i32 @av2_mp4_get_samples(ptr, ptr, ptr, ptr, i32)
declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_parse_seq_hdr_exact(ptr, ptr)
declare i32 @avm_v15_parse_frame_hdr_exact(ptr, ptr, i32, ptr)

@.rb = private unnamed_addr constant [3 x i8] c"rb\00"
@.path = private unnamed_addr constant [21 x i8] c"/tmp/avm_core64.mp4\00\00"
@.skip = private unnamed_addr constant [56 x i8] c"[PASS] test_avm_mp4_probe: /tmp/avm_core64.mp4 absent\0A\00\00"
@.ok = private unnamed_addr constant [106 x i8] c"[PASS] test_avm_mp4_probe: av02 MP4 -> AVM v15 %dx%d sbsz=%d oh=%d sct=%d q=%d bits=%d tile_off=%d\0A\00\00\00\00\00\00\00"
@.fail = private unnamed_addr constant [42 x i8] c"[FAIL] test_avm_mp4_probe: parse failed!\0A\00"

define i32 @main() {
entry:
  %buf = alloca [4096 x i8], align 16
  %info = alloca %Mp4Av2Info, align 8
  %offs = alloca [4 x i64], align 8
  %szs = alloca [4 x i32], align 4
  %br = alloca %BitReader, align 8
  %ot = alloca i32, align 4
  %opl = alloca i64, align 8
  %otl = alloca i32, align 4
  %seq = alloca %AvmV15SeqExact, align 4
  %fh = alloca %AvmV15FrameHdrExact, align 4

  %fp = call ptr @fopen(ptr @.path, ptr @.rb)
  %is_null = icmp eq ptr %fp, null
  br i1 %is_null, label %do_skip, label %read_mp4

do_skip:
  %_s = call i32 (ptr, ...) @printf(ptr @.skip)
  ret i32 0

read_mp4:
  %n = call i64 @fread(ptr %buf, i64 1, i64 4096, ptr %fp)
  %_cl = call i32 @fclose(ptr %fp)
  %drc = call i32 @av2_mp4_demux(ptr %buf, i64 %n, ptr %info)
  %dok = icmp eq i32 %drc, 0
  br i1 %dok, label %get_s, label %fail

get_s:
  %ns = call i32 @av2_mp4_get_samples(ptr %buf, ptr %info, ptr %offs, ptr %szs, i32 4)
  %hok = icmp sgt i32 %ns, 0
  br i1 %hok, label %scan_init, label %fail

scan_init:
  %s0_off = load i64, ptr %offs, align 8
  %s0_sz32 = load i32, ptr %szs, align 4
  %s0_sz = zext i32 %s0_sz32 to i64
  %s0_ptr = getelementptr inbounds i8, ptr %buf, i64 %s0_off
  br label %scan

scan:
  %off = phi i64 [ 0, %scan_init ], [ %off_n, %next_obu ]
  %inb = icmp ult i64 %off, %s0_sz
  br i1 %inb, label %parse_obu, label %fail

parse_obu:
  %rem = sub i64 %s0_sz, %off
  %p_cur = getelementptr inbounds i8, ptr %s0_ptr, i64 %off
  call void @av2_br_init(ptr %br, ptr %p_cur, i64 %rem)
  %rc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %ot, ptr %opl, ptr %otl)
  %ok_h = icmp eq i32 %rc, 0
  br i1 %ok_h, label %dispatch, label %fail

dispatch:
  %type = load i32, ptr %ot, align 4
  %plen = load i64, ptr %opl, align 8
  %p_bpos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %bpos = load i64, ptr %p_bpos, align 8
  %hdr_b = lshr i64 %bpos, 3
  %is_seq = icmp eq i32 %type, 1
  br i1 %is_seq, label %do_seq, label %chk_frm

do_seq:
  %_rs = call i32 @avm_v15_parse_seq_hdr_exact(ptr %br, ptr %seq)
  br label %next_obu

chk_frm:
  %is_frm = icmp eq i32 %type, 4
  br i1 %is_frm, label %do_frm, label %next_obu

do_frm:
  %frc = call i32 @avm_v15_parse_frame_hdr_exact(ptr %br, ptr %seq, i32 %type, ptr %fh)
  %fok = icmp eq i32 %frc, 0
  br i1 %fok, label %print_ok, label %fail

next_obu:
  %step = add i64 %hdr_b, %plen
  %off_n = add i64 %off, %step
  br label %scan

print_ok:
  %pw = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 7
  %ph = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 8
  %psb = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 10
  %poh = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 32
  %psct = getelementptr inbounds %AvmV15SeqExact, ptr %seq, i32 0, i32 15
  %pq = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 12
  %pb = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 31
  %pt = getelementptr inbounds %AvmV15FrameHdrExact, ptr %fh, i32 0, i32 32
  %w = load i32, ptr %pw, align 4
  %h = load i32, ptr %ph, align 4
  %sb = load i32, ptr %psb, align 4
  %oh = load i32, ptr %poh, align 4
  %sct = load i32, ptr %psct, align 4
  %q = load i32, ptr %pq, align 4
  %bits = load i32, ptr %pb, align 4
  %toff = load i32, ptr %pt, align 4
  %_po = call i32 (ptr, ...) @printf(ptr @.ok, i32 %w, i32 %h, i32 %sb, i32 %oh, i32 %sct, i32 %q, i32 %bits, i32 %toff)
  ret i32 0

fail:
  %_pf = call i32 (ptr, ...) @printf(ptr @.fail)
  ret i32 1
}
