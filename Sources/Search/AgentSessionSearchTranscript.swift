import CmuxAgentChat
import Foundation

/// The searchable text of one agent session, read incrementally from its
/// transcript JSONL.
///
/// `refresh()` reads only the bytes appended since the previous call and
/// parses the complete lines with the agent's own transcript parser. A file
/// that shrank or was replaced (new inode) restarts the read from the top.
/// Each read covers at most the last `readByteLimit` bytes, so a very long
/// session, or one that grew a lot between palette opens, costs one bounded
/// read; the line the cap cuts through is skipped.
///
/// `refresh()` does blocking file I/O; `AgentSessionSearchTranscripts` runs
/// it on a dedicated queue, never on the main actor.
struct AgentSessionSearchTranscript: Sendable {
    static let defaultReadByteLimit: UInt64 = 32 * 1024 * 1024
    /// Lines handed to the parser per call, to keep one batch's strings bounded.
    static let parseBatchLineCount = 2_000
    /// Longer lines are skipped unparsed. They carry image or file payloads in
    /// tool results (about 70% of the bytes of the largest transcripts measured
    /// on 2026-09-30) whose text the parser would clamp to 16 KB anyway.
    static let maxParsedLineBytes = 256 * 1024

    let path: String
    let agentKind: ChatAgentKind
    let readByteLimit: UInt64
    private(set) var text = AgentSessionSearchText()

    init(
        path: String,
        agentKind: ChatAgentKind,
        readByteLimit: UInt64 = AgentSessionSearchTranscript.defaultReadByteLimit
    ) {
        self.path = path
        self.agentKind = agentKind
        self.readByteLimit = readByteLimit
    }
}

/// Bounded text collected from parsed transcript messages.
///
/// Prompts the user typed are the strongest search signal and stay longest:
/// they keep up to `promptByteLimit` UTF-8 bytes, oldest dropped first.
/// Agent replies and tool traffic keep the newest `otherByteLimit` bytes.
/// The first prompt is kept apart so the session's opening ask survives both
/// limits.
struct AgentSessionSearchText: Equatable, Sendable {
    static let promptByteLimit = 100_000
    static let otherByteLimit = 300_000

    private(set) var firstPrompt: String?
    /// Entries appended so far, so a reader can tell whether a parse added text.
    private(set) var appendedEntryCount = 0
    private var prompts = BoundedTextQueue(byteLimit: promptByteLimit)
    private var others = BoundedTextQueue(byteLimit: otherByteLimit)

    var isEmpty: Bool { firstPrompt == nil && prompts.isEmpty && others.isEmpty }

    /// The document text, one message per line in conversation order. The
    /// first prompt leads it again only once the prompt budget dropped it.
    var documentText: String {
        let messages = (prompts.entries + others.entries).sorted { $0.seq < $1.seq }.map(\.text)
        let lead = prompts.droppedAny ? [firstPrompt].compactMap { $0 } : []
        return (lead + messages).joined(separator: "\n")
    }

    mutating func append(_ result: ChatTranscriptParseResult) {
        for message in result.messages {
            guard let entry = Self.entry(for: message) else { continue }
            if entry.isPrompt {
                if firstPrompt == nil { firstPrompt = entry.text }
                prompts.append(entry.text, seq: appendedEntryCount)
            } else {
                others.append(entry.text, seq: appendedEntryCount)
            }
            appendedEntryCount += 1
        }
        // Completed tool runs re-emit their message with the output filled in;
        // only the output is new.
        for message in result.updatedMessages {
            if let output = Self.completedOutput(of: message) {
                others.append(output, seq: appendedEntryCount)
                appendedEntryCount += 1
            }
        }
    }

    static func entry(for message: ChatMessage) -> (isPrompt: Bool, text: String)? {
        let parts: [String?]
        var isPrompt = false
        switch message.kind {
        case .prose(let prose):
            isPrompt = message.role == .user
            parts = [prose.text]
        case .toolUse(let tool):
            parts = [tool.toolName, tool.summary, tool.inputDetail, tool.output]
        case .terminal(let capture):
            parts = [capture.command, capture.output]
        case .fileEdit(let edit):
            parts = [edit.filePath]
        case .question(let question):
            parts = [question.prompt] + question.options.map(\.label)
        case .permissionRequest(let request):
            parts = [request.title, request.subject]
        case .thought, .status, .attachment, .unsupported:
            return nil
        }
        let text = parts
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return text.isEmpty ? nil : (isPrompt, text)
    }

    static func completedOutput(of message: ChatMessage) -> String? {
        let output: String?
        switch message.kind {
        case .toolUse(let tool):
            output = tool.output
        case .terminal(let capture):
            output = capture.output
        default:
            output = nil
        }
        let trimmed = output?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Oldest-first text entries that drop from the front past a UTF-8 byte limit.
/// The newest entry always stays, even when it alone is over the limit.
struct BoundedTextQueue: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        /// Position in the conversation, shared across queues.
        let seq: Int
        let text: String
    }

    let byteLimit: Int
    private var storage: [Entry] = []
    private var head = 0
    private var bytes = 0
    /// Whether the byte limit has ever dropped an entry.
    private(set) var droppedAny = false

    init(byteLimit: Int) {
        self.byteLimit = byteLimit
    }

    var isEmpty: Bool { head == storage.count }

    /// Live entries, oldest first.
    var entries: ArraySlice<Entry> { storage[head...] }

    mutating func append(_ text: String, seq: Int) {
        storage.append(Entry(seq: seq, text: text))
        bytes += text.utf8.count
        while bytes > byteLimit, head < storage.count - 1 {
            bytes -= storage[head].text.utf8.count
            head += 1
            droppedAny = true
        }
        // Compact once the dropped prefix outgrows the live entries.
        if head > 64, head * 2 > storage.count {
            storage.removeFirst(head)
            head = 0
        }
    }

    static func == (lhs: BoundedTextQueue, rhs: BoundedTextQueue) -> Bool {
        lhs.byteLimit == rhs.byteLimit
            && lhs.bytes == rhs.bytes
            && lhs.droppedAny == rhs.droppedAny
            && lhs.entries.elementsEqual(rhs.entries)
    }
}
