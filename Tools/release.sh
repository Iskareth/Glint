#!/bin/bash
#  Tools/release.sh — build Glint, verify it and put it in a DMG: the private
#  beta by default (PLAN §4.11; M6b), a public release with --public (M7).
#  docs/RELEASING.md is the owner's checklist around the public release.
#
#  Usage:  Tools/release.sh                     the beta: Apple Development, not notarized
#          Tools/release.sh --public            Developer ID, notarized, with the appcast,
#                                               the SBOM and the cask (RELEASING step 9)
#          Tools/release.sh --public --fallback-signing
#                                               only after the export was refused (step 9)
#
#  The beta, in order, stopping at the first failure:
#
#    1. `xcodegen generate`, then a Release build of the Glint scheme for
#       generic macOS into build/DerivedData, under a 30-minute watchdog. A
#       timeout is reported and never retried. The build is given
#       `GLINT_SPARKLE_PUBLIC_KEY=` on the command line, so a beta carries no
#       update key whatever project.yml holds (RELEASING step 5 commits the
#       owner's): the built Info.plist's SUPublicEDKey must be empty or
#       absent — `UpdatePolicy` then never starts the updater — or nothing is
#       packaged. Only --public builds carry the key.
#    2. Verifies the built app and the practice helper inside it:
#       `codesign --verify --deep --strict`; the signing authority (`codesign
#       -dvv`) and the identities in the keychain (`security find-identity`),
#       with any email address printed as <email>; `lipo -archs`, which must
#       list arm64 for both — the beta Macs are Apple silicon; a warning if
#       either carries an embedded provisioning profile; every code item the
#       public release verifies (`code_items`: Sparkle's helpers too, once
#       Sparkle is in), with its signing or "not in this build", and a warning
#       for any Mach-O file that is no item's executable; and each item's
#       entitlements, with a warning when one is debuggable
#       (`get-task-allow`, which an Apple Development signature brings and
#       notarization refuses — OWNER-CHECKS 256).
#    3. Packages the app with plain `hdiutil create -format UDZO` into
#       build/Glint-<version>-<short sha>.dmg (`-dirty` added, and what
#       differs listed, when the tree is not that commit — an untracked
#       file included, since it is compiled in), mounts the image
#       read-only, verifies the app inside it the same way, and detaches it.
#    4. Deletes build/DerivedData and the staging folder: the disk is tight.
#       The DMG stays in build/, which git ignores.
#
#  The public release (--public), in order, stopping at the first failure:
#
#    0. Refuses before building — exit 2, one sentence per refusal, each
#       naming the RELEASING step that answers it — unless the tree is clean;
#       project.yml sets one MARKETING_VERSION, x.y.z, and one
#       CURRENT_PROJECT_VERSION, a whole number above the highest
#       sparkle:version in build/appcast/appcast.xml (no appcast only for
#       1.0.0), and build/appcast/ holds no image or other archive beside it
#       — generate_appcast would move every earlier release whose image it
#       found there to this release's download folder; CHANGELOG.md has a
#       section for the version, with no links and nothing but paragraphs,
#       headings and top-level `- ` items (unkept_lines), under a heading
#       dated a day the calendar has and not after today,
#       `## [x.y.z] - YYYY-MM-DD`;
#       GLINT_RELEASE_TEAM is a team ID; exactly one `Developer ID
#       Application` identity of that team is listed (`security find-identity
#       -v -p codesigning`); GLINT_NOTARY_PROFILE names a notarytool profile
#       (named, not looked up — looking it up would read the keychain); and
#       project.yml's GLINT_SPARKLE_PUBLIC_KEY decodes to 32 bytes.
#    1. `xcodegen generate`; `xcodebuild archive` with the project's own
#       signing into build/Glint-<version>.xcarchive (kept: its dSYMs
#       symbolicate crash reports), under the watchdog; then Tools/sbom.sh,
#       which writes the SBOM and fails when a resolved package is not the
#       revision ARCHITECTURE records — before anything is signed or sent.
#    2. `xcodebuild -exportArchive` with Tools/ExportOptions-developer-id.plist
#       and the team: Xcode re-signs everything with Developer ID, Sparkle's
#       helpers included, keeps the hardened runtime and strips
#       get-task-allow (Sparkle's and Apple's documentation). No
#       -allowProvisioningUpdates. With --fallback-signing instead: the
#       archive is signed with Developer ID and a secure timestamp from the
#       command line (project.yml is never edited), then Sparkle's helpers
#       inside out in Sparkle's documented order and the app last — never
#       with --deep.
#    3. Verifies every code item — Developer ID Application of the team, the
#       hardened runtime (`flags=…(runtime)`), a secure `Timestamp=` and no
#       `Signed Time=`, not debuggable, arm64 and x86_64 — and that no other
#       Mach-O file is inside; then the built Info.plist's Sparkle keys and
#       both bundles' versions.
#    4. Notarizes the app (a `ditto` zip, `notarytool submit --wait`, under a
#       one-hour watchdog) and staples it; packages it as the beta does into
#       build/Glint-<version>.dmg; signs the image with Developer ID and a
#       secure timestamp, notarizes and staples it; Gatekeeper's assessment
#       of the image and of the app inside it must say `source=Notarized
#       Developer ID`.
#    5. The appcast, before the cleanup, because Sparkle's tools are inside
#       build/DerivedData: the DMG and the release notes (CHANGELOG's
#       section as plain text, Glint-<version>.txt) into build/appcast/, then
#       Sparkle's generate_appcast with the release's download prefix and
#       the notes embedded; the item, its EdDSA signature, every earlier
#       item's address — its own release's — and the feed's own signature
#       checked — the block Sparkle reads, found from the end as Sparkle
#       finds it, its length the bytes before it. A failure from here leaves
#       an appcast that lists the build, and says to put the published one
#       back and remove the image before running again.
#    6. Deletes build/DerivedData, the staging and export folders, and prints
#       the DMG's SHA-256 and Tools/homebrew/glint.rb filled in.
#
#  What it never does: edit project.yml or any signing setting; ask for,
#  read, print or store a credential — notarytool finds the profile it is
#  named, and generate_appcast the EdDSA key, in the keychain themselves, and
#  `security` is only asked to list identities; make or export a key; run
#  `osascript`, `open` or `create-dmg` (it drives Finder through AppleScript
#  and raises an Automation prompt); ask Gatekeeper for anything but an
#  assessment; launch the built app or the helper; push, tag, upload to
#  GitHub or publish anything.
#
#  Exit: 0 done and verified, 1 a step failed, 2 refused before building,
#  3 a watchdog fired (never retried), 64 a usage error.
set -euo pipefail

# Every tool comes from a variable, so the tests run each step on stand-ins:
# `ReleaseStubs` refuses to call anything until each of these resolves inside
# its own folder (once the Developer ID certificate is installed, a real
# signing call raises a keychain dialog and a real notarytool uploads).
XCRUN="${XCRUN:-xcrun}"
XCODEBUILD="${XCODEBUILD:-xcodebuild}"
XCODEGEN="${XCODEGEN:-xcodegen}"
CODESIGN="${CODESIGN:-codesign}"
SECURITY="${SECURITY:-security}"
SPCTL="${SPCTL:-spctl}"
HDIUTIL="${HDIUTIL:-hdiutil}"
DITTO="${DITTO:-ditto}"
LIPO="${LIPO:-lipo}"
PLUTIL="${PLUTIL:-plutil}"
PLISTBUDDY="${PLISTBUDDY:-/usr/libexec/PlistBuddy}"
SHASUM="${SHASUM:-shasum}"
SBOM_SH="${SBOM_SH:-Tools/sbom.sh}"
# Where SwiftPM puts Sparkle's tools beside its checkouts (Sparkle's
# documentation: `../artifacts/sparkle/Sparkle/bin/`).
GENERATE_APPCAST="${GENERATE_APPCAST:-build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast}"

