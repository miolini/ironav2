; IronAV2 — Pure LLVM 23 IR ISOBMFF MP4 (av02 + av2C) Muxer & Demuxer
; Standards-compliant ISO/IEC 14496-12 + AOMedia AV2 ISO Media File Format Binding:
;   - Fast-start layout: [ftyp(isom,av02)][moov(mvhd,trak(tkhd,mdia(mdhd,hdlr,minf(vmhd,dinf,stbl(stsd(av02(av2C)),stts,stsc,stsz,stco)))))][mdat]
;   - Big-endian box reader/writer with zero C/libc dependencies (works in native + wasm32)
; 100% pure LLVM 23 IR.

; %Mp4Av2Info = { width(i32), height(i32), fps(i32), sample_count(i32), stsz_off(i64), stco_off(i64), is_co64(i32), valid(i32) }
%Mp4Av2Info = type { i32, i32, i32, i32, i64, i64, i32, i32 }

declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly, ptr noalias readonly, i64, i1 immarg)
declare void @llvm.memset.p0.i64(ptr nocapture writeonly, i8, i64, i1 immarg)

@.str.hdlr = private unnamed_addr constant [14 x i8] c"IronAV2 Video\00"

; Big-endian helpers
define internal void @mp4_w16(ptr %buf, i64 %off, i32 %v) alwaysinline {
entry:
  %b0 = lshr i32 %v, 8
  %t0 = trunc i32 %b0 to i8
  %t1 = trunc i32 %v to i8
  %p0 = getelementptr inbounds i8, ptr %buf, i64 %off
  %o1 = add i64 %off, 1
  %p1 = getelementptr inbounds i8, ptr %buf, i64 %o1
  store i8 %t0, ptr %p0, align 1
  store i8 %t1, ptr %p1, align 1
  ret void
}

define internal void @mp4_w32(ptr %buf, i64 %off, i32 %v) alwaysinline {
entry:
  %b0 = lshr i32 %v, 24
  %b1 = lshr i32 %v, 16
  %b2 = lshr i32 %v, 8
  %t0 = trunc i32 %b0 to i8
  %t1 = trunc i32 %b1 to i8
  %t2 = trunc i32 %b2 to i8
  %t3 = trunc i32 %v to i8
  %p0 = getelementptr inbounds i8, ptr %buf, i64 %off
  %o1 = add i64 %off, 1
  %o2 = add i64 %off, 2
  %o3 = add i64 %off, 3
  %p1 = getelementptr inbounds i8, ptr %buf, i64 %o1
  %p2 = getelementptr inbounds i8, ptr %buf, i64 %o2
  %p3 = getelementptr inbounds i8, ptr %buf, i64 %o3
  store i8 %t0, ptr %p0, align 1
  store i8 %t1, ptr %p1, align 1
  store i8 %t2, ptr %p2, align 1
  store i8 %t3, ptr %p3, align 1
  ret void
}

define internal i32 @mp4_r16(ptr %buf, i64 %off) alwaysinline {
entry:
  %p0 = getelementptr inbounds i8, ptr %buf, i64 %off
  %o1 = add i64 %off, 1
  %p1 = getelementptr inbounds i8, ptr %buf, i64 %o1
  %b0 = load i8, ptr %p0, align 1
  %b1 = load i8, ptr %p1, align 1
  %z0 = zext i8 %b0 to i32
  %z1 = zext i8 %b1 to i32
  %s0 = shl i32 %z0, 8
  %r = or i32 %s0, %z1
  ret i32 %r
}

