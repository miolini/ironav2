; IronAV2 — Pure LLVM 23 IR Apple Metal GPU Compute Runtime
; Dispatches MLIR-authored GPU kernels (mlir/targets/gpu_kernels.mlir -> @av2_gpu_me_16x16)
; directly on Apple Silicon Metal GPU via -framework Metal (MTLCreateSystemDefaultDevice
; + objc_msgSend, zero-copy Unified Memory MTLResourceStorageModeShared) — ZERO C/ObjC code!

%MTLSize = type { i64, i64, i64 }

declare ptr @MTLCreateSystemDefaultDevice()
declare ptr @objc_getClass(ptr)
declare ptr @sel_registerName(ptr)
declare ptr @objc_msgSend()
declare ptr @getenv(ptr)
declare i32 @pthread_mutex_lock(ptr)
declare i32 @pthread_mutex_unlock(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)

@.env.gpume = private unnamed_addr constant [15 x i8] c"IRONAV2_GPU_ME\00"
@.cls.nsstr = private unnamed_addr constant [9 x i8] c"NSString\00"
@.sel.utf8  = private unnamed_addr constant [22 x i8] c"stringWithUTF8String:\00"
@.sel.lib   = private unnamed_addr constant [36 x i8] c"newLibraryWithSource:options:error:\00"
@.sel.fn    = private unnamed_addr constant [21 x i8] c"newFunctionWithName:\00"
@.sel.pso   = private unnamed_addr constant [43 x i8] c"newComputePipelineStateWithFunction:error:\00"
@.sel.queue = private unnamed_addr constant [16 x i8] c"newCommandQueue\00"
@.sel.buf   = private unnamed_addr constant [29 x i8] c"newBufferWithLength:options:\00"
@.sel.cont  = private unnamed_addr constant [9 x i8] c"contents\00"
@.sel.rel   = private unnamed_addr constant [8 x i8] c"release\00"
@.sel.cbuf  = private unnamed_addr constant [14 x i8] c"commandBuffer\00"
@.sel.cenc  = private unnamed_addr constant [22 x i8] c"computeCommandEncoder\00"
@.sel.setp  = private unnamed_addr constant [25 x i8] c"setComputePipelineState:\00"
@.sel.setb  = private unnamed_addr constant [26 x i8] c"setBuffer:offset:atIndex:\00"
@.sel.disp  = private unnamed_addr constant [39 x i8] c"dispatchThreads:threadsPerThreadgroup:\00"
@.sel.ende  = private unnamed_addr constant [12 x i8] c"endEncoding\00"
@.sel.comm  = private unnamed_addr constant [7 x i8] c"commit\00"
@.sel.wait  = private unnamed_addr constant [19 x i8] c"waitUntilCompleted\00"
@.fn.me16   = private unnamed_addr constant [17 x i8] c"av2_gpu_me_16x16\00"
@.fn.cdef   = private unnamed_addr constant [16 x i8] c"av2_gpu_cdef_u8\00"

