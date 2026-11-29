// Sends a debug action to a Magic Ball launched with MAGICBALL_DEBUG=1.
import Foundation
let action = CommandLine.arguments.dropFirst().joined(separator: " ")
DistributedNotificationCenter.default().postNotificationName(Notification.Name("dev.magicball.debug"), object: action, userInfo: nil, deliverImmediately: true)
