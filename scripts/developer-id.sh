#!/usr/bin/env bash
# Signs a built Calm with Developer ID, has Apple notarize it, and publishes a drafted release.
#   scripts/developer-id.sh sign <Calm.app or .dmg> <folder>      # signed only, into <folder>/Calm.app
#   scripts/developer-id.sh notarize <Calm.app or .dmg> <folder>  # signed, notarized and stapled
#   scripts/developer-id.sh release <X.Y.Z>                       # the draft release.yml left, published
#
# Xcode does the signing, with the Apple account signed in to it (Xcode → Settings → Accounts). The
# certificate is Apple's cloud-managed one: its key stays with Apple, so the keychain holds nothing,
# no password is asked for, and Xcode renews it. It needs a Mac with that account, so a CI runner
# can't do it (RUNBOOK.md → Cut a release).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
team="${CALM_TEAM_ID:-47BS66A423}"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

fail() { echo "developer-id.sh: $*" >&2; exit 1; }
step() { printf '\033[1m==>\033[0m %s\n' "$*"; }
usage() { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; }

work="$(mktemp -d -t calm-developer-id)"
mounted=""
cleanup() {
  [[ -z "$mounted" ]] || hdiutil detach -quiet "$mounted" || true
  # The copies Xcode writes can end up registered with macOS, which may start any copy it knows for
  # the bundle ID (install.sh tells how an old one came back), so they are taken back first. macOS
  # knows them by their real path: $TMPDIR leads through a link.
  find "$(cd "$work" && pwd -P)" -type d -name Calm.app -prune -exec "$lsregister" -u {} \; >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

plist() { /usr/libexec/PlistBuddy -c "$1" "$2"; }

# Xcode exports archives only, and an archive is a folder with the app and a few lines about it. So
# any built Calm can be signed, the one CI built included, without building it again here.
wrap() { # <Calm.app or .dmg>
  local input="$1" app="$1" archive="$work/Calm.xcarchive" info
  if [[ "$input" == *.dmg ]]; then
    mkdir "$work/mount"
    hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$work/mount" "$input"
    mounted="$work/mount"
    app="$mounted/Calm.app"
  fi
  [[ -d "$app" ]] || fail "$input holds no Calm.app"
  mkdir -p "$archive/Products/Applications"
  ditto "$app" "$archive/Products/Applications/Calm.app"
  if [[ -n "$mounted" ]]; then
    hdiutil detach -quiet "$mounted"
    mounted=""
  fi
  app="$archive/Products/Applications/Calm.app/Contents/Info.plist"
  info="$archive/Info.plist"
  plutil -create xml1 "$info"
  plutil -insert ArchiveVersion -integer 2 "$info"
  plutil -insert CreationDate -date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$info"
  plutil -insert Name -string Calm "$info"
  plutil -insert SchemeName -string Calm "$info"
  plutil -insert ApplicationProperties -dictionary "$info"
  plutil -insert ApplicationProperties.ApplicationPath -string Applications/Calm.app "$info"
  plutil -insert ApplicationProperties.Architectures -json '["arm64"]' "$info"
  plutil -insert ApplicationProperties.CFBundleIdentifier -string "$(plist 'Print CFBundleIdentifier' "$app")" "$info"
  plutil -insert ApplicationProperties.CFBundleShortVersionString -string "$(plist 'Print CFBundleShortVersionString' "$app")" "$info"
  plutil -insert ApplicationProperties.CFBundleVersion -string "$(plist 'Print CFBundleVersion' "$app")" "$info"
  plutil -insert ApplicationProperties.SigningIdentity -string "" "$info"
  plutil -insert ApplicationProperties.Team -string "" "$info"
}

# destination: export writes the signed app, upload sends it to Apple's notary service.
export_archive() { # <export|upload> <folder>
  local options="$work/options-$1.plist" log="$work/export-$1.log"
  plutil -create xml1 "$options"
  plutil -insert method -string developer-id "$options"
  plutil -insert destination -string "$1" "$options"
  plutil -insert signingStyle -string automatic "$options"
  plutil -insert teamID -string "$team" "$options"
  if ! xcodebuild -exportArchive -archivePath "$work/Calm.xcarchive" -exportPath "$2" \
    -exportOptionsPlist "$options" -allowProvisioningUpdates >"$log" 2>&1; then
    cat "$log" >&2
    fail "Xcode couldn't sign Calm. Is the account of team $team signed in (Xcode → Settings → Accounts)?"
  fi
}

# Every program inside must be the team's, with the hardened runtime, and open to no debugger.
check_signed() { # <Calm.app>
  local app="$1" program about
  codesign --verify --deep --strict "$app"
  for program in Contents/MacOS/Calm Contents/Resources/bin/calm Contents/Resources/bin/zmx; do
    about="$(codesign -dvv --entitlements - "$app/$program" 2>&1)"
    [[ "$about" == *"Authority=Developer ID Application: "*"($team)"* ]] || fail "$program isn't signed with team $team's Developer ID"
    [[ "$about" == *"(runtime)"* ]] || fail "$program lacks the hardened runtime"
    [[ "$about" != *get-task-allow* ]] || fail "$program lets a debugger attach"
  done
}

put() { # <Calm.app> <folder>
  mkdir -p "$2"
  rm -rf "$2/Calm.app"
  ditto "$1" "$2/Calm.app"
}

sign() {
  wrap "$1"
  step "Signing with Developer ID"
  export_archive export "$work/signed"
  check_signed "$work/signed/Calm.app"
  put "$work/signed/Calm.app" "$2"
}

notarize() {
  local try log="$work/notarized.log"
  wrap "$1"
  step "Signing with Developer ID and sending to Apple"
  export_archive upload "$work/uploaded"
  # Apple mostly answers within minutes. Xcode hands the app back, stapled, once it's accepted.
  step "Waiting for Apple"
  for try in $(seq 120); do
    if xcodebuild -exportNotarizedApp -archivePath "$work/Calm.xcarchive" -exportPath "$work/notarized" >"$log" 2>&1; then
      break
    fi
    if grep -qiE 'invalid|rejected|package approval failed' "$log"; then
      cat "$log" >&2
      fail "Apple refused to notarize Calm"
    fi
    if [[ $try -eq 120 ]]; then
      cat "$log" >&2
      fail "Apple hasn't answered in 30 minutes"
    fi
    sleep 15
  done
  check_signed "$work/notarized/Calm.app"
  xcrun stapler validate -q "$work/notarized/Calm.app" || fail "the notarized app carries no ticket"
  spctl --assess --type execute "$work/notarized/Calm.app" || fail "Gatekeeper refuses the notarized app"
  put "$work/notarized/Calm.app" "$2"
}

# release.yml built and tested the tag's Calm on a clean runner and left it in a draft, signed ad
# hoc. This signs that very app, puts it back, and publishes. published.yml does what follows.
release() {
  local version="$1" dmg="Calm-$1.dmg" draft digest built
  draft="$(gh release view "v$version" --json isDraft --jq .isDraft)" || fail "GitHub has no release v$version yet (has release.yml finished?)"
  [[ "$draft" == true ]] || fail "v$version is already published"
  step "Downloading the $dmg that CI built"
  gh release download "v$version" --pattern "$dmg" --dir "$work"
  digest="$(gh release view "v$version" --json assets --jq ".assets[] | select(.name == \"$dmg\") | .digest")"
  [[ "$digest" == "sha256:$(shasum -a 256 "$work/$dmg" | cut -d' ' -f1)" ]] || fail "$dmg doesn't match GitHub's checksum"
  notarize "$work/$dmg" "$work/release"
  built="$(plist 'Print CFBundleShortVersionString' "$work/release/Calm.app/Contents/Info.plist")"
  [[ "$built" == "$version" ]] || fail "the app in $dmg says $built, not $version"
  mkdir "$work/out"
  "$root/scripts/disk-image.sh" make "$work/release/Calm.app" "Calm $version" "$work/out/$dmg" >/dev/null
  step "Publishing v$version"
  gh release upload "v$version" "$work/out/$dmg" --clobber
  gh release edit "v$version" --draft=false
}

case "${1:-}:$#" in
  sign:3 | notarize:3) "$1" "$2" "$3" ;;
  release:2) release "$2" ;;
  *) usage >&2; exit 64 ;;
esac
