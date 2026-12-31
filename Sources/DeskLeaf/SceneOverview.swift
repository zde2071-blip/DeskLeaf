import SwiftUI
import LeafCore

struct SceneOverview: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var session: SceneSession
    @FocusState private var searching: Bool

    private var gridHeight: CGFloat {
        let rows = (model.results.count + model.columns - 1) / model.columns
        let height = CGFloat(rows * 194 + 14)
        let maximum: CGFloat = max(194, min(582, model.availableHeight - 255))
        return min(height, maximum)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(text("搜索场景、应用、文件或网页", "Search scenes, apps, files or pages"), text: $model.query)
                    .textFieldStyle(.plain).font(.title3)
                    .focused($searching)
                    .onChange(of: model.query) { _, _ in model.selection = model.results.first?.id }
                if !model.query.isEmpty {
                    SmallAction("xmark.circle.fill", text("清除搜索", "Clear search")) { model.query = "" }
                } else {
                    Text(text("场景总览", "Scene overview")).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 22).frame(height: 52)
            Divider()
            let pages = model.results
            if pages.isEmpty {
                ContentUnavailableView.search(text: model.query).frame(height: 206)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: model.columns),
                            spacing: 10
                        ) {
                            ForEach(pages) { page in
                                Button {
                                    model.activate(page.id)
                                } label: {
                                    LayoutTile(
                                        page: page, current: session.catalog.currentID,
                                        prefix: session.catalog.digitsPrefix,
                                        selected: model.selection == page.id)
                                }
                                .buttonStyle(.plain).id(page.id)
                            }
                        }.padding(12)
                    }.scrollBounceBehavior(.basedOnSize)
                        .frame(height: gridHeight)
                        .onChange(of: model.selection, initial: true) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
        }
        .onAppear { searching = true }
    }
}
