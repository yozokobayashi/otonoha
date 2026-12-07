# おとのはの FFmpeg（WMA の読み取り）

おとのは（Android の音楽プレイヤー）は、共有フォルダの WMA を端末に保存するとき FLAC（WMA Lossless と、設定に
よって WMA Pro）か M4A（AAC。ふつうの WMA と、設定によって WMA Pro）に変換するため、FFmpeg の一部（libavformat・libavcodec・libswresample・libavutil）を共有ライブラリとして組み込んでいます。
FFmpeg は GNU LGPL 2.1 以降で配布されています。ここにあるのは、その FFmpeg を同じように組み直すための材料です。

## 何を使っているか

- 元のソース: `ffmpeg-9.1.tar.xz`（<https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz>、
  SHA-256 `1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433`）。**手を入れていません**（`changes.diff` は空）。
- 組んだ環境: Android NDK r28c（28.2.13676358）、API 29、arm64-v8a。
- 構成: LGPL のまま（`--disable-gpl --disable-nonfree --disable-version3`）。読むのは ASF の入れ物と wmav1・wmav2・WMA Pro・WMA Lossless、書くのは FLAC（flac の符号器と入れ物）だけ。
  configure の全引数と、組んだ各 `.so` の SHA-256 は `BUILD_INFO`。

## 組み方

Linux（x86_64）で、NDK を `ANDROID_NDK_HOME`（または `ANDROID_HOME/ndk/28.2.13676358`）に置いて:

```sh
sh build.sh
```

`build.sh` は tarball を取得して SHA-256 を照らし、展開して configure・make・strip し、`.so` とヘッダを
アプリのソースの `app/src/main/cpp/ffmpeg/` に置き、`BUILD_INFO` を書き直します（アプリのソースの `oto-play/` から
`sh tools/ffmpeg/build.sh` として実行する作りです。材料だけで組むときは、`build.sh` の `root` を置き場所に合わせてください）。
`--host` を付けると、この機械向けに組みます（試験用）。

## 差し替え方

FFmpeg はアプリに動的にリンクしています。APK の `lib/arm64-v8a/` にある `libavformat.so`・`libavcodec.so`・
`libswresample.so`・`libavutil.so`（SONAME は版なし）を、同じ版の ABI を持つ自分で組んだものに置き換え、
APK に署名し直して入れれば、アプリはそれを使います（アプリ側の橋 `libneirowma.so` は FFmpeg の公開 API だけを呼びます）。
