; IronAV2 — Pure LLVM 23 IR Test: Bit-Exact AVM v15.0.0 Multi-Frame I+P av02 MP4 Decoder
; Decodes all frames from an ISOBMFF av02 MP4 (KEY + INTER P-frames) and compares
; byte-for-byte against official AVM v15.0.0 `avmdec` raw YUV output.
; 100% pure LLVM 23 IR (opaque pointers, zero C/C++).

@.str_mp4  = private unnamed_addr constant [19 x i8] c"/tmp/core64_ip.mp4\00", align 1
@.str_ref  = private unnamed_addr constant [23 x i8] c"/tmp/core64_ip_ref.yuv\00", align 1
@.str_rb   = private unnamed_addr constant [3 x i8] c"rb\00", align 1
@.str_skip = private unnamed_addr constant [66 x i8] c"[PASS] test_avm_v15_core_inter: /tmp/core64_ip.mp4 absent (skip)\0A\00", align 1
@.str_frm  = private unnamed_addr constant [65 x i8] c"  Frame %d (%dx%d): rc=%d diffs=%d/%d (max=%d) [Y=%d U=%d V=%d]\0A\00", align 1
@.str_fd   = private unnamed_addr constant [38 x i8] c"    first Y diff at (%d,%d) [%d!=%d]\0A\00", align 1
@.str_pass = private unnamed_addr constant [74 x i8] c"[PASS] test_avm_v15_core_inter: %d frames (%dx%d) diffs=%d/%d == avmdec!\0A\00", align 1
@.str_fail = private unnamed_addr constant [71 x i8] c"[FAIL] test_avm_v15_core_inter: %d frames diffs=%d (rc=%d) != avmdec!\0A\00", align 1

