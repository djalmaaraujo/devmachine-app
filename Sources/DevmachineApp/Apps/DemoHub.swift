import Foundation
import DevmachineCore

/// The demo's views app: the CLI's own example package (`acme-hub`), as
/// `apps list` prints it, answered from canned JSON instead of a machine.
enum DemoHub {
    static let listing = #"""
{"format": 1, "apps": [{"id": "acme-hub/hub", "package": "acme-hub", "app": "hub", "title": "Hub", "summary": "Connect services, hand out keys.", "icon": "point.3.connected.trianglepath.dotted", "sidebar": true, "rail": true, "order": 0, "origin": "local", "trust": "local", "version": "", "path": "/config/packages/acme-hub/apps/hub/app.yml", "screen": {"kind": "views", "views": {"sources": {"connector": {"run": "connector {id}"}, "connector-fields": {"run": "connector-fields {id}"}, "connectors": {"run": "connectors", "every": "60s"}, "keys": {"run": "keys", "items": "keys"}, "setup": {"run": "setup"}}, "tabs": [{"id": "connectors", "title": "Connectors", "view": "list", "source": "connectors", "search": true, "filters": [{"field": "installed", "title": "Show", "options": [{"value": "true", "title": "Installed"}, {"value": "false", "title": "Not installed"}]}, {"field": "origin", "options": [{"value": "catalog", "title": "catalog"}, {"value": "custom", "title": "custom"}]}], "group": "category", "row": {"title": "{name}", "detail": "{description}", "icon": "{icon}", "badges": [{"text": "{status}", "tones": {"connected": "ok", "error": "bad", "needs-auth": "warn"}, "when": "installed == true"}, {"text": "{origin}"}]}, "open": "connector", "empty": {"title": "No connectors", "detail": "Nothing matches what you typed."}, "actions": {"primary": {"title": "Add custom", "icon": "plus", "open": "add-custom"}, "row": [{"title": "Connect", "style": "primary", "when": "installed == false", "open": "connect"}, {"title": "Sign in", "style": "primary", "when": "status == needs-auth", "open": "connect"}, {"title": "Configure", "when": "status in [connected, error]", "open": "configure"}, {"title": "Copy address", "when": "installed == true", "copy": "{url}"}, {"title": "Open docs", "url": "{docs}"}, {"title": "Disconnect", "style": "destructive", "when": "installed == true", "confirm": {"title": "Disconnect {name}?", "detail": "Agents that use it stop working.", "destructive": true}, "run": "disconnect {id}"}]}}, {"id": "keys", "title": "Keys", "view": "list", "source": "keys", "row": {"title": "{label}", "detail": "Made {created}", "badges": [{"text": "{scope}"}]}, "empty": {"title": "No keys yet", "detail": "A key lets an agent reach the hub."}, "actions": {"primary": {"title": "New key", "style": "primary", "open": "new-key"}, "row": [{"title": "Revoke", "style": "destructive", "confirm": {}, "run": "key-revoke {id}"}]}}, {"id": "setup", "title": "Setup", "badge": {"source": "setup", "when": "done == false"}, "view": "list", "source": "setup", "row": {"title": "{title}", "detail": "{detail}", "badges": [{"text": "{state}", "tones": {"done": "ok", "todo": "warn"}}]}, "actions": {"primary": {"title": "Check again", "refresh": ["setup"]}}}], "details": {"connector": {"title": "{name}", "source": "connector", "fields": [{"title": "Status", "value": "{status}"}, {"title": "Address", "value": "{url}", "copy": true, "when": "installed == true"}, {"title": "Token", "value": "{token}", "copy": true, "secret": true, "when": "installed == true"}, {"title": "About", "value": "{description}"}], "actions": [{"title": "Connect", "style": "primary", "when": "installed == false", "open": "connect"}, {"title": "Refresh", "refresh": ["connector"]}]}}, "forms": {"add-custom": {"title": "Add a custom connector", "steps": [{"title": "Start from", "pick": {"source": "connectors", "title": "{name}", "detail": "{description}", "search": true}}, {"fields": [{"id": "name", "title": "Name", "type": "text", "required": true}, {"id": "url", "title": "Address", "type": "url", "required": true}]}], "submit": {"title": "Add", "run": "configure {id} --custom"}}, "configure": {"title": "Configure {name}", "steps": [{"fields": [{"id": "label", "title": "Label", "type": "text", "required": true, "default": "{name}"}, {"id": "endpoint", "title": "Endpoint", "type": "url", "placeholder": "https://api.example.com"}, {"id": "token", "title": "API token", "type": "secret", "help": "Kept on the machine, never shown again."}, {"id": "scope", "title": "Scope", "type": "select", "default": "read", "options": [{"value": "read", "title": "Read only"}, {"value": "write", "title": "Read and write"}]}, {"id": "groups", "title": "Groups", "type": "multi-select", "options": [{"value": "engineering", "title": "engineering"}, {"value": "support", "title": "support"}, {"value": "everyone", "title": "everyone"}]}, {"id": "enabled", "title": "Enabled", "type": "toggle", "default": "true"}, {"id": "notes", "title": "Notes", "type": "textarea", "when": "form.scope == write"}]}], "submit": {"title": "Save", "run": "configure {id}"}}, "connect": {"title": "Connect {name}", "steps": [{"when": "auth == oauth", "note": "{name} asks you to sign in with your own account. A browser page opens, and this window waits for it."}, {"title": "Settings", "when": "needs_setup == true", "fields_from": "connector-fields"}], "submit": {"title": "Connect", "run": "connect {id}", "await": {"run": "status {id}", "until": "status == connected", "every": "3s", "timeout": "5m"}}}, "new-key": {"title": "New key", "steps": [{"fields": [{"id": "label", "title": "Label", "type": "text", "required": true}, {"id": "scope", "title": "Scope", "type": "select", "default": "read", "options": [{"value": "read", "title": "read"}, {"value": "write", "title": "write"}]}]}], "submit": {"title": "Make key", "run": "key-new"}}}}, "machine": "main", "machines": ["main"]}, "available": true, "unavailable_reason": ""}], "problems": []}
"""#

    static var app: AppEntry? {
        (try? AppCatalog.decode(Data(listing.utf8)))?.apps.first
    }

    private static let sources: [String: String] = [
        "connectors": #"[{"id": "tracker", "name": "Tracker", "description": "Issues and projects", "category": "Work", "origin": "catalog", "icon": "checklist", "auth": "oauth", "needs_setup": false, "installed": true, "status": "connected", "url": "https://hub.example.com/c/tracker", "docs": "https://example.com/docs/tracker", "token": "tok_tracker_example"}, {"id": "mail", "name": "Mail", "description": "Read and send mail", "category": "Work", "origin": "catalog", "icon": "envelope", "auth": "oauth", "needs_setup": false, "installed": false, "status": "none", "url": "https://hub.example.com/c/mail", "docs": "https://example.com/docs/mail", "token": "tok_mail_example"}, {"id": "warehouse", "name": "Warehouse", "description": "Query the data warehouse", "category": "Data", "origin": "catalog", "icon": "cylinder.split.1x2", "auth": "token", "needs_setup": true, "installed": true, "status": "needs-auth", "url": "https://hub.example.com/c/warehouse", "docs": "https://example.com/docs/warehouse", "token": "tok_warehouse_example"}, {"id": "wiki", "name": "Wiki", "description": "Search the team wiki", "category": "Data", "origin": "custom", "icon": "book", "auth": "token", "needs_setup": true, "installed": false, "status": "none", "url": "https://hub.example.com/c/wiki", "docs": "https://example.com/docs/wiki", "token": "tok_wiki_example"}]"#,
        "keys": #"[{"id": "k1", "label": "laptop", "scope": "read", "created": "2026-11-02"}]"#,
        "setup": #"[{"id": "dns", "title": "Point a name at the hub", "detail": "hub.example.com", "state": "done", "done": true}, {"id": "tls", "title": "Get a certificate", "detail": "Waiting for the name", "state": "todo", "done": false}]"#,
        "connector-fields": #"{"fields": [{"id": "endpoint", "title": "Endpoint", "type": "url", "required": true, "placeholder": "https://warehouse.example.com"}, {"id": "token", "title": "API token", "type": "secret", "required": true}]}"#,
    ]

    /// The walk makes every source fail, or answer with no item, to look
    /// at those two states.
    nonisolated(unsafe) static var mode = ""

    static let runner = AppViewsRunner(
        data: { _, source, context in
            if mode == "failing" {
                return try decode(#"{"ok": false, "message": "ssh: connect to host main: Operation timed out"}"#)
            }
            if mode == "empty" { return try decode(#"{"ok": true, "data": []}"#) }
            if source == "connector" {
                let all = try JSONDecoder().decode([AppJSON].self, from: Data((sources["connectors"] ?? "[]").utf8))
                let item = all.first { $0.value(at: "id")?.text == context.lookup("id") } ?? .object([:])
                return try decode(#"{"ok": true, "data": "# + String(data: try JSONEncoder().encode(item), encoding: .utf8)! + "}")
            }
            return try decode(#"{"ok": true, "data": "# + (sources[source] ?? "[]") + "}")
        },
        run: { _, action, waits, context in
            if waits { return Data(#"{"ok": true, "done": true, "item": {"status": "connected"}}"#.utf8) }
            switch action {
            case "forms.new-key.submit":
                if context.lookup("form.label") == "laptop" {
                    return Data(#"{"ok": false, "message": "That key was not made.", "errors": {"label": "There is already a key called laptop."}}"#.utf8)
                }
                return Data(#"{"ok": true, "refresh": ["keys"], "result": {"title": "Your new key", "note": "It is shown once. Copy it now.", "fields": [{"title": "Key", "value": "hub_live_example_0123456789", "copy": true, "secret": true}, {"title": "Address", "value": "https://hub.example.com/mcp", "copy": true}]}}"#.utf8)
            case "forms.connect.submit":
                return Data(#"{"ok": true, "message": "Finish signing in to Mail in your browser.", "url": "https://example.com/signin/mail"}"#.utf8)
            default:
                return Data(#"{"ok": true, "message": "Done."}"#.utf8)
            }
        })

    private static func decode(_ text: String) throws -> AppViewData {
        try JSONDecoder().decode(AppViewData.self, from: Data(text.utf8))
    }
}