# The feed Glint's Info.plist names (lane U's `UpdateEndpoints.appcast`), and
# where GitHub serves a release's files.
APPCAST_URL="https://iskareth.github.io/glint/appcast.xml"
RELEASES_URL="https://github.com/Iskareth/glint/releases/download"

# Lane U's Sparkle keys in Glint's Info.plist, exactly: no silent install, no
# check Glint did not ask for, no system profile, the update and the feed
# verified, a feed the key did not sign never acted on however long it
# fails, no JavaScript in the release notes. `true`/`false` is a boolean,
# digits an integer, `absent` absent — the types project.yml writes.
# ReleaseFilesTests [Core] holds this list to project.yml's Glint `SU` keys,
# key for key, value for value and type for type: change one, change both.
SPARKLE_KEYS="SUEnableSystemProfiling=false SUAutomaticallyUpdate=false SUAllowsAutomaticUpdates=false
SUEnableAutomaticChecks=false SUVerifyUpdateBeforeExtraction=true SURequireSignedFeed=true
SUSignedFeedFailureExpirationInterval=0 SUEnableJavaScript=absent"

WATCHDOG_SECONDS=1800
NOTARY_WATCHDOG_SECONDS=3600

MOUNT=""
REFUSALS=0
RELEASE_VERSION=""
RELEASE_BUILD=""
IDENTITY=""

redact() { sed -E 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]+/<email>/g'; }
step() { printf '\n== %s\n' "$*"; }
fail() { printf 'release: %s\n' "$*" >&2; exit 1; }
refuse() {
    printf 'release: refused: %s\n' "$*" >&2
    REFUSALS=$((REFUSALS + 1))
}

usage() {
    printf 'usage: Tools/release.sh [--public [--fallback-signing]]\n'
    printf '  no flag      the private beta (docs/BETA.md)\n'
    printf '  --public     a public release (docs/RELEASING.md step 9)\n'
}

set_paths() {
    ROOT="$1"
    BUILD="$ROOT/build"
    DERIVED="$BUILD/DerivedData"
    STAGING="$BUILD/dmg-staging"
    EXPORT="$BUILD/export"
    APPCAST_DIR="$BUILD/appcast"
}

# Runs the rest of the arguments with an alarm of `$1` seconds, which the
# tool inherits across `exec`. Its status: 142 when the alarm fired
# (SIGALRM), 127 — said on stderr — when the tool could not be started, the
# tool's own otherwise. A failed `exec` returns to perl, which would end
# with 0 and pass a step that never ran; the block form never asks a shell.
timed() {
    local seconds="$1"
    shift
    perl -e 'alarm shift; exec { $ARGV[0] } @ARGV or do { print STDERR "release: cannot run $ARGV[0]: $!\n"; exit 127 }' \
        "$seconds" "$@"
}

# `timed`, and exit 3 when the alarm fires; the tool's own status otherwise.
watchdog() {
    local seconds="$1" status=0
    shift
    timed "$seconds" "$@" || status=$?
    if [ "$status" -eq 142 ]; then
        printf 'release: %s did not finish within %s s; not retried\n' "$(basename "$1")" "$seconds" >&2
        exit 3
    fi
    return "$status"
}

# `codesign --verify --deep --strict` on a bundle, its words printed either
# way, the script stopped when it fails. Verification only: Sparkle's
# documentation warns against --deep when signing, never when verifying.
verify() {
    local out
    if out="$("$CODESIGN" --verify --deep --strict --verbose=2 "$1" 2>&1)"; then
        printf '%s\n' "$out" | redact | sed 's/^/  /'
    else
        printf '%s\n' "$out" | redact | sed 's/^/  /' >&2
        fail "the signature of $(basename "$1") does not verify"
    fi
}

cleanup() {
    if [ -n "$MOUNT" ] && [ -d "$MOUNT" ]; then
        "$HDIUTIL" detach "$MOUNT" -quiet >/dev/null 2>&1 || "$HDIUTIL" detach "$MOUNT" -force -quiet >/dev/null 2>&1 || true
        rmdir "$MOUNT" 2>/dev/null || true
    fi
}

# The DMG name's suffix: `-dirty` when the tree is not exactly HEAD — a
# tracked change, or an untracked file git does not ignore. Untracked files
# count because every source folder is compiled whole (project.yml takes App/
# and Practice/ entire, SwiftPM every file under Sources/): a new file there
# is in the build but not in the commit the name gives. Ignored files never
# are, and never count (build/, .build/, the generated project, *.local.*).
tree_suffix() {
    if [ -n "$(git status --porcelain)" ]; then printf '%s' '-dirty'; fi
}

# Whether an entitlements plist (its text) grants
# `com.apple.security.get-task-allow`: Xcode adds it when it signs with a
# development identity — Apple Development, the beta's — so a debugger can
# attach, and notarization refuses a binary that carries it.
debuggable() {
    printf '%s' "$1" | "$PLUTIL" -convert json -o - - 2>/dev/null | grep -q '"com\.apple\.security\.get-task-allow":true'
}

# A bundle's entitlements, printed, and a warning when it is debuggable.
# Leaving get-task-allow out of the beta (CODE_SIGN_INJECT_BASE_ENTITLEMENTS)
# is a signing setting: the owner's to change, never this script's.
entitlements() {
    local bundle="$1" name plist
    name="$(basename "$bundle")"
    plist="$("$CODESIGN" -d --entitlements - --xml "$bundle" 2>/dev/null)" ||
        fail "could not read the entitlements of $name"
    if [ -z "$plist" ]; then
        printf '  %s: none\n' "$name"
        return 0
    fi
    printf '  %s:\n' "$name"
    printf '%s' "$plist" | "$PLUTIL" -p - | sed 's/^/    /'
    if debuggable "$plist"; then
        printf 'warning: %s is debuggable (com.apple.security.get-task-allow): a development-signed build, which notarization refuses\n' "$name"
    fi
}

# MARK: - The code inside Glint.app

# Every item inside Glint.app that is signed on its own, outermost first:
# the app, the practice helper (M6a), and Sparkle's framework with the
# helpers Sparkle's documentation names — Autoupdate, Updater.app and the two
# XPC services. One per line.
code_items() {
    local app="$1" sparkle="$1/Contents/Frameworks/Sparkle.framework"
    printf '%s\n' \
        "$app" \
        "$app/Contents/Helpers/Glint Practice.app" \
        "$sparkle" \
        "$sparkle/Versions/B/Autoupdate" \
        "$sparkle/Versions/B/Updater.app" \
        "$sparkle/Versions/B/XPCServices/Installer.xpc" \
        "$sparkle/Versions/B/XPCServices/Downloader.xpc"
}

# An item's executable: a bare executable is its own; a framework's is
# `Versions/B/<name>`; a bundle's is its Info.plist's CFBundleExecutable.
code_binary() {
    local item="$1" name
    if [ -f "$item" ]; then
        printf '%s\n' "$item"
        return 0
    fi
    case "$item" in
        *.framework) printf '%s/Versions/B/%s\n' "$item" "$(basename "$item" .framework)" ;;
        *)
            name="$("$PLISTBUDDY" -c 'Print :CFBundleExecutable' "$item/Contents/Info.plist" 2>/dev/null)" || return 1
            printf '%s/Contents/MacOS/%s\n' "$item" "$name"
            ;;
    esac
}

# How an item is named in what the script prints: the app by its name, the
# rest by their path inside it.
item_label() {
    if [ "$2" = "$1" ]; then basename "$1"; else printf '%s\n' "${2#"$1/"}"; fi
}

