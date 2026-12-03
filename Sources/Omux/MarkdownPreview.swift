import SwiftUI

struct MarkdownPreview: View {
    let text: String
    @ViewState private var blocks: [Block] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(blocks.indices, id: \.self) { index in
                    blockView(blocks[index])
                }
            }
            .frame(maxWidth: 750, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .textSelection(.enabled)
        .environment(\.openURL, OpenURLAction { url in
            ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
        })
        .task(id: text) {
            let update = await Self.parse(text)
            if !Task.isCancelled { blocks = update }
        }
    }

    struct Block: Sendable {
        let identity: Int?
        let kind: PresentationIntent.Kind?
        let listMarker: String?
        let nestedLists: Int
        let quoted: Bool
        var content: AttributedString
    }

    @ViewBuilder
    private func blockView(_ block: Block) -> some View {
        switch block.kind {
        case .header(let level):
            Text(block.content)
                .font(level == 1 ? .largeTitle : level == 2 ? .title2 : .headline)
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
        case .codeBlock:
            ScrollView(.horizontal) {
                Text(block.content)
                    .font(.system(.body, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(10)
            }
            .background(Palette.chrome, in: RoundedRectangle(cornerRadius: 5))
        case .thematicBreak: Divider()
        default:
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if block.quoted { Text("│").foregroundStyle(Palette.muted) }
                if let marker = block.listMarker { Text(marker).foregroundStyle(Palette.muted) }
                Text(block.content).lineSpacing(4)
            }
            .padding(.leading, CGFloat(max(0, block.nestedLists - 1)) * 14)
        }
    }

    @concurrent
    static func parse(_ text: String) async -> [Block] {
        guard let markdown = try? AttributedString(markdown: text) else {
            return [Block(identity: nil, kind: nil, listMarker: nil, nestedLists: 0, quoted: false,
                          content: AttributedString(text))]
        }
        var blocks: [Block] = []
        var listItems: Set<Int> = []
        for run in markdown.runs {
            let components = run.presentationIntent?.components ?? []
            let first = components.first
            let content = AttributedString(markdown[run.range])
            if let index = blocks.indices.last, blocks[index].identity == first?.identity {
                blocks[index].content += content
                continue
            }
            let lists = components.filter { $0.kind == .orderedList || $0.kind == .unorderedList }
            let item = components.first { if case .listItem = $0.kind { return true }; return false }
            let marker: String?
            if let item, case .listItem(let ordinal) = item.kind, listItems.insert(item.identity).inserted {
                marker = lists.first?.kind == .orderedList ? "\(ordinal)." : "•"
            } else { marker = nil }
            blocks.append(Block(identity: first?.identity, kind: first?.kind, listMarker: marker,
                                nestedLists: lists.count, quoted: components.contains { $0.kind == .blockQuote },
                                content: content))
        }
        return blocks
    }
}