; Metal compute shaders lowered 1:1 from mlir/targets/gpu_kernels.mlir (@av2_gpu_me_16x16 + @av2_gpu_cdef_u8)
@.msl.me16 = private unnamed_addr constant [5649 x i8] c"#include <metal_stdlib>\0Ausing namespace metal;\0Akernel void av2_gpu_me_16x16(\0A  device const uchar* src [[buffer(0)]],\0A  device const uchar* ref [[buffer(1)]],\0A  device int* out_mv [[buffer(2)]],\0A  device const int* params [[buffer(3)]],\0A  uint gid [[thread_position_in_grid]],\0A  uint tid [[thread_index_in_threadgroup]])\0A{\0A  int w = params[0], h = params[1], bw = params[2], bh = params[3];\0A  int idx = int(gid >> 5);\0A  uint lane = gid & 31u;\0A  uint sg = tid >> 5;\0A  if (idx >= bw * bh) return;\0A  int x0 = (idx % bw) * 16, y0 = (idx / bw) * 16;\0A  int wm1 = w - 1, hm1 = h - 1;\0A  threadgroup uchar s_blk[8][64];\0A  { int p0 = int(lane), p1 = int(lane + 32u);\0A    s_blk[sg][p0] = src[min(y0 + (p0 >> 3) * 2, hm1) * w + min(x0 + (p0 & 7) * 2, wm1)];\0A    s_blk[sg][p1] = src[min(y0 + (p1 >> 3) * 2, hm1) * w + min(x0 + (p1 & 7) * 2, wm1)];\0A  }\0A  simdgroup_barrier(mem_flags::mem_threadgroup);\0A  uint bkey = 0xFFFFFFFFu;\0A  for (int c = int(lane); c < 77; c += 32) {\0A    int cy = c / 11, cx = c - cy * 11;\0A    int dy = cy * 8 - 24, dx = cx * 8 - 40;\0A    int y_lo = y0 + dy, x_lo = x0 + dx;\0A    uint sad = 0;\0A    if (y_lo >= 0 && y_lo + 14 <= hm1 && x_lo >= 0 && x_lo + 14 <= wm1) {\0A      device const uchar* rp = ref + y_lo * w + x_lo;\0A      int w2 = w * 2;\0A      for (int py = 0; py < 8; py++) {\0A        int o = py * 8;\0A        uchar4 d0 = absdiff(uchar4(s_blk[sg][o+0],s_blk[sg][o+1],s_blk[sg][o+2],s_blk[sg][o+3]), uchar4(rp[0],rp[2],rp[4],rp[6]));\0A        uchar4 d1 = absdiff(uchar4(s_blk[sg][o+4],s_blk[sg][o+5],s_blk[sg][o+6],s_blk[sg][o+7]), uchar4(rp[8],rp[10],rp[12],rp[14]));\0A        sad += uint(d0.x)+uint(d0.y)+uint(d0.z)+uint(d0.w)+uint(d1.x)+uint(d1.y)+uint(d1.z)+uint(d1.w);\0A        rp += w2;\0A      }\0A    } else {\0A      for (int py = 0; py < 8; py++) {\0A        int rr = clamp(min(y0 + py * 2, hm1) + dy, 0, hm1) * w;\0A        int o = py * 8;\0A        for (int px = 0; px < 8; px++) sad += uint(abs(int(s_blk[sg][o + px]) - int(ref[rr + clamp(min(x0 + px * 2, wm1) + dx, 0, wm1)])));\0A      }\0A    }\0A    uint k = (sad << 16) | uint(c);\0A    bkey = min(bkey, k);\0A  }\0A  bkey = simd_min(bkey);\0A  int bc = int(bkey & 0xFFFFu);\0A  int bdy4 = (bc / 11) * 8 - 24, bdx4 = (bc % 11) * 8 - 40;\0A  uint ckey = 0xFFFFFFFFu;\0A  if (lane < 9u) {\0A    int oy = int(lane / 3u) * 4 - 4, ox = int(lane % 3u) * 4 - 4;\0A    int dy = bdy4 + oy, dx = bdx4 + ox;\0A    uint sad = 0;\0A    for (int py = 0; py < 8; py++) {\0A      int rr = clamp(min(y0 + py * 2, hm1) + dy, 0, hm1) * w;\0A      int o = py * 8;\0A      for (int px = 0; px < 8; px++) sad += uint(abs(int(s_blk[sg][o + px]) - int(ref[rr + clamp(min(x0 + px * 2, wm1) + dx, 0, wm1)])));\0A    }\0A    ckey = (sad << 8) | lane;\0A  }\0A  ckey = simd_min(ckey);\0A  uint cl = ckey & 0xFFu;\0A  int bdy = bdy4 + int(cl / 3u) * 4 - 4, bdx = bdx4 + int(cl % 3u) * 4 - 4;\0A  uint mkey = 0xFFFFFFFFu;\0A  if (lane < 9u) {\0A    int oy = int(lane / 3u) * 2 - 2, ox = int(lane % 3u) * 2 - 2;\0A    int dy = bdy + oy, dx = bdx + ox;\0A    uint sad = 0;\0A    for (int py = 0; py < 8; py++) {\0A      int rr = clamp(min(y0 + py * 2, hm1) + dy, 0, hm1) * w;\0A      int o = py * 8;\0A      for (int px = 0; px < 8; px++) sad += uint(abs(int(s_blk[sg][o + px]) - int(ref[rr + clamp(min(x0 + px * 2, wm1) + dx, 0, wm1)])));\0A    }\0A    mkey = (sad << 8) | lane;\0A  }\0A  mkey = simd_min(mkey);\0A  uint ml = mkey & 0xFFu;\0A  int mdy = bdy + int(ml / 3u) * 2 - 2, mdx = bdx + int(ml % 3u) * 2 - 2;\0A  uint fkey = 0xFFFFFFFFu;\0A  if (lane < 9u) {\0A    int oy = int(lane / 3u) - 1, ox = int(lane % 3u) - 1;\0A    int dy = mdy + oy, dx = mdx + ox;\0A    uint sad = 0;\0A    for (int py = 0; py < 16; py++) {\0A      int sy = min(y0 + py, hm1);\0A      int ry = clamp(sy + dy, 0, hm1);\0A      int sr = sy * w, rr = ry * w;\0A      for (int px = 0; px < 16; px++) {\0A        int sx = min(x0 + px, wm1);\0A        int rx = clamp(sx + dx, 0, wm1);\0A        sad += uint(abs(int(src[sr + sx]) - int(ref[rr + rx])));\0A      }\0A    }\0A    fkey = (sad << 8) | lane;\0A  }\0A  fkey = simd_min(fkey);\0A  if (lane == 0u) {\0A    uint fl = fkey & 0xFFu;\0A    int fdy = mdy + int(fl / 3u) - 1, fdx = mdx + int(fl % 3u) - 1;\0A    out_mv[idx * 2]     = fdx * 4;\0A    out_mv[idx * 2 + 1] = fdy * 4;\0A  }\0A}\0Astatic inline int cdef_tap(int d, int s) {\0A  int ad = abs(d);\0A  int r = max(0, s - (ad >> 2));\0A  int m = min(ad, r);\0A  return d < 0 ? -m : m;\0A}\0Akernel void av2_gpu_cdef_u8(\0A  device const uchar* in [[buffer(0)]],\0A  device uchar* out [[buffer(1)]],\0A  device const int* params [[buffer(2)]],\0A  uint2 gid [[thread_position_in_grid]])\0A{\0A  int w = params[0], h = params[1], s = params[2];\0A  int x = int(gid.x), y = int(gid.y);\0A  if (x >= w || y >= h) return;\0A  int idx = y * w + x;\0A  if (x == 0 || y == 0 || x == w - 1 || y == h - 1) { out[idx] = in[idx]; return; }\0A  int vc = int(in[idx]);\0A  int dl = int(in[idx - 1]) - vc, dr = int(in[idx + 1]) - vc;\0A  int du = int(in[idx - w]) - vc, dd = int(in[idx + w]) - vc;\0A  int dul = int(in[idx - w - 1]) - vc, dur = int(in[idx - w + 1]) - vc;\0A  int ddl = int(in[idx + w - 1]) - vc, ddr = int(in[idx + w + 1]) - vc;\0A  int gh = abs(dl) + abs(dr), gv = abs(du) + abs(dd);\0A  int gd1 = abs(dul) + abs(ddr), gd2 = abs(dur) + abs(ddl);\0A  int sp = s + (s >> 1), tot;\0A  if (min(gh, gv) <= min(gd1, gd2)) {\0A    int p0 = (gh <= gv) ? dl : du, p1 = (gh <= gv) ? dr : dd;\0A    tot = ((cdef_tap(p0, sp) + cdef_tap(p1, sp)) << 2) + ((cdef_tap(dul, s) + cdef_tap(dur, s) + cdef_tap(ddl, s) + cdef_tap(ddr, s)) << 1);\0A  } else {\0A    int p0 = (gd1 <= gd2) ? dul : dur, p1 = (gd1 <= gd2) ? ddr : ddl;\0A    tot = ((cdef_tap(p0, sp) + cdef_tap(p1, sp)) << 2) + ((cdef_tap(dl, s) + cdef_tap(dr, s) + cdef_tap(du, s) + cdef_tap(dd, s)) << 1);\0A  }\0A  out[idx] = uchar(clamp(vc + ((tot + 8) >> 4), 0, 255));\0A}\0A\00"

; Persistent Metal runtime state (0 = uninit, 1 = ready, -1 = unavailable)
@g_mtl_mtx     = internal global { i64, [56 x i8] } { i64 850045863, [56 x i8] zeroinitializer }, align 8
@g_mtl_state   = internal global i32 0, align 4
@g_mtl_dispatches = internal global i64 0, align 8
@g_mtl_dev     = internal global ptr null, align 8
@g_mtl_queue   = internal global ptr null, align 8
@g_mtl_pso_me  = internal global ptr null, align 8
@g_mtl_pso_cd  = internal global ptr null, align 8

; Cached Objective-C selectors
@g_sel_buf     = internal global ptr null, align 8
@g_sel_cont    = internal global ptr null, align 8
@g_sel_rel     = internal global ptr null, align 8
@g_sel_cbuf    = internal global ptr null, align 8
@g_sel_cenc    = internal global ptr null, align 8
@g_sel_setp    = internal global ptr null, align 8
@g_sel_setb    = internal global ptr null, align 8
@g_sel_disp    = internal global ptr null, align 8
@g_sel_ende    = internal global ptr null, align 8
@g_sel_comm    = internal global ptr null, align 8
@g_sel_wait    = internal global ptr null, align 8

; Reusable zero-copy Unified Memory MTLBuffers
@g_buf_src     = internal global ptr null, align 8
@g_buf_ref0    = internal global ptr null, align 8
@g_buf_ref1    = internal global ptr null, align 8
@g_buf_mv0     = internal global ptr null, align 8
@g_buf_mv1     = internal global ptr null, align 8
@g_buf_params  = internal global ptr null, align 8
@g_ptr_src     = internal global ptr null, align 8
@g_ptr_ref0    = internal global ptr null, align 8
@g_ptr_ref1    = internal global ptr null, align 8
@g_ptr_mv0     = internal global ptr null, align 8
@g_ptr_mv1     = internal global ptr null, align 8
@g_ptr_params  = internal global ptr null, align 8
@g_cap_px      = internal global i64 0, align 8
@g_cap_mv      = internal global i64 0, align 8

