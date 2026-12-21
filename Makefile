# IronAV2 — Pure 100% LLVM IR & MLIR Build System
# Zero high-level language codec sources. Only LLVM/MLIR toolchain invocations.

LLVM_BIN ?= /opt/homebrew/opt/llvm/bin
MLIR_OPT := $(LLVM_BIN)/mlir-opt
MLIR_TRANSLATE := $(LLVM_BIN)/mlir-translate
LLVM_AS := $(LLVM_BIN)/llvm-as
LLVM_LINK := $(LLVM_BIN)/llvm-link
OPT := $(LLVM_BIN)/opt
LLC := $(LLVM_BIN)/llc
CLANG := $(LLVM_BIN)/clang
WASM_LD := $(shell which wasm-ld 2>/dev/null || echo $(LLVM_BIN)/wasm-ld)
SPIRV_VAL := $(shell which spirv-val 2>/dev/null)

BUILD_DIR := build
OBJ_DIR := $(BUILD_DIR)/obj
IR_GEN_DIR := $(BUILD_DIR)/ir
BIN_DIR := $(BUILD_DIR)/bin

# MLIR -> LLVM IR lowering pipeline (bare-ptr ABI for zero-overhead LLVM IR interop)
MLIR_TO_LLVM_PASSES := \
	--convert-scf-to-cf \
	--convert-cf-to-llvm \
	--convert-arith-to-llvm \
	--convert-math-to-llvm \
	--convert-index-to-llvm \
	--finalize-memref-to-llvm \
	--convert-vector-to-llvm \
	--convert-func-to-llvm=use-bare-ptr-memref-call-conv=1 \
	--reconcile-unrealized-casts

# Source discovery (pure .ll and .mlir only)
HOST_ARCH := $(shell uname -m)
HOST_OS := $(shell uname -s)
ifeq ($(filter $(HOST_ARCH),arm64 aarch64),$(HOST_ARCH))
  MC_I8MM_EXCLUDE := ir/avm_v15_mc_i8mm_stub.ll
else
  MC_I8MM_EXCLUDE := ir/avm_v15_mc_i8mm.ll
endif
ifeq ($(HOST_OS),Darwin)
  METAL_EXCLUDE := ir/metal_gpu_stub.ll
  METAL_LDFLAGS := -framework Metal -framework Foundation -lobjc
else
  METAL_EXCLUDE := ir/metal_gpu_runtime.ll
  METAL_LDFLAGS :=
