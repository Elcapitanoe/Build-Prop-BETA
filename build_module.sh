#!/bin/bash

# Using util_functions.sh
[ -f "util_functions.sh" ] && . ./util_functions.sh || { echo "util_functions.sh not found" && exit 1; }

# Start processing directories (default to ./extracted_images)
process_directories "${BASH_SOURCE[0]}" "$1"

# Current basename
base_name=$(basename "$dir")

# Define the props path
declare EXT_PROP_FILES=$(find_prop_files "$dir")

# Store the content of all prop files safely and initialize prop cache
declare EXT_PROP_CONTENT=""
if [ -n "$EXT_PROP_FILES" ]; then
  EXT_PROP_CONTENT=$(echo "$EXT_PROP_FILES" | xargs -r cat)
fi
load_prop_cache "$EXT_PROP_CONTENT"

# Prefer generated system.prop for normalized attestation properties
PROP_SOURCE="$EXT_PROP_CONTENT"
if [ -f "$dir/system.prop" ]; then
  PROP_SOURCE=$(cat "$dir/system.prop")
fi

# Save module device information
device_name=$(grep_prop "ro.product.model" "$PROP_SOURCE")
device_build_id=$(grep_prop "ro.build.id" "$PROP_SOURCE")
device_codename=$(grep_prop "ro.product.vendor.name" "$PROP_SOURCE")
device_build_description=$(grep_prop "ro.build.description" "$PROP_SOURCE")
device_build_android_version=$(grep_prop "ro.vendor.build.version.release" "$PROP_SOURCE")
device_build_security_patch=$(grep_prop "ro.vendor.build.security_patch" "$PROP_SOURCE")
device_codename=${device_codename^}

# Construct the result base
base_name="${device_codename}_$device_build_id"
mkdir -p "result/$base_name/"

# Copy relevant files
cp "$dir"/{module,system}.prop "result/$base_name/" 2>/dev/null || {
  print_message "Missing module.prop or system.prop in $dir" error
}

if [ -d "$dir/system" ]; then
  cp -r "$dir"/system/ "result/$base_name/"
fi

cp -r ./module_files/* "result/$base_name/" 2>/dev/null || true

# Generate device-specific pif.json from extracted props
pif_id=$(grep_prop "ro.product.build.id" "$PROP_SOURCE")
[ -z "$pif_id" ] && pif_id="$device_build_id"
pif_brand=$(grep_prop "ro.product.brand" "$PROP_SOURCE")
pif_device=$(grep_prop "ro.product.device" "$PROP_SOURCE")
pif_manufacturer=$(grep_prop "ro.product.manufacturer" "$PROP_SOURCE")
pif_fingerprint=$(grep_prop "ro.product.build.fingerprint" "$PROP_SOURCE")
pif_model="$device_name"
pif_product=$(grep_prop "ro.product.product.name" "$PROP_SOURCE")
pif_security_patch="$device_build_security_patch"
[ -z "$pif_security_patch" ] && pif_security_patch=$(grep_prop "ro.build.version.security_patch" "$PROP_SOURCE")
pif_first_api=$(grep_prop "ro.product.first_api_level" "$PROP_SOURCE")
[ -z "$pif_first_api" ] && pif_first_api=$(grep_prop "ro.product.build.version.sdk" "$PROP_SOURCE")
pif_type=$(grep_prop "ro.product.build.type" "$PROP_SOURCE")
pif_tag=$(grep_prop "ro.product.build.tags" "$PROP_SOURCE")
pif_release=$(grep_prop "ro.product.build.version.release" "$PROP_SOURCE")

if command -v jq >/dev/null 2>&1 && [ -n "$pif_fingerprint" ]; then
  jq -n \
    --arg id "$pif_id" \
    --arg brand "$pif_brand" \
    --arg device "$pif_device" \
    --arg manufacturer "$pif_manufacturer" \
    --arg fingerprint "$pif_fingerprint" \
    --arg model "$pif_model" \
    --arg product "$pif_product" \
    --arg security_patch "$pif_security_patch" \
    --arg first_api "$pif_first_api" \
    --arg type "$pif_type" \
    --arg tag "$pif_tag" \
    --arg release "$pif_release" \
    '{
      ID: $id,
      BRAND: $brand,
      DEVICE: $device,
      MANUFACTURER: $manufacturer,
      FINGERPRINT: $fingerprint,
      MODEL: $model,
      PRODUCT: $product,
      SECURITY_PATCH: $security_patch,
      DEVICE_INITIAL_SDK_INT: $first_api,
      TYPE: $type,
      TAG: $tag,
      RELEASE: $release,
      DEBUG: false,
      spoofBuild: "1",
      spoofProps: "0",
      spoofProvider: "0",
      spoofSignature: "0",
      spoofVendingSdk: "0",
      verboseLogs: "0"
    }' > "result/$base_name/pif.json"
  print_message "Generated pif.json for $pif_model ($pif_id)" debug
else
  print_message "Skipped dynamic pif.json generation (missing jq or fingerprint); keeping fallback." warning
fi

# Navigate to the module directory
cd "result/$base_name" || exit 1

# Enumerate and hash all the scripts inside the module
find . -type f \( -name "*.sh" -o -name "update-binary" -o -name "updater-script" \) -print0 | while IFS= read -r -d '' file; do
	[ -f "$file" ] && sha256sum "$file" | awk '{print $1}' >"$file.sha256"
done

# Archive the module as zip
zip -r -q "../../$base_name".zip .

# Navigate out of the module directory
cd ../..

# Save the module hash
module_hash=$(sha256sum "$base_name.zip" | awk '{print $1}')
module_hash_upper=$(echo "$module_hash" | tr '[:lower:]' '[:upper:]')

# Display information about module
print_message "Built module ${base_name}.zip (SHA256: $module_hash_upper)" debug

# Save build information for GitHub output
if [[ -n "$GITHUB_OUTPUT" ]]; then
	{
		echo "module_base_name=$base_name"
		echo "module_hash=$module_hash"
		echo "device_name=$device_name"
		echo "device_codename=$device_codename"
		echo "device_build_id=$device_build_id"
		echo "device_build_description=$device_build_description"
		echo "device_build_android_version=$device_build_android_version"
		echo "device_build_security_patch=$device_build_security_patch"
	} >>"$GITHUB_OUTPUT"
fi