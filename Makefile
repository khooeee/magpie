.PHONY: all test check optimized

all:
	@mkdir -p build
	rattle-mac magpie.crates --prove -o build/magpie

# Every test on a build without proofs, for quick feedback while editing.
test:
	@mkdir -p build/quick
	rattle-mac tests.crates -o build/magpie-test
	./build/magpie-test
	rattle-mac magpie.crates -o build/quick/magpie
	MAGPIE=build/quick/magpie python3 -m unittest discover -s tests

# The quick tests go first so that mistakes show up before the slow proofs. The proved program is a
# separate build, so the command-line tests run on it too.
check: test all
	python3 -m unittest discover -s tests

# The Homebrew package has the prover. The optional LLVM backend lives in the source checkout.
optimized: all
	@test -x "$(RATTLE_SRC)/rattle/tools/variant-b-llvm/build.sh" || \
		{ echo "Set RATTLE_SRC to the root of a rattle-macos checkout." >&2; exit 1; }
	"$(RATTLE_SRC)/rattle/tools/variant-b-llvm/build.sh" build/magpie-o3 macos-arm64 O3 \
		--verdict build/magpie.build/prove/magpie.mir
	MAGPIE=build/magpie-o3 python3 -m unittest discover -s tests
