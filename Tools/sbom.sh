#!/bin/bash
#  Tools/sbom.sh — Glint's software bill of materials, SPDX 2.3 JSON (M7;
#  PLAN §4.11: "SBOM in release"), and the pin check a clean checkout gets.
#
#  Usage:  Tools/sbom.sh --checkouts DIR --revision SHA --out FILE
#                        [--resolved FILE] [--version X.Y.Z]
#                        [--project FILE] [--architecture FILE]
#
#    --checkouts     the build's SourcePackages/checkouts folder
#    --revision      the commit Glint is built from
#    --out           where the SBOM is written; nothing is written on a failure
#    --resolved      the build's Package.resolved (default: the one in the
#                    generated Glint.xcodeproj's workspace)
#    --version       Glint's version (default: project.yml's MARKETING_VERSION)
#    --project       default project.yml;  --architecture  default docs/ARCHITECTURE.md
#
#  The SBOM names Glint and every package the build resolved, each at its
#  exact version and resolved revision: KeyboardShortcuts, built from source,
#  and Sparkle, a prebuilt binary — the binary target's URL and SHA-256 come
#  from the package's manifest at that revision, the checksum SwiftPM checked
#  the download against.
#
#  The pin check, before anything is written. The app's Package.resolved lives
#  in the generated, git-ignored project (.gitignore), so a clean checkout
#  resolves afresh, and only this says it got what was recorded. For every
#  resolved package it fails unless:
#    · it is a source-control package whose revision is the one
#      docs/ARCHITECTURE.md records — the 40-hex revision on the line that
#      names its `owner/repo`, the only one there;
#    · its version is the exactVersion project.yml pins for that URL;
#    · its checkout is at that revision;
#    · this script knows its licence (a new dependency gets one here with its
#      ARCHITECTURE row);
#    · a binary target's URL and checksum can be read from its manifest.
#
#  `SBOM_CREATED` and `SBOM_NAMESPACE` set the document's `created` time and
#  `documentNamespace`, for a fixture that compares byte for byte.
#
#  It reads files and runs `git rev-parse` in each checkout; it downloads,
#  builds and signs nothing.
#
#  Exit: 0 written, 1 a check failed, 64 a usage error.
set -euo pipefail

PLUTIL="${PLUTIL:-plutil}"

fail() { printf 'sbom: %s\n' "$*" >&2; exit 1; }
usage() { sed -n '4,16p' "$0" | sed 's/^#  \{0,1\}//' >&2; exit 64; }

# Each package this SBOM may name, and its SPDX licence expression: the
# licence ARCHITECTURE's row and About's third-party notices give. Sparkle's
# LICENSE is MIT with external licences — bsdiff (BSD-style), sais (MIT),
# orlp/ed25519 (zlib), SUSignatureVerifier (BSD-style).
licence_of() {
    case "$1" in
        keyboardshortcuts) printf 'MIT' ;;
        sparkle) printf 'MIT AND BSD-2-Clause AND Zlib' ;;
        *) return 1 ;;
    esac
}

# A value that goes into the JSON as it is: nothing a string would need
# escaped, so nothing is escaped.
plain() {
    case "$1" in
        '' | *[!A-Za-z0-9._:/@+=\ -]*) return 1 ;;
    esac
}