# Every Mach-O file inside APP that is no code item's executable, one per
# line; 1 when there is one. A nested binary nobody verifies is one that
# notarization may refuse, or one that was never meant to ship.
unexpected_code() {
    local app="$1" expected="" item binary file found=0
    while IFS= read -r item; do
        if [ -e "$item" ] && binary="$(code_binary "$item")"; then expected="$expected$binary"$'\n'; fi
    done < <(code_items "$app")
    while IFS= read -r file; do
        if file -b "$file" | grep -q '^Mach-O'; then
            if ! printf '%s' "$expected" | grep -qxF "$file"; then
                printf '%s\n' "$file"
                found=1
            fi
        fi
    done < <(find "$app" -type f)
    [ "$found" -eq 0 ]
}

# What the public release verifies, item by item, as this build has it: each
# item's signing or "not in this build", then any code no item names. The
# beta prints it so the list can be checked against a real bundle.
nested_code() {
    local app="$1" item extra
    while IFS= read -r item; do
        if [ -e "$item" ]; then
            printf '  %s:\n' "$(item_label "$app" "$item")"
            "$CODESIGN" -dvv "$item" 2>&1 | grep -E '^(Identifier|Authority|TeamIdentifier|Timestamp|Signed Time)=' |
                redact | sed 's/^/    /' || true
        else
            printf '  %s: not in this build\n' "$(item_label "$app" "$item")"
        fi
    done < <(code_items "$app")
    if extra="$(unexpected_code "$app")"; then
        printf '  no other code\n'
    else
        printf 'warning: code no item names, which the public release refuses:\n'
        printf '%s\n' "$extra" | sed 's/^/  /'
    fi
}

# MARK: - Packaging

# The app and an Applications link, in a plain `hdiutil` UDZO image — the
# format owner check 272 decides; Sparkle recommends APFS with lzfse.
make_dmg() {
    local app="$1" dmg="$2" volume="$3"
    rm -rf "$STAGING"
    mkdir -p "$STAGING"
    "$DITTO" "$app" "$STAGING/Glint.app"
    ln -s /Applications "$STAGING/Applications"
    "$HDIUTIL" create -volname "$volume" -srcfolder "$STAGING" -format UDZO -ov "$dmg" -quiet
}

attach_image() {
    MOUNT="$(mktemp -d "$BUILD/dmg-mount.XXXXXX")"
    "$HDIUTIL" attach "$1" -nobrowse -noautoopen -readonly -mountpoint "$MOUNT" -quiet
}

detach_image() {
    "$HDIUTIL" detach "$MOUNT" -quiet
    rmdir "$MOUNT"
    MOUNT=""
}

# MARK: - The beta

# The built Info.plist's SUPublicEDKey must be empty or absent: then
# UpdatePolicy refuses (`noPublicKey`) and the beta never contacts anything.
# Read from the product, not argued from the command line. PlistBuddy's
# Print fails only for an absent key and prints any other value, which is
# then refused; `plutil -extract … raw -expect string` fails alike for an
# absent key and for one of another type.
beta_has_no_key() {
    local plist="$1" key
    if ! key="$("$PLISTBUDDY" -c 'Print :SUPublicEDKey' "$plist" 2>/dev/null)"; then
        printf '  SUPublicEDKey: absent — the updater never starts in this build\n'
    elif [ -z "$key" ]; then
        printf '  SUPublicEDKey: empty — the updater never starts in this build\n'
    else
        fail "the beta's Info.plist carries the update key $key, and a beta must carry none — it would start the updater; nothing was packaged"
    fi
}

beta_main() {
    local status=0 binary archs bundle item size
    trap cleanup EXIT

    SHA="$(git rev-parse --short HEAD)"
    DIRTY="$(tree_suffix)"
    if [ -n "$DIRTY" ]; then
        printf 'note: the tree is not %s, so the DMG is named %s%s; what differs:\n' "$SHA" "$SHA" "$DIRTY"
        git status --porcelain | sed 's/^/  /'
    fi

    step "generating the project"
    "$XCODEGEN" generate >/dev/null

    # The update key blanked: a setting on the command line overrides the
    # Glint target's Release value, so a beta carries no key — whatever
    # project.yml holds once the owner has pasted his (RELEASING step 5) —
    # and never starts the updater. Only --public builds carry the key.
    step "building Release with no update key (watchdog ${WATCHDOG_SECONDS} s)"
    mkdir -p "$BUILD"
    watchdog "$WATCHDOG_SECONDS" "$XCODEBUILD" build -scheme Glint -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" -quiet GLINT_SPARKLE_PUBLIC_KEY= || status=$?
    [ "$status" -eq 0 ] || fail "xcodebuild failed (exit $status) — if it is signing, report it; project.yml's signing is not touched here"

    APP="$DERIVED/Build/Products/Release/Glint.app"
    HELPER="$APP/Contents/Helpers/Glint Practice.app"
    [ -d "$APP" ] || fail "no app at $APP"
    [ -d "$HELPER" ] || fail "no practice helper at $HELPER"

    VERSION="$("$PLISTBUDDY" -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
    BUNDLE_ID="$("$PLISTBUDDY" -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
    DMG="$BUILD/Glint-$VERSION-$SHA$DIRTY.dmg"

    step "the update key"
    beta_has_no_key "$APP/Contents/Info.plist"

    step "verifying signatures"
    verify "$APP"
    verify "$HELPER"
    printf 'signing of %s (%s):\n' "$(basename "$APP")" "$BUNDLE_ID"
    "$CODESIGN" -dvv "$APP" 2>&1 | grep -E '^(Authority|TeamIdentifier|Identifier|Runtime Version|Format)=' | redact | sed 's/^/  /'
    printf 'signing of %s:\n' "$(basename "$HELPER")"
    "$CODESIGN" -dvv "$HELPER" 2>&1 | grep -E '^(Authority|TeamIdentifier|Identifier)=' | redact | sed 's/^/  /'
    printf 'code-signing identities in the keychain:\n'
    "$SECURITY" find-identity -v -p codesigning | redact | sed 's/^/  /'

    step "architectures"
    for binary in "$APP/Contents/MacOS/Glint" "$HELPER/Contents/MacOS/Glint Practice"; do
        archs="$("$LIPO" -archs "$binary")"
        printf '  %s: %s\n' "$(basename "$binary")" "$archs"
        case " $archs " in
            *" arm64 "*) ;;
            *) fail "$(basename "$binary") has no arm64 slice ($archs): the beta Macs are Apple silicon" ;;
        esac
    done

    for bundle in "$APP" "$HELPER"; do
        if [ -e "$bundle/Contents/embedded.provisionprofile" ]; then
            printf 'warning: %s carries an embedded provisioning profile\n' "$(basename "$bundle")"
        fi
    done

    step "nested code"
    nested_code "$APP"

    step "entitlements"
    while IFS= read -r item; do
        if [ -e "$item" ]; then entitlements "$item"; fi
    done < <(code_items "$APP")

    step "packaging $(basename "$DMG")"
    make_dmg "$APP" "$DMG" "Glint $VERSION"

    step "verifying the app inside the image"
    attach_image "$DMG"
    verify "$MOUNT/Glint.app"
    verify "$MOUNT/Glint.app/Contents/Helpers/Glint Practice.app"
    detach_image

    step "cleaning up"
    rm -rf "$DERIVED" "$STAGING"

    size="$(du -h "$DMG" | cut -f1)"
    printf '\npackaged: %s (%s)\n' "${DMG#"$ROOT/"}" "$size"
    printf 'not notarized: testers open it with Privacy & Security › Open Anyway (docs/BETA.md)\n'
}

# MARK: - The public release's refusals

