#if DEBUG
import Foundation
import DevmachineCore

/// Debug builds only. A second Home page for the website's "Ask for a
/// dashboard" loop: one workspace's machine numbers, site, services, logs,
/// pull requests, agent sessions and a few controls. The board is the file
/// an agent would write (`boards/home/globex.yml`), read through the app's
/// own board reader; every answer on it is a seed (`DemoWidgetSeed`), so
/// nothing runs and no approval is asked.
@MainActor
enum DemoDashboard {
    static let pageName = "globex"
    static let page = HomePage(name: pageName)
    static let site = "globex.example.com"

    static let load = "load"
    static let cpu = "cpu"
    static let memory = "memory"
    static let disk = "disk"
    static let loadChart = "load-chart"
    static let uptime = "site"
    static let services = "services"
    static let processes = "processes"
    static let logs = "logs"
    static let checks = "checks"
    static let sessions = "sessions"
    static let maintenance = "maintenance"
    static let actions = "actions"
    static let openSite = "open-site"

    static let restartLabel = "Restart web"

    /// The canvas the site walk draws on, with the sidebar open.
    static let walkCanvasWidth = 1329

    // MARK: - The board

    private static let margin = 64
    private static let gap = 16
    /// The site's bar and its log read as one block, so they sit closer.
    private static let siteGap = 8

    /// Four columns across the canvas, the last one ending at the margin.
    static func columns(canvasWidth: Int) -> (x: [Int], w: Int, last: Int) {
        let usable = max(4 * 160 + 3 * gap, canvasWidth - 2 * margin)
        let width = (usable - 3 * gap) / 4
        let xs = (0..<4).map { margin + $0 * (width + gap) }
        return (xs, width, margin + usable - xs[3])
    }

