import ArgumentParser
import Foundation

struct ListWindowsCommand: SharedLegacyFacadeCommand {
    @Argument(parsing: .allUnrecognized) var arguments: [String] = []
    static let configuration = CommandConfiguration(commandName: "list-windows", helpNames: [])
}

struct CurrentWindowCommand: SharedLegacyFacadeCommand {
    @Argument(parsing: .allUnrecognized) var arguments: [String] = []
    static let configuration = CommandConfiguration(commandName: "current-window", helpNames: [])
}

struct NewWindowCommand: SharedLegacyFacadeCommand {
    @Argument(parsing: .allUnrecognized) var arguments: [String] = []
    static let configuration = CommandConfiguration(commandName: "new-window", helpNames: [])
}

struct FocusWindowCommand: SharedLegacyFacadeCommand {
    @Option(name: .customLong("window"), completion: windowCompletion) var target: String?
    @Argument(parsing: .allUnrecognized) var arguments: [String] = []
    static let configuration = CommandConfiguration(commandName: "focus-window", helpNames: [])
}

struct CloseWindowCommand: SharedLegacyFacadeCommand {
    @Option(name: .customLong("window"), completion: windowCompletion) var target: String?
    @Flag(name: .customLong("force")) var force = false
    @Argument(parsing: .allUnrecognized) var arguments: [String] = []
    static let configuration = CommandConfiguration(commandName: "close-window", helpNames: [])
}

struct ResizeWindowCommand: SharedLegacyFacadeCommand {
    @Option(name: .customLong("window"), completion: windowCompletion) var target: String?
    // Strings, not Double: the legacy parser owns the positive-number check.
    @Option(name: .customLong("width")) var width: String?
    @Option(name: .customLong("height")) var height: String?
    @Argument(parsing: .allUnrecognized) var arguments: [String] = []
    static let configuration = CommandConfiguration(commandName: "resize-window", helpNames: [])
}