# The value of `NAME:` in project.yml — set on exactly one line, which is not
# a comment — with its quotes and any trailing comment taken off; nothing
# and 1 otherwise.
project_setting() {
    local name="$1" file="${2:-$ROOT/project.yml}" lines value
    lines="$(grep -E "^[[:space:]]*$name:" "$file" 2>/dev/null || true)"
    if [ -z "$lines" ] || [ "$(printf '%s\n' "$lines" | wc -l | tr -d ' ')" != 1 ]; then return 1; fi
    value="$(printf '%s' "${lines#*:}" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+#.*$//; s/[[:space:]]+$//')"
    case "$value" in
        \"*\") value="${value#\"}"; value="${value%\"}" ;;
        \'*\') value="${value#\'}"; value="${value%\'}" ;;
    esac
    printf '%s\n' "$value"
}

# The highest sparkle:version an appcast lists — the element generate_appcast
# writes, or the older enclosure attribute — or 0 when it lists none. 1, with
# the value printed, when one is not a whole number.
highest_appcast_version() {
    local appcast="$1" value highest=0
    while IFS= read -r value; do
        value="$(printf '%s' "$value" | tr -d '[:space:]')"
        case "$value" in
            '' | *[!0-9]*)
                printf '%s\n' "$value"
                return 1
                ;;
        esac
        if [ "$value" -gt "$highest" ]; then highest="$value"; fi
    done < <(grep -oE '<sparkle:version>[^<]*</sparkle:version>|sparkle:version="[^"]*"' "$appcast" |
        sed -E 's#^<sparkle:version>##; s#</sparkle:version>$##; s#^sparkle:version="##; s#"$##')
    printf '%s\n' "$highest"
}

# CHANGELOG's section for VERSION as it is written: the lines after its `##
# [VERSION]` heading, up to the next `## `. Nothing when there is none.
changelog_section() {
    awk -v head="## [$1]" '
        /^## / {
            if (inside) exit
            if (substr($0, 1, length(head)) == head) { inside = 1; next }
        }
        inside { print }
    ' "$2"
}

# The lines of VERSION's section the plain-text notes cannot keep, one each.
# release_notes knows paragraphs, headings and top-level `- ` items with
# their wrapped lines, and joins any other line to the one before it: a `*`,
# `+` or numbered item, a nested item, a code fence, a quote, a table row,
# a rule or underline, or an HTML tag would come out run together in the
# update window, with no warning (the M7 review, round 2).
unkept_lines() {
    changelog_section "$1" "$2" | grep -E \
        -e '^[[:space:]]*([*+]|[0-9]+[.)])([[:space:]]|$)' \
        -e '^[[:space:]]+-([[:space:]]|$)' \
        -e '^[[:space:]]*(```|~~~|>|[|]|<[A-Za-z!/])' \
        -e '^[[:space:]]*[-=*_]([[:space:]]*[-=*_])*[[:space:]]*$' || true
}

# CHANGELOG's section for VERSION — from `## [VERSION]` to the next `## ` —
# as the plain text Sparkle shows: one line per paragraph and per `- ` item,
# since CHANGELOG wraps at about 100 columns and Sparkle's plain-text view
# keeps every newline and wraps again at its own width, which broke each
# item mid-sentence (the M7 review); a heading on a line of its own, `###
# Added` becoming `Added`; bold and code marks gone; blank lines at either
# end gone. The same text is the GitHub release's notes. Nothing and 1 when
# the section is missing or empty. It knows nothing else: what unkept_lines
# prints it would run into the line before, so --public refuses it.
release_notes() {
    local version="$1" file="$2" text
    [ -f "$file" ] || return 1
    text="$(changelog_section "$version" "$file" | awk '
        function flush() { if (buf != "") print buf; buf = "" }
        { sub(/[[:space:]]+$/, "") }
        /^$/ { flush(); print ""; next }
        /^#+[[:space:]]/ { flush(); print; next }
        /^- / { flush(); buf = $0; next }
        { sub(/^[[:space:]]+/, ""); buf = (buf == "") ? $0 : buf " " $0 }
        END { flush() }
    ' | sed -E 's/^#{1,6}[[:space:]]+//; s/\*\*|__|`//g' |
        awk 'NF { for (i = 0; i < blanks; i++) print ""; print; started = 1; blanks = 0; next } started { blanks++ }')"
    [ -n "$text" ] || return 1
    printf '%s\n' "$text"
}

# Whether a key is the base64 of exactly 32 bytes — an Ed25519 public key,
# what Sparkle's SUPublicEDKey holds. That is one shape only: ten groups of
# four characters for 30 bytes, then three and one `=` for the last two —
# so the shape is the decoding, and nothing lenient decodes it first.
decodes_to_32_bytes() {
    [[ "$1" =~ ^[A-Za-z0-9+/]{43}=$ ]]
}

# The valid `Developer ID Application` identities whose team matches the
# pattern TEAM, one `HASH NAME` line each. `security find-identity` lists the
# certificates that have a private key; it reads no secret and asks nothing.
developer_id_identities() {
    "$SECURITY" find-identity -v -p codesigning 2>/dev/null |
        sed -nE 's/^[[:space:]]*[0-9]+\)[[:space:]]+([0-9A-F]{40})[[:space:]]+"(Developer ID Application: .* \('"$1"'\))"[[:space:]]*$/\1 \2/p'
}

check_clean_tree() {
    local changes
    if ! changes="$(git status --porcelain 2>&1)"; then
        refuse "git cannot read the tree ($changes)"
        return 0
    fi
    if [ -n "$changes" ]; then
        refuse "the tree is not clean, and a public build is exactly one commit: commit or remove what differs (docs/RELEASING.md step 7)"
        printf '%s\n' "$changes" | sed 's/^/  /' >&2
    fi
}

check_versions() {
    local marketing build highest appcast="$APPCAST_DIR/appcast.xml"
    if ! marketing="$(project_setting MARKETING_VERSION)"; then
        refuse "project.yml must set MARKETING_VERSION exactly once, in settings.base (docs/RELEASING.md step 7)"
        marketing=""
    elif ! [[ "$marketing" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        refuse "MARKETING_VERSION is \"$marketing\", and a release is numbered x.y.z (docs/RELEASING.md step 7)"
        marketing=""
    fi
    if ! build="$(project_setting CURRENT_PROJECT_VERSION)"; then
        refuse "project.yml must set CURRENT_PROJECT_VERSION exactly once, in settings.base (docs/RELEASING.md step 7)"
        build=""
    elif ! [[ "$build" =~ ^[1-9][0-9]*$ ]]; then
        refuse "CURRENT_PROJECT_VERSION is \"$build\", and Sparkle compares it, so it must be a whole number (docs/RELEASING.md step 7)"
        build=""
    fi
    if [ -f "$appcast" ]; then
        if ! highest="$(highest_appcast_version "$appcast")"; then
            refuse "build/appcast/appcast.xml lists a sparkle:version that is not a whole number (\"$highest\"): put the published appcast there unedited (docs/RELEASING.md step 8)"
        elif [ -n "$build" ] && [ "$build" -le "$highest" ]; then
            refuse "CURRENT_PROJECT_VERSION $build is not above $highest, the newest build the published appcast lists, so Sparkle would offer nothing: raise it (docs/RELEASING.md step 7)"
        fi
    elif [ -n "$marketing" ] && [ "$marketing" != 1.0.0 ]; then
        refuse "there is no build/appcast/appcast.xml, and every release after 1.0.0 is checked against the published one: put it there (docs/RELEASING.md step 8)"
    fi
    RELEASE_VERSION="$marketing"
    RELEASE_BUILD="$build"
}

# build/appcast/ holds the published appcast and nothing generate_appcast
# reads as an update. Sparkle 2.10.0's generate_appcast gives every archive in
# the folder this release's --download-url-prefix (Appcast.swift) and
# rewrites the published item of each one it finds (FeedXML.swift), so an
# earlier release's image left there would point that release's item at
# this release's download folder, where the image is not. It reads as an
# update every file not starting with `.` whose extension is one of
# Unarchive.swift's; notes (.txt), hidden files, folders and unused deltas
# it reads as none. One consequence: no delta updates, which come only from
# earlier images in the same folder.
check_appcast_folder() {
    local file name found=""
    [ -d "$APPCAST_DIR" ] || return 0
    while IFS= read -r file; do
        name="$(basename "$file")"
        case "$name" in
            .*) ;;
            *.zip | *.tar | *.gz | *.tgz | *.bz2 | *.tbz | *.xz | *.txz | *.lzma | *.dmg | *.aar | *.yaa)
                if [ -f "$file" ]; then found="${found:+$found and }$name"; fi
                ;;
        esac
    done < <(find "$APPCAST_DIR" -mindepth 1 -maxdepth 1 | LC_ALL=C sort)
    if [ -n "$found" ]; then
        refuse "build/appcast/ holds $found besides the published appcast.xml, and generate_appcast would point every earlier release there at this release's download folder: leave only appcast.xml (docs/RELEASING.md step 8)"
    fi
}

