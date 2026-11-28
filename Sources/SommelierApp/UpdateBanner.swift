import SwiftUI

/// A compact strip above the main window. Hidden when there is nothing to say.
struct UpdateBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.isCheckingForUpdates {
            bar {
                ProgressView().controlSize(.small)
                Text("Checking for updates…")
            }
        } else if model.isDownloadingUpdate {
            bar {
                ProgressView(value: model.updateDownloadProgress)
                    .frame(width: 130)
                Text("Downloading Sommelier update… \(Int(model.updateDownloadProgress * 100))%")
            }
        } else if model.stagedUpdate != nil {
            bar {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                Text("Update ready — restart to install.")
                Spacer()
                Button("Restart & Update") { model.installUpdate() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button { model.dismissUpdate() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
            }
        } else if let error = model.updateError {
            bar {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(error).lineLimit(2)
                Spacer()
                Button("Retry") { model.checkForUpdates(force: true) }
                    .controlSize(.small)
                Button { model.updateError = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
            }
        } else if let release = model.updateAvailable {
            bar {
                Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                Text("Sommelier \(release.version) is available.")
                Spacer()
                if !model.isDownloadingUpdate {
                    Button("Download") { model.downloadUpdate() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                Link("What's new", destination: release.pageURL)
                    .font(.caption)
                Button { model.dismissUpdate() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
            }
        } else if !model.updateStatus.isEmpty {
            bar {
                Text(model.updateStatus)
                Spacer()
                Button { model.updateStatus = "" } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
            }
        }
    }

    private func bar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 9) {
            content()
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(Theme.accent.opacity(0.10))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}
