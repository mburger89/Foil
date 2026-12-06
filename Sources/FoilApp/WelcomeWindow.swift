import Foundation
import MetalUI

/// 760 x 480, no sidebar: the mark and "Open Vault…" on the left, the recent vaults on the right.
struct WelcomeWindow: Component {
    let model: AppModel
    @State private var choosing = false
    @State private var failure: String?

    var content: some ElementGroup {
        HStack(spacing: Pixels(0)) {
            VStack(alignment: .leading, spacing: Pixels(10)) {
                Text("F")
                    .font(.system(size: 32, weight: .bold)).foregroundColor(.white)
                    .frame(width: Pixels(64), height: Pixels(64))
                    .background(Palette.accent)
                    .cornerRadius(Pixels(14))
                Text("Foil").font(.system(size: 32, weight: .bold)).foregroundColor(Palette.text)
                Text("Notes you own, as plain Markdown files.").font(.system(size: 15)).foregroundColor(Palette.secondary)
                Button { choosing = true } label: {
                    Text("Open Vault\u{2026}")
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                        .padding(.horizontal, Pixels(18))
                        .frame(height: Pixels(36))
                        .background(Palette.accent)
                        .cornerRadius(Pixels(8))
                }
                .buttonStyle(.plain)
                .padding(.top, Pixels(14))
                .accessibilityIdentifier("open-vault")
                Text(failure ?? "Pick any folder of Markdown files, or an empty folder to start fresh.")
                    .font(.system(size: 12)).foregroundColor(Palette.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, Pixels(48))
            RecentList(model: model)
                .frame(width: Pixels(300))
                .padding(Pixels(20))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.editor)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do { _ = try model.openVault(at: url) } catch { failure = "That folder could not be opened." }
            case .failure:
                failure = "That folder could not be opened."
            }
        }
    }
}

private struct RecentList: Component {
    let model: AppModel

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            Text("Recent vaults")
                .font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.secondary)
                .padding(.horizontal, Pixels(16)).frame(height: Pixels(36), alignment: .bottomLeading)
            ForEach(model.recents) { recent in
                Button { _ = try? model.openVault(at: URL(fileURLWithPath: recent.path)) } label: {
                    HStack(spacing: Pixels(10)) {
                        Image(systemName: "folder").font(.system(size: 16)).foregroundColor(Palette.secondary).frame(width: Pixels(20))
                        VStack(alignment: .leading, spacing: Pixels(2)) {
                            Text(recent.name).font(.system(size: 14)).foregroundColor(Palette.text).lineLimit(1)
                            Text(abbreviatingHome(recent.path))
                                .font(.system(size: 12)).foregroundColor(Palette.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, Pixels(16))
                    .frame(height: Pixels(48))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            Spacer().frame(height: Pixels(10))
        }
        .background(Palette.sidebar)
        .cornerRadius(Pixels(10))
    }
}

/// The welcome window's one root element.
@MainActor
func welcomeWindowContent(model: AppModel) -> some Element {
    VStack(spacing: Pixels(0)) { WelcomeWindow(model: model) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
}

/// `/Users/me/Notes` as `~/Notes`.
func abbreviatingHome(_ path: String) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    guard path == home || path.hasPrefix(home + "/") else { return path }
    return "~" + path.dropFirst(home.count)
}
