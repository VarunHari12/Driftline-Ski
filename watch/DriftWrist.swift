// Driftline • paired companion, watchOS 10+. GPL-3.0.
import Foundation
import SwiftUI
import WatchConnectivity

final class Wrist: NSObject, ObservableObject, WCSessionDelegate {
    @Published var state: [String:Any] = [:]
    @Published var notice = ""
    @Published var reachable = false
    @Published var pending = false
    private var sequence = 0
    override init() {
        super.init()
        if WCSession.isSupported() {
            let s = WCSession.default
            s.delegate = self
            s.activate()
        }
    }
    private func accept(_ values: [String:Any]) {
        guard let t = values["time"] as? NSNumber, t.doubleValue >= number("time") else { return }
        state = values
    }
    func number(_ key: String) -> Double { (state[key] as? NSNumber)?.doubleValue ?? 0 }
    func session(_ s: WCSession, activationDidCompleteWith status: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { [self] in
            if status == .activated {
                accept(s.receivedApplicationContext)
                reachable = s.isReachable
                if reachable { request("refresh") }
            } else { notice = "Open Driftline on iPhone" }
        }
    }
    func sessionReachabilityDidChange(_ s: WCSession) {
        DispatchQueue.main.async { [self] in reachable = s.activationState == .activated && s.isReachable }
    }
    func session(_ s: WCSession, didReceiveApplicationContext values: [String:Any]) {
        DispatchQueue.main.async { [self] in accept(values) }
    }
    func request(_ cmd: String, session: Int? = nil) {
        guard !pending, WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else {
            notice = "iPhone out of reach"; return
        }
        pending = true; notice = ""; sequence += 1
        let ticket = sequence
        let finish: ([String:Any]) -> Void = { [weak self] message in
            DispatchQueue.main.async {
                guard let self = self, self.sequence == ticket, self.pending else { return }
                self.pending = false
                self.accept(message)
                self.notice = message["notice"] as? String ?? ""
            }
        }
        let failure = ["notice":"No confirmation. Check iPhone."]
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { finish(failure) }
        let args: [String:Any] = ["cmd":cmd,"session":session ?? Int(number("session")),"at":Int64(Date().timeIntervalSince1970 * 1000)]
        s.sendMessage(args, replyHandler: finish, errorHandler: { _ in finish(failure) })
    }
}

struct Dashboard: View {
    @ObservedObject var link: Wrist
    @AppStorage("metric") private var metric = false
    @Environment(\.scenePhase) private var phase
    @State private var confirming = false
    @State private var selectedSession = 0
    private func height(_ key: String) -> String {
        let n = Int((link.number(key) * (metric ? 1 : 3.28084)).rounded())
        return "\(n.formatted()) \(metric ? "m" : "ft")"
    }
    private func speed(_ key: String) -> String {
        let n = Int((link.number(key) * (metric ? 3.6 : 2.23694)).rounded())
        return "\(n) \(metric ? "km/h" : "mph")"
    }
    private func duration(_ key: String) -> String {
        let minutes = Int(link.number(key)) / 60
        return minutes < 60 ? "\(minutes)m" : "\(minutes/60)h \(minutes%60)m"
    }
    private func row(_ name: String, _ value: String) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value).bold() }
            .font(.footnote).lineLimit(1).minimumScaleFactor(0.65)
    }
    private func recent(_ key: String, _ now: Date, _ limit: Double) -> Bool {
        let age = now.timeIntervalSince1970 - link.number(key)/1000
        return age >= -2 && age <= limit
    }
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 3)) { tick in
            let active = link.state["active"] as? Bool == true
            let fresh = recent("time", tick.date, 45)
            let gps = active && fresh && recent("fix", tick.date, 12)
            let at = Date(timeIntervalSince1970: link.number("time")/1000)
            let distance = link.number("distance") / (metric ? 1000.0 : 1609.344)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(link.state.isEmpty ? "DRIFTLINE" : !fresh ? "LAST SYNC" : active ? "RECORDING" : "STOPPED")
                        .font(.caption2.bold()).foregroundStyle(fresh ? Color.mint : Color.orange)
                    if link.state.isEmpty {
                        Text("Open Driftline on your paired iPhone.").font(.callout)
                    } else {
                        Text(height("meters")).font(.system(size:32,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.5)
                        row("Runs", String(Int(link.number("runs"))))
                        if active && fresh {
                            if gps {
                                row(link.state["activity"] as? String == "lift" ? "Lift" : "Speed", speed("mps"))
                                if link.state["alt"] != nil { row("Altitude",height("alt")) }
                            } else { Text("Refresh for speed").foregroundStyle(.orange).font(.caption2) }
                        }
                        Text(at, style: .relative).font(.caption2).foregroundStyle(.secondary)
                    }
                    if !link.notice.isEmpty { Text(link.notice).font(.caption).foregroundStyle(.orange) }
                    if !link.reachable { Text("iPhone offline").font(.caption2).foregroundStyle(.orange) }
                    Button(link.pending ? "Checking…" : "Refresh") { link.request("refresh") }.tint(.mint).disabled(link.pending)
                    if !link.state.isEmpty {
                        if active {
                            Button("Mark moment") { link.request("mark") }.disabled(!fresh || !link.reachable || link.pending)
                        }
                        Divider()
                        row("Downhill", String(format:"%.2f %@", distance, metric ? "km" : "mi"))
                        row("Peak",speed("peak"))
                        row("Moving",duration("skiSeconds"))
                        row("Lifts",String(Int(link.number("lifts"))))
                        row("On lifts",duration("liftSeconds"))
                        Toggle("Metric", isOn: $metric).font(.footnote)
                        Button(active ? "End recording" : "Start on iPhone") {
                            selectedSession = Int(link.number("session")); confirming = true
                        }.tint(active ? Color.red : Color.mint).disabled(!fresh || !link.reachable || link.pending)
                        if !active { Text("To start, keep Driftline open on iPhone with location allowed.").font(.caption2) }
                    }
                }.padding(.horizontal,4).monospacedDigit()
            }
        }
        .confirmationDialog(selectedSession == 0 ? "Record on iPhone?" : "Stop on iPhone?", isPresented: $confirming, titleVisibility: .visible) {
            Button(selectedSession == 0 ? "Start" : "Stop and save") {
                link.request(selectedSession == 0 ? "start" : "stop", session: selectedSession)
            }
            Button("Cancel",role: .cancel) {}
        }
        .onChange(of: phase) { _, next in
            if next == .active && link.reachable { link.request("refresh") }
        }
    }
}

@main struct DriftWrist: App {
    @StateObject private var wrist = Wrist()
    @State private var acknowledged = false
    var body: some Scene {
        WindowGroup {
            if acknowledged {
                Dashboard(link: wrist)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Driftline beta").bold().foregroundStyle(.orange)
                        Text("Not for navigation or rescue. GPS and maps can be wrong. Obey signs, closures and patrol.")
                        Text("Know your exit. Go with a trained partner. In avalanche terrain each person needs a transceiver, shovel, probe and rescue skills.")
                        Button("I understand") { acknowledged = true }.tint(.orange)
                    }.font(.caption)
                }
            }
        }
    }
}