define internal i32 @mp4_r32(ptr %buf, i64 %off) alwaysinline {
entry:
  %p0 = getelementptr inbounds i8, ptr %buf, i64 %off
  %o1 = add i64 %off, 1
  %o2 = add i64 %off, 2
  %o3 = add i64 %off, 3
  %p1 = getelementptr inbounds i8, ptr %buf, i64 %o1
  %p2 = getelementptr inbounds i8, ptr %buf, i64 %o2
  %p3 = getelementptr inbounds i8, ptr %buf, i64 %o3
  %b0 = load i8, ptr %p0, align 1
  %b1 = load i8, ptr %p1, align 1
  %b2 = load i8, ptr %p2, align 1
  %b3 = load i8, ptr %p3, align 1
  %z0 = zext i8 %b0 to i32
  %z1 = zext i8 %b1 to i32
  %z2 = zext i8 %b2 to i32
  %z3 = zext i8 %b3 to i32
  %s0 = shl i32 %z0, 24
  %s1 = shl i32 %z1, 16
  %s2 = shl i32 %z2, 8
  %r0 = or i32 %s0, %s1
  %r1 = or i32 %r0, %s2
  %r = or i32 %r1, %z3
  ret i32 %r
}

define internal i64 @mp4_r64(ptr %buf, i64 %off) alwaysinline {
entry:
  %hi = call i32 @mp4_r32(ptr %buf, i64 %off)
  %o4 = add i64 %off, 4
  %lo = call i32 @mp4_r32(ptr %buf, i64 %o4)
  %hi64 = zext i32 %hi to i64
  %lo64 = zext i32 %lo to i64
  %hs = shl i64 %hi64, 32
  %r = or i64 %hs, %lo64
  ret i64 %r
}

