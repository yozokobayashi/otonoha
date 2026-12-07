#!/bin/sh
# WMA（wmav1・wmav2・Pro・Lossless）を読み、FLAC に書くための FFmpeg を、LGPL の構成で共有ライブラリとして組む。
# oto-play/ で実行する。
#
#   sh tools/ffmpeg/build.sh            Android（arm64-v8a）向けに組み、app/src/main/cpp/ffmpeg/ へ .so とヘッダを置き、
#                                       tools/ffmpeg/BUILD_INFO を書き直す（両方コミットする）
#   sh tools/ffmpeg/build.sh --host     この機械（Linux）向けに組み、build/ffmpeg-host/ に .so と橋（libneirowma.so）を置く
#                                       （結合試験 WmaHostTest 用。コミットしない）
#   sh tools/ffmpeg/build.sh --bundle   LGPL のソース提供に配る材料一式を build/ffmpeg-source-bundle/ に作る
#                                       （tarball・changes.diff・build.sh・BUILD_INFO・README.md）
#
# 取得した tarball は SHA-256 を照らしてから使う。FFmpeg 本体には手を入れない（changes.diff は空）。
set -eu

VERSION=9.1
URL=https://ffmpeg.org/releases/ffmpeg-$VERSION.tar.xz
SHA256=1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
NDK_VERSION=28.2.13676358
API=29

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
work=$root/build/ffmpeg
mode=${1:-android}

# 共通の configure 引数（LGPL 2.1 以降の構成。GPL・nonfree・version3 を入れない。WMA の読み取りと、Lossless・Pro を FLAC に
# 書くのに要るものだけ。wmapro の解読器・flac の符号器と入れ物は LGPL 2.1 以降の頭書き）。
COMMON="--disable-gpl --disable-nonfree --disable-version3 \
--enable-shared --disable-static --disable-programs --disable-doc --disable-debug \
--disable-network --disable-autodetect --disable-avdevice --disable-avfilter --disable-swscale \
--disable-everything --enable-demuxer=asf --enable-decoder=wmav1,wmav2,wmapro,wmalossless --enable-encoder=flac --enable-muxer=flac --enable-protocol=file --enable-swresample --enable-pic"

fetch() {
  mkdir -p "$work"
  tarball=$work/ffmpeg-$VERSION.tar.xz
  if [ ! -f "$tarball" ] || ! echo "$SHA256  $tarball" | sha256sum -c - >/dev/null 2>&1; then
    curl -sSfL -o "$tarball.part" "$URL"
    mv "$tarball.part" "$tarball"
  fi
  echo "$SHA256  $tarball" | sha256sum -c - >/dev/null || { echo "NG: tarball の SHA-256 が違う"; exit 1; }
}

unpack() {   # $1 = 展開先（毎回まっさらにする）
  rm -rf "$1" && mkdir -p "$1"
  tar -xJf "$work/ffmpeg-$VERSION.tar.xz" -C "$1" --strip-components=1
  # 手を入れていないこと（changes.diff は空）。中身があればここで当てる。
  if [ -s "$here/changes.diff" ]; then (cd "$1" && patch -p1 < "$here/changes.diff"); fi
}

case "$mode" in
android)
  fetch
  ndk=${ANDROID_NDK_HOME:-${ANDROID_HOME:-/root/android-sdk}/ndk/$NDK_VERSION}
  grep -q "Pkg.Revision = $NDK_VERSION" "$ndk/source.properties" || { echo "NG: NDK $NDK_VERSION が $ndk に無い"; exit 1; }
  tc=$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin
  src=$work/src-android
  out=$work/out-android
  unpack "$src"
  rm -rf "$out"
  ARGS="--prefix=$out --target-os=android --arch=aarch64 --cpu=armv8-a --enable-cross-compile \
--cc=$tc/aarch64-linux-android$API-clang --cxx=$tc/aarch64-linux-android$API-clang++ \
--nm=$tc/llvm-nm --ar=$tc/llvm-ar --ranlib=$tc/llvm-ranlib --strip=$tc/llvm-strip \
$COMMON --extra-ldflags=-Wl,-z,max-page-size=16384"
  # shellcheck disable=SC2086
  (cd "$src" && ./configure $ARGS > "$work/configure-android.log" 2>&1) || { tail -20 "$work/configure-android.log"; exit 1; }
  (cd "$src" && make -j"$(nproc)" > "$work/make-android.log" 2>&1 && make install >> "$work/make-android.log" 2>&1) || { tail -30 "$work/make-android.log"; exit 1; }
  dest=$root/app/src/main/cpp/ffmpeg
  rm -rf "$dest" && mkdir -p "$dest/lib/arm64-v8a"
  cp -R "$out/include" "$dest/include"
  for l in avutil swresample avcodec avformat; do
    "$tc/llvm-strip" --strip-unneeded -o "$dest/lib/arm64-v8a/lib$l.so" "$out/lib/lib$l.so"
  done
  license=$(strings "$dest/lib/arm64-v8a/libavcodec.so" | sed -n 's/^libavcodec license: //p' | head -1)
  {
    echo "version=$VERSION"
    echo "url=$URL"
    echo "sha256=$SHA256"
    echo "ndk=$NDK_VERSION"
    echo "api=$API"
    echo "abi=arm64-v8a"
    echo "changes=none"
    echo "avcodec_license=$license"
    echo "configure=$(echo "$ARGS" | sed "s#$out#PREFIX#g; s#$tc/#NDK_BIN/#g" | tr -s ' ')"
    for l in avutil swresample avcodec avformat; do
      echo "lib$l.so=$(sha256sum "$dest/lib/arm64-v8a/lib$l.so" | cut -d' ' -f1)"
    done
  } > "$here/BUILD_INFO"
  echo "ok: $dest と $here/BUILD_INFO を書いた（license: $license）"
  ;;
--host)
  fetch
  src=$work/src-host
  out=$root/build/ffmpeg-host
  unpack "$src"
  rm -rf "$out"
  # shellcheck disable=SC2086
  (cd "$src" && ./configure --prefix="$out" $COMMON > "$work/configure-host.log" 2>&1) || { tail -20 "$work/configure-host.log"; exit 1; }
  (cd "$src" && make -j"$(nproc)" > "$work/make-host.log" 2>&1 && make install >> "$work/make-host.log" 2>&1) || { tail -30 "$work/make-host.log"; exit 1; }
  java_home=${JAVA_HOME:-$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")}
  cc -O2 -shared -fPIC -o "$out/libneirowma.so" "$root/app/src/main/cpp/neiro_wma.c" \
    -I"$out/include" -I"$java_home/include" -I"$java_home/include/linux" \
    -L"$out/lib" -lavformat -lavcodec -lswresample -lavutil -lm -Wl,--disable-new-dtags,-rpath,'$ORIGIN/lib'
  echo "ok: $out/libneirowma.so（HOST_WMA_JNI=$out/libneirowma.so）"
  ;;
--bundle)
  fetch
  b=$root/build/ffmpeg-source-bundle
  rm -rf "$b" && mkdir -p "$b"
  cp "$work/ffmpeg-$VERSION.tar.xz" "$here/build.sh" "$here/BUILD_INFO" "$here/changes.diff" "$here/README.md" "$b/"
  (cd "$b" && sha256sum ffmpeg-$VERSION.tar.xz build.sh BUILD_INFO changes.diff README.md > SHA256SUMS)
  echo "ok: $b"
  ls -l "$b"
  ;;
*)
  echo "使い方: sh tools/ffmpeg/build.sh [--host | --bundle]"; exit 2
  ;;
esac