# CHANGELOG's heading line for VERSION — the line release_notes starts the
# section at — or nothing and 1.
release_heading() {
    awk -v head="## [$1]" '
        /^## / && substr($0, 1, length(head)) == head { print; found = 1; exit }
        END { exit !found }
    ' "$2"
}

# The section must exist, have no link and no line the plain-text notes
# cannot keep (unkept_lines), and be dated: `## [x.y.z] - YYYY-MM-DD`
# (RELEASING step 7), a day the calendar has and not one after today. The
# heading is not in the notes, so nothing else sees one still saying
# `Unreleased`; and dating it after the build would tag a commit the SBOM
# does not record. BSD date reads 2026-02-31 as 3 March, and no year 0 at
# all, so a real day is one it gives back unchanged.
check_release_notes() {
    local notes unkept heading dated today
    [ -n "$RELEASE_VERSION" ] || return 0
    if ! notes="$(release_notes "$RELEASE_VERSION" "$ROOT/CHANGELOG.md")"; then
        refuse "CHANGELOG.md has no section \"## [$RELEASE_VERSION]\" with text in it, and the release notes are made from it (docs/RELEASING.md step 7)"
        return 0
    fi
    if printf '%s\n' "$notes" | grep -qE '\]\(|\]\[|<https?:|://'; then
        refuse "CHANGELOG.md's section for $RELEASE_VERSION has a link or a URL, and Sparkle shows the notes as plain text: write it without (docs/RELEASING.md step 7)"
    fi
    unkept="$(unkept_lines "$RELEASE_VERSION" "$ROOT/CHANGELOG.md")"
    if [ -n "$unkept" ]; then
        refuse "CHANGELOG.md's section for $RELEASE_VERSION has \"${unkept%%$'\n'*}\", and the plain-text notes keep only paragraphs, headings and top-level \"- \" items, running anything else into the line before it: write it as one of those (docs/RELEASING.md step 7)"
    fi
    heading="$(release_heading "$RELEASE_VERSION" "$ROOT/CHANGELOG.md")" || heading=""
    dated="${heading#"## [$RELEASE_VERSION]"}"
    if ! [[ "$dated" =~ ^\ -\ [0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$ ]]; then
        refuse "CHANGELOG.md's heading for $RELEASE_VERSION is \"$heading\", not \"## [$RELEASE_VERSION] - YYYY-MM-DD\": date it in the commit you build and tag (docs/RELEASING.md step 7)"
        return 0
    fi
    dated="${dated# - }"
    today="$(date +%Y-%m-%d)"
    if [ "$(date -j -f %Y-%m-%d "$dated" +%Y-%m-%d 2>/dev/null)" != "$dated" ]; then
        refuse "CHANGELOG.md's heading for $RELEASE_VERSION is dated $dated, a day the calendar does not have: date it in the commit you build and tag (docs/RELEASING.md step 7)"
    elif [[ "$dated" > "$today" ]]; then
        refuse "CHANGELOG.md's heading for $RELEASE_VERSION is dated $dated, after today ($today): date it the day you build and tag it, in that commit (docs/RELEASING.md step 7)"
    fi
}

check_team() {
    if ! [[ "${GLINT_RELEASE_TEAM:-}" =~ ^[A-Z0-9]{10}$ ]]; then
        refuse "GLINT_RELEASE_TEAM is not set to your ten-character team ID (docs/RELEASING.md step 2)"
    fi
}

check_identity() {
    local team="${GLINT_RELEASE_TEAM:-}" found count
    [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || team='[A-Z0-9]{10}'
    found="$(developer_id_identities "$team" || true)"
    count="$(printf '%s' "$found" | grep -c . || true)"
    if [ "$count" -eq 0 ]; then
        refuse "no Developer ID Application identity${GLINT_RELEASE_TEAM:+ of team $GLINT_RELEASE_TEAM} is in the keychain (docs/RELEASING.md step 2)"
    elif [ "$count" -gt 1 ]; then
        refuse "$count Developer ID Application identities${GLINT_RELEASE_TEAM:+ of team $GLINT_RELEASE_TEAM} are in the keychain, and the image is signed with one: leave one (docs/RELEASING.md step 2)"
    else
        IDENTITY="${found%% *}"
        printf '  signing as %s\n' "${found#* }" | redact
    fi
}

check_notary_profile() {
    if [ -z "${GLINT_NOTARY_PROFILE:-}" ]; then
        refuse "GLINT_NOTARY_PROFILE does not name your notarytool profile (docs/RELEASING.md step 3)"
    fi
}

check_public_key() {
    local key
    if ! key="$(project_setting GLINT_SPARKLE_PUBLIC_KEY)"; then
        refuse "project.yml must set GLINT_SPARKLE_PUBLIC_KEY exactly once, in Glint's Release settings (docs/RELEASING.md step 5)"
    elif [ -z "$key" ]; then
        refuse "GLINT_SPARKLE_PUBLIC_KEY is empty: paste the public EdDSA key into project.yml (docs/RELEASING.md steps 4 and 5)"
    elif ! decodes_to_32_bytes "$key"; then
        refuse "GLINT_SPARKLE_PUBLIC_KEY does not decode to the 32 bytes of an EdDSA public key (docs/RELEASING.md steps 4 and 5)"
    fi
}

# Every refusal, not only the first, then exit 2 before anything is built.
public_preflight() {
    REFUSALS=0
    RELEASE_VERSION=""
    RELEASE_BUILD=""
    IDENTITY=""
    check_clean_tree
    check_versions
    check_appcast_folder
    check_release_notes
    check_team
    check_identity
    check_notary_profile
    check_public_key
    if [ "$REFUSALS" -gt 0 ]; then
        printf 'release: nothing was built: %s refusal(s) above, each naming the docs/RELEASING.md step that answers it\n' "$REFUSALS" >&2
        exit 2
    fi
}

# MARK: - The public release: archive, export, verify

# The archive, signed as project.yml signs every build (Apple Development);
# the export replaces it with Developer ID. With --fallback-signing, Developer
# ID and a secure timestamp from the command line instead, and get-task-allow
# left out — project.yml is never edited.
archive_app() {
    local fallback="$1" status=0
    local -a overrides=()
    if [ "$fallback" = 1 ]; then
        overrides=(CODE_SIGN_STYLE=Manual "DEVELOPMENT_TEAM=$GLINT_RELEASE_TEAM"
            "CODE_SIGN_IDENTITY=Developer ID Application" OTHER_CODE_SIGN_FLAGS=--timestamp
            CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
    fi
    watchdog "$WATCHDOG_SECONDS" "$XCODEBUILD" archive -scheme Glint -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" -archivePath "$ARCHIVE" -quiet \
        ${overrides[@]+"${overrides[@]}"} || status=$?
    [ "$status" -eq 0 ] || fail "xcodebuild archive failed (exit $status) — if it is signing, report it; project.yml's signing is not touched here"
}

# The committed export options with the team added.
export_options() {
    cp "$ROOT/Tools/ExportOptions-developer-id.plist" "$2"
    "$PLISTBUDDY" -c "Add :teamID string $1" "$2" >/dev/null
}

export_app() {
    local options="$BUILD/ExportOptions.plist"
    export_options "$GLINT_RELEASE_TEAM" "$options"
    rm -rf "$EXPORT"
    "$XCODEBUILD" -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" -exportOptionsPlist "$options" -quiet ||
        fail "the Developer ID export was refused (its words are above); docs/RELEASING.md step 9 says when to run --fallback-signing"
    rm -f "$options"
}

# Sparkle's helpers re-signed inside out, in the order and with the options
# Sparkle's documentation gives, each with a secure timestamp — then the app,
# whose seal covers them. Never --deep: the Downloader keeps entitlements
# the others must not get.
sign_inside_out() {
    local app="$1" identity="$2" sparkle="$1/Contents/Frameworks/Sparkle.framework"
    "$CODESIGN" -f -s "$identity" -o runtime --timestamp "$sparkle/Versions/B/XPCServices/Installer.xpc"
    "$CODESIGN" -f -s "$identity" -o runtime --timestamp --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
    "$CODESIGN" -f -s "$identity" -o runtime --timestamp "$sparkle/Versions/B/Autoupdate"
    "$CODESIGN" -f -s "$identity" -o runtime --timestamp "$sparkle/Versions/B/Updater.app"
    "$CODESIGN" -f -s "$identity" -o runtime --timestamp "$sparkle"
    "$CODESIGN" -f -s "$identity" -o runtime --timestamp --preserve-metadata=entitlements "$app"
}

fallback_sign() {
    rm -rf "$EXPORT"
    mkdir -p "$EXPORT"
    "$DITTO" "$ARCHIVE/Products/Applications/Glint.app" "$EXPORT/Glint.app"
    sign_inside_out "$EXPORT/Glint.app" "$IDENTITY" || fail "signing inside out failed (above)"
}

# One code item ready for notarization: Developer ID Application of the
# team, the hardened runtime, a secure timestamp and no bare signing time,
# not debuggable, arm64 and x86_64, and a signature that verifies. Every
# problem printed on one line; 1 when there is one.
verify_item() {
    local app="$1" item="$2" label info entitlement_plist binary archs problems=""
    label="$(item_label "$app" "$item")"
    if [ ! -e "$item" ]; then
        printf 'release: %s is missing\n' "$label" >&2
        return 1
    fi
    if ! info="$("$CODESIGN" -dvvv "$item" 2>&1)"; then
        printf 'release: %s: codesign cannot read its signature\n' "$label" >&2
        return 1
    fi
    printf '  %s\n' "$label"
    printf '%s\n' "$info" | grep -E '^(Authority=Developer|TeamIdentifier|Timestamp|Signed Time|CodeDirectory)' |
        redact | sed 's/^/    /' || true
    grep -q '^Authority=Developer ID Application: ' <<<"$info" || problems="$problems; not signed with Developer ID Application"
    grep -qx "TeamIdentifier=$GLINT_RELEASE_TEAM" <<<"$info" || problems="$problems; not of team $GLINT_RELEASE_TEAM"
    grep -qE '^CodeDirectory .*flags=0x[0-9a-f]+\(([a-z-]+,)*runtime(,[a-z-]+)*\)' <<<"$info" ||
        problems="$problems; no hardened runtime"
    grep -q '^Timestamp=' <<<"$info" || problems="$problems; no secure timestamp"
    if grep -q '^Signed Time=' <<<"$info"; then problems="$problems; a bare signing time, not a secure timestamp"; fi
    if ! entitlement_plist="$("$CODESIGN" -d --entitlements - --xml "$item" 2>/dev/null)"; then
        problems="$problems; its entitlements cannot be read"
    elif [ -n "$entitlement_plist" ] && debuggable "$entitlement_plist"; then
        problems="$problems; debuggable (com.apple.security.get-task-allow)"
    fi
    if binary="$(code_binary "$item")" && archs="$("$LIPO" -archs "$binary" 2>/dev/null)"; then
        printf '    archs: %s\n' "$archs"
        case " $archs " in *" arm64 "*) ;; *) problems="$problems; no arm64 slice" ;; esac
        case " $archs " in *" x86_64 "*) ;; *) problems="$problems; no x86_64 slice" ;; esac
    else
        problems="$problems; no architectures could be read from its executable"
    fi
    if ! "$CODESIGN" --verify --strict "$item" >/dev/null 2>&1; then problems="$problems; its signature does not verify"; fi
    if [ -n "$problems" ]; then
        printf 'release: %s: %s\n' "$label" "${problems#; }" >&2
        return 1
    fi
}