; ============================================================================
; ISOBMFF MP4 (av02 + av2C) Fast-Start Muxer
; Packs an array of AV2 OBU temporal-unit samples into a valid .mp4 buffer.
; Returns total .mp4 byte length (or 0 on capacity overflow).
; ============================================================================
define i64 @av2_mp4_mux(
    ptr %samples_ptr_arr, ptr %sample_sizes, i32 %sample_count,
    i32 %width, i32 %height, i32 %fps,
    ptr %seq_hdr_obu, i32 %seq_hdr_len,
    ptr %out_buf, i64 %out_cap) {
entry:
  %sc64 = zext i32 %sample_count to i64
  %sh64 = zext i32 %seq_hdr_len to i64

  ; Sum total mdat payload bytes
  %has_s = icmp sgt i32 %sample_count, 0
  br i1 %has_s, label %sum_l, label %fail
sum_l:
  %si = phi i32 [ 0, %entry ], [ %sin, %sum_l ]
  %mdat_pay = phi i64 [ 0, %entry ], [ %mdat_pay_n, %sum_l ]
  %psz = getelementptr inbounds i32, ptr %sample_sizes, i32 %si
  %sz32 = load i32, ptr %psz, align 4
  %sz64 = zext i32 %sz32 to i64
  %mdat_pay_n = add i64 %mdat_pay, %sz64
  %sin = add i32 %si, 1
  %sc = icmp slt i32 %sin, %sample_count
  br i1 %sc, label %sum_l, label %calc_sizes

calc_sizes:
  ; Box sizes (bottom-up exact ISOBMFF layout):
  ; ftyp = 32
  ; av2C = 8 + 4 + seq_hdr_len
  %av2c_sz = add i64 12, %sh64
  ; av02 = 86 + av2C
  %av02_sz = add i64 86, %av2c_sz
  ; stsd = 16 + av02
  %stsd_sz = add i64 16, %av02_sz
  ; stts = 24, stsc = 28, stco = 20
  ; stsz = 20 + 4 * sample_count
  %stsz_arr = shl i64 %sc64, 2
  %stsz_sz = add i64 20, %stsz_arr
  ; stbl = 8 + stsd + stts(24) + stsc(28) + stsz + stco(20)
  %stbl_0 = add i64 80, %stsd_sz
  %stbl_sz = add i64 %stbl_0, %stsz_sz
  ; vmhd = 20, dinf = 36 (8 + dref(16 + url(12)))
  ; minf = 8 + 20 + 36 + stbl = 64 + stbl
  %minf_sz = add i64 64, %stbl_sz
  ; mdhd = 32, hdlr = 32 + 14 = 46
  ; mdia = 8 + 32 + 46 + minf = 86 + minf
  %mdia_sz = add i64 86, %minf_sz
  ; tkhd = 92
  ; trak = 8 + 92 + mdia = 100 + mdia
  %trak_sz = add i64 100, %mdia_sz
  ; mvhd = 108
  ; moov = 8 + 108 + trak = 116 + trak
  %moov_sz = add i64 116, %trak_sz
  ; mdat_hdr_off = 32 (ftyp) + moov_sz
  %mdat_hdr_off = add i64 32, %moov_sz
  %mdat_data_off = add i64 %mdat_hdr_off, 8
  %mdat_sz = add i64 8, %mdat_pay_n
  %total_sz = add i64 %mdat_hdr_off, %mdat_sz

  %ok_cap = icmp ule i64 %total_sz, %out_cap
  br i1 %ok_cap, label %write_boxes, label %fail

fail:
  ret i64 0

write_boxes:
  ; Zero header region [0 .. mdat_data_off)
  call void @llvm.memset.p0.i64(ptr %out_buf, i8 0, i64 %mdat_data_off, i1 false)

  ; --- ftyp (32 bytes @ 0): isom / 512 / isom, iso2, av02, mp41 ---
  call void @mp4_w32(ptr %out_buf, i64 0,  i32 32)
  call void @mp4_w32(ptr %out_buf, i64 4,  i32 1718909296) ; 'ftyp'
  call void @mp4_w32(ptr %out_buf, i64 8,  i32 1769172845) ; 'isom'
  call void @mp4_w32(ptr %out_buf, i64 12, i32 512)
  call void @mp4_w32(ptr %out_buf, i64 16, i32 1769172845) ; 'isom'
  call void @mp4_w32(ptr %out_buf, i64 20, i32 1769172786) ; 'iso2'
  call void @mp4_w32(ptr %out_buf, i64 24, i32 1635135538) ; 'av02'
  call void @mp4_w32(ptr %out_buf, i64 28, i32 1836069937) ; 'mp41'

  ; --- moov (@ 32) ---
  %moov_32 = trunc i64 %moov_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 32, i32 %moov_32)
  call void @mp4_w32(ptr %out_buf, i64 36, i32 1836019574) ; 'moov'

  ; --- mvhd (108 bytes @ 40) ---
  %ts = mul i32 %fps, 1000
  %dur = mul i32 %sample_count, 1000
  call void @mp4_w32(ptr %out_buf, i64 40, i32 108)
  call void @mp4_w32(ptr %out_buf, i64 44, i32 1836476516) ; 'mvhd'
  call void @mp4_w32(ptr %out_buf, i64 60, i32 %ts)
  call void @mp4_w32(ptr %out_buf, i64 64, i32 %dur)
  call void @mp4_w32(ptr %out_buf, i64 68, i32 65536)      ; rate 1.0
  call void @mp4_w16(ptr %out_buf, i64 72, i32 256)        ; volume 1.0
  call void @mp4_w32(ptr %out_buf, i64 84, i32 65536)      ; unity matrix[0]
  call void @mp4_w32(ptr %out_buf, i64 100, i32 65536)     ; unity matrix[4]
  call void @mp4_w32(ptr %out_buf, i64 116, i32 1073741824); unity matrix[8]
  call void @mp4_w32(ptr %out_buf, i64 144, i32 2)         ; next_track_ID

  ; --- trak (@ 148) ---
  %trak_32 = trunc i64 %trak_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 148, i32 %trak_32)
  call void @mp4_w32(ptr %out_buf, i64 152, i32 1953653099) ; 'trak'

  ; --- tkhd (92 bytes @ 156) ---
  call void @mp4_w32(ptr %out_buf, i64 156, i32 92)
  call void @mp4_w32(ptr %out_buf, i64 160, i32 1953196132) ; 'tkhd'
  call void @mp4_w32(ptr %out_buf, i64 164, i32 3)          ; flags = enabled | in_movie
  call void @mp4_w32(ptr %out_buf, i64 176, i32 1)          ; track_ID = 1
  call void @mp4_w32(ptr %out_buf, i64 184, i32 %dur)
  call void @mp4_w32(ptr %out_buf, i64 204, i32 65536)      ; matrix[0]
  call void @mp4_w32(ptr %out_buf, i64 220, i32 65536)      ; matrix[4]
  call void @mp4_w32(ptr %out_buf, i64 236, i32 1073741824) ; matrix[8]
  %w16 = shl i32 %width, 16
  %h16 = shl i32 %height, 16
  call void @mp4_w32(ptr %out_buf, i64 240, i32 %w16)
  call void @mp4_w32(ptr %out_buf, i64 244, i32 %h16)

  ; --- mdia (@ 248) ---
  %mdia_32 = trunc i64 %mdia_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 248, i32 %mdia_32)
  call void @mp4_w32(ptr %out_buf, i64 252, i32 1835297121) ; 'mdia'

  ; --- mdhd (32 bytes @ 256) ---
  call void @mp4_w32(ptr %out_buf, i64 256, i32 32)
  call void @mp4_w32(ptr %out_buf, i64 260, i32 1835296868) ; 'mdhd'
  call void @mp4_w32(ptr %out_buf, i64 276, i32 %ts)
  call void @mp4_w32(ptr %out_buf, i64 280, i32 %dur)
  call void @mp4_w16(ptr %out_buf, i64 284, i32 21956)      ; 'und'

  ; --- hdlr (46 bytes @ 288) ---
  call void @mp4_w32(ptr %out_buf, i64 288, i32 46)
  call void @mp4_w32(ptr %out_buf, i64 292, i32 1751411826) ; 'hdlr'
  call void @mp4_w32(ptr %out_buf, i64 304, i32 1986618469) ; 'vide'
  %p_hstr = getelementptr inbounds i8, ptr %out_buf, i64 320
  call void @llvm.memcpy.p0.p0.i64(ptr %p_hstr, ptr @.str.hdlr, i64 14, i1 false)

  ; --- minf (@ 334) ---
  %minf_32 = trunc i64 %minf_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 334, i32 %minf_32)
  call void @mp4_w32(ptr %out_buf, i64 338, i32 1835626086) ; 'minf'

  ; --- vmhd (20 bytes @ 342) ---
  call void @mp4_w32(ptr %out_buf, i64 342, i32 20)
  call void @mp4_w32(ptr %out_buf, i64 346, i32 1986881636) ; 'vmhd'
  call void @mp4_w32(ptr %out_buf, i64 350, i32 1)          ; flags = 1

  ; --- dinf (36 bytes @ 362) -> dref (28 @ 370) -> url (12 @ 386) ---
  call void @mp4_w32(ptr %out_buf, i64 362, i32 36)
  call void @mp4_w32(ptr %out_buf, i64 366, i32 1684631142) ; 'dinf'
  call void @mp4_w32(ptr %out_buf, i64 370, i32 28)
  call void @mp4_w32(ptr %out_buf, i64 374, i32 1685218662) ; 'dref'
  call void @mp4_w32(ptr %out_buf, i64 382, i32 1)          ; entry_count = 1
  call void @mp4_w32(ptr %out_buf, i64 386, i32 12)
  call void @mp4_w32(ptr %out_buf, i64 390, i32 1970433056) ; 'url '
  call void @mp4_w32(ptr %out_buf, i64 394, i32 1)          ; self-contained

  ; --- stbl (@ 398) ---
  %stbl_32 = trunc i64 %stbl_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 398, i32 %stbl_32)
  call void @mp4_w32(ptr %out_buf, i64 402, i32 1937007212) ; 'stbl'

  ; --- stsd (@ 406) ---
  %stsd_32 = trunc i64 %stsd_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 406, i32 %stsd_32)
  call void @mp4_w32(ptr %out_buf, i64 410, i32 1937011556) ; 'stsd'
  call void @mp4_w32(ptr %out_buf, i64 418, i32 1)          ; entry_count = 1

  ; --- av02 VisualSampleEntry (@ 422, 86 bytes + av2C) ---
  %av02_32 = trunc i64 %av02_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 422, i32 %av02_32)
  call void @mp4_w32(ptr %out_buf, i64 426, i32 1635135538) ; 'av02'
  call void @mp4_w16(ptr %out_buf, i64 436, i32 1)          ; data_reference_index = 1
  call void @mp4_w16(ptr %out_buf, i64 454, i32 %width)
  call void @mp4_w16(ptr %out_buf, i64 456, i32 %height)
  call void @mp4_w32(ptr %out_buf, i64 458, i32 4718592)    ; horizresolution 72 dpi
  call void @mp4_w32(ptr %out_buf, i64 462, i32 4718592)    ; vertresolution 72 dpi
  call void @mp4_w16(ptr %out_buf, i64 470, i32 1)          ; frame_count = 1
  call void @mp4_w16(ptr %out_buf, i64 504, i32 24)         ; depth = 24
  call void @mp4_w16(ptr %out_buf, i64 506, i32 65535)      ; pre_defined = -1

  ; --- av2C AV2CodecConfigurationBox (@ 508, 12 + seq_hdr_len) ---
  %av2c_32 = trunc i64 %av2c_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 508, i32 %av2c_32)
  call void @mp4_w32(ptr %out_buf, i64 512, i32 1635136067) ; 'av2C'
  ; marker(1)=1 | version(7)=1 -> 0x81, seq_profile/level = 0x00, flags = 0x0C, 0x00
  call void @mp4_w32(ptr %out_buf, i64 516, i32 -2130703360); 0x81000C00
  %has_sh = icmp sgt i32 %seq_hdr_len, 0
  br i1 %has_sh, label %copy_sh, label %write_tables

