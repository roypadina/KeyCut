import Darwin
import Foundation
import Testing
@testable import KeyCutCore

@Suite("keycut: keys, commands, socket")
struct AgentCLITests {
    private func keys(_ t: String) throws -> KeyCombo { try KeySyntax.parse(t) }

    @Test("key syntax: names, symbols, hyper, modifier-only")
    func keySyntax() throws {
        let optM = KeyCombo(keyCode: 46, modifiers: [.option])
        #expect(try keys("opt+m") == optM)
        #expect(try keys("⌥M") == optM)
        #expect(try keys("Alt+M") == optM)
        #expect(try keys("option + m") == optM)
        #expect(try keys("cmd+shift+s") == KeyCombo(keyCode: 1, modifiers: [.command, .shift]))
        #expect(try keys("⇧⌘S") == KeyCombo(keyCode: 1, modifiers: [.command, .shift]))
        #expect(try keys("ctrl+opt+cmd+s") == KeyCombo(keyCode: 1, modifiers: [.control, .option, .command]))
        #expect(try keys("hyper+r") == KeyCombo(keyCode: 15, modifiers: .hyper))
        #expect(try keys("cmd+space") == KeyCombo(keyCode: 49, modifiers: [.command]))
        #expect(try keys("ctrl+f5") == KeyCombo(keyCode: 96, modifiers: [.control]))
        #expect(try keys("opt+1") == KeyCombo(keyCode: 18, modifiers: [.option]))
        #expect(try keys("cmd+shift") == KeyCombo(keyCode: KeyCombo.noKey, modifiers: [.command, .shift]))
        #expect(try keys("⌘⇧") == KeyCombo(keyCode: KeyCombo.noKey, modifiers: [.command, .shift]))
        #expect(try keys("cmd+shift+shift") == KeyCombo(keyCode: 56, modifiers: [.command]))
        #expect(try keys("⌘⇧⇧") == KeyCombo(keyCode: 56, modifiers: [.command]))
        #expect(try keys("cmd+cmd") == KeyCombo(keyCode: 55, modifiers: []))
    }

    @Test("key syntax: clear errors")
    func keySyntaxErrors() {
        for (bad, says) in [("cmd+foo", "unknown key or modifier \"foo\""), ("a+b", "two keys"), ("m+cmd", "modifier after the key"),
                            ("cmd+cmd+shift+shift", "only one modifier"), ("hyper+hyper", "hyper can't be tapped twice"),
                            ("", "no keys"), ("cmd+", "unknown key or modifier \"\"")] {
            do {
                _ = try KeySyntax.parse(bad)
                Issue.record("\(bad) parsed")
            } catch {
                #expect("\(error)".contains(says), "\(bad): \(error)")
            }
        }
    }

    @Test("key text reads back to the same keys")
    func keyText() throws {
        for t in ["opt+m", "cmd+shift+s", "ctrl+opt+cmd+s", "hyper+r", "cmd+shift", "cmd+shift+shift", "cmd+space", "ctrl+f5", "opt+shift+1"] {
            let combo = try keys(t)
            #expect(try keys(KeySyntax.text(combo)) == combo, "\(t)")
        }
        #expect(KeySyntax.text(try keys("⌥M")) == "opt+m")
        #expect(KeySyntax.text(try keys("⌘⇧⇧")) == "cmd+shift+shift")
    }

