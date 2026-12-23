.PHONY: all check optimized

all:
	@mkdir -p build
	rattle-mac magpie.crates --prove -o build/magpie

check: all
	rattle-mac tests.crates -o build/magpie-test
	./build/magpie-test
	python3 -m unittest discover -s tests

# The Homebrew package has the prover. The optional LLVM backend lives in the source checkout.
optimized: all
	@test -x "$(RATTLE_SRC)/rattle/tools/variant-b-llvm/build.sh" || \
		{ echo "Set RATTLE_SRC to the root of a rattle-macos checkout." >&2; exit 1; }
	"$(RATTLE_SRC)/rattle/tools/variant-b-llvm/build.sh" build/magpie-o3 macos-arm64 O3 \
		--verdict build/magpie.build/prove/magpie.mir
	MAGPIE=build/magpie-o3 python3 -m unittest discover -s tests