copy_sh:
  %p_sh_dst = getelementptr inbounds i8, ptr %out_buf, i64 520
  call void @llvm.memcpy.p0.p0.i64(ptr %p_sh_dst, ptr %seq_hdr_obu, i64 %sh64, i1 false)
  br label %write_tables

write_tables:
  %o_stts = add i64 520, %sh64
  ; --- stts (24 bytes) ---
  call void @mp4_w32(ptr %out_buf, i64 %o_stts, i32 24)
  %o_stts_t = add i64 %o_stts, 4
  call void @mp4_w32(ptr %out_buf, i64 %o_stts_t, i32 1937011827) ; 'stts'
  %o_stts_c = add i64 %o_stts, 12
  call void @mp4_w32(ptr %out_buf, i64 %o_stts_c, i32 1)
  %o_stts_n = add i64 %o_stts, 16
  call void @mp4_w32(ptr %out_buf, i64 %o_stts_n, i32 %sample_count)
  %o_stts_d = add i64 %o_stts, 20
  call void @mp4_w32(ptr %out_buf, i64 %o_stts_d, i32 1000)

  ; --- stsc (28 bytes) ---
  %o_stsc = add i64 %o_stts, 24
  call void @mp4_w32(ptr %out_buf, i64 %o_stsc, i32 28)
  %o_stsc_t = add i64 %o_stsc, 4
  call void @mp4_w32(ptr %out_buf, i64 %o_stsc_t, i32 1937011555) ; 'stsc'
  %o_stsc_c = add i64 %o_stsc, 12
  call void @mp4_w32(ptr %out_buf, i64 %o_stsc_c, i32 1)
  %o_stsc_f = add i64 %o_stsc, 16
  call void @mp4_w32(ptr %out_buf, i64 %o_stsc_f, i32 1)
  %o_stsc_s = add i64 %o_stsc, 20
  call void @mp4_w32(ptr %out_buf, i64 %o_stsc_s, i32 %sample_count)
  %o_stsc_i = add i64 %o_stsc, 24
  call void @mp4_w32(ptr %out_buf, i64 %o_stsc_i, i32 1)

  ; --- stsz (20 + 4*sample_count bytes) ---
  %o_stsz = add i64 %o_stsc, 28
  %stsz_32 = trunc i64 %stsz_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 %o_stsz, i32 %stsz_32)
  %o_stsz_t = add i64 %o_stsz, 4
  call void @mp4_w32(ptr %out_buf, i64 %o_stsz_t, i32 1937011578) ; 'stsz'
  %o_stsz_n = add i64 %o_stsz, 16
  call void @mp4_w32(ptr %out_buf, i64 %o_stsz_n, i32 %sample_count)
  %o_stsz_arr = add i64 %o_stsz, 20
  br label %stsz_l