    /// `boards/home/globex.yml`, laid out for a canvas this wide. Rows from
    /// the top: the machine's numbers, the load chart with services and
    /// processes, the site with its log beside pull requests and agent
    /// sessions, then the controls.
    static func boardText(canvasWidth: Int = walkCanvasWidth) -> String {
        let (x, w, last) = columns(canvasWidth: canvasWidth)
        let double = 2 * w + gap
        let rowB = 24 + statHeight + gap
        let rowC = rowB + chartHeight + gap
        let logY = rowC + uptimeHeight + siteGap
        let rowD = rowC + listHeight + gap
        return #"""
            format: 1
            surface: home
            widgets:
              - id: \#(load)
                title: Load
                source: {kind: command, run: "cut -d' ' -f1 /proc/loadavg", shell: true, target: {workspace: globex}, every: 30s, parse: number}
                view: {kind: stat, window: 1h, good: down, warn: 2, crit: 4}
                frame: {x: \#(x[0]), y: 24, w: \#(w), h: \#(statHeight)}
                size: custom
              - id: \#(cpu)
                title: CPU
                source: {kind: command, run: "top -bn1 | awk '/^%Cpu/ {print 100 - $8}'", shell: true, target: {workspace: globex}, every: 30s, parse: number}
                view: {kind: stat, unit: "%", window: 1h, good: down, warn: 70, crit: 90}
                frame: {x: \#(x[1]), y: 24, w: \#(w), h: \#(statHeight)}
                size: custom
              - id: \#(memory)
                title: Memory
                source: {kind: command, run: "free | awk '/^Mem/ {printf \"%.0f\", $3 / $2 * 100}'", shell: true, target: {workspace: globex}, every: 30s, parse: number}
                view: {kind: stat, unit: "%", window: 1h, good: down, warn: 80, crit: 92}
                frame: {x: \#(x[2]), y: 24, w: \#(w), h: \#(statHeight)}
                size: custom
              - id: \#(disk)
                title: Disk
                source: {kind: command, run: "df -BG --output=used / | tail -1 | tr -dc 0-9", shell: true, target: {workspace: globex}, every: 5m, parse: number}
                view: {kind: progress, goal: 80, unit: GB, warn: 80, crit: 92}
                frame: {x: \#(x[3]), y: 24, w: \#(last), h: \#(statHeight)}
                size: custom
              - id: \#(loadChart)
                title: Load over time
                source: {kind: command, run: "cut -d' ' -f1 /proc/loadavg", shell: true, target: {workspace: globex}, every: 30s, parse: number}
                view: {kind: timeseries, range: 1h}
                frame: {x: \#(x[0]), y: \#(rowB), w: \#(double), h: \#(chartHeight)}
                size: custom
              - id: \#(services)
                title: Services
                source: {kind: command, run: "cd ~/globex && docker compose ps --format json | jq -s 'map({name: .Service, state: .State})'", shell: true, target: {workspace: globex}, every: 30s, parse: json}
                view: {kind: grid}
                frame: {x: \#(x[2]), y: \#(rowB), w: \#(w), h: \#(chartHeight)}
                size: custom
              - id: \#(processes)
                title: Top processes
                source: {kind: command, run: "ps -eo comm,pcpu --sort=-pcpu --no-headers | head -6 | jq -Rn '[inputs | split(\" \") | map(select(. != \"\")) | {name: .[0], cpu: (.[1] | tonumber)}]'", shell: true, target: {workspace: globex}, every: 30s, parse: json}
                view: {kind: top, value: "{{item.cpu}}", unit: "%", limit: 6, max: 100}
                frame: {x: \#(x[3]), y: \#(rowB), w: \#(last), h: \#(chartHeight)}
                size: custom
              - id: \#(uptime)
                title: \#(site)
                source: {kind: url, url: "https://\#(site)/health", every: 60s}
                view: {kind: uptime, window: 24h, slices: 48}
                frame: {x: \#(x[0]), y: \#(rowC), w: \#(double), h: \#(uptimeHeight)}
                size: custom
              - id: \#(logs)
                title: Errors and warnings
                source: {kind: command, run: "cd ~/globex && docker compose logs --no-color --tail 200", shell: true, target: {workspace: globex}, every: 30s}
                view: {kind: log, pattern: "error|warn|timeout", ignore_case: true, tail: 40}
                frame: {x: \#(x[0]), y: \#(logY), w: \#(double), h: \#(listHeight - uptimeHeight - siteGap)}
                size: custom
              - id: \#(checks)
                type: devmachine-app/pull-request-checks
                frame: {x: \#(x[2]), y: \#(rowC), w: \#(w)}
                size: auto
              - id: \#(sessions)
                type: devmachine-app/agent-sessions
                frame: {x: \#(x[3]), y: \#(rowC), w: \#(last)}
                size: auto
              - id: \#(maintenance)
                title: Maintenance mode
                source: {kind: command, run: "test -f ~/globex/maintenance.flag && echo on || echo off", shell: true, target: {workspace: globex}, every: 60s}
                view:
                  kind: toggle
                  icon: wrench.and.screwdriver
                  turn_on: {run: touch, args: [globex/maintenance.flag], target: {workspace: globex}}
                  turn_off: {run: rm, args: [-f, globex/maintenance.flag], target: {workspace: globex}}
                frame: {x: \#(x[0]), y: \#(rowD), w: \#(w), h: \#(controlHeight)}
                size: custom
              - id: \#(actions)
                title: Actions
                source: {kind: none}
                view:
                  kind: buttons
                  columns: 3
                  buttons:
                    - {label: \#(restartLabel), icon: arrow.clockwise, run: "cd ~/globex && docker compose restart web", shell: true, target: {workspace: globex}}
                    - {label: Deploy, icon: shippingbox, run: "cd ~/globex && git pull --ff-only && docker compose up -d --build", shell: true, target: {workspace: globex}, timeout: 10m}
                    - {label: Back up, icon: externaldrive, run: "cd ~/globex && ./bin/backup", shell: true, target: {workspace: globex}, timeout: 10m}
                frame: {x: \#(x[1]), y: \#(rowD), w: \#(double), h: \#(controlHeight)}
                size: custom
              - id: \#(openSite)
                title: Open site
                source: {kind: none}
                view: {kind: launcher, icon: safari, url: "https://\#(site)"}
                frame: {x: \#(x[3]), y: \#(rowD), w: \#(last), h: \#(controlHeight)}
                size: custom

            """#
    }

    static let statHeight = 160
    static let chartHeight = 232
    static let uptimeHeight = 78
    static let listHeight = 246
    static let controlHeight = 160

    // MARK: - Showing and removing the page

    /// Writes the page into the boards folder Home has open (in a demo,
    /// `DemoMode.boardsFolder`), the way the CLI and an agent do; Home then
    /// lists it and the dots show one more.
    static func install(in controller: HomeBoardController) {
        guard let folder = controller.configDirectory else { return }
        let url = HomePages.url(configDirectory: folder, page: page)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(boardText(canvasWidth: controller.canvasWidth).utf8).write(to: url, options: .atomic)
        controller.refreshPages()
    }

    /// Back to one Home: the first page, and no file for this one.
    static func remove(from controller: HomeBoardController) {
        controller.pageSlide = 0
        guard let folder = controller.configDirectory else { return }
        controller.show(.first)
        try? FileManager.default.removeItem(at: HomePages.url(configDirectory: folder, page: page))
        controller.refreshPages()
    }

    // MARK: - What the widgets show

    /// One moment of the dashboard. The walk moves from one to the next;
    /// each is a full set of seeds, so a frame never depends on the one before.
    enum Moment: Equatable {
        /// As the page opens.
        case steady
        /// "Restart web" was just pressed: its tile runs and `web` is starting.
        case restarting
        /// The restart answered: the tile shows its check, `web` is back,
        /// the log has the restart and the load has moved.
        case restarted
        /// Maintenance mode was just pressed.
        case switching
        /// Maintenance mode reads on.
        case maintenance
    }

    static func seeds(_ moment: Moment = .steady, now: Date = Date(), restartKey: String = "0") -> [String: DemoWidgetSeed] {
        let after = moment != .steady && moment != .restarting
        let extra: [Double] = after ? [0.71, 0.93] : []
        let loads = loadValues + extra
        let cpus = cpuValues + (after ? [34, 41] : [])
        var seeds: [String: DemoWidgetSeed] = [
            load: number(loads, every: 60, now: now),
            cpu: number(cpus, every: 60, now: now),
            memory: number(memoryValues + (after ? [62, 63] : []), every: 60, now: now),
            disk: DemoWidgetSeed(output: .number(38), lastSuccess: now),
            loadChart: DemoWidgetSeed(
                output: .number(loads.last ?? 0), history: SparklineHistory(layers: layers(extra: extra, now: now)),
                lastSuccess: now),
            uptime: DemoWidgetSeed(
                output: .status(code: 200, latency: 0.084), history: SparklineHistory(points: uptimePoints(now: now)),
                lastSuccess: now),
            services: json(servicesJSON(web: moment == .restarting ? "starting" : "running"), now: now),
            processes: json(processesJSON(busy: after), now: now),
            logs: DemoWidgetSeed(output: .text(logText(restarted: after)), lastSuccess: now),
            maintenance: DemoWidgetSeed(output: .text(moment == .maintenance ? "on" : "off"), lastSuccess: now),
            actions: DemoWidgetSeed(),
        ]
        switch moment {
        case .steady:
            break
        case .restarting:
            seeds[actions]?.actions = [restartKey: .running]
        case .restarted:
            seeds[actions]?.actions = [restartKey: .succeeded(now)]
        case .switching:
            seeds[maintenance]?.actions = [ToggleModel.turnOn: .running]
        case .maintenance:
            seeds[maintenance]?.actions = [ToggleModel.turnOn: .succeeded(now)]
        }
        return seeds
    }

    private static func number(_ values: [Double], every seconds: TimeInterval, now: Date) -> DemoWidgetSeed {
        DemoWidgetSeed(
            output: .number(values.last ?? 0), history: SparklineHistory(points: points(values, every: seconds, now: now)),
            lastSuccess: now)
    }

    private static func json(_ text: String, now: Date) -> DemoWidgetSeed {
        DemoWidgetSeed(output: try? OutputParser.parse(Data(text.utf8), as: .json), lastSuccess: now)
    }

    /// The last value is now, each one before it `seconds` earlier.
    private static func points(_ values: [Double], every seconds: TimeInterval, now: Date) -> [SparklinePoint] {
        values.enumerated().map { index, value in
            SparklinePoint(at: now.addingTimeInterval(-seconds * Double(values.count - 1 - index)), value: value)
        }
    }

    /// A wandering line that repeats for no one: two slow waves and a small
    /// fixed jitter, so the same call always draws the same history.
    static func wave(count: Int, base: Double, swing: Double, phase: Double = 0) -> [Double] {
        (0..<count).map { index in
            let t = Double(index)
            let jitter = Double((index * 7919 + 13) % 17) / 17 - 0.5
            let value = base + swing * (0.6 * sin(t / 9 + phase) + 0.3 * sin(t / 3.1 + 2 * phase) + 0.25 * jitter)
            return (max(0, value) * 100).rounded() / 100
        }
    }

    static let loadValues = wave(count: 58, base: 0.62, swing: 0.34) + [0.44, 0.42]
    static let cpuValues = wave(count: 58, base: 27, swing: 13, phase: 1.3).map { $0.rounded() } + [24, 23]
    static let memoryValues = wave(count: 58, base: 59, swing: 3, phase: 2.1).map { $0.rounded() } + [61, 61]

    /// One list per range of the chart, each `SparklineHistory.capacity`
    /// points one bucket apart; the hour ends on the stat card's own values.
    private static func layers(extra: [Double], now: Date) -> [String: [SparklinePoint]] {
        var layers: [String: [SparklinePoint]] = [:]
        for range in TimeSeriesRange.allCases {
            let count = SparklineHistory.capacity - extra.count
            let values: [Double]
            switch range {
            case .hour: values = wave(count: count - 2, base: 0.62, swing: 0.34) + [0.44, 0.42]
            case .day: values = wave(count: count, base: 0.8, swing: 0.5, phase: 0.7)
            case .week: values = wave(count: count, base: 0.7, swing: 0.45, phase: 2.4)
            }
            layers[range.rawValue] = points(values + extra, every: range.bucket, now: now)
        }
        return layers
    }

    /// 48 half-hour slices of 30 checks each: all up, but for one slow slice
    /// in the morning and a short outage last night.
    private static func uptimePoints(now: Date) -> [SparklinePoint] {
        let slice: TimeInterval = 1800
        let end = (now.timeIntervalSince1970 / slice).rounded(.down) * slice
        return (0..<48).map { index in
            let at = Date(timeIntervalSince1970: end - slice * Double(47 - index) + 60)
            switch index {
            case 17: return SparklinePoint(at: at, value: 2, samples: 30, warn: 0, down: 16)
            case 18: return SparklinePoint(at: at, value: 2, samples: 30, warn: 2, down: 3)
            case 33: return SparklinePoint(at: at, value: 1, samples: 30, warn: 4, down: 0)
            default: return SparklinePoint(at: at, value: 0, samples: 30, warn: 0, down: 0)
            }
        }
    }

    static let serviceNames = ["web", "api", "worker", "scheduler", "postgres", "redis", "caddy", "mailer"]

    static func servicesJSON(web: String) -> String {
        let items = serviceNames.map { name in
            "{\"name\":\"\(name)\",\"state\":\"\(name == "web" ? web : "running")\"}"
        }
        return "[" + items.joined(separator: ",") + "]"
    }

    static func processesJSON(busy: Bool) -> String {
        let rows: [(String, Double)] = busy
            ? [("puma", 41.2), ("postgres", 12.4), ("sidekiq", 9.8), ("node", 6.1), ("redis-server", 2.3), ("caddy", 0.9)]
            : [("postgres", 11.6), ("puma", 9.3), ("sidekiq", 8.7), ("node", 5.2), ("redis-server", 2.1), ("caddy", 0.8)]
        return "[" + rows.map { "{\"name\":\"\($0.0)\",\"cpu\":\($0.1)}" }.joined(separator: ",") + "]"
    }

    /// The tail of `docker compose logs`: requests that went well, and the
    /// few lines the widget's pattern keeps.
    static func logText(restarted: Bool) -> String {
        var lines: [String] = []
        let paths = ["/", "/reports", "/api/orders", "/api/orders/418", "/login", "/assets/app.css", "/api/customers"]
        for index in 0..<34 {
            let second = String(format: "%02d", (index * 7) % 60)
            lines.append("web-1     | 12:0\(index / 6):\(second) INFO  GET \(paths[index % paths.count]) 200 \(18 + (index * 13) % 70)ms")
            switch index {
            case 2: lines.append("web-1     | 12:00:19 WARN  cache miss rate 38% on /reports")
            case 6: lines.append("api-1     | 12:01:04 WARN  slow query 812ms  SELECT orders WHERE customer_id = 204")
            case 13: lines.append("worker-1  | 12:02:11 ERROR ExportJob failed: upstream timeout after 30s")
            case 14: lines.append("worker-1  | 12:02:12 WARN  ExportJob retry 1 of 3 in 15s")
            case 22: lines.append("api-1     | 12:03:40 ERROR POST /api/orders 502 from payments gateway 203.0.113.44")
            case 29: lines.append("mailer-1  | 12:04:52 WARN  SMTP greeting took 4.1s")
            default: break
            }
        }
        if restarted {
            // The tail moved on: the oldest lines are gone, the first match with them.
            lines.removeFirst(4)
            lines.append("web-1     | 12:06:02 WARN  SIGTERM received, draining 3 requests")
            lines.append("web-1     | 12:06:04 INFO  puma booted in 2.1s, listening on :3000")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - The app's own stores

    /// The workspace's open pull requests, by the state of their checks.
    static let pullRequests: [PullRequest] = [
        PullRequest(
            number: 27, title: "Add export-to-CSV on the dashboard", repo: "globex/dashboard",
            url: "https://github.com/globex/dashboard/pull/27", isDraft: false,
            reviewDecision: "REVIEW_REQUIRED", headRefName: "csv-export", baseRefName: "main", ci: .failure),
        PullRequest(
            number: 31, title: "Cache the reports query", repo: "globex/api",
            url: "https://github.com/globex/api/pull/31", isDraft: false,
            reviewDecision: "REVIEW_REQUIRED", headRefName: "cache-reports", baseRefName: "main", ci: .pending),
        PullRequest(
            number: 12, title: "Upgrade to Node 22", repo: "globex/web",
            url: "https://github.com/globex/web/pull/12", isDraft: false,
            reviewDecision: "APPROVED", headRefName: "node-22", baseRefName: "main", ci: .success),
        PullRequest(
            number: 8, title: "Rotate the backup bucket keys", repo: "globex/infra",
            url: "https://github.com/globex/infra/pull/8", isDraft: false,
            reviewDecision: "APPROVED", headRefName: "rotate-backup-keys", baseRefName: "main", ci: .success),
    ]

    /// The coding agent sessions of the demo sidebar, each in a state.
    static let agentSessions: [FocusSession] = [
        session("acme", "codex — landing page", .codex, .asking(AgentAsk(
            kind: .choice, context: "", question: "Run npm audit fix?",
            options: [AgentAsk.Option(number: 1, label: "Yes"), AgentAsk.Option(number: 2, label: "No")]))),
        session("globex", "claude", .claude, .working("Writing the CSV export… 2m 10s")),
        session("acme", "claude — payments refactor", .claude, .working("Running the test suite… 48s")),
        session("initech", "codex", .codex, .idle),
    ]

    private static func session(
        _ workspace: String, _ name: String, _ harness: HarnessID, _ state: AgentScreenState
    ) -> FocusSession {
        let alias = "\(workspace)-devmachine"
        return FocusSession(
            item: .session(alias: alias, name: name), target: .remote(alias: alias, session: name),
            workspace: workspace, name: name, harnesses: [harness], state: state)
    }
}
#endif
