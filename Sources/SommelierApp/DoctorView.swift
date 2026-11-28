import SwiftUI

import SommelierKit
struct DoctorView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                if let report = model.doctorReport {
                    Card {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(report.checks.enumerated()), id: \.offset) { index, check in
                                checkRow(check)
                                if index < report.checks.count - 1 { Divider().padding(.vertical, 8) }
                            }
                        }
                    }

                    Text(report.isHealthy
                         ? "Everything Sommelier needs is in place."
                         : "Use Fix on a red item — Sommelier installs or repairs it for you.")
                        .font(.caption)
                        .foregroundStyle(report.isHealthy ? .green : .orange)
                    if !model.doctorFixMessage.isEmpty {
                        Text(model.doctorFixMessage)
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                    }
                } else {
                    ProgressView().padding(30)
                }

                Card("Updates") {
                    HStack {
                        Text("Version \(model.appVersion)")
                            .font(.callout.weight(.medium))
                        Text("·")
                            .foregroundStyle(Theme.subtle)
                        Text("github.com/YujiSeto/sommelier")
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                        Spacer()
                        Button("Check now") { model.checkForUpdates(force: true) }
                            .font(.caption)
                            .disabled(model.isCheckingForUpdates)
                    }

                    Toggle("Check for updates automatically", isOn: $model.autoCheckUpdates)
                        .font(.caption)
                    Toggle("Download updates automatically", isOn: $model.autoDownloadUpdates)
                        .font(.caption)

                    if model.isDownloadingUpdate {
                        ProgressView(value: model.updateDownloadProgress)
                    }
                    if let release = model.updateAvailable {
                        HStack(spacing: 8) {
                            Text("Sommelier \(release.version) is available.")
                                .font(.caption)
                            Spacer()
                            if model.stagedUpdate != nil {
                                Button("Restart & Update") { model.installUpdate() }
                                    .font(.caption)
                            } else {
                                Button("Download") { model.downloadUpdate() }
                                    .font(.caption)
                            }
                        }
                    }
                    if !model.updateStatus.isEmpty {
                        Text(model.updateStatus)
                            .font(.caption2)
                            .foregroundStyle(Theme.subtle)
                    }
                    if let error = model.updateError {
                        Text(error)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }

                    Text("Releases are downloaded over HTTPS from GitHub and verified against the SHA-256 published with the release.")
                        .font(.caption2)
                        .foregroundStyle(Theme.subtle)
                }

                Card("What gets checked") {
                    Text("macOS version, Apple Silicon, Rosetta 2, unified memory, free disk space, Metal, installed Wine runtimes, winetricks helpers, and any existing Game Porting Toolkit or CrossOver installation.")
                        .font(.caption)
                        .foregroundStyle(Theme.subtle)
                }
            }
            .padding(26)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Doctor")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text("\(HostInfo.chipName) · macOS \(HostInfo.macOSVersion) · \(HostInfo.memoryGB) GB")
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
            }
            Spacer()
            Button {
                model.copyDoctorReport()
            } label: {
                Label("Copy report", systemImage: "doc.on.doc")
            }
            .buttonStyle(.bordered)
            .font(.caption)
            if let report = model.doctorReport, report.checks.contains(where: { $0.fix != nil }) {
                Button {
                    model.fixAllDoctorProblems()
                } label: {
                    Label("Fix All", systemImage: "wrench.and.screwdriver.fill")
                }
                .buttonStyle(.borderedProminent)
                .font(.caption)
            }
            Button {
                model.refresh()
            } label: {
                Label("Re-check", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
    }

    private func checkRow(_ check: DoctorCheck) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: check.status.symbol)
                .foregroundStyle(color(for: check.status))
                .font(.system(size: 13))
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.name)
                    .font(.callout.weight(.medium))
                Text(check.detail)
                    .font(.caption)
                    .foregroundStyle(Theme.subtle)
                    .textSelection(.enabled)
                if let suggestion = check.suggestion {
                    Text(suggestion)
                        .font(.caption2)
                        .foregroundStyle(color(for: check.status).opacity(0.9))
                }
            }
            Spacer()
            if let fix = check.fix {
                Button(fix.label) {
                    model.applyDoctorFix(fix)
                }
                .buttonStyle(.borderedProminent)
                .font(.caption)
                .controlSize(.small)
            }
        }
    }

    private func color(for status: DoctorCheck.Status) -> Color {
        switch status {
        case .ok: return .green
        case .warning: return .orange
        case .failure: return .red
        case .info: return .secondary
        }
    }
}
