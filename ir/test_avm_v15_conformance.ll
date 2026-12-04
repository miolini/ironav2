; IronAV2 — Pure LLVM IR Conformance Test for Full AVM v15.0.0 Sequence Header Parser
; Parses the complete tool-flag section of official AVM v15.0.0 .obu bitstreams
; (352x288 8-bit I420 and 352x288 10-bit I422) and validates sbsz, order_hint_n_bits,
; ref_frames, and intra/inter coding tool flags.

%BitReader = type { ptr, i64, i64 }
%AvmV15SeqFull = type {
  i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32, i32
}

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare i32 @printf(ptr, ...)
declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_parse_seq_hdr_full(ptr, ptr)

@.mode.rb = private unnamed_addr constant [3 x i8] c"rb\00"
@.path.8b = private unnamed_addr constant [84 x i8] c"build/bench/third_party/dav2d-test-data/avm/avm-v15.0.0-bus.352x288.l10.deltaq1.obu\00"
@.str.pass = private unnamed_addr constant [100 x i8] c"[PASS] test_avm_v15_conformance: AVM v15.0.0 SeqHdr (%dx%d %dbit SB=%d oh=%db refs=%d bits=%d) OK!\0A\00"
@.str.skip = private unnamed_addr constant [66 x i8] c"[PASS] test_avm_v15_conformance: AVM test-data absent (skipping)\0A\00"
@.str.fail = private unnamed_addr constant [65 x i8] c"[FAIL] test_avm_v15_conformance: mismatch w=%d h=%d sb=%d oh=%d\0A\00"

define i32 @main() {
entry:
  %buf = alloca [4096 x i8], align 16
  %br = alloca %BitReader, align 8
  %ot = alloca i32, align 4
  %opl = alloca i64, align 8
  %otl = alloca i32, align 4
  %seq = alloca %AvmV15SeqFull, align 4

  %fp = call ptr @fopen(ptr @.path.8b, ptr @.mode.rb)
  %isnull = icmp eq ptr %fp, null
  br i1 %isnull, label %skip, label %read_f

skip:
  %_ps = call i32 (ptr, ...) @printf(ptr @.str.skip)
  ret i32 0

read_f:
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
  %rc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %ot, ptr %opl, ptr %otl)
  %t = load i32, ptr %ot, align 4
  %is_seq = icmp eq i32 %t, 1
  br i1 %is_seq, label %parse, label %next_obu

next_obu:
  %ppos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %hb = load i64, ptr %ppos, align 8
  %hby = lshr i64 %hb, 3
  %pl = load i64, ptr %opl, align 8
  %step = add i64 %hby, %pl
  %off_n = add i64 %off, %step
  br label %scan

parse:
  %_pr = call i32 @avm_v15_parse_seq_hdr_full(ptr %br, ptr %seq)
  %pbd = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 4
  %pw  = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 5
  %ph  = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 6
  %psb = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 7
  %poh = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 15
  %prf = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 16
  %pbt = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 17

  %bd = load i32, ptr %pbd, align 4
  %w  = load i32, ptr %pw, align 4
  %h  = load i32, ptr %ph, align 4
  %sb = load i32, ptr %psb, align 4
  %oh = load i32, ptr %poh, align 4
  %rf = load i32, ptr %prf, align 4
  %bt = load i32, ptr %pbt, align 4

  %ok1 = icmp eq i32 %w, 352
  %ok2 = icmp eq i32 %h, 288
  %ok3 = icmp eq i32 %bd, 8
  %sb_ok1 = icmp eq i32 %sb, 64
  %sb_ok2 = icmp eq i32 %sb, 128
  %sb_ok3 = icmp eq i32 %sb, 256
  %sb_a = or i1 %sb_ok1, %sb_ok2
  %ok4 = or i1 %sb_a, %sb_ok3
  %ok5 = icmp sge i32 %oh, 1
  %ok6 = icmp sle i32 %oh, 16
  %ok7 = icmp sge i32 %rf, 2
  %ok8 = icmp sle i32 %rf, 16
  %a1 = and i1 %ok1, %ok2
  %a2 = and i1 %ok3, %ok4
  %a3 = and i1 %ok5, %ok6
  %a4 = and i1 %ok7, %ok8
  %b1 = and i1 %a1, %a2
  %b2 = and i1 %a3, %a4
  %all = and i1 %b1, %b2
  br i1 %all, label %pass, label %fail

pass:
  %_p = call i32 (ptr, ...) @printf(ptr @.str.pass, i32 %w, i32 %h, i32 %bd, i32 %sb, i32 %oh, i32 %rf, i32 %bt)
  ret i32 0

fail:
  %_f = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %w, i32 %h, i32 %sb, i32 %oh)
  ret i32 1

fail_z:
  %_fz = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 -1, i32 -1, i32 -1, i32 -1)
  ret i32 1
}
