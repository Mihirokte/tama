import XCTest
@testable import MagicBallCore

/// Labelled eval set for the conversation classifier. `keep` items must never
/// be classed `ephemeral` (that would delete useful context); `ephemeral`
/// items should mostly be caught. Unsure is allowed for either: it only
/// delays cleanup to a week.
final class ClassifierEvalTests: XCTestCase {
  typealias C = ConversationClassifier

  static let ephemeral: [String] = [
    "What is the capital of Peru?", "Who wrote Pride and Prejudice?", "When did World War II end?",
    "How many moons does Jupiter have?", "What does DNS stand for?", "Explain photosynthesis briefly",
    "Define entropy", "How far is the Moon from Earth?", "Who won the 2022 World Cup?",
    "What year did the Berlin Wall fall?", "Convert 30 celsius to fahrenheit", "How do you say thank you in Japanese?",
    "What is 17 times 23?", "Why is the sky blue?", "Which planet is the hottest?", "Is a tomato a fruit?",
    "How old is the universe?", "What's the meaning of serendipity?", "Who is the CEO of Apple?",
    "Translate good morning to Spanish", "What happened in the French Revolution?", "how tall is mount everest",
    "What is the difference between a virus and bacteria?", "When was the iPhone released?",
    "Tell me about the Roman Empire in a few lines", "What time zone is Tokyo in?",
    "What is the capital of Peru, and what is its population?", "Who is the prime minister of Japan?", "What is an API?",
  ]

  static let keep: [String] = [
    "Write a script that renames all my photos by date", "Fix the failing test in my repo",
    "Draft a reply to Priya saying the report is late", "Refactor build.ts to use esbuild",
    "Plan 3 steps to make this Node build faster", "Create a new branch and commit these changes",
    "What's using port 3773 on my Mac?", "Why is my build failing with error TS2345?",
    "Summarize the README in ~/projects/tama", "Set up a reminder for my meeting tomorrow",
    "Delete old logs in /tmp/build", "Review my pull request", "Can you install ffmpeg for me?",
    "Run the test suite and tell me what fails", "What's in my Downloads folder?",
    "Research the best Swift logging libraries and compare them", "Continue the migration we started",
    "How do I fix this error in my project: cannot find module", "Update the config to use port 8080",
    "Analyze this CSV file: data.json", "/kirocrew-research find competitors for tama",
    "Make the login page faster", "Organise my desktop files", "Start a code review of server.ts",
    "Open a PR for the fix", "Check the api server logs", "Read the file notes.txt and tell me what it says",
    "Should we use Postgres or Mongo for the new service?", "Which approach is better for our app, REST or GraphQL?",
  ]

  func verdict(_ p: String) -> Lifespan { C.classify(.init(prompts: [p], answerLength: 300)).lifespan }

  func testNoKeepIsEverEphemeral() {
    let wrong = Self.keep.filter { verdict($0) == .ephemeral }
    XCTAssertEqual(wrong, [], "would delete useful work")
  }

  func testMostOneOffQuestionsAreEphemeral() {
    let caught = Self.ephemeral.filter { verdict($0) == .ephemeral }
    let recall = Double(caught.count) / Double(Self.ephemeral.count)
    let missed = Self.ephemeral.filter { verdict($0) != .ephemeral }
    print("classifier eval: ephemeral recall \(caught.count)/\(Self.ephemeral.count) = \(Int(recall * 100))%; missed: \(missed)")
    XCTAssertGreaterThanOrEqual(recall, 0.85)
  }

  func testStrongSignalsAlwaysKeep() {
    let q = "What is the capital of Peru?"
    XCTAssertEqual(C.classify(.init(prompts: [q, "and of Chile?"], answerLength: 10)).lifespan, .keep)
    XCTAssertEqual(C.classify(.init(prompts: [q], answerLength: 10, profileId: "engineer")).lifespan, .keep)
    XCTAssertEqual(C.classify(.init(prompts: [q], answerLength: 10, access: .full)).lifespan, .keep)
    XCTAssertEqual(C.classify(.init(prompts: [q], answerLength: 10, usedAgentMode: true)).lifespan, .keep)
    XCTAssertEqual(C.classify(.init(prompts: [q], answerLength: 10, pinned: true)).lifespan, .keep)
    XCTAssertEqual(C.classify(.init(prompts: [q], answerLength: 10, hadApproval: true)).lifespan, .keep)
    XCTAssertEqual(C.classify(.init(prompts: [q], answerLength: 10, hadToolWrite: true)).lifespan, .keep)
  }

  func testLongAnswersAreNotEphemeral() {
    XCTAssertNotEqual(C.classify(.init(prompts: ["Explain quantum computing"], answerLength: 5000)).lifespan, .ephemeral)
  }
}

final class CleanupPlannerTests: XCTestCase {
  let now = Date(timeIntervalSince1970: 1_000_000)
  func item(_ l: Lifespan, idle: TimeInterval, active: Bool = false, open: Bool = false, archived: Bool = false, unread: Bool = false) -> CleanupPlanner.Item {
    .init(conversationId: UUID(), lifespan: l, lastActivity: now.addingTimeInterval(-idle), active: active, open: open, archived: archived, unread: unread)
  }

