#!/bin/bash
# Build the podman machine disk images from the bootc container image.
#
# This is the bootc counterpart of the custom-coreos-disk-images.sh step
# in ../build.sh. It takes the OCI archive produced by
# "rpm-ostree compose build-chunked-oci" (or the plain container image)
# and converts it into bootable disk images using bootc-image-builder.
#
# Usage:
#   ./bootc-image-builder/build.sh [platform...]
#   # platforms default to the CoreOS platforms for the current arch
#   # (everything except WSL, which is built from a plain tar as today)
#
# Requirements: podman (rootful).

set -exo pipefail

# util.sh sources ./podman-rpm-info-vars.sh relative to the CWD, so it
# must be sourced from the repo root.
cd "$(dirname "$0")/.."
source ./util.sh
cd bootc-image-builder

# bootc-image-builder image, pin to a version for reproducible builds.
BIB_IMAGE="${BIB_IMAGE:-quay.io/centos-bootc/bootc-image-builder:latest}"

# Platforms to build, defaults to the CoreOS platforms of the current arch.
if (( $# )); then
    PLATFORMS=("$@")
else
    read -r -a PLATFORMS <<< "${ARCH_TO_COREOS_PLATFORMS[$CPU_ARCH]}"
fi

# The container image to convert. Defaults to the OCI archive that
# ../build.sh writes into $OUTDIR, but any bootc imgref works.
IMGREF="${IMGREF:-oci-archive:${OUTDIR}/${DISK_IMAGE_NAME}.${CPU_ARCH}.tar}"

mkdir -p "${OUTDIR}"

# bootc-image-builder does not pull images itself, it only reads from
# the host container storage (mounted into the builder below). So load
# the image into the host store first and hand the builder a
# containers-storage reference.
BIB_IMGREF="${BIB_IMGREF:-}"
if [[ -z "$BIB_IMGREF" ]]; then
    if [[ "$IMGREF" == oci-archive:* ]]; then
        echo "Loading ${IMGREF#oci-archive:} into container storage"
        image_id=$(podman pull --arch "$CPU_ARCH" "$IMGREF")
        BIB_IMGREF="localhost/${DISK_IMAGE_NAME}-bootc:${OCI_VERSION}"
        podman tag "$image_id" "$BIB_IMGREF"
    else
        # Regular registry or containers-storage refs can be passed
        # through as-is (still requires the image to be pulled already).
        BIB_IMGREF="$IMGREF"
    fi
fi

for platform in "${PLATFORMS[@]}"; do
    # Per-platform config, mainly the ignition.platform.id karg.
    # Copy config.qemu.toml when adding support for a new platform.
    config="config.${platform}.toml"
    if [[ ! -f "$config" ]]; then
        echo "No bootc-image-builder config for platform '$platform' ($config missing)" 1>&2
        exit 1
    fi

    # bootc-image-builder output types map 1:1 to our disk types:
    # qemu -> qcow2, hyperv -> vhdx, applehv -> raw
    disktype="${PLATFORM_TO_DISKTYPE[$platform]}"

    echo "Building $platform disk image (type: $disktype)"
    podman run --rm --privileged \
        --security-opt label=type:unconfined_t \
        -v /dev:/dev \
        -v /var/lib/containers/storage:/var/lib/containers/storage \
        -v "${OUTDIR}:/output" \
        -v "${PWD}/${config}:/config.toml:ro" \
        "$BIB_IMAGE" \
        --type "$disktype" \
	--rootfs ext4 \
        --config /config.toml \
        "$BIB_IMGREF"

    # bootc-image-builder writes qcow2/disk.raw to /output, rename to our
    # artifact naming so the rest of the pipeline (gather.sh, verify/)
    # keeps working unchanged.
    case "$disktype" in
        qcow2) bib_name="qcow2/disk.qcow2" ;;
        raw)   bib_name="disk.raw" ;;
        vhdx)  bib_name="disk.vhdx" ;; # verify actual output name on first run
        *) echo "Unsupported disk type $disktype" 1>&2; exit 1 ;;
    esac

    filename="${DISK_IMAGE_NAME}.${CPU_ARCH}.${platform}.${disktype}"
    if [[ -f "${OUTDIR}/${bib_name}" ]]; then
        mv "${OUTDIR}/${bib_name}" "${OUTDIR}/${filename}"
    else
        echo "bootc-image-builder did not produce ${OUTDIR}/${bib_name}, check output" 1>&2
        exit 1
    fi

    zstd --rm -T0 -14 "${OUTDIR}/${filename}"
done
