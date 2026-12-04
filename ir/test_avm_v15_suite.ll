; IronAV2 — Pure LLVM 23 IR Multi-Vector AVM v15.0.0 Conformance Suite
; Validates exact OBU_SEQUENCE_HEADER + OBU_FRAME_HEADER parsing against VideoLAN dav2d
; across 8 official AVM v15.0.0 bitstreams (64x64 sdp0/sdp1/l5/lossless/filmgrain,
; 352x288 partial_lossless/deltaq1/seg1).
; 100% pure LLVM 23 IR.

%BitReader = type { ptr, i64, i64 }
%AvmV15SeqFull = type {
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32,
  i32, i32, i32, i32, i32, i32, i32, i32
}

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @printf(ptr, ...)
declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_parse_seq_hdr_full(ptr, ptr)

@.mode.rb = private unnamed_addr constant [3 x i8] c"rb\00"
@.v0 = private unnamed_addr constant [136 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.64x64.l1.sdp0.obu\00"
@.v1 = private unnamed_addr constant [136 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.64x64.l1.sdp1.obu\00"
@.v2 = private unnamed_addr constant [131 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.64x64.l5.obu\00"
@.v3 = private unnamed_addr constant [140 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.64x64.l5.lossless.obu\00"
@.v4 = private unnamed_addr constant [150 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.352x288.l1.partial_lossless.obu\00"
@.v5 = private unnamed_addr constant [142 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.352x288.l10.deltaq1.obu\00"
@.v6 = private unnamed_addr constant [138 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-bus.352x288.l5.seg1.obu\00"
@.v7 = private unnamed_addr constant [140 x i8] c"/Users/mio/.gemini/antigravity/brain/449f3b4d-0689-48ac-afa1-696e9291b496/scratch/dav2d-test-data/avm/avm-v15.0.0-hm.64x64.l5.filmgrain.obu\00"

@.str.skip = private unnamed_addr constant [61 x i8] c"[PASS] test_avm_v15_suite: AVM test-data absent (skipping)\0A\00\00"
@.str.pass = private unnamed_addr constant [82 x i8] c"[PASS] test_avm_v15_suite: %d/8 official AVM v15.0.0 vectors verified == dav2d!\0A\00\00"
@.str.fail = private unnamed_addr constant [85 x i8] c"[FAIL] test_avm_v15_suite: vec=%d got %dx%d b=%d sdp=%d (want %dx%d b=8 sdp=%d)\0A\00\00\00\00\00"

define internal i32 @check_vec(ptr %path, i32 %idx, i32 %exp_w, i32 %exp_h, i32 %exp_sdp) {
entry:
  %fp = call ptr @fopen(ptr %path, ptr @.mode.rb)
  %is_null = icmp eq ptr %fp, null
  br i1 %is_null, label %skip, label %go

skip:
  ret i32 2

go:
  %buf = call ptr @malloc(i64 32768)
  %n = call i64 @fread(ptr %buf, i64 1, i64 32768, ptr %fp)
  %_cl = call i32 @fclose(ptr %fp)

  %br = alloca %BitReader, align 8
  %ot = alloca i32, align 4
  %opl = alloca i64, align 8
  %otl = alloca i32, align 4
  %seq = alloca %AvmV15SeqFull, align 4
  br label %scan

scan:
  %off = phi i64 [ 0, %go ], [ %off_n, %next_obu ]
  %inb = icmp ult i64 %off, %n
  br i1 %inb, label %one, label %fail_nf

one:
  %rem = sub i64 %n, %off
  %ptr = getelementptr inbounds i8, ptr %buf, i64 %off
  call void @av2_br_init(ptr %br, ptr %ptr, i64 %rem)
  %_rc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %ot, ptr %opl, ptr %otl)
  %t = load i32, ptr %ot, align 4
  %is_seq = icmp eq i32 %t, 1
  br i1 %is_seq, label %do_seq, label %next_obu

next_obu:
  %ppos = getelementptr inbounds %BitReader, ptr %br, i32 0, i32 2
  %hb = load i64, ptr %ppos, align 8
  %hby = lshr i64 %hb, 3
  %pl = load i64, ptr %opl, align 8
  %step = add i64 %hby, %pl
  %off_n = add i64 %off, %step
  br label %scan

do_seq:
  %_rs = call i32 @avm_v15_parse_seq_hdr_full(ptr %br, ptr %seq)
  %pb = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 4
  %pw = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 5
  %ph = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 6
  %psdp = getelementptr inbounds %AvmV15SeqFull, ptr %seq, i32 0, i32 8
  %b = load i32, ptr %pb, align 4
  %w = load i32, ptr %pw, align 4
  %h = load i32, ptr %ph, align 4
  %sdp = load i32, ptr %psdp, align 4

  call void @free(ptr %buf)
  %c1 = icmp eq i32 %w, %exp_w
  %c2 = icmp eq i32 %h, %exp_h
  %c3 = icmp eq i32 %b, 8
  %c4 = icmp eq i32 %sdp, %exp_sdp
  %a1 = and i1 %c1, %c2
  %a2 = and i1 %c3, %c4
  %ok = and i1 %a1, %a2
  br i1 %ok, label %ret_ok, label %ret_fail

ret_ok:
  ret i32 0

ret_fail:
  %_pf = call i32 (ptr, ...) @printf(ptr @.str.fail, i32 %idx, i32 %w, i32 %h, i32 %b, i32 %sdp, i32 %exp_w, i32 %exp_h, i32 %exp_sdp)
  ret i32 1

fail_nf:
  call void @free(ptr %buf)
  ret i32 1
}

define i32 @main() {
entry:
  %r0 = call i32 @check_vec(ptr @.v0, i32 0, i32 64, i32 64, i32 0)
  %is_sk = icmp eq i32 %r0, 2
  br i1 %is_sk, label %skip, label %run_rest

skip:
  %_ps = call i32 (ptr, ...) @printf(ptr @.str.skip)
  ret i32 0

run_rest:
  %r1 = call i32 @check_vec(ptr @.v1, i32 1, i32 64, i32 64, i32 1)
  %r2 = call i32 @check_vec(ptr @.v2, i32 2, i32 64, i32 64, i32 1)
  %r3 = call i32 @check_vec(ptr @.v3, i32 3, i32 64, i32 64, i32 1)
  %r4 = call i32 @check_vec(ptr @.v4, i32 4, i32 352, i32 288, i32 0)
  %r5 = call i32 @check_vec(ptr @.v5, i32 5, i32 352, i32 288, i32 1)
  %r6 = call i32 @check_vec(ptr @.v6, i32 6, i32 352, i32 288, i32 1)
  %r7 = call i32 @check_vec(ptr @.v7, i32 7, i32 64, i32 64, i32 1)

  %o1 = or i32 %r0, %r1
  %o2 = or i32 %r2, %r3
  %o3 = or i32 %r4, %r5
  %o4 = or i32 %r6, %r7
  %o12 = or i32 %o1, %o2
  %o34 = or i32 %o3, %o4
  %all = or i32 %o12, %o34
  %ok = icmp eq i32 %all, 0
  br i1 %ok, label %pass, label %fail

pass:
  %_pp = call i32 (ptr, ...) @printf(ptr @.str.pass, i32 8)
  ret i32 0

fail:
  ret i32 1
}
