; ============================================================================
; IronAV2 Standalone Pure LLVM IR AV2 (AVM v15.0.0) Decoder CLI
; Usage: ironav2_dec <in.obu> <out.yuv>
; ============================================================================

@.str_rb   = private unnamed_addr constant [3 x i8] c"rb\00", align 1
@.str_wb   = private unnamed_addr constant [3 x i8] c"wb\00", align 1
@.str_usg  = private unnamed_addr constant [49 x i8] c"Usage: ironav2_dec <in.obu> <out.yuv> [threads]\0A\00", align 1
@.str_oerr = private unnamed_addr constant [25 x i8] c"Error opening input/out\0A\00", align 1
@.str_derr = private unnamed_addr constant [28 x i8] c"Decode error rc=%d pos=%ld\0A\00", align 1

declare ptr @fopen(ptr, ptr)
declare i32 @fclose(ptr)
declare i32 @fseek(ptr, i64, i32)
declare i64 @ftell(ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @printf(ptr, ...)
declare i32 @atoi(ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr nocapture writeonly, ptr nocapture readonly, i64, i1 immarg)

declare void @av2_br_init(ptr, ptr, i64)
declare i32 @av2_spec_read_obu_hdr(ptr, ptr, ptr, ptr)
declare i32 @avm_v15_parse_seq_hdr_exact(ptr, ptr)
declare void @avm_v15_dec_init(ptr, ptr, ptr, ptr, i64, i64)
declare void @avm_v15_dec_set_pool_slot(ptr, i32, ptr, ptr, ptr)
declare void @avm_v15_dec_set_tmv_buf(ptr, ptr, i64)
declare void @avm_v15_dec_set_traj_buf(ptr, ptr, ptr, ptr)
declare void @avm_v15_dec_set_mt_pool(ptr, ptr)
declare ptr @avm_mt_pool_create(i32)
declare void @avm_mt_pool_destroy(ptr)
declare i32 @avm_v15_dec_frame(ptr, ptr, i64, ptr, ptr, ptr, i32, i32, ptr, ptr)
declare i32 @avm_v15_dec_pop_implicit(ptr, i32, ptr, ptr, ptr, ptr, ptr)
declare i32 @avm_v15_dec_get_oh(ptr, ptr)

%CliOutQ = type { [16 x ptr], [16 x ptr], [16 x ptr], [16 x i32], [16 x i32], [16 x i32], [16 x i32] }

define internal void @cli_q_push(ptr %oq, ptr %y, ptr %u, ptr %v, i32 %w, i32 %h, i32 %yst, i32 %uvst, i32 %oh) {
entry:
  br label %find_s
find_s:
  %i = phi i32 [ 0, %entry ], [ %in, %find_n ]
  %dn = icmp sge i32 %i, 16
  br i1 %dn, label %ret_p, label %chk_s
chk_s:
  %i64 = zext i32 %i to i64
  %pu  = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 6, i64 %i64
  %uv  = load i32, ptr %pu, align 4
  %fr  = icmp eq i32 %uv, 0
  br i1 %fr, label %alloc_s, label %find_n
find_n:
  %in = add i32 %i, 1
  br label %find_s
ret_p:
  ret void

alloc_s:
  %cw0 = add i32 %w, 1
  %cw  = ashr i32 %cw0, 1
  %ch0 = add i32 %h, 1
  %ch  = ashr i32 %ch0, 1
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %cw64 = zext i32 %cw to i64
  %ch64 = zext i32 %ch to i64
  %ysz = mul i64 %w64, %h64
  %uvsz = mul i64 %cw64, %ch64
  %tot0 = add i64 %ysz, %uvsz
  %tot  = add i64 %tot0, %uvsz
  %mem  = call ptr @malloc(i64 %tot)
  %mu   = getelementptr inbounds i8, ptr %mem, i64 %ysz
  %mv   = getelementptr inbounds i8, ptr %mu, i64 %uvsz
  %yst64 = sext i32 %yst to i64
  %uvst64 = sext i32 %uvst to i64
  br label %cy_lp
cy_lp:
  %ry = phi i32 [ 0, %alloc_s ], [ %ryn, %cy_bd ]
  %cy_c = icmp slt i32 %ry, %h
  br i1 %cy_c, label %cy_bd, label %cuv_lp
cy_bd:
  %ry64 = zext i32 %ry to i64
  %sy_o = mul i64 %ry64, %yst64
  %dy_o = mul i64 %ry64, %w64
  %sy_p = getelementptr inbounds i8, ptr %y, i64 %sy_o
  %dy_p = getelementptr inbounds i8, ptr %mem, i64 %dy_o
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dy_p, ptr align 1 %sy_p, i64 %w64, i1 false)
  %ryn = add i32 %ry, 1
  br label %cy_lp
cuv_lp:
  %ruv = phi i32 [ 0, %cy_lp ], [ %ruvn, %cuv_bd ]
  %cuv_c = icmp slt i32 %ruv, %ch
  br i1 %cuv_c, label %cuv_bd, label %st_q
cuv_bd:
  %ruv64 = zext i32 %ruv to i64
  %suv_o = mul i64 %ruv64, %uvst64
  %duv_o = mul i64 %ruv64, %cw64
  %su_p  = getelementptr inbounds i8, ptr %u, i64 %suv_o
  %du_p  = getelementptr inbounds i8, ptr %mu, i64 %duv_o
  %sv_p  = getelementptr inbounds i8, ptr %v, i64 %suv_o
  %dv_p  = getelementptr inbounds i8, ptr %mv, i64 %duv_o
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %du_p, ptr align 1 %su_p, i64 %cw64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dv_p, ptr align 1 %sv_p, i64 %cw64, i1 false)
  %ruvn = add i32 %ruv, 1
  br label %cuv_lp
