import AppKit
import SwiftUI

struct PopoverView: View {
    @Environment(CreditsStore.self) private var store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                Text("Agy Credits")
                    .font(.headline)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(store.menuBarText)
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()

                    if store.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if let label = store.primaryLabel {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(statusColor)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if store.isLowQuota {
                Label(
                    "Low quota: below \(PercentFormatter.string(fromPercent: store.lowQuotaThreshold))",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.callout)
                .foregroundStyle(.orange)
            }

            if let snapshot = store.snapshot, !snapshot.groups.isEmpty {
                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    ForEach(snapshot.groups) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.name)
                                .font(.subheadline.weight(.semibold))

                            ForEach(group.buckets) { bucket in
                                QuotaBucketRow(
                                    bucket: bucket,
                                    lowThreshold: store.lowQuotaThreshold
                                )
                            }
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(store.isLoading)

                Spacer()

                Button("Open Antigravity") {
                    NSWorkspace.shared.open(URL(string: "https://antigravity.google")!)
                }
            }

            Divider()

            HStack {
                Button("Settings…") {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 320)
        .task {
            await store.refreshIfNeeded()
        }
    }

    private var statusText: String {
        if store.isLoading {
            return "Updating…"
        }
        if let error = store.error {
            return error.localizedDescription
        }
        if let lastUpdated = store.lastUpdated {
            let updated = lastUpdated.formatted(date: .omitted, time: .shortened)
            return store.isStale ? "Updated \(updated) · stale" : "Updated \(updated)"
        }
        return "No quota loaded yet."
    }

    private var statusColor: Color {
        if store.error != nil { return .red }
        if store.isStale { return .orange }
        if store.lastUpdated != nil { return .green }
        return .secondary
    }
}

private struct QuotaBucketRow: View {
    let bucket: QuotaBucket
    let lowThreshold: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(bucket.shortWindowLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                if let resetTime = bucket.resetTime {
                    Text(PercentFormatter.resetCountdown(until: resetTime))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else if bucket.remainingPercent >= 100 {
                    Text("Full")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text(PercentFormatter.string(fromPercent: bucket.remainingPercent))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(tintColor)
                    .frame(width: 36, alignment: .trailing)
            }

            ProgressView(value: bucket.remainingFraction, total: 1.0)
                .progressViewStyle(.linear)
                .tint(tintColor)
        }
    }

    private var tintColor: Color {
        if bucket.remainingPercent <= 5 {
            return .red
        }
        if bucket.remainingPercent < lowThreshold {
            return .orange
        }
        return .accentColor
    }
}
