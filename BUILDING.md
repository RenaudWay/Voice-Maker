# Building Voice Maker

You need an Apple Silicon Mac with the Xcode command line tools (`xcode-select --install`) and CMake.

## 1. Build eSpeak NG 1.52.0

Voice Maker includes eSpeak NG, built from the official source:

- Source: https://github.com/espeak-ng/espeak-ng/archive/refs/tags/1.52.0.tar.gz
- SHA-256: `bb4338102ff3b49a81423da8a1a158b420124b055b60fa76cfb4b18677130a23`

Unpack it, then from inside the eSpeak NG folder:

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0 -DCMAKE_OSX_ARCHITECTURES=arm64 -DUSE_LIBPCAUDIO=OFF -DUSE_MBROLA=OFF -DUSE_LIBSONIC=OFF -DBUILD_SHARED_LIBS=OFF -DESPEAK_BUILD_MANPAGES=OFF -DCMAKE_INSTALL_PREFIX="$PWD/install"
cmake --build build -j8 && cmake --install build
```

Copy the results into this project's `espeak/` folder:

```bash
cp install/bin/espeak-ng <voice-maker>/espeak/
cp -R install/share/espeak-ng-data <voice-maker>/espeak/
```

## 2. Build the vm-speak helper

`vm-speak.c` makes the WAV file and reports when each word is spoken, so the app can light up the words.
From inside the eSpeak NG folder:

```bash
clang -O2 -arch arm64 -mmacosx-version-min=12.0 -Iinstall/include <voice-maker>/vm-speak.c build/src/libespeak-ng/libespeak-ng.a build/src/speechPlayer/libspeechPlayer.a build/src/ucd-tools/libucd.a -lc++ -o <voice-maker>/espeak/vm-speak
```

## 3. Build the app

```bash
./build.sh <output folder>
```

This makes `<output folder>/Voice Maker.app`, signed for local use (ad-hoc). It uses only libraries built into macOS 12 and later, so it needs nothing else installed.

To share it, zip it:

```bash
ditto -c -k --keepParent "<output folder>/Voice Maker.app" "Voice Maker.zip"
```

## Other parts

- `icon/make_icon.py` draws the app icon (`python3 icon/make_icon.py`).
- `guide/guide.html` is the PDF guide; `guide/build-guide.sh` prints it with Google Chrome.
- Self-test: `"Voice Maker.app/Contents/MacOS/Voice Maker" --self-test <folder>` types a line, plays it, saves WAV and AIFF into the folder, prints the results and quits.
