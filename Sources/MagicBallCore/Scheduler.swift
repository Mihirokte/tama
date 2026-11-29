import Foundation

/// Decides which queued jobs may start.
///
/// Rules:
/// - One job at a time per conversation: an agent session takes one prompt at a
///   time, and a follow-up needs the previous answer.
/// - Different conversations run in parallel, up to `maxConcurrent`.
/// - Oldest first.
public enum Scheduler {
  public static func runnable(jobs: [Job], maxConcurrent: Int) -> [UUID] {
    let busyConversations = Set(jobs.filter { $0.status == .running || $0.status == .needsApproval }.map(\.conversationId))
    var running = jobs.filter { $0.status == .running || $0.status == .needsApproval }.count
    var claimed = busyConversations
    var result: [UUID] = []
    for job in jobs.filter({ $0.status == .queued }).sorted(by: { $0.createdAt < $1.createdAt }) {
      guard running < maxConcurrent else { break }
      guard !claimed.contains(job.conversationId) else { continue }
      claimed.insert(job.conversationId)
      result.append(job.id)
      running += 1
    }
    return result
  }

  /// Position in its conversation's queue (1 = next), or nil if not queued.
  public static func queuePosition(of jobId: UUID, in jobs: [Job]) -> Int? {
    guard let job = jobs.first(where: { $0.id == jobId }), job.status == .queued else { return nil }
    let ahead = jobs.filter { $0.conversationId == job.conversationId && $0.status.isActive && $0.createdAt < job.createdAt }
    return ahead.count + 1
  }
}

/// Guards against the same request being sent twice by accident (double
/// Enter, a voice result arriving twice).
public enum Dedupe {
  public static func isDuplicate(_ text: String, last: (text: String, at: Date)?, now: Date, window: TimeInterval = 2) -> Bool {
    guard let last else { return false }
    return normalize(text) == normalize(last.text) && now.timeIntervalSince(last.at) < window
  }

  static func normalize(_ s: String) -> String {
    s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
  }
}