verify_public() {
    local app="$1" item extra failures=0
    while IFS= read -r item; do
        verify_item "$app" "$item" || failures=$((failures + 1))
    done < <(code_items "$app")
    if ! extra="$(unexpected_code "$app")"; then
        printf 'release: code no item names — sign and verify it, and add it to code_items:\n' >&2
        printf '%s\n' "$extra" | sed 's/^/  /' >&2
        failures=$((failures + 1))
    fi
    [ "$failures" -eq 0 ] || fail "$failures problem(s) above: the build is not ready for notarization"
    verify "$app"
}

# The Sparkle keys of the built Info.plist, exactly as SPARKLE_KEYS gives
# them — real booleans, since generate_appcast and Sparkle read a string as
# nothing, and SUSignedFeedFailureExpirationInterval a real integer, as
# project.yml writes it — with SUFeedURL equal to the feed and SUPublicEDKey
# 32 bytes.
check_info_plist() {
    local plist="$1" pair key want type noun got url public_key problems=""
    for pair in $SPARKLE_KEYS; do
        key="${pair%%=*}"
        want="${pair#*=}"
        case "$want" in
            absent)
                if "$PLUTIL" -extract "$key" raw -o - "$plist" >/dev/null 2>&1; then problems="$problems; $key is set, and must be absent"; fi
                printf '  %s: %s\n' "$key" "$want"
                continue
                ;;
            true | false) type=bool noun="a boolean" ;;
            '' | *[!0-9]*)
                problems="$problems; SPARKLE_KEYS gives $key \"$want\", which is no boolean, integer or absent"
                continue
                ;;
            *) type=integer noun="an integer" ;;
        esac
        got="$("$PLUTIL" -extract "$key" raw -expect "$type" -o - "$plist" 2>/dev/null)" || got="not $noun"
        printf '  %s: %s\n' "$key" "$got"
        [ "$got" = "$want" ] || problems="$problems; $key is $got, not $want"
    done
    url="$("$PLUTIL" -extract SUFeedURL raw -expect string -o - "$plist" 2>/dev/null)" || url=""
    printf '  SUFeedURL: %s\n' "${url:-absent}"
    [ "$url" = "$APPCAST_URL" ] || problems="$problems; SUFeedURL is ${url:-absent}, not $APPCAST_URL"
    public_key="$("$PLUTIL" -extract SUPublicEDKey raw -expect string -o - "$plist" 2>/dev/null)" || public_key=""
    decodes_to_32_bytes "$public_key" || problems="$problems; SUPublicEDKey does not decode to 32 bytes"
    if [ -n "$problems" ]; then
        printf 'release: %s: %s\n' "$plist" "${problems#; }" >&2
        return 1
    fi
}

