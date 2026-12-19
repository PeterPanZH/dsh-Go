#!/usr/bin/env bash
# Publishes an iPhone OTA build: archive without codesigning, sign with the
# development certificate and wildcard profile already on this Mac, then lay
# out the page, manifest and IPA the way dsh.kiyotya.cn/install/ serves them.
#
# The wildcard profile carries no App Groups, so the app extensions are left
# out: signing them needs a profile with the group, which Xcode can only fetch
# with an Apple ID signed in. The app itself runs fine without them, and this
# is how 1.8.2 was shipped, so an install replaces it in place.
#
#   tooling/ios/release-ota.sh --version 1.8.3 --upload --target root@host:/dir
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
OTA="$ROOT/tooling/ios/ota"
APP="$ROOT/app"
HOST="${DSH_OTA_HOST:-dsh.kiyotya.cn}"
BASE="https://$HOST/install"
PROFILE="${DSH_IOS_PROFILE:-}"
TARGET="${DSH_OTA_TARGET:-}"
version="" skip_build=0 upload=0

die() { printf '%s\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }

while (($#)); do
  case $1 in
    --version) version=${2:?missing value}; shift 2 ;;
    --skip-build) skip_build=1; shift ;;
    --upload) upload=1; shift ;;
    --target) TARGET=${2:?missing value}; shift 2 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n $version ]] || version=$(sed -n 's/^version: \([0-9][^+]*\).*/\1/p' "$APP/pubspec.yaml")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-misaka\.[1-9][0-9]*)?$ ]] || die "bad version name: $version"
code=$(python3 "$ROOT/tooling/build_number.py")

if [[ -z $PROFILE ]]; then
  for f in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.mobileprovision; do
    name=$(security cms -D -i "$f" 2>/dev/null | plutil -extract Name raw - 2>/dev/null || true)
    [[ $name == "iOS Team Provisioning Profile: *" ]] && { PROFILE=$f; break; }
  done
fi
[[ -n $PROFILE && -f $PROFILE ]] || die "no wildcard development profile; sign in with Xcode > Settings > Accounts once"

# Staged inside the worktree so the 140 MB IPA and the temp tree live in one
# ignored directory instead of the system temp volume.
stage="${DSH_OTA_STAGE:-$ROOT/.harness-tmp/ota}"
mkdir -p "$stage"
work=$(mktemp -d "$stage/dsh-ota.XXXXXX")

if ((skip_build)); then
  [[ -d $APP/build/ios/iphoneos/Runner.app ]] || die "no archived app; run without --skip-build"
else
  say "==> building $version ($code) unsigned"
  (
    cd "$APP"
    flutter build ios --release --no-codesign \
      --build-name "${version%%-*}" --build-number "$code" \
      --dart-define="DSH_APP_VERSION=$version+$code"
  )
fi

# Extensions are skipped while copying rather than deleted afterwards: they
# carry entitlements the wildcard profile cannot grant.
mkdir -p "$work/Payload/Runner.app"
buyer="$work/Payload/Runner.app"
rsync -a --exclude PlugIns --exclude _CodeSignature \
  "$APP/build/ios/iphoneos/Runner.app/" "$buyer/"
bundle=$(plutil -extract CFBundleIdentifier raw "$buyer/Info.plist")

security cms -D -i "$PROFILE" > "$work/profile.plist"
team=$(plutil -extract TeamIdentifier.0 raw "$work/profile.plist")
python3 - "$work/profile.plist" "$work/entitlements.plist" "$team" "$bundle" <<'RIGHTS'
import plistlib, sys
profile, out, team, bundle = sys.argv[1:5]
rights = plistlib.load(open(profile, 'rb'))['Entitlements']
rights['application-identifier'] = f'{team}.{bundle}'
keep = ('application-identifier', 'com.apple.developer.team-identifier',
        'get-task-allow', 'keychain-access-groups')
plistlib.dump({k: rights[k] for k in keep if k in rights}, open(out, 'wb'))
RIGHTS

cert=$(python3 - "$work/profile.plist" <<'CERT'
import plistlib, hashlib, sys
certs = plistlib.load(open(sys.argv[1], 'rb'))['DeveloperCertificates']
print(hashlib.sha1(certs[0]).hexdigest().upper())
CERT
)
say "==> signing with $(basename "$PROFILE")"

cp "$PROFILE" "$buyer/embedded.mobileprovision"
# Nested code first: the outer signature seals theirs.
find "$buyer/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0 |
  xargs -0 -n1 codesign --force --timestamp=none --sign "$cert" >/dev/null
codesign --force --timestamp=none --sign "$cert" \
  --entitlements "$work/entitlements.plist" "$buyer"
codesign --verify --deep --strict "$buyer"

dist="$work/dist"
mkdir -p "$dist"
# AppleDouble entries become unsigned resources when iOS extracts the IPA.
ditto -c -k --norsrc --keepParent "$work/Payload" "$dist/dsh-go-$version.ipa"
python3 - "$dist/dsh-go-$version.ipa" <<'ZIP'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as archive:
    for name in archive.namelist():
        if any(part.startswith('._') or part == '__MACOSX' for part in name.split('/')):
            raise SystemExit(f'Unexpected macOS metadata in IPA: {name}')
ZIP

cp "$APP/ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" "$dist/icon.png"
notes=$(python3 "$OTA/notes.py" "$ROOT/docs/changelog.md" "$version")
python3 - "$OTA" "$dist" "$version" "$BASE" "$HOST" "$bundle" "$notes" <<'PAGES'
import sys
ota, dist, version, base, host, bundle, notes = sys.argv[1:8]
# The OTA server serves numeric manifest paths as XML.
manifest = 'manifest-' + version.replace('-misaka.', '.') + '.plist'
pages = {
    ('index.html', 'index.html'): {
        '{{VERSION}}': version,
        '{{INSTALL_URL}}': f'{base}/{manifest}',
        '{{HOST}}': host,
        '{{NOTES}}': notes,
    },
    ('manifest.plist', manifest): {
        '{{VERSION}}': version.split('-')[0],
        '{{IPA_URL}}': f'{base}/dsh-go-{version}.ipa',
        '{{BASE_URL}}': base,
        '{{BUNDLE_ID}}': bundle,
    },
}
for (source, target), values in pages.items():
    text = open(f'{ota}/{source}', encoding='utf-8').read()
    for key, value in values.items():
        text = text.replace(key, value)
    open(f'{dist}/{target}', 'w', encoding='utf-8').write(text)
PAGES

say "==> staged in $dist"
ls -lh "$dist" | tail -n +2 | awk '{print "    " $5 "\t" $9}'
say "==> sha256 $(shasum -a 256 "$dist/dsh-go-$version.ipa" | cut -d' ' -f1)"

if ((upload)); then
  [[ -n $TARGET ]] || die "--upload needs --target user@host:/path or DSH_OTA_TARGET"
  say "==> uploading to $TARGET"
  # macOS ships rsync 2.6.9, which has no --chmod D/F syntax.
  rsync -av "$dist/" "$TARGET/"
  say "==> live at $BASE/"
else
  say "==> not uploaded; nothing touched on $HOST"
  say "    staged at $dist"
fi