; Active frame GPU ME map state (read-only across tile worker threads)
@g_me_valid    = internal global i32 0, align 4
@g_me_bw       = internal global i32 0, align 4
@g_me_bh       = internal global i32 0, align 4
@g_me_ref0     = internal global ptr null, align 8
@g_me_ref1     = internal global ptr null, align 8
@g_me_src0     = internal global ptr null, align 8
@g_me_src1     = internal global ptr null, align 8
@g_me_ref2     = internal global ptr null, align 8
@g_me_ref3     = internal global ptr null, align 8
@g_me_mv_off   = internal global i64 0, align 8

define internal i32 @metal_init_once() {
entry:
  %st = load i32, ptr @g_mtl_state, align 4
  %is_ready = icmp eq i32 %st, 1
  br i1 %is_ready, label %ok, label %chk_fail
chk_fail:
  %is_fail = icmp slt i32 %st, 0
  br i1 %is_fail, label %fail, label %do_init
do_init:
  ; Opt-in via IRONAV2_GPU_ME=1 (preserves default CPU NEON speed while keeping real Metal GPU ME selectable)
  %env = call ptr @getenv(ptr @.env.gpume)
  %has_env = icmp ne ptr %env, null
  br i1 %has_env, label %chk_env, label %mark_fail
chk_env:
  %ec0 = load i8, ptr %env, align 1
  %is_1 = icmp eq i8 %ec0, 49
  br i1 %is_1, label %try_dev, label %mark_fail
try_dev:
  %dev = call ptr @MTLCreateSystemDefaultDevice()
  %dev_null = icmp eq ptr %dev, null
  br i1 %dev_null, label %mark_fail, label %init_sel
init_sel:
  %cls_ns   = call ptr @objc_getClass(ptr @.cls.nsstr)
  %sel_utf8 = call ptr @sel_registerName(ptr @.sel.utf8)
  %sel_lib  = call ptr @sel_registerName(ptr @.sel.lib)
  %sel_fn   = call ptr @sel_registerName(ptr @.sel.fn)
  %sel_pso  = call ptr @sel_registerName(ptr @.sel.pso)
  %sel_q    = call ptr @sel_registerName(ptr @.sel.queue)
  %sel_buf  = call ptr @sel_registerName(ptr @.sel.buf)
  %sel_cont = call ptr @sel_registerName(ptr @.sel.cont)
  %sel_rel  = call ptr @sel_registerName(ptr @.sel.rel)
  %sel_cbuf = call ptr @sel_registerName(ptr @.sel.cbuf)
  %sel_cenc = call ptr @sel_registerName(ptr @.sel.cenc)
  %sel_setp = call ptr @sel_registerName(ptr @.sel.setp)
  %sel_setb = call ptr @sel_registerName(ptr @.sel.setb)
  %sel_disp = call ptr @sel_registerName(ptr @.sel.disp)
  %sel_ende = call ptr @sel_registerName(ptr @.sel.ende)
  %sel_comm = call ptr @sel_registerName(ptr @.sel.comm)
  %sel_wait = call ptr @sel_registerName(ptr @.sel.wait)

  store ptr %sel_buf,  ptr @g_sel_buf,  align 8
  store ptr %sel_cont, ptr @g_sel_cont, align 8
  store ptr %sel_rel,  ptr @g_sel_rel,  align 8
  store ptr %sel_cbuf, ptr @g_sel_cbuf, align 8
  store ptr %sel_cenc, ptr @g_sel_cenc, align 8
  store ptr %sel_setp, ptr @g_sel_setp, align 8
  store ptr %sel_setb, ptr @g_sel_setb, align 8
  store ptr %sel_disp, ptr @g_sel_disp, align 8
  store ptr %sel_ende, ptr @g_sel_ende, align 8
  store ptr %sel_comm, ptr @g_sel_comm, align 8
  store ptr %sel_wait, ptr @g_sel_wait, align 8

  %err_ptr = alloca ptr, align 8
  store ptr null, ptr %err_ptr, align 8
  %ns_src = call ptr (ptr, ptr, ptr) @objc_msgSend(ptr %cls_ns, ptr %sel_utf8, ptr @.msl.me16)
  %lib = call ptr (ptr, ptr, ptr, ptr, ptr) @objc_msgSend(ptr %dev, ptr %sel_lib, ptr %ns_src, ptr null, ptr %err_ptr)
  %lib_null = icmp eq ptr %lib, null
  br i1 %lib_null, label %mark_fail, label %init_pso
init_pso:
  %ns_fn = call ptr (ptr, ptr, ptr) @objc_msgSend(ptr %cls_ns, ptr %sel_utf8, ptr @.fn.me16)
  %fn = call ptr (ptr, ptr, ptr) @objc_msgSend(ptr %lib, ptr %sel_fn, ptr %ns_fn)
  %fn_null = icmp eq ptr %fn, null
  br i1 %fn_null, label %mark_fail, label %mk_pso
mk_pso:
  %pso = call ptr (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %dev, ptr %sel_pso, ptr %fn, ptr %err_ptr)
  %pso_null = icmp eq ptr %pso, null
  br i1 %pso_null, label %mark_fail, label %mk_pso_cd
mk_pso_cd:
  %ns_cd = call ptr (ptr, ptr, ptr) @objc_msgSend(ptr %cls_ns, ptr %sel_utf8, ptr @.fn.cdef)
  %fn_cd = call ptr (ptr, ptr, ptr) @objc_msgSend(ptr %lib, ptr %sel_fn, ptr %ns_cd)
  %pso_cd = call ptr (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %dev, ptr %sel_pso, ptr %fn_cd, ptr %err_ptr)
  %pcd_null = icmp eq ptr %pso_cd, null
  br i1 %pcd_null, label %mark_fail, label %mk_q
mk_q:
  %queue = call ptr (ptr, ptr) @objc_msgSend(ptr %dev, ptr %sel_q)
  %q_null = icmp eq ptr %queue, null
  br i1 %q_null, label %mark_fail, label %mk_params
mk_params:
  %b_par = call ptr (ptr, ptr, i64, i64) @objc_msgSend(ptr %dev, ptr %sel_buf, i64 64, i64 0)
  %p_par = call ptr (ptr, ptr) @objc_msgSend(ptr %b_par, ptr %sel_cont)
  store ptr %dev,    ptr @g_mtl_dev,    align 8
  store ptr %queue,  ptr @g_mtl_queue,  align 8
  store ptr %pso,    ptr @g_mtl_pso_me, align 8
  store ptr %pso_cd, ptr @g_mtl_pso_cd, align 8
  store ptr %b_par, ptr @g_buf_params, align 8
  store ptr %p_par, ptr @g_ptr_params, align 8
  store i32 1, ptr @g_mtl_state, align 4
  br label %ok
mark_fail:
  store i32 -1, ptr @g_mtl_state, align 4
  br label %fail
ok:
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @metal_ensure_buffers(i64 %px_bytes, i64 %mv_bytes) {
entry:
  %c_px = load i64, ptr @g_cap_px, align 8
  %c_mv = load i64, ptr @g_cap_mv, align 8
  %ok_px = icmp uge i64 %c_px, %px_bytes
  %ok_mv = icmp uge i64 %c_mv, %mv_bytes
  %both_ok = and i1 %ok_px, %ok_mv
  br i1 %both_ok, label %done, label %alloc
alloc:
  %dev      = load ptr, ptr @g_mtl_dev, align 8
  %sel_buf  = load ptr, ptr @g_sel_buf, align 8
  %sel_cont = load ptr, ptr @g_sel_cont, align 8
  %sel_rel  = load ptr, ptr @g_sel_rel, align 8

  ; Release old buffers if any
  %ob_src  = load ptr, ptr @g_buf_src, align 8
  %has_old = icmp ne ptr %ob_src, null
  br i1 %has_old, label %rel_old, label %mk_new
rel_old:
  %ob_r0 = load ptr, ptr @g_buf_ref0, align 8
  %ob_r1 = load ptr, ptr @g_buf_ref1, align 8
  %ob_m0 = load ptr, ptr @g_buf_mv0, align 8
  %ob_m1 = load ptr, ptr @g_buf_mv1, align 8
  call void (ptr, ptr) @objc_msgSend(ptr %ob_src, ptr %sel_rel)
  call void (ptr, ptr) @objc_msgSend(ptr %ob_r0,  ptr %sel_rel)
  call void (ptr, ptr) @objc_msgSend(ptr %ob_r1,  ptr %sel_rel)
  call void (ptr, ptr) @objc_msgSend(ptr %ob_m0,  ptr %sel_rel)
  call void (ptr, ptr) @objc_msgSend(ptr %ob_m1,  ptr %sel_rel)
  br label %mk_new
mk_new:
  %nb_src = call ptr (ptr, ptr, i64, i64) @objc_msgSend(ptr %dev, ptr %sel_buf, i64 %px_bytes, i64 0)
  %nb_r0  = call ptr (ptr, ptr, i64, i64) @objc_msgSend(ptr %dev, ptr %sel_buf, i64 %px_bytes, i64 0)
  %nb_r1  = call ptr (ptr, ptr, i64, i64) @objc_msgSend(ptr %dev, ptr %sel_buf, i64 %px_bytes, i64 0)
  %nb_m0  = call ptr (ptr, ptr, i64, i64) @objc_msgSend(ptr %dev, ptr %sel_buf, i64 %mv_bytes, i64 0)
  %nb_m1  = call ptr (ptr, ptr, i64, i64) @objc_msgSend(ptr %dev, ptr %sel_buf, i64 %mv_bytes, i64 0)
  %p_src  = call ptr (ptr, ptr) @objc_msgSend(ptr %nb_src, ptr %sel_cont)
  %p_r0   = call ptr (ptr, ptr) @objc_msgSend(ptr %nb_r0,  ptr %sel_cont)
  %p_r1   = call ptr (ptr, ptr) @objc_msgSend(ptr %nb_r1,  ptr %sel_cont)
  %p_m0   = call ptr (ptr, ptr) @objc_msgSend(ptr %nb_m0,  ptr %sel_cont)
  %p_m1   = call ptr (ptr, ptr) @objc_msgSend(ptr %nb_m1,  ptr %sel_cont)

  store ptr %nb_src, ptr @g_buf_src,  align 8
  store ptr %nb_r0,  ptr @g_buf_ref0, align 8
  store ptr %nb_r1,  ptr @g_buf_ref1, align 8
  store ptr %nb_m0,  ptr @g_buf_mv0,  align 8
  store ptr %nb_m1,  ptr @g_buf_mv1,  align 8
  store ptr %p_src,  ptr @g_ptr_src,  align 8
  store ptr %p_r0,   ptr @g_ptr_ref0, align 8
  store ptr %p_r1,   ptr @g_ptr_ref1, align 8
  store ptr %p_m0,   ptr @g_ptr_mv0,  align 8
  store ptr %p_m1,   ptr @g_ptr_mv1,  align 8
  store i64 %px_bytes, ptr @g_cap_px, align 8
  store i64 %mv_bytes, ptr @g_cap_mv, align 8
  br label %done
done:
  ret i32 1
}

define i64 @ironav2_metal_get_dispatches() {
entry:
  %d = load i64, ptr @g_mtl_dispatches, align 8
  ret i64 %d
}

define void @ironav2_metal_warmup() {
entry:
  %_lk = call i32 @pthread_mutex_lock(ptr @g_mtl_mtx)
  %_ok = call i32 @metal_init_once()
  %_ul = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  ret void
}

; Run whole-frame 16x16 Motion Estimation on Apple Metal GPU for ref0 (and ref1 if non-null)
define i32 @ironav2_metal_me_prepare(ptr %src, ptr %ref0, ptr %ref1, i32 %w, i32 %h) {
entry:
  ; Only offload frames >= 256x256 (avoids GPU dispatch overhead on tiny unit test frames)
  %small_w = icmp slt i32 %w, 256
  %small_h = icmp slt i32 %h, 256
  %is_small = or i1 %small_w, %small_h
  br i1 %is_small, label %ret0, label %do_lock
do_lock:
  %_lk = call i32 @pthread_mutex_lock(ptr @g_mtl_mtx)
  %cur_v = load i32, ptr @g_me_valid, align 4
  %is_pair = icmp eq i32 %cur_v, 2
  br i1 %is_pair, label %unlock_ret0, label %chk_init
chk_init:
  store i32 0, ptr @g_me_valid, align 4
  %ok = call i32 @metal_init_once()
  %ok_b = icmp ne i32 %ok, 0
  br i1 %ok_b, label %prep, label %unlock_ret0
prep:
  %w15 = add i32 %w, 15
  %bw = sdiv i32 %w15, 16
  %h15 = add i32 %h, 15
  %bh = sdiv i32 %h15, 16
  %nblks32 = mul i32 %bw, %bh
  %nblks64 = zext i32 %nblks32 to i64
  %mv_bytes = shl i64 %nblks64, 3
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %px_bytes = mul i64 %w64, %h64
  %_eb = call i32 @metal_ensure_buffers(i64 %px_bytes, i64 %mv_bytes)

  ; Copy src + ref0 (and ref1 if present) into Unified Memory MTLBuffers
  %p_src = load ptr, ptr @g_ptr_src, align 8
  %p_r0  = load ptr, ptr @g_ptr_ref0, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_src, ptr align 1 %src,  i64 %px_bytes, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_r0,  ptr align 1 %ref0, i64 %px_bytes, i1 false)

  %has_r1 = icmp ne ptr %ref1, null
  br i1 %has_r1, label %cp_r1, label %set_par
cp_r1:
  %p_r1 = load ptr, ptr @g_ptr_ref1, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_r1, ptr align 1 %ref1, i64 %px_bytes, i1 false)
  br label %set_par