st_q:
  %py = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 0, i64 %i64
  %puq = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 1, i64 %i64
  %pvq = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 2, i64 %i64
  %pw = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 3, i64 %i64
  %ph = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 4, i64 %i64
  %po = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 5, i64 %i64
  store ptr %mem, ptr %py, align 8
  store ptr %mu, ptr %puq, align 8
  store ptr %mv, ptr %pvq, align 8
  store i32 %w, ptr %pw, align 4
  store i32 %h, ptr %ph, align 4
  store i32 %oh, ptr %po, align 4
  store i32 1, ptr %pu, align 4
  ret void
}

define internal void @cli_q_flush(ptr %oq, ptr %fo, i32 %has_max, i32 %cur_oh, i32 %ohnb) {
entry:
  %oh_ok = icmp sgt i32 %ohnb, 0
  %oh_cl = select i1 %oh_ok, i32 %ohnb, i32 8
  %sh_amt = sub i32 32, %oh_cl
  %hm_b  = icmp ne i32 %has_max, 0
  br label %outer
outer:
  br label %scan_lp
scan_lp:
  %n = phi i32 [ 0, %outer ], [ %nn, %scan_nx ]
  %cn = phi i32 [ -1, %outer ], [ %cnn, %scan_nx ]
  %coh = phi i32 [ %cur_oh, %outer ], [ %cohn, %scan_nx ]
  %sdn = icmp sge i32 %n, 16
  br i1 %sdn, label %scan_end, label %scan_chk
scan_chk:
  %n64 = zext i32 %n to i64
  %pu  = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 6, i64 %n64
  %uv  = load i32, ptr %pu, align 4
  %on  = icmp ne i32 %uv, 0
  br i1 %on, label %scan_oh, label %scan_sk
scan_oh:
  %po  = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 5, i64 %n64
  %noh = load i32, ptr %po, align 4
  %noc = icmp eq i32 %cn, -1
  br i1 %noc, label %chk_cur, label %chk_cnd
chk_cur:
  br i1 %hm_b, label %cmp_cur, label %take
cmp_cur:
  %dc0 = sub i32 %noh, %cur_oh
  %dc1 = shl i32 %dc0, %sh_amt
  %dc  = ashr i32 %dc1, %sh_amt
  %ltc = icmp slt i32 %dc, 0
  br i1 %ltc, label %take, label %scan_sk
chk_cnd:
  %da0 = sub i32 %noh, %coh
  %da1 = shl i32 %da0, %sh_amt
  %da  = ashr i32 %da1, %sh_amt
  %lta = icmp slt i32 %da, 0
  br i1 %lta, label %take, label %scan_sk
take:
  br label %scan_nx
scan_sk:
  br label %scan_nx
scan_nx:
  %cnn  = phi i32 [ %n, %take ], [ %cn, %scan_sk ]
  %cohn = phi i32 [ %noh, %take ], [ %coh, %scan_sk ]
  %nn   = add i32 %n, 1
  br label %scan_lp
scan_end:
  %found = icmp sge i32 %cn, 0
  br i1 %found, label %emit, label %done_fl
emit:
  %cn64 = zext i32 %cn to i64
  %py_e  = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 0, i64 %cn64
  %pu_e  = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 1, i64 %cn64
  %pv_e  = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 2, i64 %cn64
  %pw_e  = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 3, i64 %cn64
  %ph_e  = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 4, i64 %cn64
  %pus_e = getelementptr inbounds %CliOutQ, ptr %oq, i32 0, i32 6, i64 %cn64
  %yp = load ptr, ptr %py_e, align 8
  %up = load ptr, ptr %pu_e, align 8
  %vp = load ptr, ptr %pv_e, align 8
  %fw = load i32, ptr %pw_e, align 4
  %fh = load i32, ptr %ph_e, align 4
  %cw0 = add i32 %fw, 1
  %cw  = ashr i32 %cw0, 1
  %ch0 = add i32 %fh, 1
  %ch  = ashr i32 %ch0, 1
  call void @write_plane(ptr %fo, ptr %yp, i32 %fw, i32 %fh, i32 %fw)
  call void @write_plane(ptr %fo, ptr %up, i32 %cw, i32 %ch, i32 %cw)
  call void @write_plane(ptr %fo, ptr %vp, i32 %cw, i32 %ch, i32 %cw)
  call void @free(ptr %yp)
  store i32 0, ptr %pus_e, align 4
  br label %outer
done_fl:
  ret void
}

