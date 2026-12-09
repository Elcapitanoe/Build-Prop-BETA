#!/bin/bash

# Using util_functions.sh
[ -f "util_functions.sh" ] && . ./util_functions.sh || { echo "util_functions.sh not found" && exit 1; }

# Using requirements.sh
[ -f "requirements.sh" ] && . ./requirements.sh || { echo "requirements.sh not found" && exit 1; }

# Extracted image paths
EI="./extracted_images"
EAI="./extracted_archive_images"
EI_BP="${EI##"./"}"
EAI_BP="${EAI##"./"}"

# Determine payload_dumper invocation (PATH binary or direct submodule execution)
if command -v payload_dumper >/dev/null 2>&1; then
	PAYLOAD_DUMPER_CMD="payload_dumper"
elif [ -d "payload_dumper/src" ]; then
	PAYLOAD_DUMPER_CMD="python3 -m payload_dumper"
	export PYTHONPATH="${PYTHONPATH:+${PYTHONPATH}:}$(pwd)/payload_dumper/src"
else
	PAYLOAD_DUMPER_CMD="payload_dumper"
fi

# Extract payload as ota or system image if factory
[ -d "dl" ] && print_message "Extracting images from the Android OTA update package or factory image…\n" info
for file in ./dl/*; do                                      # Iterate through files in the directory ./dl/*
	if [ -f "${file:?}" ] && [ "${file: -4}" == ".zip" ]; then # Check if it is a ZIP file
		filename="${file##*/}"                                    # Extract the filename (remove the path)
		basename="${filename%.*}"                                 # Extract the basename (remove the extension)
		# devicename="${basename%%-*}"                              # Extract the device name (remove the extension)
		print_message "Processing \"$filename\"…" info

		# Time the extraction
		extraction_start=$(date +%s)

		# Extract images
		if unzip -l "$file" payload.bin >/dev/null 2>&1; then
			print_message "Extracting OTA image…" debug

			# Skip image if it failed to get extracted
			if ! 7z e "$file" -o"$EAI" "payload.bin" -r &>/dev/null; then
				print_message "Failed to extract payload.bin from $file using 7z. Skipping…\n" warning
				continue
			fi

			# If it managed to dump the payload then move it correspondingly.
			mv -f "$EAI_BP/payload.bin" "$EAI/$basename.bin"
			print_message "Saved to \"$EAI/$basename.bin\"." debug
		else
			print_message "Detected Factory image, Extracting everything…" debug

			# Skip image if it failed to get extracted
			if ! 7z e "$file" -o"$EAI_BP" -r -y &>/dev/null; then
				print_message "Failed to extract everything from $file. Skipping…" warning
				continue
			fi
		fi

		# We dont need the downloaded archive image anymore
		rm "$file"

		# Time the extraction
		extraction_end=$(date +%s)
		extraction_runtime=$((extraction_end - extraction_start))

		# Print the time
		print_message "Extraction time: $extraction_runtime seconds\n" debug
	fi
done

