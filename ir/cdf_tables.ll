; IronAV2 — Pure LLVM IR AV2 Default Q15 CDF Tables & 8-Slot Frame Context Bank
; Implements AV2 Spec Section 7.21 (CDF Initialization, Primary Ref Restore,
; and Refresh Frame Context Persistence) for the 15-bit MSAC entropy coder.
; 100% pure LLVM 23 IR.

%Av2TxbCdfs = type {
  [3 x i16], ; txb_skip
  [6 x i16], ; eob_pt
  [4 x i16], ; base_eob
  [5 x i16], ; base
  [5 x i16], ; br
  [3 x i16]  ; dc_sign
}

%Av2FrameContext = type {
  [4 x [9 x i16]], ; 0: partition_cdf (4 size ctxs x 8 modes + para)
  [7 x i16],       ; 1: intra_mode_cdf (6 modes + para)
  [5 x i16],       ; 2: inter_mode_cdf (4 modes + para)
  [3 x i16],       ; 3: drl_cdf        (2 syms + para)
  [5 x i16],       ; 4: tx_size_cdf    (4 sizes + para)
  [5 x i16],       ; 5: tx_type_cdf    (4 types + para)
  [3 x i16],       ; 6: skip_cdf       (2 syms + para)
  [9 x i16],       ; 7: seg_id_cdf     (8 segs + para)
  [3 x i16],       ; 8: palette_cdf    (2 syms + para)
  %Av2TxbCdfs      ; 9: level-map TXB CDFs
}

%Av2CdfBank = type {
  [8 x %Av2FrameContext], ; 0: 8 DPB frame context slots
  [8 x i8]                ; 1: slot valid flags
}

; Default AV2 Q15 inverse CDFs (descending, para = 0x4900 = 18688)
@av2_def_partition_cdf = private unnamed_addr constant [9 x i16] [
  i16 26000, i16 21500, i16 17000, i16 10500,
  i16 7500,  i16 4500,  i16 2000,  i16 18688, i16 0
]
@av2_def_intra_cdf = private unnamed_addr constant [7 x i16] [
  i16 23000, i16 17500, i16 12500, i16 8000, i16 4000, i16 18688, i16 0
]
@av2_def_inter_cdf = private unnamed_addr constant [5 x i16] [
  i16 22000, i16 14000, i16 7000, i16 18688, i16 0
]
@av2_def_drl_cdf = private unnamed_addr constant [3 x i16] [
  i16 20480, i16 18688, i16 0
]
@av2_def_tx_size_cdf = private unnamed_addr constant [5 x i16] [
  i16 24576, i16 16384, i16 8192, i16 18688, i16 0
]
@av2_def_tx_type_cdf = private unnamed_addr constant [5 x i16] [
  i16 21000, i16 14000, i16 7000, i16 18688, i16 0
]
@av2_def_seg_id_cdf = private unnamed_addr constant [9 x i16] [
  i16 28672, i16 24576, i16 20480, i16 16384,
  i16 12288, i16 8192,  i16 4096,  i16 18688, i16 0
]
@av2_def_palette_cdf = private unnamed_addr constant [3 x i16] [
  i16 29000, i16 18688, i16 0
]

declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)
declare void @av2_txb_cdfs_init(ptr)