set_par:
  %p_par = load ptr, ptr @g_ptr_params, align 8
  %pp1 = getelementptr inbounds i32, ptr %p_par, i64 1
  %pp2 = getelementptr inbounds i32, ptr %p_par, i64 2
  %pp3 = getelementptr inbounds i32, ptr %p_par, i64 3
  store i32 %w,  ptr %p_par, align 4
  store i32 %h,  ptr %pp1,   align 4
  store i32 %bw, ptr %pp2,   align 4
  store i32 %bh, ptr %pp3,   align 4

  ; Dispatch Metal compute command buffer
  %queue    = load ptr, ptr @g_mtl_queue,  align 8
  %pso      = load ptr, ptr @g_mtl_pso_me, align 8
  %b_src    = load ptr, ptr @g_buf_src,    align 8
  %b_r0     = load ptr, ptr @g_buf_ref0,   align 8
  %b_m0     = load ptr, ptr @g_buf_mv0,    align 8
  %b_par    = load ptr, ptr @g_buf_params, align 8
  %sel_cbuf = load ptr, ptr @g_sel_cbuf,   align 8
  %sel_cenc = load ptr, ptr @g_sel_cenc,   align 8
  %sel_setp = load ptr, ptr @g_sel_setp,   align 8
  %sel_setb = load ptr, ptr @g_sel_setb,   align 8
  %sel_disp = load ptr, ptr @g_sel_disp,   align 8
  %sel_ende = load ptr, ptr @g_sel_ende,   align 8
  %sel_comm = load ptr, ptr @g_sel_comm,   align 8
  %sel_wait = load ptr, ptr @g_sel_wait,   align 8

  %sz_grid = alloca %MTLSize, align 8
  %sz_tpg  = alloca %MTLSize, align 8
  %sg0 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 0
  %sg1 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 1
  %sg2 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 2
  %nblks_sg = shl i64 %nblks64, 5
  store i64 %nblks_sg, ptr %sg0, align 8
  store i64 1,         ptr %sg1, align 8
  store i64 1,         ptr %sg2, align 8
  store %MTLSize { i64 256, i64 1, i64 1 }, ptr %sz_tpg, align 8

  %cbuf = call ptr (ptr, ptr) @objc_msgSend(ptr %queue, ptr %sel_cbuf)
  %cenc = call ptr (ptr, ptr) @objc_msgSend(ptr %cbuf,  ptr %sel_cenc)
  call void (ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_setp, ptr %pso)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_src, i64 0, i64 0)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_r0,  i64 0, i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_m0,  i64 0, i64 2)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_par, i64 0, i64 3)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)

  br i1 %has_r1, label %disp_r1, label %finish_cb