define internal void @write_plane(ptr %fo, ptr %buf, i32 %w, i32 %h, i32 %stride) {
entry:
  %w64 = zext i32 %w to i64
  %st64 = sext i32 %stride to i64
  br label %loop
loop:
  %r = phi i32 [ 0, %entry ], [ %rn, %body ]
  %done = icmp sge i32 %r, %h
  br i1 %done, label %exit, label %body
body:
  %r64 = zext i32 %r to i64
  %off = mul i64 %r64, %st64
  %p = getelementptr inbounds i8, ptr %buf, i64 %off
  %_wr = call i64 @fwrite(ptr %p, i64 1, i64 %w64, ptr %fo)
  %rn = add i32 %r, 1
  br label %loop
exit:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %ok_args = icmp sge i32 %argc, 3
  br i1 %ok_args, label %open_in, label %bad_args

bad_args:
  %_pu = call i32 (ptr, ...) @printf(ptr @.str_usg)
  ret i32 2

open_in:
  %p_a1 = getelementptr inbounds ptr, ptr %argv, i64 1
  %p_a2 = getelementptr inbounds ptr, ptr %argv, i64 2
  %in_path = load ptr, ptr %p_a1, align 8
  %out_path = load ptr, ptr %p_a2, align 8
  %fi = call ptr @fopen(ptr %in_path, ptr @.str_rb)
  %fi_ok = icmp ne ptr %fi, null
  br i1 %fi_ok, label %read_in, label %err_io

err_io:
  %_po = call i32 (ptr, ...) @printf(ptr @.str_oerr)
  ret i32 1

read_in:
  %_s1 = call i32 @fseek(ptr %fi, i64 0, i32 2)
  %fsz = call i64 @ftell(ptr %fi)
  %_s0 = call i32 @fseek(ptr %fi, i64 0, i32 0)
  %fsz_ok = icmp sgt i64 %fsz, 0
  br i1 %fsz_ok, label %alloc_in, label %err_io_close

err_io_close:
  %_ci0 = call i32 @fclose(ptr %fi)
  br label %err_io

alloc_in:
  %buf_sz = add i64 %fsz, 1
  %buf = call ptr @malloc(i64 %buf_sz)
  %nread = call i64 @fread(ptr %buf, i64 1, i64 %fsz, ptr %fi)
  %_ci1 = call i32 @fclose(ptr %fi)

  %fo = call ptr @fopen(ptr %out_path, ptr @.str_wb)
  %fo_ok = icmp ne ptr %fo, null
  br i1 %fo_ok, label %init_dec, label %err_out

err_out:
  call void @free(ptr %buf)
  br label %err_io

init_dec:
  %ictx = call ptr @malloc(i64 1048576)
  %core = call ptr @malloc(i64 40960)
  %mig  = call ptr @malloc(i64 8912896)
  %dtmv = call ptr @malloc(i64 4718592)
  %dtraj = call ptr @malloc(i64 1835008)
  %dmap = call ptr @malloc(i64 2752512)
  %drmv = call ptr @malloc(i64 524288)
  %dpb  = call ptr @malloc(i64 187170816)
  %tmp  = call ptr @malloc(i64 13369344)
  call void @llvm.memset.p0.i64(ptr align 8 %ictx, i8 0, i64 1048576, i1 false)
  call void @llvm.memset.p0.i64(ptr align 8 %core, i8 0, i64 40960, i1 false)
  call void @llvm.memset.p0.i64(ptr align 8 %mig,  i8 0, i64 8912896, i1 false)
  call void @llvm.memset.p0.i64(ptr align 8 %dtmv, i8 0, i64 4718592, i1 false)
  call void @llvm.memset.p0.i64(ptr align 1 %tmp,  i8 0, i64 13369344, i1 false)

  call void @avm_v15_dec_init(ptr %ictx, ptr %core, ptr %mig, ptr %dpb, i64 8912896, i64 2228224)
  br label %reg_extra_slots
reg_extra_slots:
  %ps_i = phi i32 [ 8, %init_dec ], [ %ps_in, %reg_extra_slots ]
  %ps_i64 = zext i32 %ps_i to i64
  %ps_off = mul i64 %ps_i64, 13369344
  %ps_py = getelementptr inbounds i8, ptr %dpb, i64 %ps_off
  %ps_pu = getelementptr inbounds i8, ptr %ps_py, i64 8912896
  %ps_pv = getelementptr inbounds i8, ptr %ps_pu, i64 2228224
  call void @avm_v15_dec_set_pool_slot(ptr %ictx, i32 %ps_i, ptr %ps_py, ptr %ps_pu, ptr %ps_pv)
  %ps_in = add nuw nsw i32 %ps_i, 1
  %ps_done = icmp sge i32 %ps_in, 13
  br i1 %ps_done, label %after_extra_slots, label %reg_extra_slots
after_extra_slots:
  call void @avm_v15_dec_set_tmv_buf(ptr %ictx, ptr %dtmv, i64 524288)
  call void @avm_v15_dec_set_traj_buf(ptr %ictx, ptr %dtraj, ptr %dmap, ptr %drmv)
  %has_th = icmp sge i32 %argc, 4
  br i1 %has_th, label %parse_th, label %def_th
parse_th:
  %p_a3 = getelementptr inbounds ptr, ptr %argv, i64 3
  %th_s = load ptr, ptr %p_a3, align 8
  %th0  = call i32 @atoi(ptr %th_s)
  %th_lo = icmp slt i32 %th0, 1
  %th1   = select i1 %th_lo, i32 1, i32 %th0
  %th_hi = icmp sgt i32 %th1, 16
  %th_cl = select i1 %th_hi, i32 16, i32 %th1
  br label %th_join
def_th:
  br label %th_join
th_join:
  %nth = phi i32 [ %th_cl, %parse_th ], [ 8, %def_th ]
  %dpool = call ptr @avm_mt_pool_create(i32 %nth)
  call void @avm_v15_dec_set_mt_pool(ptr %ictx, ptr %dpool)

  %dy = getelementptr inbounds i8, ptr %tmp, i64 0
  %du = getelementptr inbounds i8, ptr %tmp, i64 8912896
  %dv = getelementptr inbounds i8, ptr %tmp, i64 11141120

  %br   = alloca [64 x i8], align 8
  %ot_p = alloca i32, align 4
  %pl_p = alloca i64, align 8
  %tl_p = alloca i64, align 8
  %w_p  = alloca i32, align 4
  %h_p  = alloca i32, align 4
  %py_pop = alloca ptr, align 8
  %pu_pop = alloca ptr, align 8
  %pv_pop = alloca ptr, align 8
  %pw_pop = alloca i32, align 4
  %ph_pop = alloca i32, align 4
  %seq_tmp = alloca [64 x i32], align 4
  store i32 0, ptr %w_p, align 4
  store i32 0, ptr %h_p, align 4
  %oq = alloca %CliOutQ, align 8
  %ohnb_p = alloca i32, align 4
  call void @llvm.memset.p0.i64(ptr align 8 %oq, i8 0, i64 640, i1 false)
  store i32 8, ptr %ohnb_p, align 4
  br label %obu_loop

obu_loop:
  %pos = phi i64 [ 0, %th_join ], [ %pos_n, %obu_next ]
  %tu_start = phi i64 [ -1, %th_join ], [ %tu_start_n, %obu_next ]
  %cur_w = phi i32 [ 0, %th_join ], [ %cur_w_n, %obu_next ]
  %done = icmp sge i64 %pos, %fsz
  br i1 %done, label %finish_ok, label %obu_read

obu_read:
  %rem = sub i64 %fsz, %pos
  %p_cur = getelementptr inbounds i8, ptr %buf, i64 %pos
  call void @av2_br_init(ptr %br, ptr %p_cur, i64 %rem)
  %hrc = call i32 @av2_spec_read_obu_hdr(ptr %br, ptr %ot_p, ptr %pl_p, ptr %tl_p)
  %hok = icmp eq i32 %hrc, 0
  br i1 %hok, label %obu_chk_len, label %finish_ok

obu_chk_len:
  %p_bpos = getelementptr inbounds i64, ptr %br, i64 2
  %bpos = load i64, ptr %p_bpos, align 8
  %hdr_b = lshr i64 %bpos, 3
  %pl = load i64, ptr %pl_p, align 8
  %tl = add i64 %hdr_b, %pl
  %tl_pos = icmp sgt i64 %tl, 0
  %end_pos = add i64 %pos, %tl
  %in_b = icmp sle i64 %end_pos, %fsz
  %len_ok = and i1 %tl_pos, %in_b
  br i1 %len_ok, label %obu_dispatch, label %finish_ok

obu_dispatch:
  %ot = load i32, ptr %ot_p, align 4
  %is_seq = icmp eq i32 %ot, 1
  br i1 %is_seq, label %on_seq, label %chk_frm

on_seq:
  %seq_pay = getelementptr inbounds i8, ptr %p_cur, i64 %hdr_b
  call void @av2_br_init(ptr %br, ptr %seq_pay, i64 %pl)
  %sr = call i32 @avm_v15_parse_seq_hdr_exact(ptr %br, ptr %seq_tmp)
  %sr_ok = icmp eq i32 %sr, 0
  %p_slay = getelementptr inbounds [64 x i32], ptr %seq_tmp, i64 0, i64 4
  %p_sbd  = getelementptr inbounds [64 x i32], ptr %seq_tmp, i64 0, i64 6
  %p_mw   = getelementptr inbounds [64 x i32], ptr %seq_tmp, i64 0, i64 7
  %slay   = load i32, ptr %p_slay, align 4
  %sbd    = load i32, ptr %p_sbd, align 4
  %mw_v   = load i32, ptr %p_mw, align 4
  %s_lay  = icmp eq i32 %slay, 0
  %s_bd   = icmp eq i32 %sbd, 8
  %s_mw0  = icmp sgt i32 %mw_v, 0
  %s_mw1  = icmp sle i32 %mw_v, 4096
  %s_ok0  = and i1 %sr_ok, %s_lay
  %s_ok1  = and i1 %s_bd, %s_mw0
  %s_ok2  = and i1 %s_ok0, %s_ok1
  %s_ok   = and i1 %s_ok2, %s_mw1
  br i1 %s_ok, label %on_seq_ok, label %cleanup_err

on_seq_ok:
  %no_pend = icmp slt i64 %tu_start, 0
  %ts_seq = select i1 %no_pend, i64 %pos, i64 %tu_start
  br label %obu_next

chk_frm:
  %is_k2  = icmp eq i32 %ot, 3
  %is_k3  = icmp eq i32 %ot, 4
  %is_k5  = icmp eq i32 %ot, 5
  %is_k6  = icmp eq i32 %ot, 6
  %is_reg = icmp eq i32 %ot, 7
  %is_k10 = icmp eq i32 %ot, 10
  %is_s11 = icmp eq i32 %ot, 11
  %is_s12 = icmp eq i32 %ot, 12
  %is_t13 = icmp eq i32 %ot, 13
  %is_t14 = icmp eq i32 %ot, 14
  %f0 = or i1 %is_k2, %is_k3
  %f0b = or i1 %is_k5, %is_k6
  %f1 = or i1 %f0, %f0b
  %f1b = or i1 %f1, %is_reg
  %f1c = or i1 %f1b, %is_k10
  %f2 = or i1 %f1c, %is_s11
  %f3 = or i1 %f2, %is_s12
  %f4 = or i1 %f3, %is_t13
  %is_frm = or i1 %f4, %is_t14
  br i1 %is_frm, label %on_frm, label %on_other

on_frm:
  %is_clkf = icmp eq i32 %ot, 4
  br i1 %is_clkf, label %flush_clkf, label %dec_frm_go
flush_clkf:
  %ohnb_ck = load i32, ptr %ohnb_p, align 4
  call void @cli_q_flush(ptr %oq, ptr %fo, i32 0, i32 0, i32 %ohnb_ck)
  br label %dec_frm_go
dec_frm_go:
  %no_p_f = icmp slt i64 %tu_start, 0
  %start_f = select i1 %no_p_f, i64 %pos, i64 %tu_start
  %tu_ptr = getelementptr inbounds i8, ptr %buf, i64 %start_f
  %tu_len = sub i64 %end_pos, %start_f
  %has_cw = icmp sgt i32 %cur_w, 0
  %yst_u = select i1 %has_cw, i32 %cur_w, i32 4096
  %uvst_u = lshr i32 %yst_u, 1
  %drc = call i32 @avm_v15_dec_frame(ptr %ictx, ptr %tu_ptr, i64 %tu_len, ptr %dy, ptr %du, ptr %dv, i32 %yst_u, i32 %uvst_u, ptr %w_p, ptr %h_p)
  %derr = icmp slt i32 %drc, 0
  br i1 %derr, label %dec_fail, label %chk_show

chk_show:
  %shown = icmp eq i32 %drc, 0
  br i1 %shown, label %pop_imp_pre, label %chk_imp_q

chk_imp_q:
  %is_imp_q = icmp eq i32 %drc, 1
  br i1 %is_imp_q, label %push_imp_q, label %obu_next_reset

push_imp_q:
  %fw_q = load i32, ptr %w_p, align 4
  %fh_q = load i32, ptr %h_p, align 4
  %oh_q = call i32 @avm_v15_dec_get_oh(ptr %ictx, ptr %ohnb_p)
  %ohpk_q = load i32, ptr %ohnb_p, align 4
  %ohnb_q = and i32 %ohpk_q, 255
  store i32 %ohnb_q, ptr %ohnb_p, align 4
  %shimp_q = and i32 %ohpk_q, 256
  %do_qp   = icmp ne i32 %shimp_q, 0
  br i1 %do_qp, label %do_q_push, label %obu_next_reset
do_q_push:
  call void @cli_q_push(ptr %oq, ptr %dy, ptr %du, ptr %dv, i32 %fw_q, i32 %fh_q, i32 %yst_u, i32 %uvst_u, i32 %oh_q)
  br label %obu_next_reset

pop_imp_pre:
  %oh_pre = call i32 @avm_v15_dec_get_oh(ptr %ictx, ptr %ohnb_p)
  %ohpk_pr = load i32, ptr %ohnb_p, align 4
  %ohnb_pr = and i32 %ohpk_pr, 255
  store i32 %ohnb_pr, ptr %ohnb_p, align 4
  call void @cli_q_flush(ptr %oq, ptr %fo, i32 1, i32 %oh_pre, i32 %ohnb_pr)
  br label %write_frm

write_frm:
  %fw = load i32, ptr %w_p, align 4
  %fh = load i32, ptr %h_p, align 4
  %cw0 = add i32 %fw, 1
  %cw  = ashr i32 %cw0, 1
  %ch0 = add i32 %fh, 1
  %ch  = ashr i32 %ch0, 1
  call void @write_plane(ptr %fo, ptr %dy, i32 %fw, i32 %fh, i32 %yst_u)
  call void @write_plane(ptr %fo, ptr %du, i32 %cw, i32 %ch, i32 %uvst_u)
  call void @write_plane(ptr %fo, ptr %dv, i32 %cw, i32 %ch, i32 %uvst_u)
  br label %obu_next_reset

obu_next_reset:
  br label %obu_next

on_other:
  br label %obu_next

obu_next:
  %pos_n = phi i64 [ %end_pos, %on_seq_ok ], [ %end_pos, %obu_next_reset ], [ %end_pos, %on_other ]
  %tu_start_n = phi i64 [ %ts_seq, %on_seq_ok ], [ -1, %obu_next_reset ], [ %tu_start, %on_other ]
  %cur_w_n = phi i32 [ %mw_v, %on_seq_ok ], [ %cur_w, %obu_next_reset ], [ %cur_w, %on_other ]
  br label %obu_loop

dec_fail:
  %_pd = call i32 (ptr, ...) @printf(ptr @.str_derr, i32 %drc, i64 %pos)
  br label %cleanup_err

finish_ok:
  %ohnb_eof = load i32, ptr %ohnb_p, align 4
  call void @cli_q_flush(ptr %oq, ptr %fo, i32 0, i32 0, i32 %ohnb_eof)
  br label %cleanup_ok

cleanup_ok:
  %_co = call i32 @fclose(ptr %fo)
  call void @avm_mt_pool_destroy(ptr %dpool)
  call void @free(ptr %tmp)
  call void @free(ptr %dpb)
  call void @free(ptr %drmv)
  call void @free(ptr %dmap)
  call void @free(ptr %dtraj)
  call void @free(ptr %dtmv)
  call void @free(ptr %mig)
  call void @free(ptr %core)
  call void @free(ptr %ictx)
  call void @free(ptr %buf)
  ret i32 0

cleanup_err:
  %_co2 = call i32 @fclose(ptr %fo)
  call void @avm_mt_pool_destroy(ptr %dpool)
  call void @free(ptr %tmp)
  call void @free(ptr %dpb)
  call void @free(ptr %drmv)
  call void @free(ptr %dmap)
  call void @free(ptr %dtraj)
  call void @free(ptr %dtmv)
  call void @free(ptr %mig)
  call void @free(ptr %core)
  call void @free(ptr %ictx)
  call void @free(ptr %buf)
  ret i32 1
}