    @Test("commands: options, required, either/or, help, json")
    func parse() throws {
        let add = try AgentCLI.parse(["shortcuts", "add", "--keys", "opt+m", "--name", "Start Notetaker", "--global", "--show-name", "on", "--json"])
        #expect(add.command == "shortcuts add" && add.option("keys") == "opt+m" && add.option("name") == "Start Notetaker")
        #expect(add.has("global") && add.json && add.help == nil)
        func usage(_ args: [String], _ says: String) {
            #expect(throws: AgentCLI.UsageError.self) { try AgentCLI.parse(args) }
            do { _ = try AgentCLI.parse(args) } catch { #expect("\(error)".contains(says), "\(args): \(error)") }
        }
        usage(["shortcuts", "add", "--keys", "opt+m", "--global"], "--name is required")
        usage(["shortcuts", "add", "--keys", "opt+m", "--name", "x"], "--app <app> or --global")
        usage(["shortcuts", "add", "--keys", "opt+m", "--name", "x", "--app", "Safari", "--global"], "not both")
        usage(["shortcuts", "add", "--keys", "opt+zz", "--name", "x", "--global"], "unknown key or modifier \"zz\"")
        usage(["shortcuts", "add", "--keys", "opt+m", "--name", "x", "--global", "--show-name", "maybe"], "on or off")
        usage(["shortcuts", "add", "--keys", "opt+m", "--name", "x", "--global", "--colour", "red"], "no option --colour")
        usage(["shortcuts", "rename", "--name", "x"], "usage: keycut shortcuts rename")
        usage(["shortcuts", "fly"], "unknown command \"shortcuts fly\"")
        usage(["dance"], "unknown command \"dance\"")
        usage(["library", "show", "--row", "a", "--category", "b"], "one of --row")
        usage(["settings", "set", "sort"], "usage: keycut settings set")
        usage(["order", "move", "opt+m"], "give one of --before or --after")
        usage(["order", "move-app", "Safari", "--before", "global", "--after", "Notes"], "give one of --before or --after")
        usage(["library", "offer", "cmd+t", "maybe"], "on or off")
        usage(["shortcuts", "add", "--keys", "f5", "--name", "x", "--global"], "KeyCut never sees F5")
        usage(["shortcuts", "edit", "abcd1234", "--keys", "shift+a"], "KeyCut never sees ⇧A")
        #expect(try AgentCLI.parse(["settings", "set", "--help"]).help?.contains("source.raycast") == true)
        #expect(try AgentCLI.parse([]).help?.contains("COMMANDS") == true)
        #expect(try AgentCLI.parse(["help"]).help?.contains("keycut shortcuts add") == true)
        #expect(try AgentCLI.parse(["shortcuts", "add", "--help"]).help?.hasPrefix("keycut shortcuts add --keys") == true)
        #expect(try AgentCLI.parse(["shortcuts"]).help?.contains("keycut shortcuts remove") == true)
        #expect(try AgentCLI.parse(["help", "settings"]).help?.contains("preset.apps") == true)
    }

    @Test("help covers every command, key form and setting")
    func helpIsComplete() {
        let help = AgentCLI.help("")
        for c in AgentCLI.commands { #expect(help.contains("  keycut \(c.name)" + (c.usage.isEmpty ? "\n" : " ")), "\(c.name)") }
        for s in AgentSettings.all { #expect(help.contains(s.key), "\(s.key)") }
        for form in ["opt+m", "⌥M", "cmd+shift+s", "ctrl+opt+cmd+s", "hyper+r", "cmd+shift ", "cmd+shift+shift"] {
            #expect(help.contains(form), "\(form)")
        }
        #expect(help.contains("3 KeyCut is not running"))
    }

    @Test("request and response survive the wire")
    func codec() throws {
        let request = AgentRequest(args: ["shortcuts", "add", "--keys", "⌥M", "--name", "Wispr Flow: \"Start\" Notetaker"])
        #expect(try JSONDecoder().decode(AgentRequest.self, from: JSONEncoder().encode(request)) == request)
        let response = AgentResponse(.notFound, "keycut: no shortcut on ⌥M\nsecond line")
        #expect(try JSONDecoder().decode(AgentResponse.self, from: JSONEncoder().encode(response)) == response)
        #expect(response.code == 4)
    }

    @Test("socket round trip in process; 0600; nobody listening is 'not running'")
    func socket() throws {
        let path = NSTemporaryDirectory() + "kc-\(UUID().uuidString.prefix(8)).sock"
        #expect(throws: AgentSocket.Failure.notRunning) { try AgentSocket.send(AgentRequest(args: ["x"]), to: path) }
        let server = try AgentSocket.Server(path: path) { request in
            AgentResponse(request.args.first == "fail" ? .notFound : .ok, "got " + request.args.joined(separator: " "))
        }
        var info = stat()
        #expect(stat(path, &info) == 0 && info.st_mode & 0o777 == 0o600)
        #expect(try AgentSocket.send(AgentRequest(args: ["shortcuts", "list", "--json"]), to: path) == AgentResponse(.ok, "got shortcuts list --json"))
        #expect(try AgentSocket.send(AgentRequest(args: ["fail", "⌥M"]), to: path) == AgentResponse(.notFound, "got fail ⌥M"))
        let big = String(repeating: "x", count: 200_000)
        #expect(try AgentSocket.send(AgentRequest(args: [big]), to: path).output.count == big.count + 4)
        server.stop()
        #expect(throws: AgentSocket.Failure.notRunning) { try AgentSocket.send(AgentRequest(args: ["x"]), to: path) }
    }
}
