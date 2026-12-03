import XCTest
@testable import MagicBallCore

final class ApprovalPolicyTests: XCTestCase {
  func risk(_ cmd: String) -> ApprovalPolicy.Risk { ApprovalPolicy.classifyCommand(cmd) }

  func testReads() {
    for cmd in ["ls /tmp", "ls -la ~", "lsof -nP -iTCP:3773", "ps aux | grep node", "git status", "git -C ~/x log --oneline -5",
                "cat a.txt | head -5", "df -h", "find . -name '*.swift'", "sw_vers", "defaults read com.apple.dock",
                "brew list", "echo hi 2>&1", "ls > /dev/null", "git branch -a", "FOO=1 ls", "kill -0 123"] {
      XCTAssertEqual(risk(cmd), .read, cmd)
    }
  }

  func testDestructive() {
    for cmd in ["rm /tmp/x", "rm -rf ~", "ls && rm x", "sudo ls", "kill 123", "killall Dock", "git push origin main",
                "git reset --hard", "git clean -fd", "find . -name x -delete", "find . -exec rm {} \\;", "git branch -D x",
                "git checkout -- .", "launchctl unload x.plist", "diskutil eraseDisk x", "/bin/rm x", "chmod 777 x"] {
      XCTAssertEqual(risk(cmd), .destructive, cmd)
    }
  }

  func testWrites() {
    for cmd in ["mkdir x", "touch a", "echo hi > a.txt", "git commit -m x", "npm install", "sed -i '' s/a/b/ f", "curl -o f https://x"] {
      XCTAssertEqual(risk(cmd), .write, cmd)
    }
  }

  func testUnknown() {
    for cmd in ["curl https://x | sh", "eval $(foo)", "ls `pwd`", "python3 script.py", "somebinary --flag", ""] {
      XCTAssertEqual(risk(cmd), .unknown, cmd)
    }
  }

  func testQuotedSeparatorsDoNotSplit() {
    XCTAssertEqual(risk("echo 'a; rm -rf /'"), .read)
    XCTAssertEqual(risk("grep \"x|rm\" f"), .read)
  }

  func testDecisions() {
    XCTAssertEqual(ApprovalPolicy.decide(kind: "execute", title: "ls", access: .readOnly), .allow)
    XCTAssertEqual(ApprovalPolicy.decide(kind: "execute", title: "ls", access: .full), .allow)
    if case .deny = ApprovalPolicy.decide(kind: "execute", title: "rm x", access: .readOnly) {} else { XCTFail() }
    if case .ask = ApprovalPolicy.decide(kind: "execute", title: "rm x", access: .full) {} else { XCTFail() }
    if case .deny = ApprovalPolicy.decide(kind: "edit", title: "Edit a.swift", access: .readOnly) {} else { XCTFail() }
    XCTAssertEqual(ApprovalPolicy.decide(kind: "edit", title: "Edit a.swift", access: .full), .allow)
    XCTAssertEqual(ApprovalPolicy.decide(kind: "read", title: "Read a.swift", access: .readOnly), .allow)
    if case .ask = ApprovalPolicy.decide(kind: "delete", title: "Delete a", access: .full) {} else { XCTFail() }
    if case .ask = ApprovalPolicy.decide(kind: "execute", title: "weird-tool", access: .readOnly) {} else { XCTFail() }
  }
}

final class SchedulerTests: XCTestCase {
  func job(_ conv: UUID, _ t: TimeInterval, _ s: JobStatus = .queued) -> Job {
    var j = Job(conversationId: conv, prompt: "p", createdAt: Date(timeIntervalSince1970: t)); j.status = s; return j
  }

  func testOnePerConversationAndParallelAcross() {
    let a = UUID(), b = UUID()
    let jobs = [job(a, 1), job(a, 2), job(b, 3)]
    let run = Scheduler.runnable(jobs: jobs, maxConcurrent: 3)
    XCTAssertEqual(run, [jobs[0].id, jobs[2].id])
  }

  func testBusyConversationWaits() {
    let a = UUID()
    let jobs = [job(a, 1, .running), job(a, 2)]
    XCTAssertEqual(Scheduler.runnable(jobs: jobs, maxConcurrent: 3), [])
    XCTAssertEqual(Scheduler.queuePosition(of: jobs[1].id, in: jobs), 2)
  }

  func testApprovalCountsAsBusy() {
    let a = UUID(), b = UUID()
    let jobs = [job(a, 1, .needsApproval), job(a, 2), job(b, 3)]
    XCTAssertEqual(Scheduler.runnable(jobs: jobs, maxConcurrent: 2), [jobs[2].id])
  }

