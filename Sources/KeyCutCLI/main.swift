import Foundation
import KeyCutCore

/// `keycut`: KeyCut from the command line, for agents and scripts. Help and usage errors are answered here; every
/// other command goes to the running app over its local socket (AgentSocket), which applies it.
let args = Array(CommandLine.arguments.dropFirst())
let json = args.contains("--json")

func finish(_ code: AgentExit, _ text: String) -> Never {
    let out = text.isEmpty || text.hasSuffix("\n") ? text : text + "\n"
    // with --json the answer (an error too) is JSON on stdout; text errors go to stderr
    (code == .ok || json ? FileHandle.standardOutput : FileHandle.standardError).write(Data(out.utf8))
    exit(code.rawValue)
}

func failure(_ code: AgentExit, _ message: String) -> Never {
    guard json else { finish(code, "keycut: \(message)") }
    let body = try? JSONSerialization.data(withJSONObject: ["error": message, "code": Int(code.rawValue)], options: [.sortedKeys])
    finish(code, body.map { String(decoding: $0, as: UTF8.self) } ?? "{}")
}

do {
    if let help = try AgentCLI.parse(args).help { finish(.ok, help) }
} catch let e as AgentCLI.UsageError {
    failure(.usage, e.description)
}

do {
    let response = try AgentSocket.send(AgentRequest(args: args))
    finish(AgentExit(rawValue: response.code) ?? .failed, response.output)
} catch AgentSocket.Failure.notRunning {
    failure(.notRunning, "KeyCut is not running; open KeyCut first")
} catch {
    failure(.failed, "\(error)")
}
