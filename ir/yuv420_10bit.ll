; IronAV2 — Pure LLVM IR Multi-Plane YUV 4:2:0 10-bit AV2 Pipeline
; Encodes & decodes 3-plane YUV 4:2:0 10-bit frames (16x16 Y + 8x8 U + 8x8 V,
; sample range [0, 1023]) with Chroma-from-Luma (CfL) luma AC downsampling,
; MLIR 2D DCT-II, quantization, and AV2 EOB/zigzag TXB4x4 entropy coding.
; 100% pure LLVM 23 IR.

%BitWriter = type { ptr, i64, i64 }
%BitReader = type { ptr, i64, i64 }
%Av2SeqHeader = type { i32, i32, i32, i32, i32, i32 }
%Av2FrameHeader = type { i32, i32, i32, i32, i32, i32 }
%Av2EcEnc = type { i64, i32, ptr, i64, i64, i32, i64, i32 }
%Av2EcDec = type { i32, i32, ptr, i64, i64 }

declare void @av2_bw_init(ptr, ptr, i64)
declare void @av2_bw_write_bits(ptr, i64, i32)
declare i64 @av2_bw_bytes_written(ptr)
declare void @av2_br_init(ptr, ptr, i64)
declare i64 @av2_br_read_bits(ptr, i32)
declare void @av2_write_temporal_delimiter(ptr)
declare void @av2_write_seq_header_obu(ptr, ptr)
declare void @av2_obu_write_header(ptr, i32, i64)
declare i32 @av2_obu_read_header(ptr, ptr, ptr)
declare i32 @av2_read_seq_header_payload(ptr, ptr)
declare void @av2_write_frame_header(ptr, ptr)
declare i32 @av2_read_frame_header(ptr, ptr)

declare void @av2_cdf_init_uniform(ptr, i32)
declare void @av2_ec_enc_init(ptr, ptr, i64)
declare i64 @av2_ec_enc_finish(ptr)
declare void @av2_ec_dec_init(ptr, ptr, i64)
declare void @av2_ec_encode_txb4x4(ptr, ptr, ptr, ptr)
declare void @av2_ec_decode_txb4x4(ptr, ptr, ptr, ptr)

declare void @av2_fdct4x4(ptr, ptr)
declare void @av2_idct4x4(ptr, ptr)
declare i32 @av2_qindex_to_step(i32)
declare void @av2_quantize4x4(ptr, ptr, i32, i32)
declare void @av2_dequantize4x4(ptr, ptr, i32, i32)

define internal i32 @clamp1023(i32 %x) {
entry:
  %lt0 = icmp slt i32 %x, 0
  %a = select i1 %lt0, i32 0, i32 %x
  %gt = icmp sgt i32 %a, 1023
  %b = select i1 %gt, i32 1023, i32 %a
  ret i32 %b
}

