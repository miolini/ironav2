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
	--convert-func-to-llvm=use-bare-ptr-memref-call-conv=1 \
	--reconcile-unrealized-casts

# Source discovery (pure .ll and .mlir only)
LIB_IR_SRCS := $(filter-out ir/test_%.ll ir/bench_%.ll, $(wildcard ir/*.ll))
TEST_IR_SRCS := $(wildcard ir/test_*.ll)
BENCH_IR_SRC := ir/bench_ironav2.ll
MLIR_KERNEL_SRCS := $(wildcard mlir/*.mlir)
MLIR_TARGET_SRCS := $(wildcard mlir/targets/*.mlir)

LIB_IR_OBJS := $(patsubst ir/%.ll, $(OBJ_DIR)/ir_%.o, $(LIB_IR_SRCS))
LIB_IR_BCS := $(patsubst ir/%.ll, $(IR_GEN_DIR)/ir_%.bc, $(LIB_IR_SRCS))
MLIR_KERNEL_LLS := $(patsubst mlir/%.mlir, $(IR_GEN_DIR)/mlir_%.ll, $(MLIR_KERNEL_SRCS))
MLIR_KERNEL_BCS := $(patsubst mlir/%.mlir, $(IR_GEN_DIR)/mlir_%.bc, $(MLIR_KERNEL_SRCS))
MLIR_KERNEL_OBJS := $(patsubst mlir/%.mlir, $(OBJ_DIR)/mlir_%.o, $(MLIR_KERNEL_SRCS))

.PHONY: all verify test bench bench-gpu targets clean dirs

all: verify test

dirs:
	@mkdir -p $(OBJ_DIR) $(IR_GEN_DIR) $(BIN_DIR) $(BUILD_DIR)/targets

# Lower MLIR kernel -> LLVM dialect -> LLVM IR (.ll)
$(IR_GEN_DIR)/mlir_%.ll: mlir/%.mlir | dirs
	@echo "[MLIR->LLVM] $<"
	@$(MLIR_OPT) $< $(MLIR_TO_LLVM_PASSES) | $(MLIR_TRANSLATE) --mlir-to-llvmir -o $@

# Compile lowered MLIR LLVM IR -> native host object (.o)
$(IR_GEN_DIR)/mlir_%.bc: $(IR_GEN_DIR)/mlir_%.ll | dirs
	@$(OPT) -O2 $< -o $@

$(OBJ_DIR)/mlir_%.o: $(IR_GEN_DIR)/mlir_%.bc | dirs
	@echo "[OPT+LLC] $< -> $@"
	@$(LLC) -O2 -mcpu=native -filetype=obj $< -o $@

# Compile hand-written pure LLVM IR -> native host object (.o)
$(IR_GEN_DIR)/ir_%.bc: ir/%.ll | dirs
	@$(LLVM_AS) $< -o $@

$(OBJ_DIR)/ir_%.o: $(IR_GEN_DIR)/ir_%.bc | dirs
	@echo "[LLVM-AS+LLC] $< -> $@"
	@$(OPT) -passes='verify,default<O2>' $< -o $(IR_GEN_DIR)/ir_$*.opt.bc
	@$(LLC) -O2 -mcpu=native -filetype=obj $(IR_GEN_DIR)/ir_$*.opt.bc -o $@

# Whole-library LLVM IR LTO object (-O2 -mcpu=native: cross-module inlining across MSAC, TXB, frame_codec, bitstream, OBU)
$(OBJ_DIR)/libironav2_ir.lto.o: $(LIB_IR_BCS) | dirs
	@echo "[LTO] Linking $(words $(LIB_IR_BCS)) LLVM IR modules -> $@"
	@$(LLVM_LINK) $(LIB_IR_BCS) -o $(IR_GEN_DIR)/libironav2_ir.bc
	@$(OPT) -passes='default<O2>' $(IR_GEN_DIR)/libironav2_ir.bc -o $(IR_GEN_DIR)/libironav2_ir.opt.bc
	@$(LLC) -O2 -mcpu=native -filetype=obj $(IR_GEN_DIR)/libironav2_ir.opt.bc -o $@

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
test: dirs $(LIB_IR_OBJS) $(MLIR_KERNEL_OBJS)
	@echo "=== Running Pure LLVM IR + MLIR Native Tests ==="
	@for tf in $(TEST_IR_SRCS); do \
		name=$$(basename $$tf .ll); \
		echo "  [build-test] $$name"; \
		$(LLVM_AS) $$tf -o $(IR_GEN_DIR)/$$name.bc || exit 1; \
		$(LLC) -O3 -mcpu=native -filetype=obj $(IR_GEN_DIR)/$$name.bc -o $(OBJ_DIR)/$$name.o || exit 1; \
		$(CLANG) $(OBJ_DIR)/$$name.o $(LIB_IR_OBJS) $(MLIR_KERNEL_OBJS) -o $(BIN_DIR)/$$name || exit 1; \
		echo "  [run-test] $$name"; \
		$(BIN_DIR)/$$name || exit 1; \
	done
	@echo "=== All native tests passed ==="

# Build and run pure LLVM IR + MLIR benchmark suite (with LLVM IR LTO -O2 -mcpu=native)
bench: dirs $(OBJ_DIR)/libironav2_ir.lto.o $(MLIR_KERNEL_OBJS)
	@$(LLVM_AS) $(BENCH_IR_SRC) -o $(IR_GEN_DIR)/bench_ironav2.bc
	@$(OPT) -passes='verify,default<O2>' $(IR_GEN_DIR)/bench_ironav2.bc -o $(IR_GEN_DIR)/bench_ironav2.opt.bc
	@$(LLC) -O2 -mcpu=native -filetype=obj $(IR_GEN_DIR)/bench_ironav2.opt.bc -o $(OBJ_DIR)/bench_ironav2.o
	@$(CLANG) $(OBJ_DIR)/bench_ironav2.o $(OBJ_DIR)/libironav2_ir.lto.o $(MLIR_KERNEL_OBJS) -o $(BIN_DIR)/bench_ironav2
	@bash scripts/benchmark.sh

# Build and run pure LLVM IR CPU + Apple Metal GPU benchmark (with LLVM IR LTO -O2 -mcpu=native)
bench-gpu: dirs $(OBJ_DIR)/libironav2_ir.lto.o $(MLIR_KERNEL_OBJS)
	@$(LLVM_AS) ir/bench_metal_gpu.ll -o $(IR_GEN_DIR)/bench_metal_gpu.bc
	@$(OPT) -passes='verify,default<O2>' $(IR_GEN_DIR)/bench_metal_gpu.bc -o $(IR_GEN_DIR)/bench_metal_gpu.opt.bc
	@$(LLC) -O2 -mcpu=native -filetype=obj $(IR_GEN_DIR)/bench_metal_gpu.opt.bc -o $(OBJ_DIR)/bench_metal_gpu.o
	@$(CLANG) $(OBJ_DIR)/bench_metal_gpu.o $(OBJ_DIR)/libironav2_ir.lto.o $(MLIR_KERNEL_OBJS) -framework Metal -framework Foundation -lobjc -o $(BIN_DIR)/bench_metal_gpu
	@$(BIN_DIR)/bench_metal_gpu

# Cross-compile and verify all 7 target backends
targets: dirs $(MLIR_KERNEL_LLS)
	@LLVM_BIN=$(LLVM_BIN) bash scripts/build_targets.sh

clean:
	@rm -rf $(BUILD_DIR)