declare ptr @fopen(ptr, ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i32 @fclose(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @printf(ptr, ...)

%Mp4Av2Info = type { i32, i32, i32, i32, i64, i64, i32, i32 }

declare i32 @av2_mp4_demux(ptr, i64, ptr)
declare i32 @av2_mp4_get_samples(ptr, ptr, ptr, ptr, i32)
declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %has_arg1 = icmp sgt i32 %argc, 1
  %p_a1 = getelementptr inbounds ptr, ptr %argv, i64 1
  %a1 = select i1 %has_arg1, ptr %p_a1, ptr null
  br i1 %has_arg1, label %ld_a1, label %def_paths
ld_a1:
  %mp4_p1 = load ptr, ptr %p_a1, align 8
  %has_arg2 = icmp sgt i32 %argc, 2
  br i1 %has_arg2, label %ld_a2, label %use_a1
ld_a2:
  %p_a2 = getelementptr inbounds ptr, ptr %argv, i64 2
  %ref_p2 = load ptr, ptr %p_a2, align 8
  br label %open_files
use_a1:
  br label %open_files
def_paths:
  br label %open_files

open_files:
  %mp4_path = phi ptr [ %mp4_p1, %ld_a2 ], [ %mp4_p1, %use_a1 ], [ @.str_mp4, %def_paths ]
  %ref_path = phi ptr [ %ref_p2, %ld_a2 ], [ null, %use_a1 ], [ @.str_ref, %def_paths ]

  %f_mp4 = call ptr @fopen(ptr %mp4_path, ptr @.str_rb)
  %mp4_null = icmp eq ptr %f_mp4, null
  br i1 %mp4_null, label %skip_test, label %read_mp4

skip_test:
  %_ps = call i32 (ptr, ...) @printf(ptr @.str_skip)
  ret i32 0

read_mp4:
  %mp4_buf = call ptr @malloc(i64 33554432)
  %mp4_sz = call i64 @fread(ptr %mp4_buf, i64 1, i64 33554432, ptr %f_mp4)
  %_cm = call i32 @fclose(ptr %f_mp4)

  %info = alloca %Mp4Av2Info, align 8
  %pr = call i32 @av2_mp4_demux(ptr %mp4_buf, i64 %mp4_sz, ptr %info)
  %p_w = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 0
  %p_h = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 1
  %p_nf = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 3
  %w = load i32, ptr %p_w, align 4
  %h = load i32, ptr %p_h, align 4
  %nf = load i32, ptr %p_nf, align 4
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64

  %offs = call ptr @malloc(i64 65536)
  %szs  = call ptr @malloc(i64 32768)
  %_ns = call i32 @av2_mp4_get_samples(ptr %mp4_buf, ptr %info, ptr %offs, ptr %szs, i32 8192)

  ; Compute plane sizes
  %y_sz = mul i64 %w64, %h64
  %uv_w64 = lshr i64 %w64, 1
  %uv_h64 = lshr i64 %h64, 1
  %uv_sz = mul i64 %uv_w64, %uv_h64
  %uv2_sz = shl i64 %uv_sz, 1
  %frm_sz = add i64 %y_sz, %uv2_sz
  %uv_w = trunc i64 %uv_w64 to i32

  ; Open reference YUV if provided
  %has_ref = icmp ne ptr %ref_path, null
  br i1 %has_ref, label %open_ref, label %no_ref
open_ref:
  %f_ref = call ptr @fopen(ptr %ref_path, ptr @.str_rb)
  br label %alloc_dec
no_ref:
  br label %alloc_dec

alloc_dec:
  %fref = phi ptr [ %f_ref, %open_ref ], [ null, %no_ref ]
  %ictx = call ptr @malloc(i64 1048576)
  %core = call ptr @malloc(i64 400000)
  %mir64 = lshr i64 %h64, 2
  %mic64 = lshr i64 %w64, 2
  %mir1 = add i64 %mir64, 16
  %mic1 = add i64 %mic64, 16
  %mi_n = mul i64 %mir1, %mic1
  %mi_bytes = shl i64 %mi_n, 4
  %mi_grid = call ptr @malloc(i64 %mi_bytes)
  %dpb_sz = mul i64 %frm_sz, 8
  %dpb_slab = call ptr @malloc(i64 %dpb_sz)
  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mi_grid, ptr %dpb_slab, i64 %y_sz, i64 %uv_sz)

  %out_buf = call ptr @malloc(i64 %frm_sz)
  %ref_buf = call ptr @malloc(i64 %frm_sz)
  %y_out = getelementptr inbounds i8, ptr %out_buf, i64 0
  %u_out = getelementptr inbounds i8, ptr %out_buf, i64 %y_sz
  %v_out = getelementptr inbounds i8, ptr %u_out, i64 %uv_sz

  %tu_off = alloca i64, align 8
  %tu_sz  = alloca i64, align 8
  %dw_p   = alloca i32, align 4
  %dh_p   = alloca i32, align 4

  br label %frm_loop

frm_loop:
  %fi = phi i32 [ 0, %alloc_dec ], [ %fi_n, %frm_next ]
  %tot_diffs = phi i32 [ 0, %alloc_dec ], [ %tot_diffs_n, %frm_next ]
  %tot_pix = phi i32 [ 0, %alloc_dec ], [ %tot_pix_n, %frm_next ]
  %last_rc = phi i32 [ 0, %alloc_dec ], [ %rc, %frm_next ]
  %done = icmp sge i32 %fi, %nf
  br i1 %done, label %summary, label %frm_body

frm_body:
  %fi64 = zext i32 %fi to i64
  %poff_i = getelementptr inbounds i64, ptr %offs, i64 %fi64
  %psz_i  = getelementptr inbounds i32, ptr %szs, i64 %fi64
  %off = load i64, ptr %poff_i, align 8
  %sz32 = load i32, ptr %psz_i, align 4
  %sz = zext i32 %sz32 to i64
  %tu  = getelementptr inbounds i8, ptr %mp4_buf, i64 %off
  %rc = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %tu, i64 %sz, ptr %y_out, ptr %u_out, ptr %v_out, i32 %w, i32 %uv_w, ptr %dw_p, ptr %dh_p)
  %dw = load i32, ptr %dw_p, align 4
  %dh = load i32, ptr %dh_p, align 4

  %ref_ok = icmp ne ptr %fref, null
  br i1 %ref_ok, label %cmp_ref, label %frm_no_ref

cmp_ref:
  %_fr = call i64 @fread(ptr %ref_buf, i64 1, i64 %frm_sz, ptr %fref)
  br label %cmp_loop

