//  ReleaseStubs.swift — stand-ins for every tool `Tools/release.sh` names
//  (M7, lane R), so its steps run in tests without a real signing,
//  notarization, keychain, Gatekeeper or Sparkle tool.
//
//  Once the owner's Developer ID certificate is installed, a real `codesign
//  -s "Developer ID…"` raises a keychain dialog on his screen and a real
//  `notarytool submit` uploads to Apple. So the stand-ins come with a guard:
//  after the script is sourced and before any of its functions is called, a
//  snippet checks that every tool variable the script declares
//  (`NAME="${NAME:-…}"`) resolves — `command -v` — to a file inside the
//  stand-ins' folder, and exits 99 otherwise. The variables are read from the
//  script itself, so a tool added there without a stand-in here stops every
//  test rather than reaching the real one. A second folder first on `PATH`
//  holds tripwires named like the real tools, for a call that skips its
//  variable.
//
//  The stand-ins answer the way the real tools were measured to on this Mac
//  (`codesign -dvvv` and `spctl --assess` on an installed Developer ID app
//  with Sparkle 2.9, 2026-10-20) or as their documentation shows (notarytool's
//  `status: Accepted`, Sparkle's signed-feed block). `ditto`, `plutil`,
//  `PlistBuddy` and `shasum` are passed through to the real ones, which write
//  nothing outside the scratch folders and ask nothing.

import Foundation
import Testing

struct ReleaseStubs {
    /// The scratch folder: `stubs/`, `trap/`, `responses/`, `fixture/`,
    /// `calls.log`, and the scratch repository at `repo/` when a test makes one.
    let folder: URL
    var bin: URL { folder.appendingPathComponent("stubs") }
    var trap: URL { folder.appendingPathComponent("trap") }
    var responses: URL { folder.appendingPathComponent("responses") }
    var fixture: URL { folder.appendingPathComponent("fixture") }
    var log: URL { folder.appendingPathComponent("calls.log") }

    /// The team the stand-ins sign for, and a public key of 32 bytes.
    static let team = "ABCDE12345"
    static let publicKey = Data(repeating: 7, count: 32).base64EncodedString()
    /// An Ed25519 signature's shape, 64 bytes in base64, for the feed's block.
    static let feedSignature = Data(repeating: 9, count: 64).base64EncodedString()

    /// The source guard every sourcing test checks for first.
    static let sourceGuard = #"if [ "${BASH_SOURCE[0]}" != "$0" ]; then return 0; fi"#

    /// Each tool variable and the stand-in that answers for it.
    static let standIns: [String: String] = [
        "XCRUN": "xcrun", "XCODEBUILD": "xcodebuild", "XCODEGEN": "xcodegen", "CODESIGN": "codesign",
        "SECURITY": "security", "SPCTL": "spctl", "HDIUTIL": "hdiutil", "DITTO": "ditto", "LIPO": "lipo",
        "PLUTIL": "plutil", "PLISTBUDDY": "PlistBuddy", "SHASUM": "shasum", "SBOM_SH": "sbom.sh",
        "GENERATE_APPCAST": "generate_appcast",
    ]

    /// Tools whose real versions sign, upload, read the keychain or build:
    /// the script must declare a variable for each.
    static let mustBeVariables = ["XCRUN", "XCODEBUILD", "XCODEGEN", "CODESIGN", "SECURITY", "SPCTL", "HDIUTIL",
                                  "GENERATE_APPCAST", "SBOM_SH"]

    /// Names a tripwire stands in for on `PATH`.
    static let tripwires = ["codesign", "xcrun", "security", "spctl", "notarytool", "stapler", "hdiutil",
                            "xcodebuild", "xcodegen", "generate_appcast", "sign_update", "generate_keys", "gh",
                            "ditto", "lipo", "plutil", "PlistBuddy", "shasum", "open", "osascript"]

