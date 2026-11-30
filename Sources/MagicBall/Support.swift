import AppKit
import Foundation

let homeDir = FileManager.default.homeDirectoryForCurrentUser.path
let appSupportDir: URL = {
  let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MagicBall")
  try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}()
let logURL = URL(fileURLWithPath: "\(homeDir)/Library/Logs/MagicBall.log")
private let launchTime = Date()
private let logQueue = DispatchQueue(label: "magicball.log")

func log(_ message: String) {
  let line = String(format: "[%8.2fs] ", Date().timeIntervalSince(launchTime)) + message + "\n"
  logQueue.async {
    FileHandle.standardError.write(Data(line.utf8))
    if let h = try? FileHandle(forWritingTo: logURL) {
      h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
    } else {
      try? line.write(to: logURL, atomically: true, encoding: .utf8)
    }
  }
}

/// GUI apps don't inherit the login shell PATH, so list the usual places.
let searchPaths = ["\(homeDir)/.local/bin", "/usr/local/bin", "/opt/homebrew/bin", "\(homeDir)/.cargo/bin", "/usr/bin", "/bin"]

func childEnvironment(extra: [String: String] = [:]) -> [String: String] {
  var env = ProcessInfo.processInfo.environment
  env["PATH"] = (searchPaths + [(env["PATH"] ?? "")]).joined(separator: ":")
  env["TERM"] = "dumb"
  env["NO_COLOR"] = "1"
  for (k, v) in extra { env[k] = v }
  return env
}

func findExecutable(_ name: String) -> String? {
  for dir in searchPaths {
    let path = "\(dir)/\(name)"
    if FileManager.default.isExecutableFile(atPath: path) { return path }
  }
  return nil
}

/// Runs a short command and returns (exit code, stdout). For status checks only.
func runQuick(_ path: String, _ args: [String], env: [String: String] = [:], timeout: TimeInterval = 15, completion: @escaping (Int32, String) -> Void) {
  DispatchQueue.global().async {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.environment = childEnvironment(extra: env)
    p.currentDirectoryURL = URL(fileURLWithPath: homeDir)
    let out = Pipe(); p.standardOutput = out; p.standardError = out; p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { DispatchQueue.main.async { completion(-1, "\(error)") }; return }
    let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit(); timer.cancel()
    let text = String(data: data, encoding: .utf8) ?? ""
    DispatchQueue.main.async { completion(p.terminationStatus, text) }
  }
}

/// Splits a byte stream into lines and delivers them on the main queue.
final class LineReader {
  private var buffer = Data()
  private let onLine: (String) -> Void

  init(handle: FileHandle, onLine: @escaping (String) -> Void, onEOF: @escaping () -> Void) {
    self.onLine = onLine
    handle.readabilityHandler = { [weak self] h in
      let data = h.availableData
      if data.isEmpty {
        h.readabilityHandler = nil
        DispatchQueue.main.async { onEOF() }
        return
      }
      self?.consume(data)
    }
  }

  private func consume(_ data: Data) {
    buffer.append(data)
    while let nl = buffer.firstIndex(of: 0x0A) {
      let lineData = buffer[buffer.startIndex..<nl]
      buffer.removeSubrange(buffer.startIndex...nl)
      if let line = String(data: lineData, encoding: .utf8), !line.isEmpty {
        DispatchQueue.main.async { self.onLine(line) }
      }
    }
  }
}

extension CGRect {
  var area: CGFloat { isNull || isEmpty ? 0 : width * height }
}

extension NSScreen {
  static var withMouse: NSScreen {
    let p = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
  }
}
