import EstranCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.config.hasFinishedSetup { pages } else { SetupView() }
        }
        .sheet(item: $model.previewed) { PreviewSheet(wallpaper: $0) }
        .alert("Something went wrong", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var pages: some View {
        NavigationSplitView {
            List(Page.allCases, selection: Binding(get: { model.page }, set: { if let page = $0 { model.page = page } })) { page in
                Label(page.title, systemImage: page.symbol).tag(page)
            }
            .navigationSplitViewColumnWidth(min: 184, ideal: 208, max: 260)
            .safeAreaInset(edge: .bottom) {
                if let job = model.lightJob { LightJobView(job: job) }
            }
        } detail: {
            Group {
                switch model.page {
                case .home: HomeView()
                case .library: LibraryView()
                case .discover: DiscoverView()
                case .displays: DisplaysView()
                case .settings: SettingsView()
                }
            }
            .navigationTitle(model.page.title)
        }
    }
}

private struct LightJobView: View {
    let job: LightJob
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Preparing a light copy")
                Spacer()
                Button("Cancel", systemImage: "xmark") { model.cancelLightJob() }
                    .buttonStyle(.plain)
                    .labelStyle(.iconOnly)
            }
            ProgressView(value: min(max(job.progress, 0), 1))
            Text(job.name).foregroundStyle(.secondary).lineLimit(1)
        }
        .font(.callout)
        .padding(16)
    }
}
