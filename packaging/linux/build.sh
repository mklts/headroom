#!/usr/bin/env bash
# Run from the repository root after cargo build --release --locked.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p dist
out=$PWD/dist
version=$(sed -n 's/^version = "\(.*\)"$/\1/p' Cargo.toml)
if [[ ${GITHUB_REF_TYPE:-} == tag ]]; then
    version=${GITHUB_REF_NAME#v}
elif [[ -n ${GITHUB_RUN_NUMBER:-} ]]; then
    version="$version+git$GITHUB_RUN_NUMBER"
fi
dpkg --validate-version "$version"
desktop-file-validate packaging/linux/headroom.desktop
install -Dm755 target/release/headroom "$work/root/usr/bin/headroom"
install -Dm644 packaging/linux/headroom.desktop "$work/root/usr/share/applications/headroom.desktop"
install -Dm644 packaging/linux/headroom.png "$work/root/usr/share/icons/hicolor/256x256/apps/headroom.png"
install -Dm644 LICENSE "$work/root/usr/share/doc/headroom/copyright"
cd "$work"
mkdir debian root/DEBIAN
cat >debian/control <<'CONTROL'
Source: headroom
Maintainer: mklts <4997065+mklts@users.noreply.github.com>

Package: headroom
Architecture: amd64
Description: Desktop monitor for memory, CPU and GPU usage
CONTROL
deps=$(dpkg-shlibdeps -O root/usr/bin/headroom | sed -n 's/^shlibs:Depends=//p')
test -n "$deps"
cat >root/DEBIAN/control <<CONTROL
Package: headroom
Version: $version
Architecture: amd64
Maintainer: mklts <4997065+mklts@users.noreply.github.com>
Section: utils
Priority: optional
Depends: $deps, libxkbcommon-x11-0, libvulkan1, libwayland-client0
Description: Desktop monitor for memory, CPU and GPU usage
CONTROL
dpkg-deb --build --root-owner-group root "$out/headroom-amd64.deb"
dpkg-deb -x "$out/headroom-amd64.deb" unpacked
unpacked/usr/bin/headroom --demo --dump > report.txt
grep '^RAM ' report.txt

mkdir Headroom.AppDir
mv root/usr Headroom.AppDir/
cd Headroom.AppDir
ln -s usr/bin/headroom AppRun
ln -s usr/share/applications/headroom.desktop headroom.desktop
ln -s usr/share/icons/hicolor/256x256/apps/headroom.png headroom.png
cd ..
curl -fsSL --retry 3 https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage -o tool
curl -fsSL --retry 3 https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 -o runtime
sha256sum -c <<'HASHES'
ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0  tool
2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d  runtime
HASHES
chmod +x tool
image="$out/Headroom-Linux-x64.AppImage"
ARCH=x86_64 ./tool --appimage-extract-and-run --runtime-file "$work/runtime" Headroom.AppDir "$image"
"$image" --appimage-extract-and-run --demo --dump > report.txt
grep '^RAM ' report.txt