# `NAME:` in project.yml, set on exactly one line that is not a comment.
project_value() {
    local lines value
    lines="$(grep -E "^[[:space:]]*$1:" "$PROJECT" 2>/dev/null || true)"
    if [ -z "$lines" ] || [ "$(printf '%s\n' "$lines" | wc -l | tr -d ' ')" != 1 ]; then return 1; fi
    value="$(printf '%s' "${lines#*:}" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+#.*$//; s/[[:space:]]+$//; s/^"(.*)"$/\1/')"
    printf '%s\n' "$value"
}

# The exactVersion project.yml pins for the package at URL: the entry under
# `packages:` whose `url:` is URL.
pinned_version() {
    awk -v want="$1" '
        /^packages:/ { inside = 1; next }
        inside && /^[^ #]/ { inside = 0 }
        inside && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { url = ""; version = "" }
        inside && /^    url:/ { url = $2 }
        inside && /^    exactVersion:/ { version = $2; gsub(/"/, "", version) }
        inside && url == want && version != "" { print version; exit }
    ' "$PROJECT"
}

# The revisions ARCHITECTURE records for `owner/repo`: every 40-hex word on a
# line that names it, one per line, each once.
recorded_revisions() {
    grep -F -- "$1" "$ARCHITECTURE" | grep -oE '(^|[^0-9a-f])[0-9a-f]{40}([^0-9a-f]|$)' |
        grep -oE '[0-9a-f]{40}' | sort -u || true
}

# A binary target's URL and checksum from its manifest, `URL CHECKSUM`: the
# constants Sparkle's Package.swift declares (`let url`, `let checksum`, the
# `\(tag)` in the URL filled from `let tag`), or literal `url:` and
# `checksum:` arguments.
binary_target() {
    local manifest="$1" tag url checksum
    tag="$(sed -nE 's/^let tag = "([^"]+)"$/\1/p' "$manifest" | head -1)"
    url="$(sed -nE 's/^let url = "([^"]+)"$/\1/p' "$manifest" | head -1)"
    checksum="$(sed -nE 's/^let checksum = "([0-9a-f]{64})"$/\1/p' "$manifest" | head -1)"
    if [ -z "$url" ]; then url="$(sed -nE 's/.*\.binaryTarget\(.*url: "([^"]+)".*/\1/p; s/^[[:space:]]*url: "([^"]+)",?$/\1/p' "$manifest" | head -1)"; fi
    if [ -z "$checksum" ]; then checksum="$(sed -nE 's/.*checksum: "([0-9a-f]{64})".*/\1/p' "$manifest" | head -1)"; fi
    if [ -n "$tag" ]; then url="${url//\\(tag)/$tag}"; fi
    case "$url" in https://*) ;; *) return 1 ;; esac
    [ -n "$checksum" ] || return 1
    plain "$url" || return 1
    printf '%s %s\n' "$url" "$checksum"
}

main() {
    local checkouts="" revision="" out="" version=""
    RESOLVED="Glint.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    PROJECT="project.yml"
    ARCHITECTURE="docs/ARCHITECTURE.md"
    while [ $# -gt 0 ]; do
        case "$1" in
            --checkouts) checkouts="${2:-}"; shift ;;
            --revision) revision="${2:-}"; shift ;;
            --out) out="${2:-}"; shift ;;
            --resolved) RESOLVED="${2:-}"; shift ;;
            --version) version="${2:-}"; shift ;;
            --project) PROJECT="${2:-}"; shift ;;
            --architecture) ARCHITECTURE="${2:-}"; shift ;;
            -h | --help) usage ;;
            *) printf 'sbom: unknown argument %s\n' "$1" >&2; usage ;;
        esac
        shift
    done
    [ -n "$checkouts" ] && [ -n "$revision" ] && [ -n "$out" ] || usage
    [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || fail "--revision is not a full commit hash: $revision"
    [ -f "$RESOLVED" ] || fail "no Package.resolved at $RESOLVED: resolve the packages first (a build does)"
    [ -f "$PROJECT" ] || fail "no project.yml at $PROJECT"
    [ -f "$ARCHITECTURE" ] || fail "no ARCHITECTURE.md at $ARCHITECTURE"
    if [ -z "$version" ]; then version="$(project_value MARKETING_VERSION)" || fail "project.yml sets MARKETING_VERSION more than once, or not at all"; fi
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Glint's version is not x.y.z: $version"

    local count index identity kind location pin_revision pin_version path name recorded pinned head licence
    local binary url checksum packages="" relationships="" problems=0 spdx_id purpose relationship
    count="$("$PLUTIL" -extract pins raw -o - "$RESOLVED" 2>/dev/null)" || fail "$RESOLVED has no pins"
    [[ "$count" =~ ^[0-9]+$ ]] || fail "$RESOLVED has no pins"

    index=0
    while [ "$index" -lt "$count" ]; do
        identity="$("$PLUTIL" -extract "pins.$index.identity" raw -o - "$RESOLVED")"
        kind="$("$PLUTIL" -extract "pins.$index.kind" raw -o - "$RESOLVED")"
        location="$("$PLUTIL" -extract "pins.$index.location" raw -o - "$RESOLVED")"
        pin_revision="$("$PLUTIL" -extract "pins.$index.state.revision" raw -o - "$RESOLVED" 2>/dev/null || true)"
        pin_version="$("$PLUTIL" -extract "pins.$index.state.version" raw -o - "$RESOLVED" 2>/dev/null || true)"
        index=$((index + 1))

        if [ "$kind" != remoteSourceControl ]; then
            printf 'sbom: %s is a %s package; only exact source-control pins are recorded\n' "$identity" "$kind" >&2
            problems=$((problems + 1)); continue
        fi
        if ! plain "$location" || ! [[ "$pin_revision" =~ ^[0-9a-f]{40}$ ]] || ! [[ "$pin_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            printf 'sbom: %s is not pinned to an exact version and revision\n' "$identity" >&2
            problems=$((problems + 1)); continue
        fi
        path="${location#*://*/}"
        path="${path%/}"
        path="${path%.git}"
        name="${path##*/}"

        recorded="$(recorded_revisions "$path")"
        if [ -z "$recorded" ]; then
            printf 'sbom: docs/ARCHITECTURE.md records no revision for %s (resolved %s at %s)\n' "$path" "$pin_version" "$pin_revision" >&2
            problems=$((problems + 1))
        elif [ "$(printf '%s\n' "$recorded" | wc -l | tr -d ' ')" != 1 ]; then
            printf 'sbom: docs/ARCHITECTURE.md records more than one revision for %s: %s\n' "$path" "$(printf '%s' "$recorded" | tr '\n' ' ')" >&2
            problems=$((problems + 1))
        elif [ "$recorded" != "$pin_revision" ]; then
            printf 'sbom: %s resolved to %s, and docs/ARCHITECTURE.md records %s\n' "$path" "$pin_revision" "$recorded" >&2
            problems=$((problems + 1))
        fi

        pinned="$(pinned_version "$location")"
        if [ "$pinned" != "$pin_version" ]; then
            printf 'sbom: %s resolved to %s, and project.yml pins %s\n' "$path" "$pin_version" "${pinned:-nothing at $location}" >&2
            problems=$((problems + 1))
        fi

        if [ ! -d "$checkouts/$name" ]; then
            printf 'sbom: no checkout of %s in %s\n' "$name" "$checkouts" >&2
            problems=$((problems + 1)); continue
        fi
        head="$(git -C "$checkouts/$name" rev-parse HEAD 2>/dev/null || true)"
        if [ "$head" != "$pin_revision" ]; then
            printf 'sbom: the checkout of %s is at %s, not the resolved %s\n' "$name" "${head:-no commit}" "$pin_revision" >&2
            problems=$((problems + 1))
        fi

        if ! licence="$(licence_of "$identity")"; then
            printf 'sbom: no licence is known for %s: add it to licence_of with its ARCHITECTURE row\n' "$identity" >&2
            problems=$((problems + 1)); continue
        fi

        spdx_id="SPDXRef-Package-$name"
        if grep -q '\.binaryTarget(' "$checkouts/$name/Package.swift" 2>/dev/null; then
            if ! binary="$(binary_target "$checkouts/$name/Package.swift")"; then
                printf 'sbom: %s is a binary target whose URL and checksum its manifest does not say plainly\n' "$name" >&2
                problems=$((problems + 1)); continue
            fi
            url="${binary% *}"
            checksum="${binary#* }"
            purpose=FRAMEWORK
            relationship=DYNAMIC_LINK
            packages="$packages"$(printf ',\n    {\n      "SPDXID": "%s",\n      "name": "%s",\n      "versionInfo": "%s",\n      "primaryPackagePurpose": "%s",\n      "downloadLocation": "%s",\n      "checksums": [\n        { "algorithm": "SHA256", "checksumValue": "%s" }\n      ],\n      "sourceInfo": "A prebuilt binary: the SwiftPM binary target of git+%s@%s, whose manifest gives this URL and checksum",\n      "filesAnalyzed": false,\n      "licenseConcluded": "%s",\n      "licenseDeclared": "%s",\n      "copyrightText": "NOASSERTION",\n      "externalRefs": [\n        { "referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl", "referenceLocator": "pkg:swift/%s@%s" }\n      ]\n    }' \
                "$spdx_id" "$name" "$pin_version" "$purpose" "$url" "$checksum" "$location" "$pin_revision" \
                "$licence" "$licence" "${location#*://}" "$pin_version")
        else
            purpose=LIBRARY
            relationship=STATIC_LINK
            packages="$packages"$(printf ',\n    {\n      "SPDXID": "%s",\n      "name": "%s",\n      "versionInfo": "%s",\n      "primaryPackagePurpose": "%s",\n      "downloadLocation": "git+%s@%s",\n      "sourceInfo": "Built from source, from the resolved revision",\n      "filesAnalyzed": false,\n      "licenseConcluded": "%s",\n      "licenseDeclared": "%s",\n      "copyrightText": "NOASSERTION",\n      "externalRefs": [\n        { "referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl", "referenceLocator": "pkg:swift/%s@%s" }\n      ]\n    }' \
                "$spdx_id" "$name" "$pin_version" "$purpose" "$location" "$pin_revision" \
                "$licence" "$licence" "${location#*://}" "$pin_version")
        fi
        relationships="$relationships"$(printf ',\n    { "spdxElementId": "SPDXRef-Package-Glint", "relationshipType": "%s", "relatedSpdxElement": "%s" }' \
            "$relationship" "$spdx_id")
    done
    [ "$problems" -eq 0 ] || fail "$problems problem(s) above: no SBOM was written"

    local created="${SBOM_CREATED:-}" namespace="${SBOM_NAMESPACE:-}" temporary
    [ -n "$created" ] || created="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    [ -n "$namespace" ] || namespace="https://github.com/Iskareth/glint/spdx/Glint-$version-$(uuidgen | tr 'A-Z' 'a-z')"
    plain "$created" && plain "$namespace" || fail "SBOM_CREATED or SBOM_NAMESPACE holds a character JSON would need escaped"

    temporary="$(mktemp "${out}.XXXXXX")"
    cat >"$temporary" <<JSON
{
  "spdxVersion": "SPDX-2.3",
  "dataLicense": "CC0-1.0",
  "SPDXID": "SPDXRef-DOCUMENT",
  "name": "Glint-$version",
  "documentNamespace": "$namespace",
  "creationInfo": {
    "created": "$created",
    "creators": [ "Tool: Glint Tools/sbom.sh" ]
  },
  "documentDescribes": [ "SPDXRef-Package-Glint" ],
  "packages": [
    {
      "SPDXID": "SPDXRef-Package-Glint",
      "name": "Glint",
      "versionInfo": "$version",
      "primaryPackagePurpose": "APPLICATION",
      "downloadLocation": "git+https://github.com/Iskareth/glint@$revision",
      "filesAnalyzed": false,
      "licenseConcluded": "MIT",
      "licenseDeclared": "MIT",
      "copyrightText": "NOASSERTION",
      "externalRefs": [
        { "referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl", "referenceLocator": "pkg:github/Iskareth/glint@v$version" }
      ]
    }$packages
  ],
  "relationships": [
    { "spdxElementId": "SPDXRef-DOCUMENT", "relationshipType": "DESCRIBES", "relatedSpdxElement": "SPDXRef-Package-Glint" }$relationships
  ]
}
JSON
    "$PLUTIL" -convert json -o /dev/null "$temporary" 2>/dev/null || { rm -f "$temporary"; fail "the SBOM written is not JSON"; }
    mv "$temporary" "$out"
    printf '  %s: Glint %s and %s package(s), each at the revision ARCHITECTURE records\n' "$out" "$version" "$count"
}

# Sourced — the tests do — it stops here.
if [ "${BASH_SOURCE[0]}" != "$0" ]; then return 0; fi
main "$@"
