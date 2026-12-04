# podman-machine-os

This repo is for building the disk images for podman machine.

## Building the image
```
sudo podman build -t localhost/podman-machine-bootc:test -f podman-image/Containerfile.BOOTC ./podman-image --build-arg FEDORA_VERSION=45
sudo IMGREF=localhost/podman-machine-bootc:test ./bootc-image-builder/build.sh qemu
podman machine init --image-path outdir/podman-machine.x86_64.qemu.qcow2.zst machine-os-test --log-level debug
```

## Testing the image using qemu directly
```
qemu-system-x86_64 -accel kvm -cpu host -smp 2 -m 2048  -drive if=virtio,file=/home/prkumar/.local/share/containers/podman/machine/qemu/machine-os-test-amd64.qcow2,snapshot=on -fw_cfg name=opt/com.coreos/config,file=/home/prkumar/.config/containers/podman/machine/qemu/qemu/machine-os-test.ign -display none -serial stdio -monitor none
```

Environment variables that affect the build:

- `OUTDIR`: folder where the images are generated. The default is `./outdir`.
- `REPO`: container registry repository used when tagging the image. The default
  is `quay.io/podman`.

Some environment variables are set in `podman-rpm-info-vars.sh`:

- `PODMAN_VERION`: used for the image tag (only the x.y, the patch version is
  ignored)
- `PODMAN_PR_NUM`: used to add a podman version from a PR. The default is empty
  (and rpms will be fetched from the `rhcontainerbot/podman-next` copr)

## Running the tests

See ./verify/README.md

### Requirements

- golang
- ginkgo (`cd ./verify && go install github.com/onsi/ginkgo/v2/ginkgo`)
