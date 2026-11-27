#!/bin/sh
set -eu
app=${1:-build/IPS Lichtpult.app}
output=${2:-build/release/IPS-Lichtpult-1.2-macOS.pkg}
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
workspace=$(mktemp -d "${TMPDIR:-/tmp}/MiniSpider-pkg.XXXXXXXX")
trap 'rm -rf "$workspace"' EXIT HUP INT TERM

test -s "$app/Contents/Resources/Kurzanleitung.pdf"
architectures=$(lipo -archs "$app/Contents/MacOS/IPSLichtpult")
for cpu in arm64 x86_64; do
    case " $architectures " in *" $cpu "*) ;; *) echo "Fehlende Architektur: $cpu" >&2; exit 1;; esac
done
codesign --verify --strict --all-architectures "$app"
mkdir -p "$workspace/root" "$(dirname "$output")"
/usr/bin/ditto --norsrc --noextattr --noqtn "$app" "$workspace/root/IPS Lichtpult.app"

# Update only the per-user copy, including files removed in future releases.
# Relocation could otherwise find a separately installed or currently running copy.
pkgbuild --analyze --root "$workspace/root" "$workspace/components.plist"
/usr/bin/plutil -replace 0.BundleIsRelocatable -bool false "$workspace/components.plist"
/usr/libexec/PlistBuddy -c 'Set :0:BundleOverwriteAction upgrade' "$workspace/components.plist"
pkgbuild --root "$workspace/root" --component-plist "$workspace/components.plist" \
    --identifier de.ichpromptesongs.minispiderfx.pkg --version "$version" \
    --install-location /Applications "$workspace/Application.pkg"
cat > "$workspace/distribution.xml" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<installer-gui-script minSpecVersion="2">
  <title>IPS Lichtpult $version</title>
  <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
  <domains enable_anywhere="false" enable_currentUserHome="true" enable_localSystem="false"/>
  <volume-check><allowed-os-versions><os-version min="13.0"/></allowed-os-versions></volume-check>
  <conclusion file="Fertig.html" mime-type="text/html"/>
  <choices-outline><line choice="app"/></choices-outline>
  <choice id="app" visible="false" title="IPS Lichtpult"><pkg-ref id="de.ichpromptesongs.minispiderfx.pkg"/></choice>
  <pkg-ref id="de.ichpromptesongs.minispiderfx.pkg" version="$version" onConclusion="None">Application.pkg</pkg-ref>
</installer-gui-script>
XML
cat > "$workspace/Fertig.html" <<'HTML'
<!doctype html><html lang="de"><meta charset="UTF-8"><style>body{font:14px -apple-system,sans-serif}h2{font-size:19px}</style>
<h2>IPS Lichtpult ist installiert</h2>
<p>Öffne im Finder das Menü <b>Gehe zu → Benutzerordner</b>. Im Ordner <b>Programme</b> findest du <b>IPS Lichtpult</b>.</p>
<p>Im Startfenster der App findest du <b>Lampe verbinden</b> und die <b>Kurzanleitung</b>.</p></html>
HTML
mkdir "$workspace/resources"
mv "$workspace/Fertig.html" "$workspace/resources/"
productbuild --distribution "$workspace/distribution.xml" --resources "$workspace/resources" \
    --package-path "$workspace" "$workspace/MiniSpider.pkg"
mv -f "$workspace/MiniSpider.pkg" "$output"