stsz_l:
  %wi = phi i32 [ 0, %write_tables ], [ %win, %stsz_l ]
  %pws = getelementptr inbounds i32, ptr %sample_sizes, i32 %wi
  %wsz = load i32, ptr %pws, align 4
  %wi64 = zext i32 %wi to i64
  %wi4 = shl i64 %wi64, 2
  %wo = add i64 %o_stsz_arr, %wi4
  call void @mp4_w32(ptr %out_buf, i64 %wo, i32 %wsz)
  %win = add i32 %wi, 1
  %wc = icmp slt i32 %win, %sample_count
  br i1 %wc, label %stsz_l, label %write_stco

write_stco:
  %o_stco = add i64 %o_stsz, %stsz_sz
  call void @mp4_w32(ptr %out_buf, i64 %o_stco, i32 20)
  %o_stco_t = add i64 %o_stco, 4
  call void @mp4_w32(ptr %out_buf, i64 %o_stco_t, i32 1937007471) ; 'stco'
  %o_stco_c = add i64 %o_stco, 12
  call void @mp4_w32(ptr %out_buf, i64 %o_stco_c, i32 1)
  %o_stco_v = add i64 %o_stco, 16
  %mdat_d32 = trunc i64 %mdat_data_off to i32
  call void @mp4_w32(ptr %out_buf, i64 %o_stco_v, i32 %mdat_d32)

  ; --- mdat (@ mdat_hdr_off) ---
  %mdat_sz32 = trunc i64 %mdat_sz to i32
  call void @mp4_w32(ptr %out_buf, i64 %mdat_hdr_off, i32 %mdat_sz32)
  %o_mdat_t = add i64 %mdat_hdr_off, 4
  call void @mp4_w32(ptr %out_buf, i64 %o_mdat_t, i32 1835295092) ; 'mdat'
  br label %copy_mdat

