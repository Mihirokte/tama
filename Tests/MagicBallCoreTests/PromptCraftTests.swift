import XCTest
@testable import MagicBallCore

final class PromptCraftTests: XCTestCase {
  typealias P = PromptCraft

  func testParseQuestions() {
    let r = "READINESS: 40\nQUESTIONS:\n1. Which repo?\n2) Should tests be added,\n   or not?\n- What's the deadline?"
    XCTAssertEqual(P.parse(r), .questions(["Which repo?", "Should tests be added, or not?", "What's the deadline?"], readiness: 40))
  }

  func testParseFinal() {
    let r = "READINESS: 100\n<<<PROMPT\nYou are working in ~/projects/tama.\nDo X.\nPROMPT>>>"
    XCTAssertEqual(P.parse(r), .final("You are working in ~/projects/tama.\nDo X."))
    XCTAssertEqual(P.parse("<<<PROMPT\nUnclosed prompt"), .final("Unclosed prompt"))
  }

  func testParseOther() {
    if case .other = P.parse("Sorry, I can't help with that.") {} else { XCTFail() }
  }

  func testWantsFinal() {
    for t in ["done", "That's it.", "just write it", "no more questions", "skip", "good enough, go ahead"] { XCTAssertTrue(P.wantsFinal(t), t) }
    for t in ["Use the tama repo", "It should be done by Friday with tests", "write tests for the parser"] { XCTAssertFalse(P.wantsFinal(t), t) }
  }

  func testRoundCapForcesFinal() {
    XCTAssertTrue(P.answerPrompt("the tama repo", roundsAsked: 3).contains("Write the final prompt now"))
    XCTAssertTrue(P.answerPrompt("done", roundsAsked: 1).contains("Write the final prompt now"))
    XCTAssertFalse(P.answerPrompt("the tama repo", roundsAsked: 1).contains("Write the final prompt now"))
  }

  func testDigestPicksRelevantWithinBudget() {
    let files = [
      P.MemoryFile(path: "/m/projects.md", source: "Kiro", text: "# Projects\n\ntama is a Swift macOS app at ~/projects/magic-ball, built with SwiftPM.\n\nportfolio is a Vite site deployed to GitHub Pages."),
      P.MemoryFile(path: "/m/preferences.md", source: "Kiro", text: "Prefer concise answers and plain English in all writing."),
      P.MemoryFile(path: "/m/gym.md", source: "Claude", text: "Leg day is Monday, push day Wednesday, with deadlifts."),
    ]
    let d = P.digest(task: "Add a settings screen to the tama Swift app", files: files, budget: 400)
    XCTAssertTrue(d.text.contains("tama is a Swift macOS app"))
    XCTAssertFalse(d.text.contains("Leg day"))
    XCTAssertLessThanOrEqual(d.text.count, 400)
    XCTAssertEqual(P.digest(task: "anything", files: []).text, "")
  }

  func testMustAsk() {
    XCTAssertTrue(P.mustAsk("add dark mode to my site"))
    XCTAssertFalse(P.mustAsk("add dark mode to my site, no questions"))
    XCTAssertFalse(P.mustAsk(String(repeating: "word ", count: 70)))
    XCTAssertTrue(P.firstPrompt(task: "add dark mode", digest: "", otherFiles: []).contains("you MUST ask questions now"))
  }

  func testFirstPromptContainsContract() {
    let p = P.firstPrompt(task: "Refactor the parser", digest: "[Kiro: /m/a.md]\nnote", otherFiles: ["/m/b.md"])
    for s in ["Refactor the parser", "<<<PROMPT", "QUESTIONS:", "READINESS", "/m/b.md", "never run the task"] { XCTAssertTrue(p.contains(s), s) }
  }
}
