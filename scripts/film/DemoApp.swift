// A made-up app for How to films. Its window sits behind the desktop picture, so nobody at this Mac sees it, and it is never active.
// Usage: demo screen, which says the monitor the mouse is not on. Then: demo desk|plan|chat x y width height go-file, with that number in
// FILM_SCREEN and x and y from its bottom left. It moves once the go-file has the moment the film starts.
import AppKit
import SwiftUI

let a = CommandLine.arguments
if a[1] == "screen" {
    print(NSScreen.screens.firstIndex { !$0.frame.contains(NSEvent.mouseLocation) } ?? 0)
    exit(0)
}
let screen = NSScreen.screens[Int(ProcessInfo.processInfo.environment["FILM_SCREEN"] ?? "") ?? 0].frame.origin
let kind = a[1], go = a[6]
let at = NSRect(x: screen.x + Double(a[2])!, y: screen.y + Double(a[3])!, width: Double(a[4])!, height: Double(a[5])!)

final class Clock: ObservableObject {
    @Published var t = 0.0
    private var start: Double?
    init() {
        Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [self] _ in
            if start == nil { start = (try? String(contentsOfFile: go, encoding: .utf8)).flatMap(Double.init) }
            if let start { t = Date().timeIntervalSince1970 - start }
        }
    }
}

struct Bar: View {
    let title: String
    var body: some View {
        HStack(spacing: 7) {
            ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)], id: \.self) { Circle().fill($0).frame(width: 11, height: 11) }
            Spacer()
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.black.opacity(0.7))
            Spacer()
            Color.clear.frame(width: 47, height: 1)
        }
        .padding(.horizontal, 12).frame(height: 34).background(Color(white: 0.93))
    }
}

struct Plan: View {
    @ObservedObject var clock: Clock
    private let line = "Film the short version first"
    var body: some View {
        VStack(spacing: 0) {
            Bar(title: "Launch plan")
            VStack(alignment: .leading, spacing: 15) {
                Text("Launch plan").font(.system(size: 30, weight: .bold))
                row("Write the script", clock.t > 1.5)
                row("Record the demo", clock.t > 7.2)
                row("Send it to the team", false)
                HStack(spacing: 10) {
                    Image(systemName: "square").foregroundStyle(.gray)
                    Text(String(line.prefix(max(0, Int((clock.t - 8.4) * 13)))) + (clock.t.truncatingRemainder(dividingBy: 1) < 0.5 ? "|" : " "))
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 20)).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.white)
        }
        .foregroundStyle(.black)
    }
    private func row(_ words: String, _ done: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.square.fill" : "square").foregroundStyle(done ? .green : .gray)
            Text(words).strikethrough(done).opacity(done ? 0.5 : 1)
        }
    }
}

struct Chat: View {
    @ObservedObject var clock: Clock
    var body: some View {
        VStack(spacing: 0) {
            Bar(title: "Chat")
            VStack(alignment: .leading, spacing: 9) {
                bubble("Is Sam in the call?", false)
                bubble("Yes. Don't say a word!", true)
                if clock.t > 1.2 { bubble("The surprise party is on Friday", false) }
                if clock.t > 7.8 { bubble("Cake is ordered", false) }
                if clock.t > 9.6 { bubble("Sam has no idea", true) }
                Spacer(minLength: 0)
            }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
        }
        .foregroundStyle(.black)
    }
    private func bubble(_ words: String, _ mine: Bool) -> some View {
        HStack {
            if mine { Spacer(minLength: 20) }
            Text(words).font(.system(size: 16)).foregroundStyle(mine ? .white : .black).padding(.horizontal, 12).padding(.vertical, 7)
                .background(mine ? Color.blue : Color(white: 0.9), in: RoundedRectangle(cornerRadius: 15))
            if !mine { Spacer(minLength: 20) }
        }
    }
}

struct Desk: View {
    var body: some View { LinearGradient(colors: [Color(red: 0.98, green: 0.72, blue: 0.5), Color(red: 0.55, green: 0.42, blue: 0.75)], startPoint: .topLeading, endPoint: .bottomTrailing) }
}

let app = NSApplication.shared
// No Dock icon and never in front. With `.prohibited` an app that has an Info.plist draws no window at all.
app.setActivationPolicy(.accessory)
let window = NSWindow(contentRect: at, styleMask: [.borderless], backing: .buffered, defer: false)
let clock = Clock()
switch kind {
case "plan": window.contentView = NSHostingView(rootView: Plan(clock: clock))
case "chat": window.contentView = NSHostingView(rootView: Chat(clock: clock))
default: window.contentView = NSHostingView(rootView: Desk())
}
window.title = kind
// Just under the desktop picture. The one opened last is in front.
window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 2)
window.ignoresMouseEvents = true
window.appearance = NSAppearance(named: .aqua)
if kind != "desk" { window.isOpaque = false; window.backgroundColor = .clear; window.contentView!.wantsLayer = true; window.contentView!.layer!.cornerRadius = 11; window.contentView!.layer!.masksToBounds = true; window.hasShadow = true }
window.orderFrontRegardless()
// Again, as macOS can put a new window on another monitor.
window.setFrame(at, display: true)
// Never left behind, whatever happens to the film.
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
app.run()