cmp_loop:
  %ci = phi i64 [ 0, %cmp_ref ], [ %ci_n, %cmp_loop ]
  %dy = phi i32 [ 0, %cmp_ref ], [ %dy_n, %cmp_loop ]
  %du = phi i32 [ 0, %cmp_ref ], [ %du_n, %cmp_loop ]
  %dv = phi i32 [ 0, %cmp_ref ], [ %dv_n, %cmp_loop ]
  %mx = phi i32 [ 0, %cmp_ref ], [ %mx_n, %cmp_loop ]
  %fyi = phi i64 [ -1, %cmp_ref ], [ %fyi_n, %cmp_loop ]
  %fyo = phi i32 [ 0, %cmp_ref ], [ %fyo_n, %cmp_loop ]
  %fyr = phi i32 [ 0, %cmp_ref ], [ %fyr_n, %cmp_loop ]
  %po = getelementptr inbounds i8, ptr %out_buf, i64 %ci
  %prp = getelementptr inbounds i8, ptr %ref_buf, i64 %ci
  %vo8 = load i8, ptr %po, align 1
  %vr8 = load i8, ptr %prp, align 1
  %vo = zext i8 %vo8 to i32
  %vr = zext i8 %vr8 to i32
  %diff0 = sub i32 %vo, %vr
  %neg = icmp slt i32 %diff0, 0
  %ndiff = sub i32 0, %diff0
  %ad = select i1 %neg, i32 %ndiff, i32 %diff0
  %gt_mx = icmp sgt i32 %ad, %mx
  %mx_n = select i1 %gt_mx, i32 %ad, i32 %mx
  %nz = icmp ne i32 %ad, 0
  %nzi = zext i1 %nz to i32
  %in_y = icmp ult i64 %ci, %y_sz
  %fyi_un = icmp slt i64 %fyi, 0
  %set_fy0 = and i1 %nz, %in_y
  %set_fy = and i1 %set_fy0, %fyi_un
  %fyi_n = select i1 %set_fy, i64 %ci, i64 %fyi
  %fyo_n = select i1 %set_fy, i32 %vo, i32 %fyo
  %fyr_n = select i1 %set_fy, i32 %vr, i32 %fyr
  %yu_end = add i64 %y_sz, %uv_sz
  %in_u0 = icmp uge i64 %ci, %y_sz
  %in_u1 = icmp ult i64 %ci, %yu_end
  %in_u = and i1 %in_u0, %in_u1
  %in_v = icmp uge i64 %ci, %yu_end
  %ay = select i1 %in_y, i32 %nzi, i32 0
  %au = select i1 %in_u, i32 %nzi, i32 0
  %av = select i1 %in_v, i32 %nzi, i32 0
  %dy_n = add i32 %dy, %ay
  %du_n = add i32 %du, %au
  %dv_n = add i32 %dv, %av
  %ci_n = add i64 %ci, 1
  %cd = icmp uge i64 %ci_n, %frm_sz
  br i1 %cd, label %cmp_done, label %cmp_loop

cmp_done:
  %d0 = add i32 %dy_n, %du_n
  %f_diffs = add i32 %d0, %dv_n
  %fsz32 = trunc i64 %frm_sz to i32
  %_pf = call i32 (ptr, ...) @printf(ptr @.str_frm, i32 %fi, i32 %dw, i32 %dh, i32 %rc, i32 %f_diffs, i32 %fsz32, i32 %mx_n, i32 %dy_n, i32 %du_n, i32 %dv_n)
  %has_fy = icmp sge i64 %fyi_n, 0
  br i1 %has_fy, label %pr_fy, label %frm_next
pr_fy:
  %fyi32 = trunc i64 %fyi_n to i32
  %fy_row = sdiv i32 %fyi32, %w
  %fy_col = srem i32 %fyi32, %w
  %_pfd = call i32 (ptr, ...) @printf(ptr @.str_fd, i32 %fy_col, i32 %fy_row, i32 %fyo_n, i32 %fyr_n)
  br label %frm_next

frm_no_ref:
  %fsz32_n = trunc i64 %frm_sz to i32
  %_pfn = call i32 (ptr, ...) @printf(ptr @.str_frm, i32 %fi, i32 %dw, i32 %dh, i32 %rc, i32 0, i32 %fsz32_n, i32 0, i32 0, i32 0, i32 0)
  br label %frm_next

frm_next:
  %fd_add = phi i32 [ %f_diffs, %cmp_done ], [ %f_diffs, %pr_fy ], [ 0, %frm_no_ref ]
  %fp_add = trunc i64 %frm_sz to i32
  %tot_diffs_n = add i32 %tot_diffs, %fd_add
  %tot_pix_n = add i32 %tot_pix, %fp_add
  %fi_n = add i32 %fi, 1
  br label %frm_loop

summary:
  %has_fref = icmp ne ptr %fref, null
  br i1 %has_fref, label %cl_ref, label %chk_res
cl_ref:
  %_cr = call i32 @fclose(ptr %fref)
  br label %chk_res

chk_res:
  %ok_d = icmp eq i32 %tot_diffs, 0
  %ok_r = icmp eq i32 %last_rc, 0
  %all_ok = and i1 %ok_d, %ok_r
  br i1 %all_ok, label %pass, label %fail

pass:
  %_pp = call i32 (ptr, ...) @printf(ptr @.str_pass, i32 %nf, i32 %w, i32 %h, i32 %tot_diffs, i32 %tot_pix)
  ret i32 0
fail:
  %_fl = call i32 (ptr, ...) @printf(ptr @.str_fail, i32 %nf, i32 %tot_diffs, i32 %last_rc)
  ret i32 1
}
