import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(CreditsStore.self) private var store
    @Environment(LaunchAtLoginController.self) private var launchAtLogin

    @State private var testMessage: String?
    @State private var testMessageIsError = false
    @State private var isTestingCLI = false
    @State private var settingsApplyTask: Task<Void, Never>?

    @AppStorage(AppSettings.cliPathKey) private var cliPath = ""
    @AppStorage(AppSettings.menuBarGroupKey) private var menuBarGroup = AppSettings.defaultMenuBarGroup
    @AppStorage(AppSettings.lowQuotaThresholdKey) private var lowQuotaThreshold = AppSettings.defaultLowQuotaThreshold
    @AppStorage(AppSettings.slowRefreshIntervalKey)
    private var slowRefreshSeconds = AppSettings.defaultSlowRefreshInterval
    @AppStorage(AppSettings.fastRefreshIntervalKey)
    private var fastRefreshSeconds = AppSettings.defaultFastRefreshInterval
    @AppStorage(AppSettings.unchangedRefreshLimitKey)
    private var unchangedRefreshLimit = AppSettings.defaultUnchangedRefreshLimit

    var body: some View {
        Form {
            Section("Agy CLI") {
                TextField(
                    "CLI path",
                    text: $cliPath,
                    prompt: Text("Auto-detect (~/.local/bin/agy)")
                )

                HStack {
                    Button(isTestingCLI ? "Testing…" : "Test CLI") {
                        testCLI()
                    }
                    .disabled(isTestingCLI)

                    if !cliPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("Reset") {
                            cliPath = ""
                        }
                    }
                }

                if let testMessage {
                    Text(testMessage)
                        .font(.callout)
                        .foregroundStyle(testMessageIsError ? Color.red : Color.secondary)
                } else if let resolved = AgyCLIClient.resolveCLIPath(customPath: cliPath)?.path {
                    Text("Using \(resolved)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Could not find 'agy'. Install the Agy CLI or enter its full path above.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Quota") {
                Picker("Menu bar shows", selection: $menuBarGroup) {
                    Text("Lowest across groups").tag(AppSettings.lowestGroupID)
                    ForEach(groupOptions, id: \.self) { groupName in
                        Text(groupName).tag(groupName)
                    }
                }

                Text("Displays 5-hour / weekly remaining limits (for example 82% / 35%).")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Stepper(
                    "Low-quota threshold: \(PercentFormatter.string(fromPercent: lowQuotaThreshold))",
                    value: $lowQuotaThreshold,
                    in: 0...100,
                    step: 5
                )
            }

            Section("Refresh") {
                LabeledContent("Slow refresh") {
                    HStack(spacing: 6) {
                        TextField("Slow refresh", value: slowMinutes, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                        Text("min")
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("Fast refresh") {
                    HStack(spacing: 6) {
                        TextField("Fast refresh", value: fastMinutes, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 60)
                        Text("min")
                            .foregroundStyle(.secondary)
                    }
                }

                Stepper(
                    "Slow down after \(unchangedRefreshLimit) unchanged checks",
                    value: $unchangedRefreshLimit,
                    in: 1...50
                )

                Text("The app refreshes slowly while quota is steady. A change switches it to the fast interval until \(unchangedRefreshLimit) consecutive checks show no change.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Display") {
                Toggle(
                    "Launch at login",
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    )
                )

                if let error = launchAtLogin.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section {
                HStack {
                    Spacer()
                    Text(versionText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(.vertical, 8)
        .background(SettingsWindowActivator())
        .onChange(of: cliPath) { _, _ in
            store.syncDisplaySettings()
        }
        .onChange(of: menuBarGroup) { _, _ in
            store.syncDisplaySettings()
        }
        .onChange(of: lowQuotaThreshold) { _, _ in
            store.syncDisplaySettings()
        }
        .onChange(of: slowRefreshSeconds) { _, _ in scheduleRefreshSettingsApply() }
        .onChange(of: fastRefreshSeconds) { _, _ in scheduleRefreshSettingsApply() }
        .onChange(of: unchangedRefreshLimit) { _, _ in scheduleRefreshSettingsApply() }
    }

    private var groupOptions: [String] {
        if let snapshot = store.snapshot, !snapshot.groups.isEmpty {
            return snapshot.groups.map(\.name)
        }
        return [
            "Gemini Models",
            "Claude and GPT models",
        ]
    }

    private var slowMinutes: Binding<Double> {
        Binding(
            get: { slowRefreshSeconds / 60 },
            set: { newValue in
                slowRefreshSeconds = max(newValue, 1) * 60
                if fastRefreshSeconds > slowRefreshSeconds {
                    fastRefreshSeconds = slowRefreshSeconds
                }
            }
        )
    }

    private var fastMinutes: Binding<Double> {
        Binding(
            get: { fastRefreshSeconds / 60 },
            set: { newValue in
                fastRefreshSeconds = min(max(newValue, 0.5), slowRefreshSeconds / 60) * 60
            }
        )
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Agy Credits \(version) (\(build))"
    }

    private func scheduleRefreshSettingsApply() {
        settingsApplyTask?.cancel()
        settingsApplyTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            store.syncRefreshSettings()
            store.restartRefreshLoop()
        }
    }

    private func testCLI() {
        isTestingCLI = true
        testMessage = nil

        Task {
            let result = await store.testCLI(cliPath: cliPath)
            isTestingCLI = false

            switch result {
            case .success(let snapshot):
                if let lowest = snapshot.lowestBucket {
                    testMessage = "Connected. Lowest remaining quota: \(PercentFormatter.string(fromPercent: lowest.remainingPercent))."
                } else {
                    testMessage = "Connected."
                }
                testMessageIsError = false
                await store.refresh()
            case .failure(let error):
                testMessage = error.localizedDescription
                testMessageIsError = true
            }
        }
    }
}