disp_r1:
  %b_r1 = load ptr, ptr @g_buf_ref1, align 8
  %b_m1 = load ptr, ptr @g_buf_mv1,  align 8
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_r1, i64 0, i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_m1, i64 0, i64 2)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)
  br label %finish_cb
finish_cb:
  call void (ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_ende)
  call void (ptr, ptr) @objc_msgSend(ptr %cbuf, ptr %sel_comm)
  call void (ptr, ptr) @objc_msgSend(ptr %cbuf, ptr %sel_wait)

  %dc0 = load i64, ptr @g_mtl_dispatches, align 8
  %dc1 = add i64 %dc0, 1
  store i64 %dc1, ptr @g_mtl_dispatches, align 8

  store i32 %bw,   ptr @g_me_bw,    align 4
  store i32 %bh,   ptr @g_me_bh,    align 4
  store ptr %src,  ptr @g_me_src0,  align 8
  store ptr %ref0, ptr @g_me_ref0,  align 8
  store ptr %ref1, ptr @g_me_ref1,  align 8
  store i32 1,     ptr @g_me_valid, align 4
  %_ul1 = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  ret i32 1
unlock_ret0:
  %_ul0 = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  br label %ret0
ret0:
  ret i32 0
}

; O(1) lookup of GPU-computed 16x16 quarter-pel MV for (ref_ptr, x, y)
define i32 @ironav2_metal_me_lookup(ptr %ref_ptr, i32 %x, i32 %y, ptr %out_mvx, ptr %out_mvy) {
entry:
  %v = load i32, ptr @g_me_valid, align 4
  %is_v = icmp ne i32 %v, 0
  br i1 %is_v, label %chk_r0, label %miss
chk_r0:
  %r0 = load ptr, ptr @g_me_ref0, align 8
  %m0 = icmp eq ptr %ref_ptr, %r0
  br i1 %m0, label %hit0, label %chk_r1
hit0:
  %p0 = load ptr, ptr @g_ptr_mv0, align 8
  br label %do_load
chk_r1:
  %r1 = load ptr, ptr @g_me_ref1, align 8
  %r1_ok = icmp ne ptr %r1, null
  %m1 = icmp eq ptr %ref_ptr, %r1
  %both1 = and i1 %r1_ok, %m1
  br i1 %both1, label %hit1, label %miss
hit1:
  %p1 = load ptr, ptr @g_ptr_mv1, align 8
  br label %do_load
do_load:
  %mv_ptr = phi ptr [ %p0, %hit0 ], [ %p1, %hit1 ]
  %bw = load i32, ptr @g_me_bw, align 4
  %bh = load i32, ptr @g_me_bh, align 4
  %bx0 = ashr i32 %x, 4
  %by0 = ashr i32 %y, 4
  %bwm1 = sub i32 %bw, 1
  %bhm1 = sub i32 %bh, 1
  %bx1 = select i1 false, i32 0, i32 %bx0
  %bx_lo = icmp slt i32 %bx1, 0
  %bx2 = select i1 %bx_lo, i32 0, i32 %bx1
  %bx_hi = icmp sgt i32 %bx2, %bwm1
  %bx = select i1 %bx_hi, i32 %bwm1, i32 %bx2
  %by_lo = icmp slt i32 %by0, 0
  %by2 = select i1 %by_lo, i32 0, i32 %by0
  %by_hi = icmp sgt i32 %by2, %bhm1
  %by = select i1 %by_hi, i32 %bhm1, i32 %by2
  %row = mul i32 %by, %bw
  %bi = add i32 %row, %bx
  %bi2 = shl i32 %bi, 1
  %bi2_64 = sext i32 %bi2 to i64
  %bi2_p1 = add i64 %bi2_64, 1
  %px = getelementptr inbounds i32, ptr %mv_ptr, i64 %bi2_64
  %py = getelementptr inbounds i32, ptr %mv_ptr, i64 %bi2_p1
  %mvx = load i32, ptr %px, align 4
  %mvy = load i32, ptr %py, align 4
  store i32 %mvx, ptr %out_mvx, align 4
  store i32 %mvy, ptr %out_mvy, align 4
  ret i32 1
miss:
  ret i32 0
}

define void @ironav2_metal_me_clear() {
entry:
  store i32 0, ptr @g_me_valid, align 4
  ret void
}

