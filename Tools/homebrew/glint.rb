# Tools/homebrew/glint.rb — Glint's Homebrew cask (M7), a template.
#
# `Tools/release.sh --public` prints it with the version and the SHA-256 of the
# notarized image it built filled in (docs/RELEASING.md step 13). Homebrew takes
# notarized apps only, so there is no cask for the beta (PLAN §4.11). Submitted
# by the owner, to his own tap or to homebrew/cask — never by an agent.
#
# Sparkle updates Glint in place, so the cask says `auto_updates true`, and
# `brew livecheck` reads the same appcast Glint does — the newest item's
# short version, which is the cask's `version`. Without `&:short_version`
# Homebrew joins it with the build number (`1.0.0,2`), and `brew audit` finds
# the versions differ.
cask "glint" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/Iskareth/glint/releases/download/v#{version}/Glint-#{version}.dmg"
  name "Glint"
  desc "Ask your own Claude Code or Codex CLI about selected text, from the menu bar"
  homepage "https://github.com/Iskareth/glint"

  livecheck do
    url "https://iskareth.github.io/glint/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Glint.app"

  uninstall quit: [
    "com.iskareth.glint",
    "com.iskareth.glint.practice",
  ]

  # What Glint and Sparkle write (docs/ARCHITECTURE.md §9), and nothing else.
  # What holds the user's text or a sign-in is deleted at once, never sent to
  # the Trash — as Glint's own Forget unlinks a pinned conversation: pinned
  # conversations, the composed system prompt (it carries the voice), and
  # Codex's own home, where its sign-in for Glint lives. The rest goes to the
  # Trash, the user's voices with it, as Glint's own Remove does, and so do
  # Sparkle's caches and what Foundation keeps for its requests: the HTTP
  # store and, beside it, the cookie file that holds the refusal of every
  # cookie.
  zap delete: [
        "~/Library/Application Support/Glint/codex-home",
        "~/Library/Application Support/Glint/pinned",
        "~/Library/Application Support/Glint/prompts",
      ],
      trash:  [
        "~/Library/Application Support/Glint",
        "~/Library/Caches/com.iskareth.glint",
        "~/Library/HTTPStorages/com.iskareth.glint",
        "~/Library/HTTPStorages/com.iskareth.glint.binarycookies",
        "~/Library/Preferences/com.iskareth.glint.plist",
      ]
end