copy_mdat:
  %mi = phi i32 [ 0, %write_stco ], [ %min, %copy_mdat ]
  %moff = phi i64 [ %mdat_data_off, %write_stco ], [ %moff_n, %copy_mdat ]
  %pp_src = getelementptr inbounds ptr, ptr %samples_ptr_arr, i32 %mi
  %p_src = load ptr, ptr %pp_src, align 4
  %pm_sz = getelementptr inbounds i32, ptr %sample_sizes, i32 %mi
  %msz32 = load i32, ptr %pm_sz, align 4
  %msz64 = zext i32 %msz32 to i64
  %p_dst = getelementptr inbounds i8, ptr %out_buf, i64 %moff
  call void @llvm.memcpy.p0.p0.i64(ptr %p_dst, ptr %p_src, i64 %msz64, i1 false)
  %moff_n = add i64 %moff, %msz64
  %min = add i32 %mi, 1
  %mc = icmp slt i32 %min, %sample_count
  br i1 %mc, label %copy_mdat, label %done

done:
  ret i64 %total_sz
}

; ============================================================================
; ISOBMFF MP4 (av02) Recursive Box Scanner & Demuxer
; ============================================================================
define internal void @mp4_scan_boxes(ptr %buf, i64 %start, i64 %end, ptr %info) {
entry:
  br label %loop
loop:
  %pos = phi i64 [ %start, %entry ], [ %next, %cont ]
  %rem = sub i64 %end, %pos
  %has8 = icmp uge i64 %rem, 8
  br i1 %has8, label %read_hdr, label %done

read_hdr:
  %sz32 = call i32 @mp4_r32(ptr %buf, i64 %pos)
  %o_ty = add i64 %pos, 4
  %ty = call i32 @mp4_r32(ptr %buf, i64 %o_ty)
  %is_ext = icmp eq i32 %sz32, 1
  br i1 %is_ext, label %ext_sz, label %norm_sz

ext_sz:
  %o_ext = add i64 %pos, 8
  %sz64_e = call i64 @mp4_r64(ptr %buf, i64 %o_ext)
  br label %have_sz

norm_sz:
  %is_z = icmp eq i32 %sz32, 0
  %sz64_n = zext i32 %sz32 to i64
  %sz64_z = select i1 %is_z, i64 %rem, i64 %sz64_n
  br label %have_sz

have_sz:
  %bsz = phi i64 [ %sz64_e, %ext_sz ], [ %sz64_z, %norm_sz ]
  %hdr_len = phi i64 [ 16, %ext_sz ], [ 8, %norm_sz ]
  %ok_sz = icmp uge i64 %bsz, %hdr_len
  %next = add i64 %pos, %bsz
  %ok_end = icmp ule i64 %next, %end
  %ok = and i1 %ok_sz, %ok_end
  br i1 %ok, label %dispatch, label %done

dispatch:
  %pay = add i64 %pos, %hdr_len
  ; Container boxes: moov, trak, mdia, minf, stbl
  %is_moov = icmp eq i32 %ty, 1836019574
  %is_trak = icmp eq i32 %ty, 1953653099
  %is_mdia = icmp eq i32 %ty, 1835297121
  %is_minf = icmp eq i32 %ty, 1835626086
  %is_stbl = icmp eq i32 %ty, 1937007212
  %c1 = or i1 %is_moov, %is_trak
  %c2 = or i1 %is_mdia, %is_minf
  %c3 = or i1 %c1, %c2
  %is_cont = or i1 %c3, %is_stbl
  br i1 %is_cont, label %do_cont, label %chk_stsd

do_cont:
  call void @mp4_scan_boxes(ptr %buf, i64 %pay, i64 %next, ptr %info)
  br label %cont

chk_stsd:
  %is_stsd = icmp eq i32 %ty, 1937011556 ; 'stsd'
  br i1 %is_stsd, label %do_stsd, label %chk_mdhd

do_stsd:
  ; stsd: 4B ver/flags + 4B entry_count, then sample entry ('av02')
  %e_off = add i64 %pay, 8
  %e_ty_o = add i64 %e_off, 4
  %e_ty = call i32 @mp4_r32(ptr %buf, i64 %e_ty_o)
  %is_av02 = icmp eq i32 %e_ty, 1635135538 ; 'av02'
  br i1 %is_av02, label %parse_av02, label %cont

parse_av02:
  %w_o = add i64 %e_off, 32
  %h_o = add i64 %e_off, 34
  %w = call i32 @mp4_r16(ptr %buf, i64 %w_o)
  %h = call i32 @mp4_r16(ptr %buf, i64 %h_o)
  %pw = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 0
  %ph = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 1
  %pv = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 7
  store i32 %w, ptr %pw, align 4
  store i32 %h, ptr %ph, align 4
  store i32 1, ptr %pv, align 4
  br label %cont

chk_mdhd:
  %is_mdhd = icmp eq i32 %ty, 1835296868 ; 'mdhd'
  br i1 %is_mdhd, label %do_mdhd, label %chk_stsz

do_mdhd:
  %pver = getelementptr inbounds i8, ptr %buf, i64 %pay
  %ver8 = load i8, ptr %pver, align 1
  %is_v1 = icmp eq i8 %ver8, 1
  %ts_off = select i1 %is_v1, i64 20, i64 12
  %ts_o = add i64 %pay, %ts_off
  %ts = call i32 @mp4_r32(ptr %buf, i64 %ts_o)
  %fps_est = udiv i32 %ts, 1000
  %ok_fps = icmp sgt i32 %fps_est, 0
  %fps_v = select i1 %ok_fps, i32 %fps_est, i32 30
  %pfps = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 2
  store i32 %fps_v, ptr %pfps, align 4
  br label %cont

chk_stsz:
  %is_stsz = icmp eq i32 %ty, 1937011578 ; 'stsz'
  br i1 %is_stsz, label %do_stsz, label %chk_stco

do_stsz:
  %sc_o = add i64 %pay, 8
  %sc = call i32 @mp4_r32(ptr %buf, i64 %sc_o)
  %psc = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 3
  %poff = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 4
  store i32 %sc, ptr %psc, align 4
  store i64 %pay, ptr %poff, align 8
  br label %cont

chk_stco:
  %is_stco = icmp eq i32 %ty, 1937007471 ; 'stco'
  %is_co64 = icmp eq i32 %ty, 1668232756 ; 'co64'
  %is_co = or i1 %is_stco, %is_co64
  br i1 %is_co, label %do_stco, label %cont

do_stco:
  %pco = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 5
  %p64 = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 6
  %c64i = zext i1 %is_co64 to i32
  store i64 %pay, ptr %pco, align 8
  store i32 %c64i, ptr %p64, align 4
  br label %cont

cont:
  br label %loop
done:
  ret void
}