; Batched 2-frame GPU ME prepare: dispatches (src0 vs r0a,r0b) + (src1 vs r1a,r1b) in ONE Metal command buffer!
define i32 @ironav2_metal_me_prepare_pair(
    ptr %src0, ptr %r0a, ptr %r0b,
    ptr %src1, ptr %r1a, ptr %r1b,
    i32 %w, i32 %h) {
entry:
  %small_w = icmp slt i32 %w, 256
  %small_h = icmp slt i32 %h, 256
  %is_small = or i1 %small_w, %small_h
  br i1 %is_small, label %ret0, label %do_lock
do_lock:
  %_lk = call i32 @pthread_mutex_lock(ptr @g_mtl_mtx)
  %ok = call i32 @metal_init_once()
  %ok_b = icmp ne i32 %ok, 0
  br i1 %ok_b, label %run, label %unlock_ret0
run:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %npix = mul i64 %w64, %h64
  %npix2 = shl i64 %npix, 1
  %w15 = add i32 %w, 15
  %h15 = add i32 %h, 15
  %bw = lshr i32 %w15, 4
  %bh = lshr i32 %h15, 4
  %nblks = mul i32 %bw, %bh
  %nblks64 = zext i32 %nblks to i64
  %mv_bytes = shl i64 %nblks64, 3 ; nblks * 2 * 4 bytes
  %mv_bytes2 = shl i64 %mv_bytes, 1
  %_eb = call i32 @metal_ensure_buffers(i64 %npix2, i64 %mv_bytes2)

  %p_s0  = load ptr, ptr @g_ptr_src,  align 8
  %p_r0a = load ptr, ptr @g_ptr_ref0, align 8
  %p_r0b = load ptr, ptr @g_ptr_ref1, align 8
  %p_s1  = getelementptr inbounds i8, ptr %p_s0,  i64 %npix
  %p_r1a = getelementptr inbounds i8, ptr %p_r0a, i64 %npix
  %p_r1b = getelementptr inbounds i8, ptr %p_r0b, i64 %npix
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_s0,  ptr align 1 %src0, i64 %npix, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_r0a, ptr align 1 %r0a,  i64 %npix, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_s1,  ptr align 1 %src1, i64 %npix, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_r1a, ptr align 1 %r1a,  i64 %npix, i1 false)
  %has_0b = icmp ne ptr %r0b, null
  br i1 %has_0b, label %cp_0b, label %chk_1b
cp_0b:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_r0b, ptr align 1 %r0b, i64 %npix, i1 false)
  br label %chk_1b
chk_1b:
  %has_1b = icmp ne ptr %r1b, null
  br i1 %has_1b, label %cp_1b, label %setup_par
cp_1b:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_r1b, ptr align 1 %r1b, i64 %npix, i1 false)
  br label %setup_par
setup_par:
  %p_par = load ptr, ptr @g_ptr_params, align 8
  %pp1 = getelementptr inbounds i32, ptr %p_par, i64 1
  %pp2 = getelementptr inbounds i32, ptr %p_par, i64 2
  %pp3 = getelementptr inbounds i32, ptr %p_par, i64 3
  store i32 %w,  ptr %p_par, align 4
  store i32 %h,  ptr %pp1,   align 4
  store i32 %bw, ptr %pp2,   align 4
  store i32 %bh, ptr %pp3,   align 4

  %queue    = load ptr, ptr @g_mtl_queue,  align 8
  %pso      = load ptr, ptr @g_mtl_pso_me, align 8
  %b_src    = load ptr, ptr @g_buf_src,    align 8
  %b_r0     = load ptr, ptr @g_buf_ref0,   align 8
  %b_r1     = load ptr, ptr @g_buf_ref1,   align 8
  %b_m0     = load ptr, ptr @g_buf_mv0,    align 8
  %b_m1     = load ptr, ptr @g_buf_mv1,    align 8
  %b_par    = load ptr, ptr @g_buf_params, align 8
  %sel_cbuf = load ptr, ptr @g_sel_cbuf,   align 8
  %sel_cenc = load ptr, ptr @g_sel_cenc,   align 8
  %sel_setp = load ptr, ptr @g_sel_setp,   align 8
  %sel_setb = load ptr, ptr @g_sel_setb,   align 8
  %sel_disp = load ptr, ptr @g_sel_disp,   align 8
  %sel_ende = load ptr, ptr @g_sel_ende,   align 8
  %sel_comm = load ptr, ptr @g_sel_comm,   align 8
  %sel_wait = load ptr, ptr @g_sel_wait,   align 8

  %sz_grid = alloca %MTLSize, align 8
  %sz_tpg  = alloca %MTLSize, align 8
  %sg0 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 0
  %sg1 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 1
  %sg2 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 2
  %nblks_sg = shl i64 %nblks64, 5
  store i64 %nblks_sg, ptr %sg0, align 8
  store i64 1,         ptr %sg1, align 8
  store i64 1,         ptr %sg2, align 8
  store %MTLSize { i64 256, i64 1, i64 1 }, ptr %sz_tpg, align 8

  %cbuf = call ptr (ptr, ptr) @objc_msgSend(ptr %queue, ptr %sel_cbuf)
  %cenc = call ptr (ptr, ptr) @objc_msgSend(ptr %cbuf,  ptr %sel_cenc)
  call void (ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_setp, ptr %pso)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_par, i64 0, i64 3)
  ; Dispatch 0: (src0, r0a) -> mv0[0]
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_src, i64 0, i64 0)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_r0,  i64 0, i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_m0,  i64 0, i64 2)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)
  br i1 %has_0b, label %d_0b, label %d_1a
d_0b:
  ; Dispatch 1: (src0, r0b) -> mv1[0]
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_r1,  i64 0, i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_m1,  i64 0, i64 2)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)
  br label %d_1a
d_1a:
  ; Dispatch 2: (src1, r1a) -> mv0[mv_bytes]
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_src, i64 %npix,     i64 0)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_r0,  i64 %npix,     i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_m0,  i64 %mv_bytes, i64 2)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)
  br i1 %has_1b, label %d_1b, label %fin_cb
d_1b:
  ; Dispatch 3: (src1, r1b) -> mv1[mv_bytes]
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_r1,  i64 %npix,     i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_m1,  i64 %mv_bytes, i64 2)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)
  br label %fin_cb
fin_cb:
  call void (ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_ende)
  call void (ptr, ptr) @objc_msgSend(ptr %cbuf, ptr %sel_comm)
  call void (ptr, ptr) @objc_msgSend(ptr %cbuf, ptr %sel_wait)

  %dc0 = load i64, ptr @g_mtl_dispatches, align 8
  %dc1 = add i64 %dc0, 1
  store i64 %dc1, ptr @g_mtl_dispatches, align 8

  store i32 %bw,        ptr @g_me_bw,     align 4
  store i32 %bh,        ptr @g_me_bh,     align 4
  store ptr %src0,      ptr @g_me_src0,   align 8
  store ptr %r0a,       ptr @g_me_ref0,   align 8
  store ptr %r0b,       ptr @g_me_ref1,   align 8
  store ptr %src1,      ptr @g_me_src1,   align 8
  store ptr %r1a,       ptr @g_me_ref2,   align 8
  store ptr %r1b,       ptr @g_me_ref3,   align 8
  store i64 %mv_bytes,  ptr @g_me_mv_off, align 8
  store i32 2,          ptr @g_me_valid,  align 4
  %_ul1 = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  ret i32 1
unlock_ret0:
  %_ul0 = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  br label %ret0
ret0:
  ret i32 0
}