; Initialize %Av2FrameContext from AV2 default Q15 tables (quantizer-aware skip prior)
define void @av2_cdf_ctx_init_default(ptr %ctx, i32 %base_q_idx) {
entry:
  br label %p_l

p_l:
  %pi = phi i32 [ 0, %entry ], [ %pi_n, %p_l ]
  %pp = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 0, i32 %pi
  call void @llvm.memcpy.p0.p0.i64(ptr %pp, ptr @av2_def_partition_cdf, i64 18, i1 false)
  %pi_n = add i32 %pi, 1
  %pc = icmp slt i32 %pi_n, 4
  br i1 %pc, label %p_l, label %rest

rest:
  %p1 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 1
  %p2 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 2
  %p3 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 3
  %p4 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 4
  %p5 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 5
  %p6 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 6
  %p7 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 7
  %p8 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 8
  %p9 = getelementptr inbounds %Av2FrameContext, ptr %ctx, i32 0, i32 9

  call void @llvm.memcpy.p0.p0.i64(ptr %p1, ptr @av2_def_intra_cdf, i64 14, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p2, ptr @av2_def_inter_cdf, i64 10, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p3, ptr @av2_def_drl_cdf,   i64 6,  i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p4, ptr @av2_def_tx_size_cdf, i64 10, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p5, ptr @av2_def_tx_type_cdf, i64 10, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p7, ptr @av2_def_seg_id_cdf,  i64 18, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p8, ptr @av2_def_palette_cdf, i64 6,  i1 false)

  ; Quantizer-aware skip prior: higher base_q_idx -> lower P(not-skip)
  %q_hi = icmp sgt i32 %base_q_idx, 128
  %skip_p = select i1 %q_hi, i16 12288, i16 24576
  %p6_0 = getelementptr inbounds [3 x i16], ptr %p6, i32 0, i32 0
  %p6_1 = getelementptr inbounds [3 x i16], ptr %p6, i32 0, i32 1
  %p6_2 = getelementptr inbounds [3 x i16], ptr %p6, i32 0, i32 2
  store i16 %skip_p, ptr %p6_0, align 2
  store i16 18688,   ptr %p6_1, align 2
  store i16 0,       ptr %p6_2, align 2

  call void @av2_txb_cdfs_init(ptr %p9)
  ret void
}

define void @av2_cdf_bank_init(ptr %bank) {
entry:
  br label %l
l:
  %i = phi i32 [ 0, %entry ], [ %in, %l ]
  %pv = getelementptr inbounds %Av2CdfBank, ptr %bank, i32 0, i32 1, i32 %i
  store i8 0, ptr %pv, align 1
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 8
  br i1 %c, label %l, label %done
done:
  ret void
}

; Load frame context: if primary_ref_frame in [0..6] and slot is valid, restore it;
; otherwise (7 = PRIMARY_REF_NONE) initialize from AV2 default Q15 tables.
define void @av2_cdf_bank_load(
    ptr %bank, i32 %primary_ref_frame, i32 %base_q_idx, ptr %out_ctx) {
entry:
  %in_rng = icmp ult i32 %primary_ref_frame, 7
  br i1 %in_rng, label %chk_v, label %use_def

chk_v:
  %pv = getelementptr inbounds %Av2CdfBank, ptr %bank, i32 0, i32 1, i32 %primary_ref_frame
  %v = load i8, ptr %pv, align 1
  %ok = icmp ne i8 %v, 0
  br i1 %ok, label %do_copy, label %use_def

do_copy:
  %src = getelementptr inbounds %Av2CdfBank, ptr %bank, i32 0, i32 0, i32 %primary_ref_frame
  %sz_ptr = getelementptr %Av2FrameContext, ptr null, i32 1
  %sz = ptrtoint ptr %sz_ptr to i64
  call void @llvm.memcpy.p0.p0.i64(ptr %out_ctx, ptr %src, i64 %sz, i1 false)
  ret void

use_def:
  call void @av2_cdf_ctx_init_default(ptr %out_ctx, i32 %base_q_idx)
  ret void
}

; Save adapted frame context into all DPB slots indicated by refresh_flags (8-bit mask)
define void @av2_cdf_bank_save(ptr %bank, i32 %refresh_flags, ptr %src_ctx) {
entry:
  %sz_ptr = getelementptr %Av2FrameContext, ptr null, i32 1
  %sz = ptrtoint ptr %sz_ptr to i64
  br label %l

l:
  %i = phi i32 [ 0, %entry ], [ %in, %next ]
  %bit = shl i32 1, %i
  %m = and i32 %refresh_flags, %bit
  %do_s = icmp ne i32 %m, 0
  br i1 %do_s, label %save_one, label %next

save_one:
  %dst = getelementptr inbounds %Av2CdfBank, ptr %bank, i32 0, i32 0, i32 %i
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src_ctx, i64 %sz, i1 false)
  %pv = getelementptr inbounds %Av2CdfBank, ptr %bank, i32 0, i32 1, i32 %i
  store i8 1, ptr %pv, align 1
  br label %next

next:
  %in = add i32 %i, 1
  %c = icmp slt i32 %in, 8
  br i1 %c, label %l, label %done

done:
  ret void
}
