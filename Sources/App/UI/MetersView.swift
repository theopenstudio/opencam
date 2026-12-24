import SwiftUI

extension View {
    /// Takes the space it is given, and whatever changes inside never makes the window measure itself again.
    /// For anything that changes many times a second.
    func apart(_ alignment: Alignment = .topLeading) -> some View { Color.clear.overlay(alignment: alignment) { self } }
}

/// Text that changes all the time, in the space `widest` takes.
struct SteadyText: View {
    let text: String, widest: String

    var body: some View { Text(widest).hidden().overlay(alignment: .leading) { Text(text).fixedSize() } }
}

struct VideoPanel: View {
    @ObservedObject var clock: ClockModel
    let lowDisk: Bool
    @Environment(\.fit) private var fit

    var body: some View {
        VStack(alignment: .leading, spacing: fit < 0.8 ? 0 : 5) {
            KitLabel("Video")
            // All one size, the biggest that fits.
            ViewThatFits(in: .horizontal) {
                stats(15, 24)
                stats(13.5, 16)
                stats(12.5, 10)
                stats(11, 7)
            }
        }
        .padding(.horizontal, 14 * fit).padding(.vertical, fit < 0.8 ? 4 : 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .howTo("Levels", "The picture that's arriving, and how much space is left. Drops are frames the Mac couldn't keep up with: there should be none.")
    }

    private func stats(_ size: Double, _ gap: Double) -> some View {
        HStack(spacing: gap) {
            stat("Picture", clock.width > 0 ? "\(clock.width)x\(clock.height)" : "None", size)
            stat("FPS", String(format: "%.1f", clock.fps), size)
            stat("Drops", "\(clock.dropped)", size, clock.dropped > 0 ? Kit.amber : .white)
            stat("Time", clockText(clock.time), size)
            stat("Size", sizeText(clock.fileSize), size)
            stat("Free", clock.freeSpace.map(sizeText) ?? "?", size, lowDisk ? Kit.amber : .white)
        }
    }

    private func stat(_ name: String, _ value: String, _ size: Double, _ color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: min(11, size - 1.5))).foregroundStyle(.quiet)
            Text(value).font(.system(size: size, weight: .semibold)).monospacedDigit().foregroundStyle(color)
        }
        .lineLimit(1).fixedSize()
    }
}

struct AudioPanel: View {
    @ObservedObject var meter: MeterModel
    let mic: String?
    let muted: Bool
    /// The mic is a camera's own, and its name is the camera's. Said beside it, where there is room.
    var ofCamera = false
    @Environment(\.fit) private var fit

    var body: some View {
        VStack(alignment: .leading, spacing: fit < 0.8 ? 0 : 5) {
            HStack {
                KitLabel("Audio")
                Text(mic ?? "No mic connected")
                    .font(.system(size: 12.5))
                    .foregroundStyle(mic == nil ? Kit.amber : .white)
                    .lineLimit(1)
                if ofCamera, mic != nil {
                    Text("camera's own mic").font(.system(size: 12.5)).foregroundStyle(.quiet).lineLimit(1).layoutPriority(-1)
                }
                Spacer()
                if muted {
                    Text("MUTED").fixedSize()
                        .font(.system(size: 14, weight: .black))
                        .padding(.horizontal, 10)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                Text("CLIP").fixedSize()
                    .font(.system(size: 11, weight: .black))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .foregroundStyle(meter.clipping ? Color.white : .white.opacity(0.2))
                    .background(meter.clipping ? Color.red : Kit.fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            HStack(spacing: 12) {
                LevelBar(peak: meter.peak, rms: meter.rms).frame(height: 16)
                Text(meter.peak <= -99 ? "-inf dB" : String(format: "%.0f dB", meter.peak))
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .frame(width: 72, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14 * fit).padding(.vertical, fit < 0.8 ? 4 : 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .howTo("Levels", "How loud you are. If CLIP lights up, turn the mic down or move back.")
    }
}

/// -60 to 0 dBFS. Solid to the RMS, faint on to the peak, with a line at the peak.
private struct LevelBar: View {
    let peak: Float, rms: Float

    private static let zones: [(low: Float, high: Float, color: Color)] = [
        (-60, -12, Kit.green), (-12, -3, Kit.amber), (-3, 0, Kit.red),
    ]

    var body: some View {
        Canvas { context, size in
            func x(_ db: Float) -> CGFloat { size.width * CGFloat(min(max((db + 60) / 60, 0), 1)) }
            for zone in Self.zones {
                let left = x(zone.low)
                let layers: [(Float, Double)] = [(0, 0.12), (peak, 0.4), (rms, 1)]
                for (db, opacity) in layers {
                    let right = min(x(db), x(zone.high))
                    if right > left {
                        let rect = CGRect(x: left, y: 0, width: right - left, height: size.height)
                        context.fill(Path(rect), with: .color(zone.color.opacity(opacity)))
                    }
                }
            }
            if peak > -60 {
                let rect = CGRect(x: max(0, x(peak) - 3), y: 0, width: 3, height: size.height)
                context.fill(Path(rect), with: .color(.white))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