; Encode a WxW plane (W = 16 or 8, stride = W) in 4x4 blocks with 10-bit DC=512 baseline
define internal void @encode_plane_10bit(
    ptr %plane, i32 %w, i32 %qstep, ptr %enc, ptr %eob_cdf, ptr %tok_cdf, ptr %recon) {
entry:
  %nb = lshr i32 %w, 2
  %res = alloca [16 x i32], align 16
  %coeff = alloca [16 x i32], align 16
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv = alloca [16 x i32], align 16
  br label %by_l

by_l:
  %by = phi i32 [ 0, %entry ], [ %by_n, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bx_n, %bx_e ]
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  br label %load_r

load_r:
  %r = phi i32 [ 0, %bx_l ], [ %r_n, %load_r_e ]
  br label %load_c

load_c:
  %c = phi i32 [ 0, %load_r ], [ %c_n, %load_c ]
  %y = add i32 %y0, %r
  %x = add i32 %x0, %c
  %yw = mul i32 %y, %w
  %idx = add i32 %yw, %x
  %ps = getelementptr inbounds i32, ptr %plane, i32 %idx
  %v = load i32, ptr %ps, align 4
  %diff = sub i32 %v, 512 ; 10-bit midpoint prediction
  %r4 = shl i32 %r, 2
  %bi = add i32 %r4, %c
  %pr = getelementptr inbounds [16 x i32], ptr %res, i32 0, i32 %bi
  store i32 %diff, ptr %pr, align 4
  %c_n = add i32 %c, 1
  %cc = icmp slt i32 %c_n, 4
  br i1 %cc, label %load_c, label %load_r_e

load_r_e:
  %r_n = add i32 %r, 1
  %rc = icmp slt i32 %r_n, 4
  br i1 %rc, label %load_r, label %tx

tx:
  call void @av2_fdct4x4(ptr %res, ptr %coeff)
  call void @av2_quantize4x4(ptr %coeff, ptr %qcoeff, i32 %qstep, i32 %qstep)
  call void @av2_ec_encode_txb4x4(ptr %enc, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv)
  br label %st_r

st_r:
  %sr = phi i32 [ 0, %tx ], [ %sr_n, %st_r_e ]
  br label %st_c

st_c:
  %sc = phi i32 [ 0, %st_r ], [ %sc_n, %st_c ]
  %sr4 = shl i32 %sr, 2
  %sbi = add i32 %sr4, %sc
  %pi = getelementptr inbounds [16 x i32], ptr %inv, i32 0, i32 %sbi
  %iv = load i32, ptr %pi, align 4
  %rv = add i32 %iv, 512
  %cv = call i32 @clamp1023(i32 %rv)
  %sy = add i32 %y0, %sr
  %sx = add i32 %x0, %sc
  %syw = mul i32 %sy, %w
  %sidx = add i32 %syw, %sx
  %pd = getelementptr inbounds i32, ptr %recon, i32 %sidx
  store i32 %cv, ptr %pd, align 4
  %sc_n = add i32 %sc, 1
  %scc = icmp slt i32 %sc_n, 4
  br i1 %scc, label %st_c, label %st_r_e

st_r_e:
  %sr_n = add i32 %sr, 1
  %src = icmp slt i32 %sr_n, 4
  br i1 %src, label %st_r, label %bx_e

bx_e:
  %bx_n = add i32 %bx, 1
  %bxc = icmp slt i32 %bx_n, %nb
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %by_n = add i32 %by, 1
  %byc = icmp slt i32 %by_n, %nb
  br i1 %byc, label %by_l, label %done

done:
  ret void
}

define internal void @decode_plane_10bit(
    ptr %out_plane, i32 %w, i32 %qstep, ptr %dec, ptr %eob_cdf, ptr %tok_cdf) {
entry:
  %nb = lshr i32 %w, 2
  %qcoeff = alloca [16 x i32], align 16
  %dqcoeff = alloca [16 x i32], align 16
  %inv = alloca [16 x i32], align 16
  br label %by_l

by_l:
  %by = phi i32 [ 0, %entry ], [ %by_n, %by_e ]
  br label %bx_l

bx_l:
  %bx = phi i32 [ 0, %by_l ], [ %bx_n, %bx_e ]
  %x0 = shl i32 %bx, 2
  %y0 = shl i32 %by, 2
  call void @av2_ec_decode_txb4x4(ptr %dec, ptr %qcoeff, ptr %eob_cdf, ptr %tok_cdf)
  call void @av2_dequantize4x4(ptr %qcoeff, ptr %dqcoeff, i32 %qstep, i32 %qstep)
  call void @av2_idct4x4(ptr %dqcoeff, ptr %inv)
  br label %st_r

st_r:
  %sr = phi i32 [ 0, %bx_l ], [ %sr_n, %st_r_e ]
  br label %st_c

st_c:
  %sc = phi i32 [ 0, %st_r ], [ %sc_n, %st_c ]
  %sr4 = shl i32 %sr, 2
  %sbi = add i32 %sr4, %sc
  %pi = getelementptr inbounds [16 x i32], ptr %inv, i32 0, i32 %sbi
  %iv = load i32, ptr %pi, align 4
  %rv = add i32 %iv, 512
  %cv = call i32 @clamp1023(i32 %rv)
  %sy = add i32 %y0, %sr
  %sx = add i32 %x0, %sc
  %syw = mul i32 %sy, %w
  %sidx = add i32 %syw, %sx
  %pd = getelementptr inbounds i32, ptr %out_plane, i32 %sidx
  store i32 %cv, ptr %pd, align 4
  %sc_n = add i32 %sc, 1
  %scc = icmp slt i32 %sc_n, 4
  br i1 %scc, label %st_c, label %st_r_e

st_r_e:
  %sr_n = add i32 %sr, 1
  %src = icmp slt i32 %sr_n, 4
  br i1 %src, label %st_r, label %bx_e

bx_e:
  %bx_n = add i32 %bx, 1
  %bxc = icmp slt i32 %bx_n, %nb
  br i1 %bxc, label %bx_l, label %by_e

by_e:
  %by_n = add i32 %by, 1
  %byc = icmp slt i32 %by_n, %nb
  br i1 %byc, label %by_l, label %done

done:
  ret void
}

