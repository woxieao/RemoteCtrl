#!/usr/bin/env bash
set -euo pipefail

# Build static OpenSSL + FreeRDP 3.33.1 XCFrameworks for iOS (arm64 + arm64-simulator)
# Enabled features: Apple VideoToolbox H.264/AVC444, MS-RDPEUDP, MS-RDPEI, DISP, CLIPRDR, RDPSND

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${ROOT_DIR}/Vendor/build"
SRC_DIR="${ROOT_DIR}/Vendor/src"
OUT_DIR="${ROOT_DIR}/Vendor/Frameworks"

OPENSSL_VERSION="${OPENSSL_VERSION:-3.4.1}"
FREERDP_VERSION="${FREERDP_VERSION:-3.33.1}"
MIN_IOS_VERSION="${MIN_IOS_VERSION:-17.0}"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

mkdir -p "${WORK_DIR}" "${SRC_DIR}" "${OUT_DIR}"

download_sources() {
  if [ ! -d "${SRC_DIR}/openssl-${OPENSSL_VERSION}" ]; then
    echo "==> Downloading OpenSSL ${OPENSSL_VERSION}"
    curl -fSL "https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz" \
      -o "${SRC_DIR}/openssl-${OPENSSL_VERSION}.tar.gz"
    tar -xzf "${SRC_DIR}/openssl-${OPENSSL_VERSION}.tar.gz" -C "${SRC_DIR}"
  fi

  if [ ! -d "${SRC_DIR}/FreeRDP-${FREERDP_VERSION}" ]; then
    echo "==> Downloading FreeRDP ${FREERDP_VERSION}"
    curl -fSL "https://github.com/FreeRDP/FreeRDP/archive/refs/tags/${FREERDP_VERSION}.tar.gz" \
      -o "${SRC_DIR}/freerdp-${FREERDP_VERSION}.tar.gz"
    tar -xzf "${SRC_DIR}/freerdp-${FREERDP_VERSION}.tar.gz" -C "${SRC_DIR}"
  fi
}

build_openssl_slice() {
  local slice="$1" # iphoneos | iphonesimulator
  local prefix="${WORK_DIR}/install/openssl/${slice}"
  if [ -f "${prefix}/lib/libssl.a" ] && [ -f "${prefix}/lib/libcrypto.a" ]; then
    echo "==> OpenSSL (${slice}) already built, skipping."
    return
  fi

  echo "==> Building OpenSSL ${OPENSSL_VERSION} for ${slice}"
  local build_dir="${WORK_DIR}/openssl-${slice}"
  rm -rf "${build_dir}"
  cp -R "${SRC_DIR}/openssl-${OPENSSL_VERSION}" "${build_dir}"

  local sdk_path
  sdk_path="$(xcrun --sdk "${slice}" --show-sdk-path)"
  local cc_path
  cc_path="$(xcrun --sdk "${slice}" --find clang)"

  (
    cd "${build_dir}"
    unset CROSS_TOP CROSS_SDK
    if [ "${slice}" = "iphoneos" ]; then
      export CROSS_TOP="$(dirname "$(dirname "${sdk_path}")")"
      export CROSS_SDK="$(basename "${sdk_path}")"
      export CC="${cc_path} -arch arm64 -isysroot ${sdk_path} -miphoneos-version-min=${MIN_IOS_VERSION}"
      ./Configure ios64-cross no-shared no-dso no-hw no-engine no-tests no-ui-console \
        --prefix="${prefix}" --openssldir="${prefix}/ssl"
    else
      export CC="${cc_path} -target arm64-apple-ios${MIN_IOS_VERSION}-simulator -isysroot ${sdk_path}"
      ./Configure darwin64-arm64-cc no-shared no-dso no-hw no-engine no-tests no-ui-console \
        --prefix="${prefix}" --openssldir="${prefix}/ssl"
    fi
    make -j"${JOBS}" build_libs
    make install_sw
  )
}

