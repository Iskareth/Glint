//  CopyAITests.swift — the words of Settings › AI and Choose your AI,
//  verbatim (M6a lane I; DESIGN §9.1, §9.5).

import GlintCore
import Testing
@testable import GlintUI

/// Every string `Copy.AI` holds.
private var everyString: [String] {
    var strings = [
        Copy.AI.found, Copy.AI.notFound, Copy.AI.checking, Copy.AI.notSignedIn, Copy.AI.couldNotCheck,
        Copy.AI.notAvailable, Copy.AI.chooseFootnote, Copy.AI.selected, Copy.AI.checkAgain, Copy.AI.check,
        Copy.AI.model, Copy.AI.engineDefaultModel, Copy.AI.enginesSection, Copy.AI.answersSection,
        Copy.AI.offerOther, Copy.AI.keepWarm, Copy.AI.selfTest, Copy.AI.selfTestCost, Copy.AI.runSelfTest,
        Copy.AI.memory(megabytes: 312), Copy.AI.ready(email: "you@example.com", plan: "Max"),
    ]
    for engine in EngineID.allCases {
        strings += [Copy.AI.use(engine), Copy.AI.selfTestRunning(engine)]
    }
    return strings
}

@Test func theReadoutsAreVerbatim() {
    #expect(Copy.AI.found == "Found")
    #expect(Copy.AI.notFound == "Not found")
    #expect(Copy.AI.checking == "Checking")
    #expect(Copy.AI.notSignedIn == "Not signed in")
    #expect(Copy.AI.couldNotCheck == "Couldn't check")
    #expect(Copy.AI.notAvailable == "Not available")
    #expect(Copy.AI.ready(email: "you@example.com", plan: "Max") == "Ready · you@example.com · Max")
    #expect(Copy.AI.ready(email: nil, plan: "Max") == "Ready · Max")
    #expect(Copy.AI.ready(email: "you@example.com", plan: nil) == "Ready · you@example.com")
    #expect(Copy.AI.ready(email: nil, plan: nil) == "Ready")
}

@Test func thePanesWordsAreVerbatim() {
    #expect(Copy.AI.enginesSection == "Engines")
    #expect(Copy.AI.answersSection == "Answers")
    #expect(Copy.AI.check == "Check")
    #expect(Copy.AI.checkAgain == "Check again")
    #expect(Copy.AI.use(.chatgpt) == "Use ChatGPT")
    #expect(Copy.AI.use(.claude) == "Use Claude")
    #expect(Copy.AI.model == "Model")
    #expect(Copy.AI.engineDefaultModel == "Engine default")
    #expect(Copy.AI.offerOther == "When one AI can't answer, offer the other")
    #expect(Copy.AI.keepWarm == "Keep engines warm")
    #expect(Copy.AI.memory(megabytes: 312) == "Uses about 312 MB while warm")
    #expect(Copy.AI.selfTest == "Self-test")
    #expect(Copy.AI.selfTestCost == "Uses a little of your plan.")
    #expect(Copy.AI.runSelfTest == "Run self-test")
    #expect(Copy.AI.selfTestRunning(.claude) == "Testing Claude…")
    #expect(Copy.AI.selfTestRunning(.chatgpt) == "Testing ChatGPT…")
}

@Test func theStepsWordsAreVerbatim() {
    #expect(Copy.AI.chooseFootnote == "You can keep going while it installs — Glint checks again when you come back.")
    #expect(Copy.AI.selected == "Selected")
}

/// A model is named by the engine, never by speed (PLAN §3.6): nothing here
/// says fast, quick or slow.
@Test func nothingIsLabelledBySpeed() {
    for text in everyString {
        for word in ["fast", "quick", "slow", "speed"] {
            #expect(!text.lowercased().contains(word), "\(text)")
        }
    }
}

@Test func theAIWordsHaveNoExclamationMarks() {
    for text in everyString {
        #expect(!text.contains("!"), "\(text)")
    }
}

/// Provider names appear as plain text only (PLAN §11).
@Test func theAIWordsNameProvidersInPlainText() {
    for text in everyString {
        #expect(!text.contains("Anthropic"), "\(text)")
        #expect(!text.contains("OpenAI"), "\(text)")
    }
}

/// Sentence case: uppercase is the view's rendering (D4, D39), never the
/// copy. An ellipsis is the one character, as everywhere in DESIGN §9.
@Test func theAIWordsAreInSentenceCase() {
    for text in everyString {
        let letters = text.filter(\.isLetter)
        #expect(letters != letters.uppercased() || letters.count <= 2, "\(text) is in capitals")
        #expect(text.first?.isUppercase == true, "\(text) does not start with a capital")
        #expect(!text.contains("..."), "\(text)")
    }
}