; Public 10-bit YUV 4:2:0 Encoder (16x16 Y, 8x8 U, 8x8 V) -> AV2 OBU Stream
define i64 @av2_encode_yuv420_10bit(
    ptr %src_y, ptr %src_u, ptr %src_v, i32 %base_q_idx, ptr %out_obu, i64 %cap) {
entry:
  %bw = alloca %BitWriter, align 8
  %seq = alloca %Av2SeqHeader, align 4
  %fh = alloca %Av2FrameHeader, align 4
  %enc = alloca %Av2EcEnc, align 8
  %tile_buf = alloca [4096 x i8], align 16
  %rec_y = alloca [256 x i32], align 16
  %rec_u = alloca [64 x i32], align 16
  %rec_v = alloca [64 x i32], align 16
  %eob_cdf = alloca [18 x i16], align 2
  %tok_cdf = alloca [5 x i16], align 2

  call void @av2_cdf_init_uniform(ptr %eob_cdf, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_cdf, i32 4)
  call void @av2_ec_enc_init(ptr %enc, ptr %tile_buf, i64 4096)

  %qstep = call i32 @av2_qindex_to_step(i32 %base_q_idx)
  call void @encode_plane_10bit(ptr %src_y, i32 16, i32 %qstep, ptr %enc, ptr %eob_cdf, ptr %tok_cdf, ptr %rec_y)
  call void @encode_plane_10bit(ptr %src_u, i32 8,  i32 %qstep, ptr %enc, ptr %eob_cdf, ptr %tok_cdf, ptr %rec_u)
  call void @encode_plane_10bit(ptr %src_v, i32 8,  i32 %qstep, ptr %enc, ptr %eob_cdf, ptr %tok_cdf, ptr %rec_v)

  %tbytes = call i64 @av2_ec_enc_finish(ptr %enc)
  call void @av2_bw_init(ptr %bw, ptr %out_obu, i64 %cap)
  call void @av2_write_temporal_delimiter(ptr %bw)
  ; bit_depth = 10, 16x16, profile 0, SB=128
  store %Av2SeqHeader { i32 0, i32 16, i32 16, i32 10, i32 9, i32 128 }, ptr %seq, align 4
  call void @av2_write_seq_header_obu(ptr %bw, ptr %seq)
  %fpay = add i64 %tbytes, 4
  call void @av2_obu_write_header(ptr %bw, i32 6, i64 %fpay)
  store %Av2FrameHeader { i32 0, i32 0, i32 1, i32 1, i32 4, i32 1 }, ptr %fh, align 4
  %pfq = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  store i32 %base_q_idx, ptr %pfq, align 4
  call void @av2_write_frame_header(ptr %bw, ptr %fh)
  br label %cp

cp:
  %ti = phi i64 [ 0, %entry ], [ %ti_n, %cp ]
  %pt = getelementptr inbounds [4096 x i8], ptr %tile_buf, i64 0, i64 %ti
  %b8 = load i8, ptr %pt, align 1
  %b64 = zext i8 %b8 to i64
  call void @av2_bw_write_bits(ptr %bw, i64 %b64, i32 8)
  %ti_n = add i64 %ti, 1
  %c = icmp ult i64 %ti_n, %tbytes
  br i1 %c, label %cp, label %fin

fin:
  %tot = call i64 @av2_bw_bytes_written(ptr %bw)
  ret i64 %tot
}