endif
LIB_IR_SRCS := $(filter-out ir/test_%.ll ir/bench_%.ll ir/wasm_%.ll ir/encode_%.ll ir/ivf_to_%.ll ir/gst_%.ll ir/ironav2_%.ll $(MC_I8MM_EXCLUDE) $(METAL_EXCLUDE), $(wildcard ir/*.ll))
TEST_IR_SRCS := $(wildcard ir/test_*.ll)
BENCH_IR_SRC := ir/bench_ironav2.ll
MLIR_KERNEL_SRCS := $(wildcard mlir/*.mlir)
MLIR_TARGET_SRCS := $(wildcard mlir/targets/*.mlir)

LIB_IR_OBJS := $(patsubst ir/%.ll, $(OBJ_DIR)/ir_%.o, $(LIB_IR_SRCS))
LIB_IR_BCS := $(patsubst ir/%.ll, $(IR_GEN_DIR)/ir_%.bc, $(LIB_IR_SRCS))
MLIR_KERNEL_LLS := $(patsubst mlir/%.mlir, $(IR_GEN_DIR)/mlir_%.ll, $(MLIR_KERNEL_SRCS))
MLIR_KERNEL_BCS := $(patsubst mlir/%.mlir, $(IR_GEN_DIR)/mlir_%.bc, $(MLIR_KERNEL_SRCS))
MLIR_KERNEL_OBJS := $(patsubst mlir/%.mlir, $(OBJ_DIR)/mlir_%.o, $(MLIR_KERNEL_SRCS))

.PHONY: all verify test bench bench-gpu wasm gst encoder decoder mp4mux targets clean dirs

all: verify test

dirs:
	@mkdir -p $(OBJ_DIR) $(IR_GEN_DIR) $(BIN_DIR) $(BUILD_DIR)/targets

# Lower MLIR kernel -> LLVM dialect -> LLVM IR (.ll)
$(IR_GEN_DIR)/mlir_%.ll: mlir/%.mlir | dirs
	@echo "[MLIR->LLVM] $<"
	@$(MLIR_OPT) $< $(MLIR_TO_LLVM_PASSES) | $(MLIR_TRANSLATE) --mlir-to-llvmir -o $@

# Compile lowered MLIR LLVM IR -> native host object (.o) with -O3 -mcpu=native
$(IR_GEN_DIR)/mlir_%.bc: $(IR_GEN_DIR)/mlir_%.ll | dirs
	@$(OPT) -mcpu=native -passes='default<O3>' $< -o $@

$(OBJ_DIR)/mlir_%.o: $(IR_GEN_DIR)/mlir_%.bc | dirs
	@echo "[OPT+LLC] $< -> $@"
	@$(LLC) -O3 -mcpu=native -relocation-model=pic -filetype=obj $< -o $@

# Compile hand-written pure LLVM IR -> native host object (.o)
$(IR_GEN_DIR)/ir_%.bc: ir/%.ll | dirs
	@$(LLVM_AS) $< -o $@

$(OBJ_DIR)/ir_%.o: $(IR_GEN_DIR)/ir_%.bc | dirs
	@echo "[LLVM-AS+LLC] $< -> $@"
	@$(OPT) -mcpu=native -passes='verify,default<O3>' $< -o $(IR_GEN_DIR)/ir_$*.opt.bc
	@$(LLC) -O3 -mcpu=native -relocation-model=pic -filetype=obj $(IR_GEN_DIR)/ir_$*.opt.bc -o $@

# Whole-library LLVM IR + MLIR LTO object (-O3 -mcpu=native: cross-module inlining across IR and MLIR)
$(OBJ_DIR)/libironav2_ir.lto.o: $(LIB_IR_BCS) $(MLIR_KERNEL_BCS) | dirs
	@echo "[LTO] Linking $(words $(LIB_IR_BCS)) LLVM IR + $(words $(MLIR_KERNEL_BCS)) MLIR modules -> $@"
	@$(LLVM_LINK) $(LIB_IR_BCS) $(MLIR_KERNEL_BCS) -o $(IR_GEN_DIR)/libironav2_ir.bc
	@$(OPT) -mcpu=native -passes='default<O3>' $(IR_GEN_DIR)/libironav2_ir.bc -o $(IR_GEN_DIR)/libironav2_ir.opt.bc
	@$(LLC) -O3 -mcpu=native -relocation-model=pic -filetype=obj $(IR_GEN_DIR)/libironav2_ir.opt.bc -o $@

# Verify all .ll and .mlir modules parse and pass IR verification
verify: dirs
	@echo "=== Verifying Pure LLVM IR (.ll) modules ==="
	@bash -c 'set -o pipefail; for f in $(wildcard ir/*.ll); do \
		echo "  [verify-ll] $$f"; \
		$(LLVM_AS) $$f -o - | $(OPT) -passes=verify -disable-output || exit 1; \
	done'
	@echo "=== Verifying Pure MLIR (.mlir) kernel modules ==="
	@for f in $(MLIR_KERNEL_SRCS); do \
		echo "  [verify-mlir] $$f"; \
		$(MLIR_OPT) $$f $(MLIR_TO_LLVM_PASSES) | $(MLIR_TRANSLATE) --mlir-to-llvmir | $(OPT) -passes=verify -disable-output || exit 1; \
	done
	@echo "=== Verifying Target MLIR (.mlir) modules ==="
	@for f in $(MLIR_TARGET_SRCS); do \
		echo "  [verify-target-mlir] $$f"; \
		$(MLIR_OPT) $$f -o /dev/null || exit 1; \
	done
	@echo "=== All IR/MLIR verification checks passed ==="

# Build and run every pure LLVM IR test binary (ir/test_*.ll)
test: dirs $(LIB_IR_OBJS) $(MLIR_KERNEL_OBJS) $(OBJ_DIR)/gst_ironav2.o
	@echo "=== Running Pure LLVM IR + MLIR Native Tests ==="
	@for tf in $(TEST_IR_SRCS); do \
		name=$$(basename $$tf .ll); \
		echo "  [build-test] $$name"; \
		$(LLVM_AS) $$tf -o $(IR_GEN_DIR)/$$name.bc || exit 1; \
		$(LLC) -O3 -mcpu=native -filetype=obj $(IR_GEN_DIR)/$$name.bc -o $(OBJ_DIR)/$$name.o || exit 1; \
		extra=""; \
		if [ "$$name" = "test_gst_ironav2" ]; then extra="$(OBJ_DIR)/gst_ironav2.o"; fi; \
		$(CLANG) $(OBJ_DIR)/$$name.o $$extra $(LIB_IR_OBJS) $(MLIR_KERNEL_OBJS) $(METAL_LDFLAGS) -o $(BIN_DIR)/$$name || exit 1; \
		echo "  [run-test] $$name"; \
		$(BIN_DIR)/$$name || exit 1; \
	done
	@echo "=== All native tests passed ==="

# Build and run pure LLVM IR + MLIR benchmark suite (with LLVM IR LTO -O2 -mcpu=native)
bench: dirs $(OBJ_DIR)/libironav2_ir.lto.o
	@$(LLVM_AS) $(BENCH_IR_SRC) -o $(IR_GEN_DIR)/bench_ironav2.bc
	@$(OPT) -passes='verify,default<O2>' $(IR_GEN_DIR)/bench_ironav2.bc -o $(IR_GEN_DIR)/bench_ironav2.opt.bc
	@$(LLC) -O2 -mcpu=native -filetype=obj $(IR_GEN_DIR)/bench_ironav2.opt.bc -o $(OBJ_DIR)/bench_ironav2.o
	@$(CLANG) $(OBJ_DIR)/bench_ironav2.o $(OBJ_DIR)/libironav2_ir.lto.o $(METAL_LDFLAGS) -o $(BIN_DIR)/bench_ironav2
	@bash scripts/benchmark.sh

# Build and run pure LLVM IR CPU + Apple Metal GPU benchmark (with LLVM IR LTO -O2 -mcpu=native)
bench-gpu: dirs $(OBJ_DIR)/libironav2_ir.lto.o
	@$(LLVM_AS) ir/bench_metal_gpu.ll -o $(IR_GEN_DIR)/bench_metal_gpu.bc
	@$(OPT) -passes='verify,default<O2>' $(IR_GEN_DIR)/bench_metal_gpu.bc -o $(IR_GEN_DIR)/bench_metal_gpu.opt.bc
	@$(LLC) -O2 -mcpu=native -filetype=obj $(IR_GEN_DIR)/bench_metal_gpu.opt.bc -o $(OBJ_DIR)/bench_metal_gpu.o
	@$(CLANG) $(OBJ_DIR)/bench_metal_gpu.o $(OBJ_DIR)/libironav2_ir.lto.o -framework Metal -framework Foundation -lobjc -o $(BIN_DIR)/bench_metal_gpu
	@$(BIN_DIR)/bench_metal_gpu

# Build pure LLVM IR multi-frame YUV 4:2:0 -> AVM v15.0.0 AV2 OBU encoder CLI
encoder: dirs $(OBJ_DIR)/libironav2_ir.lto.o
	@$(LLVM_AS) ir/bench_avm_v15_codec.ll -o $(IR_GEN_DIR)/bench_avm_v15_codec.bc
	@$(OPT) -passes='verify,default<O3>' $(IR_GEN_DIR)/bench_avm_v15_codec.bc -o $(IR_GEN_DIR)/bench_avm_v15_codec.opt.bc
	@$(LLC) -O3 -mcpu=native -filetype=obj $(IR_GEN_DIR)/bench_avm_v15_codec.opt.bc -o $(OBJ_DIR)/bench_avm_v15_codec.o
	@$(CLANG) $(OBJ_DIR)/bench_avm_v15_codec.o $(OBJ_DIR)/libironav2_ir.lto.o $(METAL_LDFLAGS) -lpthread -lm -o $(BIN_DIR)/ironav2_enc

# Build pure LLVM IR standalone AV2 (AVM v15.0.0) decoder CLI
decoder: dirs $(OBJ_DIR)/libironav2_ir.lto.o
	@$(LLVM_AS) ir/ironav2_dec_cli.ll -o $(IR_GEN_DIR)/ironav2_dec_cli.bc
	@$(OPT) -passes='verify,default<O3>' $(IR_GEN_DIR)/ironav2_dec_cli.bc -o $(IR_GEN_DIR)/ironav2_dec_cli.opt.bc
	@$(LLC) -O3 -mcpu=native -filetype=obj $(IR_GEN_DIR)/ironav2_dec_cli.opt.bc -o $(OBJ_DIR)/ironav2_dec_cli.o
	@$(CLANG) $(OBJ_DIR)/ironav2_dec_cli.o $(OBJ_DIR)/libironav2_ir.lto.o $(METAL_LDFLAGS) -lpthread -lm -o $(BIN_DIR)/ironav2_dec

# Build pure LLVM IR IVF (AVM/AV2) -> ISOBMFF MP4 (av02 + av2C) muxer CLI
mp4mux: dirs $(OBJ_DIR)/ir_mp4_av2.o
	@$(LLVM_AS) ir/ivf_to_mp4_av2.ll -o $(IR_GEN_DIR)/ivf_to_mp4_av2.bc
	@$(OPT) -passes='verify,default<O2>' $(IR_GEN_DIR)/ivf_to_mp4_av2.bc -o $(IR_GEN_DIR)/ivf_to_mp4_av2.opt.bc
	@$(LLC) -O2 -mcpu=native -filetype=obj $(IR_GEN_DIR)/ivf_to_mp4_av2.opt.bc -o $(OBJ_DIR)/ivf_to_mp4_av2.o
	@$(CLANG) $(OBJ_DIR)/ivf_to_mp4_av2.o $(OBJ_DIR)/ir_mp4_av2.o -o $(BIN_DIR)/ivf_to_mp4_av2

# Cross-compile and verify all 7 target backends
targets: dirs $(MLIR_KERNEL_LLS)
	@LLVM_BIN=$(LLVM_BIN) bash scripts/build_targets.sh

# Build standalone WebAssembly (wasm32 + simd128) WebCodecs decoder from 100% pure LLVM IR + MLIR
WASM_IR_SRCS := ir/bitstream.ll ir/obu.ll ir/av2_spec_obu.ll ir/mp4_av2.ll ir/avm_v15_frame_hdr.ll ir/avm_v15_cdf_core.ll ir/avm_v15_gdf_tables.ll ir/avm_v15_wiener_tables.ll ir/avm_v15_qm_tables.ll ir/avm_v15_ccso_gdf.ll ir/avm_v15_mc_i8mm_stub.ll ir/metal_gpu_stub.ll ir/avm_v15_recon_txfm.ll ir/avm_v15_core_intra.ll ir/avm_v15_core_inter.ll ir/cdf_tables.ll ir/msac.ll ir/txb_msac.ll ir/frame_codec.ll ir/wasm_webcodec.ll
WASM_MLIR_SRCS := mlir/transforms.mlir mlir/quant.mlir mlir/intra_pred.mlir mlir/inter_pred.mlir mlir/loop_filter.mlir
WASM_IR_BCS := $(patsubst ir/%.ll, $(IR_GEN_DIR)/wasm_ir_%.bc, $(WASM_IR_SRCS))
WASM_MLIR_BCS := $(patsubst mlir/%.mlir, $(IR_GEN_DIR)/wasm_mlir_%.bc, $(WASM_MLIR_SRCS))

$(IR_GEN_DIR)/wasm_ir_%.bc: ir/%.ll | dirs
	@$(LLVM_AS) $< -o $@

$(IR_GEN_DIR)/wasm_mlir_%.bc: $(IR_GEN_DIR)/mlir_%.ll | dirs
	@$(LLVM_AS) $< -o $@

wasm: dirs $(WASM_IR_BCS) $(WASM_MLIR_BCS)
	@mkdir -p $(BUILD_DIR)/wasm
	@echo "[WASM-LTO] Linking pure LLVM IR + MLIR -> wasm32-unknown-unknown (+simd128)"
	@$(LLVM_LINK) $(WASM_IR_BCS) $(WASM_MLIR_BCS) -o $(BUILD_DIR)/wasm/ironav2.bc
	@$(OPT) -mtriple=wasm32-unknown-unknown -passes='default<O3>' $(BUILD_DIR)/wasm/ironav2.bc -o $(BUILD_DIR)/wasm/ironav2.opt.bc
	@$(LLC) -mtriple=wasm32-unknown-unknown -mattr=+simd128 -O3 -filetype=obj $(BUILD_DIR)/wasm/ironav2.opt.bc -o $(BUILD_DIR)/wasm/ironav2.o
	@$(WASM_LD) --no-entry --strip-all -z stack-size=262144 \
		--export=ironav2_wasm_alloc \
		--export=ironav2_wasm_reset_io \
		--export=ironav2_wasm_probe_obu \
		--export=ironav2_wasm_decode_yuv420_rgba \
		--export=ironav2_wasm_decode_yuv420_planes \
		--export=ironav2_wasm_decode_iv2_frame_planes \
		--export=ironav2_wasm_decode_obu_rgba \
		--export=ironav2_wasm_av2_mp4_open \
		--export=ironav2_wasm_av2_mp4_decode_frame \
		--export=ironav2_wasm_av2_mp4_decode_tu \
		$(BUILD_DIR)/wasm/ironav2.o -o $(BUILD_DIR)/wasm/ironav2.wasm
	@ls -lh $(BUILD_DIR)/wasm/ironav2.wasm

# Build loadable GStreamer 1.0 plugin shared library (ironav2enc + ironav2dec) in 100% pure LLVM IR + MLIR
# Full unified LLVM IR + MLIR whole-program LTO (-O3 -mcpu=native)
$(OBJ_DIR)/gst_ironav2.o: ir/gst_ironav2.ll | dirs
	@$(LLVM_AS) ir/gst_ironav2.ll -o $(IR_GEN_DIR)/gst_ironav2.bc
	@$(OPT) -mcpu=native -passes='verify,default<O3>' $(IR_GEN_DIR)/gst_ironav2.bc -o $(IR_GEN_DIR)/gst_ironav2.opt.bc
	@$(LLC) -O3 -mcpu=native -relocation-model=pic -filetype=obj $(IR_GEN_DIR)/gst_ironav2.opt.bc -o $@

$(OBJ_DIR)/libironav2_gst.lto.o: ir/gst_ironav2.ll $(LIB_IR_BCS) $(MLIR_KERNEL_BCS) | dirs
	@echo "[FULL-LTO] Linking gst_ironav2 + $(words $(LIB_IR_BCS)) IR + $(words $(MLIR_KERNEL_BCS)) MLIR -> $@"
	@$(LLVM_AS) ir/gst_ironav2.ll -o $(IR_GEN_DIR)/gst_ironav2.bc
	@$(LLVM_LINK) $(IR_GEN_DIR)/gst_ironav2.bc $(LIB_IR_BCS) $(MLIR_KERNEL_BCS) -o $(IR_GEN_DIR)/libironav2_gst.bc
	@$(OPT) -mcpu=native -passes='default<O3>' $(IR_GEN_DIR)/libironav2_gst.bc -o $(IR_GEN_DIR)/libironav2_gst.opt.bc
	@$(LLC) -O3 -mcpu=native -relocation-model=pic -filetype=obj $(IR_GEN_DIR)/libironav2_gst.opt.bc -o $@

gst: dirs $(OBJ_DIR)/libironav2_gst.lto.o
	@mkdir -p $(BUILD_DIR)/gst
	@UNAME_S=$$(uname -s); \
	if [ "$$UNAME_S" = "Darwin" ]; then \
		GST_EXT="dylib"; \
		GST_FLAGS="-dynamiclib"; \
		if pkg-config --exists gstreamer-1.0 gstreamer-video-1.0 2>/dev/null; then \
			GST_LIBS="$$(pkg-config --libs gstreamer-1.0 gstreamer-video-1.0 gobject-2.0 glib-2.0)"; \
		else \
			GST_LIBS="-undefined dynamic_lookup"; \
		fi; \
	else \
		GST_EXT="so"; \
		GST_FLAGS="-shared"; \
		GST_LIBS="$$(pkg-config --libs gstreamer-1.0 gstreamer-video-1.0 gobject-2.0 glib-2.0 2>/dev/null || true)"; \
	fi; \
	echo "[GST-PLUGIN] Linking pure LLVM IR + MLIR -> $(BUILD_DIR)/gst/libgstironav2.$$GST_EXT"; \
	$(CLANG) $$GST_FLAGS $(OBJ_DIR)/libironav2_gst.lto.o $$GST_LIBS $(METAL_LDFLAGS) -o $(BUILD_DIR)/gst/libgstironav2.$$GST_EXT; \
	ls -lh $(BUILD_DIR)/gst/libgstironav2.$$GST_EXT

clean:
	@rm -rf $(BUILD_DIR)
