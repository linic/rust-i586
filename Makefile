# Build rust-$RUST_VERSION-i586-unknown-linux-gnu.tar.gz
ARCHITECTURE=x86
CHANGE_ID=160100
CPU_CORES=6
RUST_VERSION=1.99.1
TCL_VERSION=17.1
# Host directory for the Docker build: one subdirectory per version holds the source
# checkout and the build tree. Never deleted by the scripts.
WORK_ROOT=/mnt/sdb1/rust-i586-work

.PHONY: all build build-locally image

all: build

build:
	tools/build.sh ${ARCHITECTURE} ${CHANGE_ID} ${CPU_CORES} ${RUST_VERSION} ${TCL_VERSION} ${WORK_ROOT}

build-locally:
	tools/build-locally.sh ${RUST_VERSION} ${CHANGE_ID} ${CPU_CORES}

# Only rebuild the published image from release/$RUST_VERSION (step 4 of tools/build.sh).
image:
	sudo docker compose --progress=plain -f docker-compose.yml build