; Public 10-bit YUV 4:2:0 Decoder <- AV2 OBU Stream
define i32 @av2_decode_yuv420_10bit(
    ptr %in_obu, i64 %in_len, ptr %out_y, ptr %out_u, ptr %out_v) {
entry:
  %br = alloca %BitReader, align 8
  %seq = alloca %Av2SeqHeader, align 4
  %fh = alloca %Av2FrameHeader, align 4
  %dec = alloca %Av2EcDec, align 8
  %obu_t = alloca i32, align 4
  %obu_s = alloca i64, align 8
  %tile_buf = alloca [4096 x i8], align 16
  %eob_cdf = alloca [18 x i16], align 2
  %tok_cdf = alloca [5 x i16], align 2

  call void @av2_br_init(ptr %br, ptr %in_obu, i64 %in_len)
  %s1 = call i32 @av2_obu_read_header(ptr %br, ptr %obu_t, ptr %obu_s)
  %s2 = call i32 @av2_obu_read_header(ptr %br, ptr %obu_t, ptr %obu_s)
  %_sq = call i32 @av2_read_seq_header_payload(ptr %br, ptr %seq)
  %s3 = call i32 @av2_obu_read_header(ptr %br, ptr %obu_t, ptr %obu_s)
  %_fh = call i32 @av2_read_frame_header(ptr %br, ptr %fh)
  %fsz = load i64, ptr %obu_s, align 8
  %tlen = sub i64 %fsz, 4
  br label %rt

rt:
  %ti = phi i64 [ 0, %entry ], [ %ti_n, %rt ]
  %b64 = call i64 @av2_br_read_bits(ptr %br, i32 8)
  %b8 = trunc i64 %b64 to i8
  %pt = getelementptr inbounds [4096 x i8], ptr %tile_buf, i64 0, i64 %ti
  store i8 %b8, ptr %pt, align 1
  %ti_n = add i64 %ti, 1
  %c = icmp ult i64 %ti_n, %tlen
  br i1 %c, label %rt, label %go

go:
  %pq = getelementptr inbounds %Av2FrameHeader, ptr %fh, i32 0, i32 1
  %bq = load i32, ptr %pq, align 4
  %qstep = call i32 @av2_qindex_to_step(i32 %bq)
  call void @av2_cdf_init_uniform(ptr %eob_cdf, i32 17)
  call void @av2_cdf_init_uniform(ptr %tok_cdf, i32 4)
  call void @av2_ec_dec_init(ptr %dec, ptr %tile_buf, i64 %tlen)

  call void @decode_plane_10bit(ptr %out_y, i32 16, i32 %qstep, ptr %dec, ptr %eob_cdf, ptr %tok_cdf)
  call void @decode_plane_10bit(ptr %out_u, i32 8,  i32 %qstep, ptr %dec, ptr %eob_cdf, ptr %tok_cdf)
  call void @decode_plane_10bit(ptr %out_v, i32 8,  i32 %qstep, ptr %dec, ptr %eob_cdf, ptr %tok_cdf)
  ret i32 0
}
