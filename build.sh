# Bash 5.3.0
# Linux & Mac compatible script.


RESET=$'\033[0m'
BOLD=$'\033[1m'
BLACK=$'\x1B[30m'
RED=$'\x1B[31m'
GREEN=$'\x1B[32m'
ORANGE=$'\x1B[33m'

GPP='g++'
MAC_GPP_PATH="/opt/local/bin/g++-mp-14" # If you installed GCC (g++) through Homebrew, you will need to change this to the proper location.
BIN_SIZE_LIMIT=140000
# We build using the C++ 26 standard. Anything 20 & above works too, so if you prefer to building with another standard you are free to do so. However, floating point numbers will work slightly differently, failing some tests.
COMMON_BUILD_ARGS='-std=c++26 -Wall -Wconversion -flto=4 -fno-exceptions -fno-rtti -fno-unwind-tables -fgcse-las -fno-plt -ffunction-sections -fdata-sections -Wl,--gc-sections -Wl,--as-needed'

DO_TEST=0
DEBUG=0
RUNTIME_DEBUG=1
INCLUDE_SHELL=1
DO_CAPTURE=0
USE_UPX=1
OPTIM='balanced'
OPTIM_balanced='-O2 -finline-limit=4'
OPTIM_speed='-Ofast'
OPTIM_size='-Os -finline-limit=0'

LINKS='.Ity_tmp_generated.cpp -o ity.o Shell/Main.cpp -o ity.bin'


if [[ "$(uname -s)" == "Darwin" ]]; then
	GPP="$MAC_GPP_PATH"
fi


# Parse arguments.
for i in "$@"; do
	case $i in
		-t|--test)
			DO_TESTS=1
		;;
		-d|--debug)
			DEBUG=1
		;;
		-s|--static)
			COMMON_BUILD_ARGS="-static ${COMMON_BUILD_ARGS}"
		;;
		-m|--minimal*)
			OPTIM="size"
			RUNTIME_DEBUG=0
			INCLUDE_SHELL=0
		;;
		-o=*|--optimize=*)
			OPTIM="${i#*=}"
		;;
		-nx|--no-upx)
			USE_UPX=0
		;;
		-srd|--strip-runtime-debug)
			RUNTIME_DEBUG=0
		;;
		-ns|--no-shell)
			INCLUDE_SHELL=0
		;;
		--capture)
			DO_CAPTURE=1
		;;
		*)
			echo "${RED}Unknown option \"$i\"."
			exit 1
		;;
	esac
done


# Parse "BuildWithLibs.txt" to decide which libraries to include in the build.
readarray -t LibrariesFile <<< "$(cat BuildWithLibs.txt)"
LibNames=()
for line in "${LibrariesFile[@]}"; do
	# Only add lines beginning with ".".
	if [[ ${line:0:1} == "." ]]; then
		LibNames+=(${line:1})
	fi
done

echo "${LINKS}"


# Choose optimization profile...
optim=""
if [[ "$OPTIM" == "balanced" ]]; then
	optim=$OPTIM_balanced
fi
if [[ "$OPTIM" == "speed" ]]; then
	optim=$OPTIM_speed
fi
if [[ "$OPTIM" == "size" ]]; then
	optim=$OPTIM_size
fi

echo "(Optimization: ${OPTIM})"




# Put everything into a final BUILD_ARGS variable.
BUILD_ARGS="${optim} ${COMMON_BUILD_ARGS} ${LINKS}"
if [[ $DEBUG == 0 ]]; then
	BUILD_ARGS+=" -Wl,-s"
fi
if [[ $RUNTIME_DEBUG -eq 1 ]]; then
	BUILD_ARGS+=" -DRUNTIME_DEBUG"
fi
if [[ $INCLUDE_SHELL -eq 1 ]]; then
	BUILD_ARGS+=" -DINCLUDE_SHELL"
fi




