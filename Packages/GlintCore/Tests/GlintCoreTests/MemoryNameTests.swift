//  MemoryNameTests.swift — what a memory's title and links may be (M9 lane M,
//  THREAT-MODEL T35). A title becomes a file name and a link a `[[link]]`, so
//  every refusal here is a disk rule: each was mutation-tested.

import Testing
@testable import GlintCore

@Test(arguments: [
    "x/../../etc/passwd", "a/b", "a\\b", "a:b", "Q3 [budget]", "Q3 #budget", "a^b", "a|b", "a*b", "a\"b",
    "a<b", "a>b", "a?b", "50% done", "[[Ada]]",
])
func aTitleWithAPathOrLinkCharacterIsRefused(_ raw: String) {
    #expect(MemoryName.title(raw) == .failure(.forbiddenCharacter), "\(raw)")
    #expect(MemoryName.link(raw) == .failure(.forbiddenCharacter), "\(raw)")
}

@Test(arguments: [".hidden", "..", "-rf", "!embed"])
func aNameCannotLeadWithADotADashOrABang(_ raw: String) {
    #expect(MemoryName.title(raw) == .failure(.forbiddenLeading) || MemoryName.title(raw) == .failure(.noLetter),
            "\(raw)")
    #expect(MemoryName.title(raw).isFailure)
}

@Test func aNameIsOneLine() {
    #expect(MemoryName.title("Q3\nbudget") == .failure(.newline))
    #expect(MemoryName.title("Q3\tbudget") == .failure(.newline))
    #expect(MemoryName.link("Ada\nLovelace") == .failure(.newline))
}

@Test func aNameWithAHiddenCharacterIsRefusedNotCleaned() {
    #expect(MemoryName.title("Q3 bud\u{200B}get") == .failure(.hiddenCharacters))
    #expect(MemoryName.title("\u{202E}Q3 budget") == .failure(.hiddenCharacters))
    #expect(MemoryName.link("Ada\u{E0041}") == .failure(.hiddenCharacters))
}

@Test func aNameNeedsALetter() {
    #expect(MemoryName.title("2026") == .failure(.noLetter))
    #expect(MemoryName.title("   ") == .failure(.empty))
    #expect(MemoryName.title("") == .failure(.empty))
}

@Test func aTitleIsCappedInCharactersAndInBytes() {
    #expect(MemoryName.title(String(repeating: "a", count: 80)).isSuccess)
    #expect(MemoryName.title(String(repeating: "a", count: 81)) == .failure(.tooLong))
    // 60 characters of three bytes each: under the character cap, over the
    // file name's byte budget — refused, never cut.
    let japanese = String(repeating: "予", count: 60)
    #expect(japanese.count <= MemoryName.titleMaxCharacters)
    #expect(japanese.utf8.count > MemoryName.titleMaxBytes)
    #expect(MemoryName.title(japanese) == .failure(.tooManyBytes))
    #expect(MemoryName.title(String(repeating: "å", count: 75)).isSuccess, "150 bytes is inside the budget")
}

@Test func aNameIsNormalisedAndTrimmedAndOtherwiseKept() {
    #expect(MemoryName.title("  Q3 budget with Ada  ") == .success("Q3 budget with Ada"))
    // A decomposed å becomes the precomposed one.
    #expect(MemoryName.title("Ma\u{0308}rta") == .success("Märta"))
    #expect(MemoryName.title("Möte om budgeten — måndag").isSuccess)
}

@Test func linksAreCheckedDeduplicatedAndCapped() {
    let names = ["Ada Lovelace", "ada lovelace", "[[Planted]]", "Grace Hopper", "", "Q3", "Alan", "Barbara",
                 "Edsger", "Frances"]
    #expect(MemoryName.links(names) == ["Ada Lovelace", "Grace Hopper", "Q3", "Alan", "Barbara"])
}

@Test func strippingHiddenLeavesWhatAPersonSees() {
    #expect(MemoryName.strippingHidden("Q3\u{200B} budget\u{202E}") == "Q3 budget")
    #expect(MemoryName.strippingHidden("Thanks \u{2764}\u{FE0F}") == "Thanks \u{2764}\u{FE0F}")
}

extension Result {
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    var isFailure: Bool { !isSuccess }
}