if [ -d "$EAI_BP" ]; then
	shopt -s nullglob
	archives=("$EAI"/*.zip "$EAI"/*.bin)
	shopt -u nullglob
	if [ ${#archives[@]} -gt 0 ]; then
		print_message "Dumping images from \"$EAI_BP\"…\n" info

		for file in "${archives[@]}"; do                                         # List directory zip & bin files
			if [ -f "${file:?}" ] && [[ "$file" == *.zip || "$file" == *.bin ]]; then # Check if file is a zip or bin file
				filename="${file##*/}"                                                   # Remove the path
				basename="${filename%.*}"                                                # Remove the extension
				print_message "Processing \"$filename\"…" info

				# Time the extraction
				extraction_start=$(date +%s)

			    # Extract/Dump
				if [ "${file: -4}" == ".bin" ]; then # If is payload use the Android OTA Dumper
					partitions_csv=$(IFS=,; echo "${PARTITIONS2EXTRACT[*]}")
					print_message "Dumping partitions ($partitions_csv) from payload…" debug

					if ! $PAYLOAD_DUMPER_CMD "$file" --partitions="$partitions_csv" --out="$EI_BP/$basename" 2>/dev/null; then
						print_message "Batch dump failed, falling back to sequential extraction…" warning
						for image_name in "${PARTITIONS2EXTRACT[@]}"; do
							print_message "Dumping \"$image_name\" from payload…" debug

							if ! $PAYLOAD_DUMPER_CMD "$file" --partitions="$image_name" --out="$EI_BP/$basename" 2>/dev/null; then
								print_message "Failed to extract $image_name from $file using Android OTA Dumper. Skipping…" warning
								rm -f "$EI_BP/$basename/$image_name.img"
								continue
							fi
						done
					fi
				else # Else directly extract all the required image using 7z
					for image_name in "${PARTITIONS2EXTRACT[@]}"; do
						print_message "Extracting \"$image_name\"…" debug

						# Skip image if it failed to get extracted
						if ! 7z e "$file" -o"$EI_BP/$basename" "$image_name.img" -r &>/dev/null; then
							print_message "Failed to extract $image_name.img from $file using 7z. Skipping…\n" warning
							rm -rf "$EI_BP/$basename/$image_name.img"
							continue
						fi
					done
				fi

				# We dont need the image anymore
				rm "$file"

				# Time the extraction
				extraction_end=$(date +%s)
				extraction_runtime=$((extraction_end - extraction_start))

				# Print the time
				print_message "Extraction time: $extraction_runtime seconds\n" debug
			fi
		done
	else
		print_message "The directory \"$EAI_BP\" does not have any ZIP or BIN files.\n" warning
	fi
fi

# Extract the images directories
[ -d "$EI" ] && print_message "Extracting images…\n" info

# Sanity check: if we have nothing in extracted_images and nothing in extracted_archive_images, abort
if [ ! -d "$EI" ] || [ -z "$(ls -A "$EI" 2>/dev/null)" ]; then
  print_message "No extracted images in \"$EI_BP\" and no archives in \"$EAI_BP\". Nothing to process.\n" error
fi

for dir in "$EI"/*; do  # List directory ./*
	if [ -d "$dir" ]; then # Check if it is a directory
		dir=${dir%*/}         # Remove last /
		print_message "Processing \"${dir##*/}\"…" info

		# Time the extraction
		extraction_start=$(date +%s)

		# Extract all and clean
		for image_name in "${PARTITIONS2EXTRACT[@]}"; do
			if [ -f "$dir/$image_name.img" ]; then
				extract_image "$dir" "$image_name"
			fi
		done

		# Time the extraction
		extraction_end=$(date +%s)
		extraction_runtime=$((extraction_end - extraction_start))

		# Print the extraction time
		print_message "Extraction time: $extraction_runtime seconds\n" debug
	fi
done

# Build props, feature and module files after extraction
[ -d "$EI" ] && print_message "Building module props and features…\n" info
for dir in "$EI"/*; do  # List directory ./*
	if [ -d "$dir" ]; then # Check if it is a directory
		dir=${dir%*/}         # Remove last /
		print_message "Processing \"${dir##*/}\"…" info

		# Time the extraction
		extraction_start=$(date +%s)

		# Build system.prop
		print_message "Building props…" info
		./build_props.sh "$dir"

		# Build product sysconfig for Pixel Experience features
		print_message "Building sysconfig features…" info
		./build_sysconfig.sh "$dir"

		# Build media bootanimation
		# (Optional) It increases the module size significantly!
		# print_message "Building media bootanimation…" info
		# ./build_bootanimation.sh "$dir"

		# Build Magisk module
		print_message "Building module…" info
		./build_module.sh "$dir"

		# Time the extraction
		extraction_end=$(date +%s)
		extraction_runtime=$((extraction_end - extraction_start))

		# Print the build time
		print_message "Build time: $extraction_runtime seconds\n" debug
	fi
done