define i32 @av2_mp4_demux(ptr %mp4_buf, i64 %mp4_len, ptr %out_info) {
entry:
  call void @llvm.memset.p0.i64(ptr %out_info, i8 0, i64 40, i1 false)
  call void @mp4_scan_boxes(ptr %mp4_buf, i64 0, i64 %mp4_len, ptr %out_info)
  %pv = getelementptr inbounds %Mp4Av2Info, ptr %out_info, i32 0, i32 7
  %v = load i32, ptr %pv, align 4
  %ok = icmp ne i32 %v, 0
  %rc = select i1 %ok, i32 0, i32 -1
  ret i32 %rc
}

; Populate sample_offsets (i64[]) and sample_sizes (i32[]) from demuxed Mp4Av2Info
define i32 @av2_mp4_get_samples(ptr %mp4_buf, ptr %info, ptr %out_offsets, ptr %out_sizes, i32 %max_samples) {
entry:
  %psc = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 3
  %pstsz = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 4
  %pstco = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 5
  %p64 = getelementptr inbounds %Mp4Av2Info, ptr %info, i32 0, i32 6
  %sc = load i32, ptr %psc, align 4
  %stsz_off = load i64, ptr %pstsz, align 8
  %stco_off = load i64, ptr %pstco, align 8
  %is64 = load i32, ptr %p64, align 4

  %lt = icmp slt i32 %sc, %max_samples
  %n = select i1 %lt, i32 %sc, i32 %max_samples
  %ok = icmp sgt i32 %n, 0
  br i1 %ok, label %read_co, label %done0
done0:
  ret i32 0

read_co:
  %co_e0 = add i64 %stco_off, 8
  %use64 = icmp ne i32 %is64, 0
  br i1 %use64, label %r_co64, label %r_co32
r_co64:
  %base64 = call i64 @mp4_r64(ptr %mp4_buf, i64 %co_e0)
  br label %loop_init
r_co32:
  %base32 = call i32 @mp4_r32(ptr %mp4_buf, i64 %co_e0)
  %base32_64 = zext i32 %base32 to i64
  br label %loop_init

loop_init:
  %base = phi i64 [ %base64, %r_co64 ], [ %base32_64, %r_co32 ]
  %sz_arr = add i64 %stsz_off, 12
  br label %loop

loop:
  %i = phi i32 [ 0, %loop_init ], [ %in, %loop ]
  %cur = phi i64 [ %base, %loop_init ], [ %cur_n, %loop ]
  %i64 = zext i32 %i to i64
  %i4 = shl i64 %i64, 2
  %so = add i64 %sz_arr, %i4
  %ssz = call i32 @mp4_r32(ptr %mp4_buf, i64 %so)
  %po = getelementptr inbounds i64, ptr %out_offsets, i32 %i
  %ps = getelementptr inbounds i32, ptr %out_sizes, i32 %i
  store i64 %cur, ptr %po, align 8
  store i32 %ssz, ptr %ps, align 4
  %ssz64 = zext i32 %ssz to i64
  %cur_n = add i64 %cur, %ssz64
  %in = add i32 %i, 1
  %cont = icmp slt i32 %in, %n
  br i1 %cont, label %loop, label %done

done:
  ret i32 %n
}