# Generate new source file with library definitons inserted...
readarray -t source <<< "$(cat src/Ity.cpp)"
new_source=""
for line in "${source[@]}"; do
	new_source+=${line}$'\n'
	if [[ "${line}" == "//BUILDER_INSERT: Lib Includes" ]]; then
		for lib_name in "${LibNames[@]}"; do
			new_source+="#include \"Lib/${lib_name}/m.hpp\""$'\n'
		done
	fi
	if [[ "${line}" == "//BUILDER_INSERT: Lib Names" ]]; then
		for lib_name in "${LibNames[@]}"; do
			new_source+="LIB_${lib_name},"$'\n'
		done
	fi
done

echo "${new_source}" > "src/.Ity_tmp_generated.cpp"




# Run build process...

if [[ $DEBUG == 1 ]]; then
	echo "${BOLD}Building debug binary...${RESET}"
fi
if [[ $DEBUG == 0 ]]; then
	echo "${BOLD}Building prodution binary...${RESET}"
fi

start=$(date +%s)
cd src

result=0
if [[ $DEBUG == 0 ]]; then
	if [[ $DO_CAPTURE -eq 1 ]]; then
		$GPP $BUILD_ARGS 2> log.txt
	else
		$GPP $BUILD_ARGS
	fi
	result=$?
	strip ity.bin # Better results than "-s" flag for gcc.
	objcopy \
		--remove-section=.gnu.version \
		--remove-section=.note.gnu.build-id \
		--remove-section=.note.ABI-tag \
		--remove-section=.note.gnu.property \
		--remove-section=.note.stapsdt \
		--remove-section=.comment \
		--remove-section=.annobin.notes \
		--remove-section=.gnu.build.attributes \
		--remove-section=.eh_frame_hdr \
		--remove-section=.eh_frame \
		ity.bin ity.bin
fi
if [[ $DEBUG == 1 ]]; then
	$GPP -g $BUILD_ARGS
	result=$?
fi

if (( $result != 0 )); then
	echo "${RED}Build failed... Resolve errors then try again.${RESET}"
	exit 1
fi


# Run through UPX.
if [[ $USE_UPX -eq 1 ]]; then
	if command -v upx >/dev/null 2>&1; then
		upx --best --small --small ity.bin >/dev/null # "--small" x2 does actually do something, it's not documented. It removes some of the watermarking crap UPX packs into the binary.
	else
		echo "${ORANGE}UPX (upx) not installed, binary not compressed.${RESET}"
	fi
fi


cd ../
mv src/ity.bin ity.bin
rm src/.Ity_tmp_generated.cpp




# Print results...

end=$(date +%s)
echo "Done in $((end-start))s."

# Get size difference between this & the last build.
bin_size=""
if [[ $USE_UPX -eq 1 ]]; then
	bin_size=$(stat --format=%s ity.bin)
else
	bin_size=$(size -A ity.bin)
fi
bin_size=${bin_size#*"Total"}
bin_size=${bin_size//[[:space:]]/}
prev_bin_size=0
if [[ -e ".last_build_size" ]]; then
	prev_bin_size=$(cat .last_build_size)
fi
diff=$((bin_size-prev_bin_size))
diff_text="${RED}+${diff}${RESET}"
if (( $diff < 0 )); then
	diff_text="${GREEN}${diff}${RESET}"
fi
if (( $diff == 0 )); then
	diff_text="${GREEN}+${diff}${RESET}"
fi
# Save size of current build for next diff.
echo "$bin_size" > .last_build_size

# Print results...
echo "Final size: ${ORANGE}${bin_size}${RESET} bytes. (${diff_text})"
if (( $bin_size > $BIN_SIZE_LIMIT )); then
	echo "${RED}Binary size is over the goal of \"${BIN_SIZE_LIMIT}\".${RESET}"
fi




# Run tests...

if [[ $DO_TESTS == 1 ]]; then
	echo
	echo "${BOLD}Running tests...${RESET}"
	./run_tests.sh
fi