# Glint and the helper inside it carry the version and build project.yml
# sets — the build a release names.
check_built_versions() {
    local plist short build
    for plist in "$1/Contents/Info.plist" "$1/Contents/Helpers/Glint Practice.app/Contents/Info.plist"; do
        short="$("$PLISTBUDDY" -c 'Print :CFBundleShortVersionString' "$plist" 2>/dev/null)" || short=""
        build="$("$PLISTBUDDY" -c 'Print :CFBundleVersion' "$plist" 2>/dev/null)" || build=""
        if [ "$short" != "$RELEASE_VERSION" ] || [ "$build" != "$RELEASE_BUILD" ]; then
            fail "$plist says $short ($build), not $RELEASE_VERSION ($RELEASE_BUILD)"
        fi
    done
    printf '  Glint and Glint Practice: %s (%s)\n' "$RELEASE_VERSION" "$RELEASE_BUILD"
}

# MARK: - The public release: notarize, package, assess

# Sends FILE to the notary service with the named profile and waits; passes
# only on `status: Accepted`. notarytool reads the profile's credentials from
# the keychain itself — none passes through here.
notarize() {
    local file="$1" log status=0 id
    log="$BUILD/notary-$(basename "$file").log"
    timed "$NOTARY_WATCHDOG_SECONDS" \
        "$XCRUN" notarytool submit "$file" --keychain-profile "$GLINT_NOTARY_PROFILE" --wait >"$log" 2>&1 || status=$?
    redact <"$log" | sed 's/^/  /'
    id="$(sed -nE 's/^[[:space:]]*id: ([0-9A-Za-z-]+)[[:space:]]*$/\1/p' "$log" | tail -1)"
    if [ "$status" -eq 142 ]; then
        printf 'release: notarytool did not finish within %s s; not retried%s\n' "$NOTARY_WATCHDOG_SECONDS" "${id:+ — the submission is $id}" >&2
        exit 3
    fi
    if [ "$status" -eq 127 ] && grep -q '^release: cannot run ' "$log"; then
        fail "notarytool could not be run (above): nothing was sent to Apple"
    fi
    if [ "$status" -ne 0 ] || ! grep -qE '^[[:space:]]*status: Accepted[[:space:]]*$' "$log"; then
        fail "the notary service did not accept $(basename "$file")${id:+ — its log: xcrun notarytool log $id --keychain-profile \"\$GLINT_NOTARY_PROFILE\"}"
    fi
}

# The ticket stapled to FILE, then validated.
staple() {
    "$XCRUN" stapler staple "$1" | sed 's/^/  /' || fail "the ticket could not be stapled to $(basename "$1")"
    "$XCRUN" stapler validate "$1" | sed 's/^/  /' || fail "the ticket stapled to $(basename "$1") does not validate"
}

notarize_app() {
    local app="$1" zip="$BUILD/Glint-notarize.zip"
    rm -f "$zip"
    "$DITTO" -c -k --keepParent "$app" "$zip"
    notarize "$zip"
    rm -f "$zip"
    staple "$app"
}

# Gatekeeper's verdict on FILE (its output) must name notarized Developer ID.
notarized_source() {
    printf '%s\n' "$2" | redact | sed 's/^/  /'
    grep -qx 'source=Notarized Developer ID' <<<"$2" ||
        fail "Gatekeeper does not take $(basename "$1") as notarized Developer ID"
}

assess_image() {
    local out
    out="$("$SPCTL" --assess --type open --context context:primary-signature -v "$1" 2>&1)" ||
        { printf '%s\n' "$out" | sed 's/^/  /' >&2; fail "Gatekeeper refuses $(basename "$1")"; }
    notarized_source "$1" "$out"
}

assess_app() {
    local out
    out="$("$SPCTL" --assess --type execute -vv "$1" 2>&1)" ||
        { printf '%s\n' "$out" | sed 's/^/  /' >&2; fail "Gatekeeper refuses $(basename "$1")"; }
    notarized_source "$1" "$out"
}

# MARK: - The public release: the appcast and the cask

download_prefix() { printf '%s/v%s/' "$RELEASES_URL" "$1"; }

# The item for BUILD in APPCAST — `<item>` to `</item>` — or nothing.
appcast_item() {
    awk -v want="<sparkle:version>$2</sparkle:version>" '
        /<item[ >]/ { inside = 1; block = "" }
        inside { block = block $0 "\n" }
        /<\/item>/ { if (inside && index(block, want)) { printf "%s", block; exit } inside = 0 }
    ' "$1"
}

# Nothing when FILE ends in the block that signs a feed, as Sparkle reads it
# (SPUExtractSignedFeed.m: the last `<!-- sparkle-signatures:` line, found
# from the end; the feed is every byte before it): an Ed25519 signature,
# 64 bytes in base64, and a length equal to the bytes before the block, as
# signAppcast writes them (common_cli/Signing.swift), then only `-->`.
# generate_appcast appends the block straight after `</rss>`, on the same
# line, since the document it pretty-prints ends without a newline. Read as
# bytes, as Sparkle counts them, whatever PERL_UNICODE says. The problem,
# and 1, otherwise.
feed_signature_problem() {
    perl -e '
        local $/;
        open(my $in, "<", $ARGV[0]) or do { print "the feed cannot be read"; exit 1 };
        binmode $in;
        my $feed = <$in>;
        my $at = rindex($feed, "<!-- sparkle-signatures:\n");
        if ($at < 0) { print "the feed itself is not signed"; exit 1 }
        if (substr($feed, $at) !~ m{\A<!-- sparkle-signatures:\nedSignature: [A-Za-z0-9+/]{86}==\nlength: ([0-9]+)\n-->\s*\z}) {
            print "the signature block of the feed is not an EdDSA signature and a length, at its end"; exit 1
        }
        if ($1 != $at) { print "the feed changed after it was signed: its signature covers $1 bytes, and $at precede it"; exit 1 }
    ' "$1"
}

# Nothing when every item in FILE downloads from its own release —
# `<RELEASES_URL>/v<its short version>/Glint-<its short version>.dmg`, as
# download_prefix and the image's name make it; the problems, and 1,
# otherwise. generate_appcast rewrites the address of every earlier item
# whose image it finds beside the feed (check_appcast_folder), and checking
# the new item alone would not see it.
every_item_problem() {
    perl -e '
        local $/;
        open(my $in, "<", $ARGV[0]) or do { print "the feed cannot be read"; exit 1 };
        my $feed = <$in>;
        my $releases = $ARGV[1];
        my @problems;
        while ($feed =~ m{<item[ >](.*?)</item>}sg) {
            my $item = $1;
            my ($short) = $item =~ m{<sparkle:shortVersionString>([^<]*)</sparkle:shortVersionString>};
            if (!defined $short) { push @problems, "an item names no sparkle:shortVersionString"; next }
            my $want = "$releases/v$short/Glint-$short.dmg";
            my @urls = $item =~ m{<enclosure\b[^>]*?\burl="([^"]*)"}g;
            push @problems, "the item for $short has no enclosure" unless @urls;
            for my $url (@urls) {
                push @problems, "the item for $short downloads from $url, not $want" if $url ne $want;
            }
        }
        print join("; ", @problems);
        exit(@problems ? 1 : 0);
    ' "$1" "$RELEASES_URL"
}