  func testDueRules() {
    let day: TimeInterval = 86400
    let a = item(.ephemeral, idle: day + 1)
    let b = item(.ephemeral, idle: day - 60)
    let c = item(.keep, idle: 100 * day)
    let d = item(.unsure, idle: 8 * day)
    let e = item(.unsure, idle: 2 * day)
    let f = item(.ephemeral, idle: 3 * day, active: true)
    let g = item(.ephemeral, idle: 3 * day, open: true)
    let h = item(.ephemeral, idle: 3 * day, archived: true)
    let future = item(.ephemeral, idle: -5 * day) // clock went backwards
    let u = item(.ephemeral, idle: 3 * day, unread: true)
    XCTAssertEqual(Set(CleanupPlanner.due([a, b, c, d, e, f, g, h, future, u], now: now, policy: .init())), Set([a.conversationId]))
    XCTAssertEqual(Set(CleanupPlanner.due([d, e], now: now, policy: .init(unsureAfter: 7 * day))), Set([d.conversationId]))
  }

  func testCapPerSweepOldestFirst() {
    let items = (1...9).map { item(.ephemeral, idle: Double($0) * 86400 + 10) }
    let due = CleanupPlanner.due(items, now: now, policy: .init())
    XCTAssertEqual(due.count, 5)
    XCTAssertEqual(due.first, items.last?.conversationId)
  }

  func testDisabled() {
    XCTAssertEqual(CleanupPlanner.due([item(.ephemeral, idle: 10 * 86400)], now: now, policy: .init(enabled: false)), [])
  }
}

final class VoiceRouterTests: XCTestCase {
  func testRouting() {
    XCTAssertEqual(VoiceRouter.choose(preferred: .wispr, wispr: .ready), .init(engine: .wispr, warning: nil))
    for s in [VoiceRouter.WisprState.notInstalled, .notRunning, .signedOut] {
      let c = VoiceRouter.choose(preferred: .wispr, wispr: s)
      XCTAssertEqual(c.engine, .apple); XCTAssertNotNil(c.warning)
    }
    XCTAssertEqual(VoiceRouter.choose(preferred: .apple, wispr: .notRunning), .init(engine: .apple, warning: nil))
    XCTAssertEqual(VoiceRouter.choose(preferred: .wispr, wispr: .ready, recentWisprFailures: 2).engine, .apple)
  }
}

final class ClickAndDictionaryTests: XCTestCase {
  func testClickLock() {
    XCTAssertEqual(ClickPolicy.action(agentBusy: false, control: false), .startNew)
    XCTAssertEqual(ClickPolicy.action(agentBusy: true, control: false), .showBusy)
    XCTAssertEqual(ClickPolicy.action(agentBusy: true, control: true), .startNew)
  }

  func testDictionary() {
    let d = [(phrase: "tamma", replacement: "tama"), (phrase: "kiro cli", replacement: "kiro-cli"), (phrase: "x", replacement: "")]
    XCTAssertEqual(DictionaryFix.apply("Open Tamma and run kiro CLI", d), "Open tama and run kiro-cli")
    XCTAssertEqual(DictionaryFix.apply("tammany hall", d), "tammany hall")
  }
}

final class BallPlacementTests: XCTestCase {
  let screen = (x: 0.0, y: 0.0, w: 1440.0, h: 875.0)
  func testRoundTripAndEdges() {
    let p = BallPlacement.from(center: 1400, 500, in: screen, size: 60)
    XCTAssertEqual(p.edge, .right)
    let o = p.origin(in: screen, size: 60)
    XCTAssertEqual(o.x, 1440 - 60 - 2, accuracy: 0.01)
    XCTAssertEqual(o.y + 30, 500, accuracy: 0.5)
    XCTAssertEqual(BallPlacement.from(center: 100, 500, in: screen, size: 60).edge, .left)
  }

  func testSurvivesSmallerScreenAndClamps() {
    let p = BallPlacement.from(center: 1400, 860, in: screen, size: 60)
    let small = (x: 0.0, y: 0.0, w: 1280.0, h: 700.0)
    let o = p.origin(in: small, size: 60)
    XCTAssertLessThanOrEqual(o.y + 60, 700); XCTAssertGreaterThanOrEqual(o.y, 0)
    XCTAssertEqual(BallPlacement(edge: .left, fraction: 7).fraction, 1)
    XCTAssertEqual(BallPlacement(edge: .left, fraction: -3).fraction, 0)
  }

  func testSecondDisplayOffset() {
    let second = (x: 1440.0, y: 100.0, w: 1920.0, h: 1055.0)
    let p = BallPlacement.from(center: 1500, 600, in: second, size: 60)
    XCTAssertEqual(p.edge, .left)
    XCTAssertEqual(p.origin(in: second, size: 60).x, 1442, accuracy: 0.01)
  }
}