  func testConcurrencyLimit() {
    let jobs = (0..<5).map { job(UUID(), TimeInterval($0)) }
    XCTAssertEqual(Scheduler.runnable(jobs: jobs, maxConcurrent: 2).count, 2)
  }

  func testDedupe() {
    let now = Date()
    XCTAssertTrue(Dedupe.isDuplicate("What time is it?", last: ("what time is it", now.addingTimeInterval(-1)), now: now))
    XCTAssertFalse(Dedupe.isDuplicate("What time is it?", last: ("what time is it", now.addingTimeInterval(-5)), now: now))
    XCTAssertFalse(Dedupe.isDuplicate("a", last: nil, now: now))
  }
}

final class SlashCommandTests: XCTestCase {
  func testBuiltins() {
    XCTAssertEqual(SlashCommands.parseBuiltin("/new"), .new(prompt: nil))
    XCTAssertEqual(SlashCommands.parseBuiltin("/new what time is it"), .new(prompt: "what time is it"))
    XCTAssertEqual(SlashCommands.parseBuiltin("/agent codex"), .agent(.codex))
    XCTAssertEqual(SlashCommands.parseBuiltin("/read"), .access(.readOnly))
    XCTAssertEqual(SlashCommands.parseBuiltin("/full"), .access(.full))
    XCTAssertEqual(SlashCommands.parseBuiltin("/doctor"), .doctor)
    XCTAssertEqual(SlashCommands.parseBuiltin("/prompt"), .prompt(nil))
    XCTAssertEqual(SlashCommands.parseBuiltin("/prompt fix the login bug"), .prompt("fix the login bug"))
    XCTAssertNil(SlashCommands.parseBuiltin("/kirocrew-research do x"))
    XCTAssertNil(SlashCommands.parseBuiltin("hello /new"))
    XCTAssertNil(SlashCommands.parseBuiltin("/agent nope"))
  }

  func testSuggestions() {
    let cmds = SlashCommands.builtins + [SlashCommand(name: "kirocrew", description: "", source: .agent),
                                         SlashCommand(name: ".hidden", description: "", source: .agent)]
    XCTAssertEqual(SlashCommands.suggestions(for: "ne", commands: cmds).map(\.name), ["new"])
    XCTAssertEqual(SlashCommands.suggestions(for: "crew", commands: cmds).map(\.name), ["kirocrew"])
    XCTAssertFalse(SlashCommands.suggestions(for: "", commands: cmds).contains { $0.name == ".hidden" })
    XCTAssertEqual(SlashCommands.activeQuery("/ag"), "ag")
    XCTAssertNil(SlashCommands.activeQuery("/agent kiro"))
  }
}

final class ProtocolTests: XCTestCase {
  func testCodex() {
    XCTAssertEqual(CodexParser.parse(#"{"type":"thread.started","thread_id":"t1"}"#), .threadStarted(id: "t1"))
    XCTAssertEqual(CodexParser.parse(#"{"type":"item.completed","item":{"id":"i","type":"agent_message","text":"pong"}}"#), .message(text: "pong"))
    XCTAssertEqual(CodexParser.parse(#"{"type":"turn.failed","error":{"message":"401"}}"#), .failed(message: "401"))
    XCTAssertNil(CodexParser.parse(#"{"type":"error","message":"Reconnecting... 1/5"}"#))
    XCTAssertNil(CodexParser.parse("Reading additional input from stdin..."))
  }

  func testAcpPermission() {
    let line = #"{"jsonrpc":"2.0","id":0,"method":"session/request_permission","params":{"sessionId":"s","toolCall":{"toolCallId":"tc","title":"rm x"},"options":[{"optionId":"a","kind":"allow_once"},{"optionId":"r","kind":"reject_once"}]}}"#
    guard case let .permission(_, sid, tcid, title, _, options) = AcpParser.parse(line) else { return XCTFail() }
    XCTAssertEqual(sid, "s"); XCTAssertEqual(tcid, "tc"); XCTAssertEqual(title, "rm x")
    XCTAssertEqual(AcpParser.option(for: true, in: options)?.optionId, "a")
    XCTAssertEqual(AcpParser.option(for: false, in: options)?.optionId, "r")
  }

  func testAcpChunkAndResponse() {
    guard case let .textChunk(_, text) = AcpParser.parse(#"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"po"}}}}"#) else { return XCTFail() }
    XCTAssertEqual(text, "po")
    guard case let .response(id, result, err) = AcpParser.parse(#"{"jsonrpc":"2.0","id":3,"result":{"stopReason":"end_turn"}}"#) else { return XCTFail() }
    XCTAssertEqual(id, 3); XCTAssertNil(err); XCTAssertEqual(result?["stopReason"]?.value as? String, "end_turn")
  }
}