# What generate_appcast wrote, checked: an item for this build and version
# whose enclosure is the release's download URL and carries an EdDSA
# signature, the notes embedded as plain text, every earlier item still at
# its own release's address, and the feed signed — Sparkle's
# `<!-- sparkle-signatures:` block, which SURequireSignedFeed needs.
check_appcast() {
    local appcast="$1" version="$2" build="$3" url="$4" item feed items problems=""
    if [ ! -f "$appcast" ]; then
        printf 'release: generate_appcast wrote no %s\n' "$appcast" >&2
        return 1
    fi
    item="$(appcast_item "$appcast" "$build")"
    if [ -z "$item" ]; then
        problems="no item for build $build"
    else
        grep -qF "<sparkle:shortVersionString>$version</sparkle:shortVersionString>" <<<"$item" ||
            problems="$problems; the item is not version $version"
        grep -qF "url=\"$url\"" <<<"$item" || problems="$problems; its enclosure is not $url"
        grep -qF 'sparkle:edSignature="' <<<"$item" || problems="$problems; its enclosure has no EdDSA signature"
        grep -qF 'sparkle:format="plain-text"' <<<"$item" || problems="$problems; its notes are not embedded as plain text"
    fi
    if ! items="$(every_item_problem "$appcast")"; then problems="$problems; $items"; fi
    if ! feed="$(feed_signature_problem "$appcast")"; then problems="$problems; $feed"; fi
    if [ -n "$problems" ]; then
        printf 'release: %s: %s\n' "$appcast" "${problems#; }" >&2
        return 1
    fi
}

# The DMG and its notes into build/appcast/ — beside the published appcast
# the owner put there — then Sparkle's generate_appcast, which reads his
# EdDSA key from his keychain itself and may ask him for it.
make_appcast() {
    local dmg="$1" notes="$2" name prefix again
    name="$(basename "$dmg" .dmg)"
    prefix="$(download_prefix "$RELEASE_VERSION")"
    mkdir -p "$APPCAST_DIR"
    "$DITTO" "$dmg" "$APPCAST_DIR/$name.dmg"
    printf '%s\n' "$notes" >"$APPCAST_DIR/$name.txt"
    "$GENERATE_APPCAST" --download-url-prefix "$prefix" --embed-release-notes "$APPCAST_DIR" ||
        fail "generate_appcast failed (above); if the keychain asked for the EdDSA key and was refused, see docs/RELEASING.md step 9"
    # From here a failure leaves an appcast that already lists this build,
    # which the next run's refusals would read as published.
    again="build/appcast/appcast.xml now lists build $RELEASE_BUILD: before running --public again, put the published appcast back there, or for 1.0.0 remove it, and remove build/appcast/$name.dmg (docs/RELEASING.md step 8)"
    cmp -s "$dmg" "$APPCAST_DIR/$name.dmg" || fail "the image generate_appcast signed is not $(basename "$dmg"); $again"
    check_appcast "$APPCAST_DIR/appcast.xml" "$RELEASE_VERSION" "$RELEASE_BUILD" "$prefix$name.dmg" ||
        fail "the appcast is not ready to publish (above); $again"
}

# Tools/homebrew/glint.rb with the version and the image's SHA-256 in it.
fill_cask() {
    case "$1" in '' | *[!0-9.]*) return 1 ;; esac
    [[ "$2" =~ ^[0-9a-f]{64}$ ]] || return 1
    sed -e "s/@VERSION@/$1/g" -e "s/@SHA256@/$2/g" "$ROOT/Tools/homebrew/glint.rb"
}

public_main() {
    local fallback="$1" notes digest size
    step "what a public release needs"
    public_preflight
    trap cleanup EXIT

    ARCHIVE="$BUILD/Glint-$RELEASE_VERSION.xcarchive"
    APP="$EXPORT/Glint.app"
    DMG="$BUILD/Glint-$RELEASE_VERSION.dmg"
    notes="$(release_notes "$RELEASE_VERSION" "$ROOT/CHANGELOG.md")"

    step "generating the project"
    "$XCODEGEN" generate >/dev/null

    step "archiving Release (watchdog ${WATCHDOG_SECONDS} s)"
    mkdir -p "$BUILD"
    rm -rf "$ARCHIVE"
    archive_app "$fallback"

    step "the SBOM, and the resolved packages against ARCHITECTURE's pins"
    "$SBOM_SH" --resolved "$ROOT/Glint.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved" \
        --checkouts "$DERIVED/SourcePackages/checkouts" --revision "$(git rev-parse HEAD)" \
        --out "$BUILD/Glint-$RELEASE_VERSION.spdx.json" ||
        fail "the SBOM's pin check failed (above): nothing was signed or sent"
    [ -x "$GENERATE_APPCAST" ] || fail "no generate_appcast at $GENERATE_APPCAST: the archive resolved no Sparkle"

    if [ "$fallback" = 1 ]; then
        step "signing inside out (--fallback-signing)"
        fallback_sign
    else
        step "exporting with Developer ID"
        export_app
    fi
    [ -d "$APP" ] || fail "no app at $APP"

    step "verifying every code item"
    verify_public "$APP"

    step "the built Info.plist"
    check_info_plist "$APP/Contents/Info.plist" || fail "the built Info.plist is not lane U's (above)"
    check_built_versions "$APP"

    step "notarizing the app (watchdog ${NOTARY_WATCHDOG_SECONDS} s)"
    notarize_app "$APP"

    step "packaging $(basename "$DMG")"
    make_dmg "$APP" "$DMG" "Glint $RELEASE_VERSION"
    "$CODESIGN" --sign "$IDENTITY" --timestamp "$DMG" || fail "the image could not be signed"

    step "notarizing the image"
    notarize "$DMG"
    staple "$DMG"

    step "Gatekeeper"
    assess_image "$DMG"
    attach_image "$DMG"
    verify "$MOUNT/Glint.app"
    assess_app "$MOUNT/Glint.app"
    detach_image

    step "the appcast"
    make_appcast "$DMG" "$notes"

    step "cleaning up"
    rm -rf "$DERIVED" "$STAGING" "$EXPORT"

    digest="$("$SHASUM" -a 256 "$DMG" | cut -d ' ' -f 1)"
    size="$(du -h "$DMG" | cut -f1)"
    printf '\nbuilt, notarized and verified — nothing is published:\n'
    printf '  image:    %s (%s)\n' "${DMG#"$ROOT/"}" "$size"
    printf '  sha256:   %s\n' "$digest"
    printf '  SBOM:     build/Glint-%s.spdx.json\n' "$RELEASE_VERSION"
    printf '  appcast:  build/appcast/appcast.xml, with build/appcast/Glint-%s.txt\n' "$RELEASE_VERSION"
    printf '  archive:  %s\n' "${ARCHIVE#"$ROOT/"}"
    printf '\nTools/homebrew/glint.rb, filled in:\n\n'
    fill_cask "$RELEASE_VERSION" "$digest" || fail "the cask could not be filled in"
    printf '\nnext: docs/RELEASING.md step 10\n'
}

main() {
    local mode=beta fallback=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --public) mode=public ;;
            --fallback-signing) fallback=1 ;;
            -h | --help)
                usage
                exit 0
                ;;
            *)
                printf 'release: unknown argument %s\n' "$1" >&2
                usage >&2
                exit 64
                ;;
        esac
        shift
    done
    if [ "$fallback" = 1 ] && [ "$mode" != public ]; then
        printf 'release: --fallback-signing goes with --public\n' >&2
        exit 64
    fi
    set_paths "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
    cd "$ROOT"
    if [ "$mode" = public ]; then public_main "$fallback"; else beta_main; fi
}

# Sourced — the tests do, to run the functions above on stand-ins — it stops
# here, before it changes directory or builds anything.
if [ "${BASH_SOURCE[0]}" != "$0" ]; then return 0; fi
main "$@"