    /// The tool variables a script declares, `NAME="${NAME:-…}"`, in order.
    static func toolVariables(in script: String) -> [String] {
        script.components(separatedBy: "\n").compactMap { line in
            guard let match = line.wholeMatch(of: /([A-Z][A-Z0-9_]*)="\$\{([A-Z][A-Z0-9_]*):-.*\}"/),
                  match.1 == match.2 else { return nil }
            return String(match.1)
        }
    }

    init() throws {
        folder = try ReleaseKit.scratch("release-stubs")
        for directory in [bin, trap, responses, fixture] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        for name in Set(Self.standIns.values) {
            try ReleaseKit.write(Self.standInScript, to: "stubs/\(name)", in: folder, executable: true)
        }
        for name in Self.tripwires {
            try ReleaseKit.write("""
            #!/bin/bash
            printf 'TRIPWIRE %s %s\\n' "$(basename "$0")" "$*" >> "\(log.path)"
            exit 97

            """, to: "trap/\(name)", in: folder, executable: true)
        }
        try ReleaseKit.write("", to: "calls.log", in: folder)
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    /// Sets what a stand-in answers: a file in `responses/`.
    func respond(_ name: String, with text: String) throws {
        try ReleaseKit.write(text, to: "responses/\(name)", in: folder)
    }

    /// Every call the stand-ins took, one line each: the tool's name and
    /// its arguments. Tripwires write `TRIPWIRE <name> …`.
    var calls: [String] {
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    func calls(to tool: String) -> [String] { calls.filter { $0.hasPrefix("\(tool) ") || $0 == tool } }

    /// The index of the first call that starts with `prefix`, or nil.
    func firstCall(_ prefix: String) -> Int? { calls.firstIndex { $0.hasPrefix(prefix) } }

    /// Runs `call` in `/bin/bash` with `script` sourced, every tool variable
    /// pointed at its stand-in and the guard passed first. A script without
    /// the source guard is never sourced.
    func run(_ call: String, script: URL, in directory: URL,
             environment: [String: String] = [:]) throws -> ReleaseKit.Run
    {
        let text = try String(contentsOf: script, encoding: .utf8)
        try #require(text.contains(Self.sourceGuard), "\(script.lastPathComponent) would run when sourced")
        let variables = Self.toolVariables(in: text)
        for name in Self.mustBeVariables {
            try #require(variables.contains(name), "release.sh calls \(name) without a variable a test can point")
        }
        var overrides = environment
        for variable in variables {
            let standIn = try #require(Self.standIns[variable], "no stand-in for \(variable): add one before any test runs")
            overrides[variable] = bin.appendingPathComponent(standIn).path
        }
        overrides["STUB_VARIABLES"] = variables.joined(separator: " ")
        overrides["STUB_BIN"] = bin.path
        overrides["STUB_TEAM"] = Self.team
        overrides["PATH"] = trap.path + ":/usr/bin:/bin:/usr/sbin:/sbin"
        return try ReleaseKit.bash(#"source "$1"; "# + Self.guardSnippet + "\n" + call,
                                   in: directory, arguments: [script.path], environment: overrides)
    }

    /// The guard: every tool variable resolves inside `STUB_BIN`, to a file
    /// that is not a link, or nothing is called.
    static let guardSnippet = #"""
    for variable in $STUB_VARIABLES; do
        value="${!variable-}"
        if ! resolved="$(command -v "$value" 2>/dev/null)"; then
            printf 'stub guard: %s (%s) resolves to nothing; nothing was called\n' "$variable" "$value"
            exit 99
        fi
        case "$resolved" in
            "$STUB_BIN"/*) ;;
            *) printf 'stub guard: %s resolves to %s, outside the stand-ins; nothing was called\n' "$variable" "$resolved"
               exit 99 ;;
        esac
        if [ -L "$resolved" ]; then
            printf 'stub guard: %s is a link; nothing was called\n' "$variable"
            exit 99
        fi
    done
    """#

    // MARK: - The bundle the stand-in build makes

    /// The Sparkle keys of the Info.plist the stand-in build makes: what
    /// `project.yml`'s Glint target sets, value for value and type for type,
    /// with a 32-byte key for `$(GLINT_SPARKLE_PUBLIC_KEY)` — the keyed
    /// Release build after RELEASING step 5. `ReleaseFilesTests` holds it to
    /// `project.yml`, so "as built" means what the project builds (the M7
    /// review: a hand-copied list let release.sh drift from the project).
    static let sparkleInfo: [String: any Sendable] = [
        "SUFeedURL": "https://iskareth.github.io/glint/appcast.xml", "SUPublicEDKey": publicKey,
        "SUEnableSystemProfiling": false, "SUAutomaticallyUpdate": false, "SUAllowsAutomaticUpdates": false,
        "SUEnableAutomaticChecks": false, "SUVerifyUpdateBeforeExtraction": true, "SURequireSignedFeed": true,
        "SUSignedFeedFailureExpirationInterval": 0,
    ]

    /// A Glint.app the shape of the real one, its executables text files:
    /// Glint, the practice helper, and Sparkle's framework with Autoupdate,
    /// Updater.app and the two XPC services. `info` is laid over
    /// `sparkleInfo` (a nil value removes the key).
    @discardableResult
    func makeApp(version: String = "1.0.0", build: String = "2", sparkle: Bool = true,
                 info: [String: Any?] = [:]) throws -> URL
    {
        let app = fixture.appendingPathComponent("Glint.app")
        try? FileManager.default.removeItem(at: app)
        var glint: [String: Any] = [
            "CFBundleExecutable": "Glint", "CFBundleIdentifier": "com.iskareth.glint",
            "CFBundleShortVersionString": version, "CFBundleVersion": build,
        ]
        for (key, value) in Self.sparkleInfo { glint[key] = value }
        for (key, value) in info { glint[key] = value }
        try bundle(app, executable: "Glint", info: glint)
        try bundle(app.appendingPathComponent("Contents/Helpers/Glint Practice.app"), executable: "Glint Practice",
                   info: ["CFBundleIdentifier": "com.iskareth.glint.practice",
                          "CFBundleShortVersionString": version, "CFBundleVersion": build])
        guard sparkle else { return app }
        let framework = app.appendingPathComponent("Contents/Frameworks/Sparkle.framework")
        let versionB = framework.appendingPathComponent("Versions/B")
        try ReleaseKit.write("#!/bin/sh\n", to: "Sparkle", in: versionB, executable: true)
        try ReleaseKit.write("#!/bin/sh\n", to: "Autoupdate", in: versionB, executable: true)
        try bundle(versionB.appendingPathComponent("Updater.app"), executable: "Updater",
                   info: ["CFBundleIdentifier": "org.sparkle-project.Sparkle.Updater"])
        try bundle(versionB.appendingPathComponent("XPCServices/Installer.xpc"), executable: "Installer",
                   info: ["CFBundleIdentifier": "org.sparkle-project.InstallerLauncher"])
        try bundle(versionB.appendingPathComponent("XPCServices/Downloader.xpc"), executable: "Downloader",
                   info: ["CFBundleIdentifier": "org.sparkle-project.DownloaderService"])
        try FileManager.default.createSymbolicLink(atPath: framework.appendingPathComponent("Versions/Current").path,
                                                   withDestinationPath: "B")
        try FileManager.default.createSymbolicLink(atPath: framework.appendingPathComponent("Sparkle").path,
                                                   withDestinationPath: "Versions/Current/Sparkle")
        return app
    }

    private func bundle(_ url: URL, executable: String, info: [String: Any]) throws {
        var plist = info
        plist["CFBundleExecutable"] = executable
        try ReleaseKit.writePlist(plist, to: url.appendingPathComponent("Contents/Info.plist"))
        try ReleaseKit.write("#!/bin/sh\n", to: "Contents/MacOS/\(executable)", in: url, executable: true)
    }

    // MARK: - The repository the public release runs in

    /// A committed scratch repository at `repo/` with release.sh, its export
    /// options and the cask template copied from the real tree, and a
    /// project.yml, CHANGELOG.md and .gitignore a release would accept.
    func makeRepository(version: String = "1.0.0", build: String = "2",
                        changelog: String? = nil) throws -> URL
    {
        let repo = folder.appendingPathComponent("repo")
        for path in ["Tools/release.sh", "Tools/ExportOptions-developer-id.plist", "Tools/homebrew/glint.rb"] {
            let target = repo.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: ReleaseKit.url(path), to: target)
        }
        try ReleaseKit.write(Self.projectYML(version: version, build: build), to: "project.yml", in: repo)
        try ReleaseKit.write(changelog ?? Self.changelog(version: version), to: "CHANGELOG.md", in: repo)
        try ReleaseKit.write("build/\n", to: ".gitignore", in: repo)
        try ReleaseKit.commitAll(in: repo)
        return repo
    }

    static func projectYML(version: String, build: String, key: String = publicKey) -> String {
        """
        settings:
          base:
            MARKETING_VERSION: "\(version)"
            CURRENT_PROJECT_VERSION: "\(build)"
        targets:
          Glint:
            settings:
              configs:
                Release:
                  GLINT_SPARKLE_PUBLIC_KEY: "\(key)"

        """
    }

    static func changelog(version: String) -> String {
        """
        # Changelog

        ## [Unreleased]

        ## [\(version)] - 2026-10-02

        ### Added

        - Select text in any app and a **spark** appears beside it. Click it, and a
          prompt opens next to the text.
        - Press `Return` to put the answer back.

        ## [0.9.0] - 2026-10-01

        - Something older.

        """
    }

    /// The environment a public release needs from its owner.
    static let releaseEnvironment = ["GLINT_RELEASE_TEAM": team, "GLINT_NOTARY_PROFILE": "glint-tests"]

    // MARK: - The stand-in

    /// One script for every stand-in; it answers by the name it is run as.
    static let standInScript = #"""
    #!/bin/bash
    # A stand-in for one tool of Tools/release.sh (ReleaseStubs.swift).
    here="$(cd "$(dirname "$0")/.." && pwd -P)"
    name="$(basename "$0")"
    responses="$here/responses"
    { printf '%s' "$name"; for argument in "$@"; do printf ' %s' "$argument"; done; printf '\n'; } >> "$here/calls.log"
    target=""
    for target in "$@"; do :; done
    item="${target##*/}"
    answer() { [ -f "$responses/$1" ] && cat "$responses/$1"; }
    fails() { [ -f "$responses/$1" ]; }
    team="${STUB_TEAM:-ABCDE12345}"

    case "$name" in
    xcodegen) exit 0 ;;
    xcodebuild)
        action="" archive="" export_path="" derived="" options="" key_set="" key="" built=""
        while [ $# -gt 0 ]; do
            case "$1" in
                archive | build) action="$1" ;;
                -exportArchive) action=export ;;
                -archivePath) archive="$2"; shift ;;
                -exportPath) export_path="$2"; shift ;;
                -derivedDataPath) derived="$2"; shift ;;
                -exportOptionsPlist) options="$2"; shift ;;
                # A build setting on the command line overrides the
                # target's, as Xcode's does: the fixture stands for what
                # project.yml builds, its key the one pasted at RELEASING
                # step 5, and Info.plist's `$(GLINT_SPARKLE_PUBLIC_KEY)`
                # takes the override.
                GLINT_SPARKLE_PUBLIC_KEY=*) key_set=1; key="${1#*=}" ;;
            esac
            shift
        done
        if fails "xcodebuild-$action-fails"; then echo "xcodebuild: $action refused (stand-in)" >&2; exit 65; fi
        case "$action" in
            archive)
                mkdir -p "$archive/Products/Applications" "$derived/SourcePackages/artifacts/sparkle/Sparkle/bin"
                printf '%s' "$derived" > "$here/derived-data"
                built="$archive/Products/Applications/Glint.app"
                /usr/bin/ditto "$here/fixture/Glint.app" "$built" ;;
            export)
                cp "$options" "$here/export-options.plist"
                mkdir -p "$export_path"
                /usr/bin/ditto "$archive/Products/Applications/Glint.app" "$export_path/Glint.app" ;;
            build)
                mkdir -p "$derived/Build/Products/Release"
                built="$derived/Build/Products/Release/Glint.app"
                /usr/bin/ditto "$here/fixture/Glint.app" "$built" ;;
        esac
        # `xcodebuild-ignores-overrides`: a build that kept the project's key.
        if [ -n "$built" ] && [ -n "$key_set" ] && ! fails xcodebuild-ignores-overrides; then
            /usr/bin/plutil -replace SUPublicEDKey -string "$key" "$built/Contents/Info.plist"
        fi
        exit 0 ;;
    codesign)
        if [ -f "$responses/codesign-reads-for-real" ]; then
            case " $* " in *" -s "* | *" --sign "* | *" -f "* | *" --force "*) exit 97 ;; esac
            exec /usr/bin/codesign "$@"
        fi
        case " $* " in
            *" --verify "*)
                if fails "verify-fails.$item"; then echo "$target: invalid signature (stand-in)" >&2; exit 1; fi
                echo "$target: valid on disk" >&2
                exit 0 ;;
            *" --entitlements "*) answer "entitlements.$item"; exit 0 ;;
            *" -dvvv "* | *" -dvv "*)
                if [ -f "$responses/display.$item" ]; then cat "$responses/display.$item" >&2; exit 0; fi
                {
                    echo "Executable=$target"
                    echo "Identifier=org.example.$item"
                    echo "Format=bundle with Mach-O universal (x86_64 arm64)"
                    echo "CodeDirectory v=20500 size=881 flags=0x10000(runtime) hashes=16+7 location=embedded"
                    echo "Authority=Developer ID Application: Glint Tests ($team)"
                    echo "Authority=Developer ID Certification Authority"
                    echo "Authority=Apple Root CA"
                    echo "Timestamp=20 Oct 2026 at 12:00:00"
                    echo "TeamIdentifier=$team"
                    echo "Runtime Version=26.2.0"
                } >&2
                exit 0 ;;
            *" -s "* | *" --sign "*) exit 0 ;;
        esac
        echo "codesign stand-in: not expected: $*" >&2
        exit 97 ;;
    security)
        if [ "$*" != "find-identity -v -p codesigning" ]; then exit 97; fi
        if [ -f "$responses/identities" ]; then cat "$responses/identities"; exit 0; fi
        echo '  1) 0123456789ABCDEF0123456789ABCDEF01234567 "Apple Development: tests@glint.invalid (ZZZZZZZZZZ)"'
        echo "  2) 89ABCDEF0123456789ABCDEF0123456789ABCDEF \"Developer ID Application: Glint Tests ($team)\""
        echo '     2 valid identities found'
        exit 0 ;;
    spctl)
        if [ "$1" != --assess ]; then exit 97; fi
        if fails "spctl-refuses.$item"; then echo "$target: rejected" >&2; exit 3; fi
        echo "$target: accepted" >&2
        echo "source=$(answer "spctl-source.$item" || echo 'Notarized Developer ID')" >&2
        exit 0 ;;
    hdiutil)
        case "$1" in
            create)
                source_folder="" image="" previous=""
                for argument in "$@"; do
                    if [ "$previous" = -srcfolder ]; then source_folder="$argument"; fi
                    if [ "$previous" = -ov ]; then image="$argument"; fi
                    previous="$argument"
                done
                rm -rf "$here/image-contents"
                /usr/bin/ditto "$source_folder" "$here/image-contents"
                echo "an image of $source_folder" > "$image" ;;
            attach)
                mountpoint=""
                previous=""
                for argument in "$@"; do
                    if [ "$previous" = -mountpoint ]; then mountpoint="$argument"; fi
                    previous="$argument"
                done
                /usr/bin/ditto "$here/image-contents" "$mountpoint" ;;
            detach) rm -rf "$2"; mkdir -p "$2" ;;
            *) exit 97 ;;
        esac
        exit 0 ;;
    ditto) exec /usr/bin/ditto "$@" ;;
    plutil) exec /usr/bin/plutil "$@" ;;
    PlistBuddy) exec /usr/libexec/PlistBuddy "$@" ;;
    shasum) exec /usr/bin/shasum "$@" ;;
    lipo)
        if [ "$1" != -archs ]; then exit 97; fi
        answer "archs.$item" || echo "x86_64 arm64"
        exit 0 ;;
    xcrun)
        case "$1 $2" in
            "notarytool submit")
                status="$(answer "notary-status.$(basename "$3")" || echo Accepted)"
                echo "Conducting pre-submission checks for $(basename "$3") and initiating connection to the Apple notary service..."
                echo "Submission ID received"
                echo "  id: 2efe2717-52ef-43a5-96dc-0797e4ca1041"
                echo "Successfully uploaded file"
                echo "Waiting for processing to complete."
                echo "Current status: $status...."
                echo "Processing complete"
                echo "  id: 2efe2717-52ef-43a5-96dc-0797e4ca1041"
                echo "  status: $status"
                exit "$(answer "notary-exit.$(basename "$3")" || echo 0)" ;;
            "stapler staple")
                if fails "staple-fails.$item"; then echo "Could not staple $target (stand-in)"; exit 65; fi
                echo "Processing: $target"; echo "The staple and validate action worked!"; exit 0 ;;
            "stapler validate")
                echo "Processing: $target"; echo "The validate action worked!"; exit 0 ;;
        esac
        exit 97 ;;
    generate_appcast)
        prefix="" previous=""
        for argument in "$@"; do
            if [ "$previous" = --download-url-prefix ]; then prefix="$argument"; fi
            previous="$argument"
        done
        if fails generate-appcast-fails; then exit 1; fi
        # The real tool lives in the archive's derived data, so it is gone
        # once that is deleted.
        if [ -f "$here/derived-data" ] && [ ! -d "$(cat "$here/derived-data")" ]; then
            echo "generate_appcast: no such file (the derived data was deleted)" >&2
            exit 127
        fi
        if [ -f "$responses/appcast.xml" ]; then cp "$responses/appcast.xml" "$target/appcast.xml"; exit 0; fi
        dmg="$(cd "$target" && ls Glint-*.dmg | tail -1)"
        version="${dmg#Glint-}"; version="${version%.dmg}"
        # Sparkle's never does; the release must notice if one did.
        if fails generate-appcast-alters-image; then echo altered >> "$target/$dmg"; fi
        build="$(answer appcast-build || echo 2)"
        # As generate_appcast writes it: the document as XMLDocument
        # pretty-prints it, which ends at `</rss>` with no newline, then
        # signAppcast's block appended to those bytes as they are, its
        # length theirs (Sparkle 2.10.0, common_cli/Signing.swift).
        document="$(cat <<XML
    <?xml version="1.0" standalone="yes"?><!-- sparkle-sign-warning: … --><rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
        <channel>
            <title>Glint</title>
            <item>
                <title>$version</title>
                <sparkle:version>$build</sparkle:version>
                <sparkle:shortVersionString>$version</sparkle:shortVersionString>
                <description sparkle:format="plain-text"><![CDATA[$(cat "$target/Glint-$version.txt")]]></description>
                <enclosure url="$prefix$dmg" length="20" type="application/octet-stream" sparkle:edSignature="c2lnbmF0dXJl"/>
            </item>
        </channel>
    </rss>
    XML
    )"
        length="$(printf '%s' "$document" | wc -c | tr -d ' ')"
        printf '%s<!-- sparkle-signatures:\nedSignature: %s\nlength: %s\n-->\n' "$document" \#(ReleaseStubs.feedSignature) "$length" \
            > "$target/appcast.xml"
        exit 0 ;;
    sbom.sh)
        out="" previous=""
        for argument in "$@"; do
            if [ "$previous" = --out ]; then out="$argument"; fi
            previous="$argument"
        done
        if fails sbom-fails; then echo "sbom: a pin differs (stand-in)" >&2; exit 1; fi
        echo '{}' > "$out"
        exit 0 ;;
    esac
    echo "no stand-in answers as $name" >&2
    exit 97

    """#
}