; O(1) lookup keyed by (frame_src, ref_ptr) — supports both 1-frame (valid==1) and 2-frame pair (valid==2)!
define i32 @ironav2_metal_me_lookup_sr(ptr %src_ptr, ptr %ref_ptr, i32 %x, i32 %y, ptr %out_mvx, ptr %out_mvy) {
entry:
  %v = load i32, ptr @g_me_valid, align 4
  %is1 = icmp eq i32 %v, 1
  br i1 %is1, label %one_frame, label %chk2
one_frame:
  %s0_1 = load ptr, ptr @g_me_src0, align 8
  %ms0_1 = icmp eq ptr %src_ptr, %s0_1
  br i1 %ms0_1, label %one_frame_hit, label %miss
one_frame_hit:
  %r1 = call i32 @ironav2_metal_me_lookup(ptr %ref_ptr, i32 %x, i32 %y, ptr %out_mvx, ptr %out_mvy)
  ret i32 %r1
chk2:
  %is2 = icmp eq i32 %v, 2
  br i1 %is2, label %two_frame, label %miss
two_frame:
  %s0 = load ptr, ptr @g_me_src0, align 8
  %ms0 = icmp eq ptr %src_ptr, %s0
  br i1 %ms0, label %f0_chk, label %chk_s1
f0_chk:
  %r0a = load ptr, ptr @g_me_ref0, align 8
  %m0a = icmp eq ptr %ref_ptr, %r0a
  br i1 %m0a, label %hit_0a, label %f0_b
hit_0a:
  %p0a = load ptr, ptr @g_ptr_mv0, align 8
  br label %do_load
f0_b:
  %r0b = load ptr, ptr @g_me_ref1, align 8
  %ok0b = icmp ne ptr %r0b, null
  %m0b = icmp eq ptr %ref_ptr, %r0b
  %b0b = and i1 %ok0b, %m0b
  br i1 %b0b, label %hit_0b, label %miss
hit_0b:
  %p0b = load ptr, ptr @g_ptr_mv1, align 8
  br label %do_load
chk_s1:
  %s1 = load ptr, ptr @g_me_src1, align 8
  %ms1 = icmp eq ptr %src_ptr, %s1
  br i1 %ms1, label %f1_chk, label %miss
f1_chk:
  %mv_off = load i64, ptr @g_me_mv_off, align 8
  %r1a = load ptr, ptr @g_me_ref2, align 8
  %m1a = icmp eq ptr %ref_ptr, %r1a
  br i1 %m1a, label %hit_1a, label %f1_b
hit_1a:
  %p1a_0 = load ptr, ptr @g_ptr_mv0, align 8
  %p1a = getelementptr inbounds i8, ptr %p1a_0, i64 %mv_off
  br label %do_load
f1_b:
  %r1b = load ptr, ptr @g_me_ref3, align 8
  %ok1b = icmp ne ptr %r1b, null
  %m1b = icmp eq ptr %ref_ptr, %r1b
  %b1b = and i1 %ok1b, %m1b
  br i1 %b1b, label %hit_1b, label %miss
hit_1b:
  %p1b_0 = load ptr, ptr @g_ptr_mv1, align 8
  %p1b = getelementptr inbounds i8, ptr %p1b_0, i64 %mv_off
  br label %do_load
do_load:
  %mv_ptr = phi ptr [ %p0a, %hit_0a ], [ %p0b, %hit_0b ], [ %p1a, %hit_1a ], [ %p1b, %hit_1b ]
  %bw = load i32, ptr @g_me_bw, align 4
  %bh = load i32, ptr @g_me_bh, align 4
  %bx0 = ashr i32 %x, 4
  %by0 = ashr i32 %y, 4
  %bwm1 = sub i32 %bw, 1
  %bhm1 = sub i32 %bh, 1
  %bx_lo = icmp slt i32 %bx0, 0
  %bx2 = select i1 %bx_lo, i32 0, i32 %bx0
  %bx_hi = icmp sgt i32 %bx2, %bwm1
  %bx = select i1 %bx_hi, i32 %bwm1, i32 %bx2
  %by_lo = icmp slt i32 %by0, 0
  %by2 = select i1 %by_lo, i32 0, i32 %by0
  %by_hi = icmp sgt i32 %by2, %bhm1
  %by = select i1 %by_hi, i32 %bhm1, i32 %by2
  %row = mul i32 %by, %bw
  %bi = add i32 %row, %bx
  %bi2 = shl i32 %bi, 1
  %bi2_64 = sext i32 %bi2 to i64
  %bi2_p1 = add i64 %bi2_64, 1
  %px = getelementptr inbounds i32, ptr %mv_ptr, i64 %bi2_64
  %py = getelementptr inbounds i32, ptr %mv_ptr, i64 %bi2_p1
  %mvx = load i32, ptr %px, align 4
  %mvy = load i32, ptr %py, align 4
  store i32 %mvx, ptr %out_mvx, align 4
  store i32 %mvy, ptr %out_mvy, align 4
  ret i32 1
miss:
  ret i32 0
}

; Thread-safe bit-exact 8-tap CDEF on Apple Metal GPU (used by both ironav2enc and ironav2dec)
define i32 @ironav2_metal_cdef_plane(ptr %buf, i32 %w, i32 %h, i32 %s) {
entry:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %npix = mul i64 %w64, %h64
  %big = icmp uge i64 %npix, 65536
  br i1 %big, label %do_lock, label %ret0
do_lock:
  %_lk = call i32 @pthread_mutex_lock(ptr @g_mtl_mtx)
  %ok = call i32 @metal_init_once()
  %ok_b = icmp ne i32 %ok, 0
  br i1 %ok_b, label %run, label %unlock_0
run:
  %_eb = call i32 @metal_ensure_buffers(i64 %npix, i64 1024)
  %p_in  = load ptr, ptr @g_ptr_src,  align 8
  %p_out = load ptr, ptr @g_ptr_ref0, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_in, ptr align 1 %buf, i64 %npix, i1 false)

  %p_par = load ptr, ptr @g_ptr_params, align 8
  %pp1 = getelementptr inbounds i32, ptr %p_par, i64 1
  %pp2 = getelementptr inbounds i32, ptr %p_par, i64 2
  store i32 %w, ptr %p_par, align 4
  store i32 %h, ptr %pp1,   align 4
  store i32 %s, ptr %pp2,   align 4

  %queue    = load ptr, ptr @g_mtl_queue,  align 8
  %pso      = load ptr, ptr @g_mtl_pso_cd, align 8
  %b_in     = load ptr, ptr @g_buf_src,    align 8
  %b_out    = load ptr, ptr @g_buf_ref0,   align 8
  %b_par    = load ptr, ptr @g_buf_params, align 8
  %sel_cbuf = load ptr, ptr @g_sel_cbuf,   align 8
  %sel_cenc = load ptr, ptr @g_sel_cenc,   align 8
  %sel_setp = load ptr, ptr @g_sel_setp,   align 8
  %sel_setb = load ptr, ptr @g_sel_setb,   align 8
  %sel_disp = load ptr, ptr @g_sel_disp,   align 8
  %sel_ende = load ptr, ptr @g_sel_ende,   align 8
  %sel_comm = load ptr, ptr @g_sel_comm,   align 8
  %sel_wait = load ptr, ptr @g_sel_wait,   align 8

  %sz_grid = alloca %MTLSize, align 8
  %sz_tpg  = alloca %MTLSize, align 8
  %sg0 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 0
  %sg1 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 1
  %sg2 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 2
  store i64 %w64, ptr %sg0, align 8
  store i64 %h64, ptr %sg1, align 8
  store i64 1,    ptr %sg2, align 8
  store %MTLSize { i64 16, i64 16, i64 1 }, ptr %sz_tpg, align 8

  %cbuf = call ptr (ptr, ptr) @objc_msgSend(ptr %queue, ptr %sel_cbuf)
  %cenc = call ptr (ptr, ptr) @objc_msgSend(ptr %cbuf,  ptr %sel_cenc)
  call void (ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_setp, ptr %pso)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_in,  i64 0, i64 0)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_out, i64 0, i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_par, i64 0, i64 2)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)
  call void (ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_ende)
  call void (ptr, ptr) @objc_msgSend(ptr %cbuf, ptr %sel_comm)
  call void (ptr, ptr) @objc_msgSend(ptr %cbuf, ptr %sel_wait)

  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %buf, ptr align 1 %p_out, i64 %npix, i1 false)
  %_ul1 = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  ret i32 1