build_freerdp_slice() {
  local slice="$1" # iphoneos | iphonesimulator
  local platform_flag="$2" # OS64 | SIMULATORARM64
  local openssl_prefix="${WORK_DIR}/install/openssl/${slice}"
  local prefix="${WORK_DIR}/install/freerdp/${slice}"
  local build_dir="${WORK_DIR}/freerdp-${slice}"

  echo "==> Building FreeRDP ${FREERDP_VERSION} for ${slice} (${platform_flag})"
  rm -rf "${build_dir}" "${prefix}"

  cmake -S "${SRC_DIR}/FreeRDP-${FREERDP_VERSION}" -B "${build_dir}" \
    -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="${SRC_DIR}/FreeRDP-${FREERDP_VERSION}/cmake/ios.toolchain.cmake" \
    -DPLATFORM="${platform_flag}" \
    -DDEPLOYMENT_TARGET="${MIN_IOS_VERSION}" \
    -DENABLE_BITCODE=OFF \
    -DENABLE_ARC=ON \
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION=OFF \
    -DCMAKE_C_FLAGS="-fno-lto" \
    -DCMAKE_CXX_FLAGS="-fno-lto" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="${prefix}" \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TESTING=OFF \
    -DBUILD_TESTING_INTERNAL=OFF \
    -DOPENSSL_ROOT_DIR="${openssl_prefix}" \
    -DOPENSSL_INCLUDE_DIR="${openssl_prefix}/include" \
    -DOPENSSL_CRYPTO_LIBRARY="${openssl_prefix}/lib/libcrypto.a" \
    -DOPENSSL_SSL_LIBRARY="${openssl_prefix}/lib/libssl.a" \
    -DWITH_OPENSSL=ON \
    -DWITH_APPLE_VIDEOTOOLBOX=ON \
    -DWITH_RDPEUDP=ON \
    -DWITH_SIMD=ON \
    -DWITH_NEON=ON \
    -DWITH_CLIENT=ON \
    -DWITH_CLIENT_COMMON=ON \
    -DWITH_CLIENT_IOS=OFF \
    -DWITH_CLIENT_MAC=OFF \
    -DWITH_CLIENT_SDL=OFF \
    -DWITH_SERVER=OFF \
    -DWITH_SAMPLE=OFF \
    -DWITH_MANPAGES=OFF \
    -DWITH_FFMPEG=OFF \
    -DWITH_DSP_FFMPEG=OFF \
    -DWITH_VIDEO_FFMPEG=OFF \
    -DWITH_OPENH264=OFF \
    -DWITH_CAIRO=OFF \
    -DWITH_SWSCALE=OFF \
    -DWITH_CUPS=OFF \
    -DWITH_PCSC=OFF \
    -DWITH_PULSE=OFF \
    -DWITH_ALSA=OFF \
    -DWITH_WAYLAND=OFF \
    -DWITH_X11=OFF \
    -DWITH_KRB5=OFF \
    -DWITH_WEBVIEW=OFF \
    -DWITH_JSON_DISABLED=ON \
    -DWITH_FREERDP_DEPRECATED_COMMANDLINE=OFF \
    -DCHANNEL_URBDRC=OFF \
    -DCHANNEL_DISP=ON \
    -DCHANNEL_DISP_CLIENT=ON \
    -DCHANNEL_RDPEI=ON \
    -DCHANNEL_RDPEI_CLIENT=ON \
    -DCHANNEL_CLIPRDR=ON \
    -DCHANNEL_CLIPRDR_CLIENT=ON \
    -DCHANNEL_RDPSND=ON \
    -DCHANNEL_RDPSND_CLIENT=ON \
    -DCHANNEL_RDPGFX=ON \
    -DCHANNEL_RDPGFX_CLIENT=ON \
    -DCHANNEL_DRDYNVC=ON \
    -DCHANNEL_DRDYNVC_CLIENT=ON \
    -DCHANNEL_ENCOMSP=OFF \
    -DCHANNEL_REMOTEDESK=OFF

  cmake --build "${build_dir}" --parallel "${JOBS}"
  cmake --install "${build_dir}"
}

package_xcframeworks() {
  echo "==> Merging static archives and generating XCFrameworks"
  rm -rf "${OUT_DIR}/OpenSSL.xcframework" "${OUT_DIR}/FreeRDP.xcframework"

  for slice in iphoneos iphonesimulator; do
    local ssl_dir="${WORK_DIR}/install/openssl/${slice}"
    mkdir -p "${WORK_DIR}/merged/openssl/${slice}"
    libtool -static -o "${WORK_DIR}/merged/openssl/${slice}/libOpenSSL.a" \
      "${ssl_dir}/lib/libssl.a" \
      "${ssl_dir}/lib/libcrypto.a"

    local rdp_dir="${WORK_DIR}/install/freerdp/${slice}"
    mkdir -p "${WORK_DIR}/merged/freerdp/${slice}"
    local rdp_libs=()
    while IFS= read -r -d '' libfile; do
      rdp_libs+=("${libfile}")
    done < <(find "${rdp_dir}/lib" -name "*.a" -print0)

    if [ "${#rdp_libs[@]}" -eq 0 ]; then
      echo "ERROR: No FreeRDP static libraries found in ${rdp_dir}/lib" >&2
      exit 1
    fi
    echo "    [${slice}] Merging ${#rdp_libs[@]} FreeRDP static libs"
    libtool -static -o "${WORK_DIR}/merged/freerdp/${slice}/libFreeRDP.a" "${rdp_libs[@]}"
  done

  xcodebuild -create-xcframework \
    -library "${WORK_DIR}/merged/openssl/iphoneos/libOpenSSL.a" \
    -headers "${WORK_DIR}/install/openssl/iphoneos/include" \
    -library "${WORK_DIR}/merged/openssl/iphonesimulator/libOpenSSL.a" \
    -headers "${WORK_DIR}/install/openssl/iphonesimulator/include" \
    -output "${OUT_DIR}/OpenSSL.xcframework"

  xcodebuild -create-xcframework \
    -library "${WORK_DIR}/merged/freerdp/iphoneos/libFreeRDP.a" \
    -headers "${WORK_DIR}/install/freerdp/iphoneos/include" \
    -library "${WORK_DIR}/merged/freerdp/iphonesimulator/libFreeRDP.a" \
    -headers "${WORK_DIR}/install/freerdp/iphonesimulator/include" \
    -output "${OUT_DIR}/FreeRDP.xcframework"

  echo "==> Done! Generated:"
  ls -lh "${OUT_DIR}"
}

download_sources
build_openssl_slice "iphoneos"
build_openssl_slice "iphonesimulator"
build_freerdp_slice "iphoneos" "OS64"
build_freerdp_slice "iphonesimulator" "SIMULATORARM64"
package_xcframeworks