unlock_0:
  %_ul0 = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  br label %ret0
ret0:
  ret i32 0
}

; Batched 2-plane bit-exact 8-tap CDEF on Apple Metal GPU in a SINGLE command buffer (1 commit + 1 wait!)
define i32 @ironav2_metal_cdef_2planes(ptr %buf0, ptr %buf1, i32 %w, i32 %h, i32 %s0, i32 %s1) {
entry:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %npix = mul i64 %w64, %h64
  %big = icmp uge i64 %npix, 65536
  br i1 %big, label %do_lock, label %ret0
do_lock:
  %_lk = call i32 @pthread_mutex_lock(ptr @g_mtl_mtx)
  %ok = call i32 @metal_init_once()
  %ok_b = icmp ne i32 %ok, 0
  br i1 %ok_b, label %run, label %unlock_0
run:
  %npix2 = shl i64 %npix, 1
  %_eb = call i32 @metal_ensure_buffers(i64 %npix2, i64 1024)
  %p_in0  = load ptr, ptr @g_ptr_src,  align 8
  %p_out0 = load ptr, ptr @g_ptr_ref0, align 8
  %p_in1  = getelementptr inbounds i8, ptr %p_in0,  i64 %npix
  %p_out1 = getelementptr inbounds i8, ptr %p_out0, i64 %npix
  %do0 = icmp sgt i32 %s0, 0
  %do1 = icmp sgt i32 %s1, 0
  br i1 %do0, label %cp_in0, label %chk_in1
cp_in0:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_in0, ptr align 1 %buf0, i64 %npix, i1 false)
  br label %chk_in1
chk_in1:
  br i1 %do1, label %cp_in1, label %setup_par
cp_in1:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_in1, ptr align 1 %buf1, i64 %npix, i1 false)
  br label %setup_par
setup_par:
  %p_par = load ptr, ptr @g_ptr_params, align 8
  %pp1 = getelementptr inbounds i32, ptr %p_par, i64 1
  %pp2 = getelementptr inbounds i32, ptr %p_par, i64 2
  %pp4 = getelementptr inbounds i32, ptr %p_par, i64 4
  %pp5 = getelementptr inbounds i32, ptr %p_par, i64 5
  %pp6 = getelementptr inbounds i32, ptr %p_par, i64 6
  store i32 %w,  ptr %p_par, align 4
  store i32 %h,  ptr %pp1,   align 4
  store i32 %s0, ptr %pp2,   align 4
  store i32 %w,  ptr %pp4,   align 4
  store i32 %h,  ptr %pp5,   align 4
  store i32 %s1, ptr %pp6,   align 4

  %queue    = load ptr, ptr @g_mtl_queue,  align 8
  %pso      = load ptr, ptr @g_mtl_pso_cd, align 8
  %b_in     = load ptr, ptr @g_buf_src,    align 8
  %b_out    = load ptr, ptr @g_buf_ref0,   align 8
  %b_par    = load ptr, ptr @g_buf_params, align 8
  %sel_cbuf = load ptr, ptr @g_sel_cbuf,   align 8
  %sel_cenc = load ptr, ptr @g_sel_cenc,   align 8
  %sel_setp = load ptr, ptr @g_sel_setp,   align 8
  %sel_setb = load ptr, ptr @g_sel_setb,   align 8
  %sel_disp = load ptr, ptr @g_sel_disp,   align 8
  %sel_ende = load ptr, ptr @g_sel_ende,   align 8
  %sel_comm = load ptr, ptr @g_sel_comm,   align 8
  %sel_wait = load ptr, ptr @g_sel_wait,   align 8

  %sz_grid = alloca %MTLSize, align 8
  %sz_tpg  = alloca %MTLSize, align 8
  %sg0 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 0
  %sg1 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 1
  %sg2 = getelementptr inbounds %MTLSize, ptr %sz_grid, i32 0, i32 2
  store i64 %w64, ptr %sg0, align 8
  store i64 %h64, ptr %sg1, align 8
  store i64 1,    ptr %sg2, align 8
  store %MTLSize { i64 16, i64 16, i64 1 }, ptr %sz_tpg, align 8

  %cbuf = call ptr (ptr, ptr) @objc_msgSend(ptr %queue, ptr %sel_cbuf)
  %cenc = call ptr (ptr, ptr) @objc_msgSend(ptr %cbuf,  ptr %sel_cenc)
  call void (ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_setp, ptr %pso)
  br i1 %do0, label %disp0, label %chk_disp1
disp0:
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_in,  i64 0, i64 0)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_out, i64 0, i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_par, i64 0, i64 2)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)
  br label %chk_disp1
chk_disp1:
  br i1 %do1, label %disp1, label %finish_gpu
disp1:
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_in,  i64 %npix, i64 0)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_out, i64 %npix, i64 1)
  call void (ptr, ptr, ptr, i64, i64) @objc_msgSend(ptr %cenc, ptr %sel_setb, ptr %b_par, i64 16,    i64 2)
  call void (ptr, ptr, ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_disp, ptr %sz_grid, ptr %sz_tpg)
  br label %finish_gpu
finish_gpu:
  call void (ptr, ptr) @objc_msgSend(ptr %cenc, ptr %sel_ende)
  call void (ptr, ptr) @objc_msgSend(ptr %cbuf, ptr %sel_comm)
  call void (ptr, ptr) @objc_msgSend(ptr %cbuf, ptr %sel_wait)
  br i1 %do0, label %cp_out0, label %chk_out1
cp_out0:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %buf0, ptr align 1 %p_out0, i64 %npix, i1 false)
  br label %chk_out1
chk_out1:
  br i1 %do1, label %cp_out1, label %unlock_ok
cp_out1:
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %buf1, ptr align 1 %p_out1, i64 %npix, i1 false)
  br label %unlock_ok
unlock_ok:
  %_ul1 = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  ret i32 1
unlock_0:
  %_ul0 = call i32 @pthread_mutex_unlock(ptr @g_mtl_mtx)
  br label %ret0
ret0:
  ret i32 0
}
