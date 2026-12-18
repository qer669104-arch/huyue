import SwiftUI

@MainActor
final class ThreadViewModel: ObservableObject {
    @Published var detail: ThreadDetail?
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load(tid: Int) async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await HupuAPI.shared.fetchThread(tid: tid)
        } catch {
            if detail == nil { errorMessage = error.localizedDescription }
        }
        isLoading = false
    }
}

struct ThreadView: View {
    let tid: Int
    let title: String
    @StateObject private var model = ThreadViewModel()

    var body: some View {
        Group {
            if model.isLoading && model.detail == nil {
                LoadingStateView()
            } else if let error = model.errorMessage, model.detail == nil {
                ErrorStateView(message: error) {
                    Task { await model.load(tid: tid) }
                }
            } else if let detail = model.detail {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(detail.title)
                                .font(.title3.bold())
                            HStack(spacing: 8) {
                                if let author = detail.authorName {
                                    Text(author).font(.subheadline.bold())
                                }
                                if let board = detail.boardName {
                                    Text(board)
                                        .font(.caption)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.15), in: Capsule())
                                }
                                Spacer()
                                Text("\(detail.totalReplies) 回复")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            ContentBlocksView(blocks: detail.blocks)
                        }
                        .padding(.vertical, 6)
                    }

                    if !detail.lightReplies.isEmpty {
                        Section("亮了的回复") {
                            ForEach(detail.lightReplies) { reply in
                                ReplyRowView(reply: reply)
                            }
                        }
                    }

                    Section("全部回复") {
                        if detail.replies.isEmpty {
                            Text("暂无回复")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(detail.replies) { reply in
                                ReplyRowView(reply: reply)
                            }
                            if detail.totalReplies > detail.replies.count {
                                Text("仅显示前 \(detail.replies.count) 条回复，完整内容可在原帖查看")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let detail = model.detail {
                    ShareLink(item: detail.url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .refreshable { await model.load(tid: tid) }
        .task {
            if model.detail == nil { await model.load(tid: tid) }
        }
    }
}

struct ReplyRowView: View {
    let reply: Reply

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AvatarView(url: reply.avatarURL, size: 30)
                Text(reply.username)
                    .font(.subheadline.bold())
                if reply.isOP {
                    Text("楼主")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.2), in: Capsule())
                        .foregroundStyle(.orange)
                }
                Spacer()
                if let time = reply.timeText {
                    Text(time).font(.caption).foregroundStyle(.secondary)
                }
            }

            if let quoteUser = reply.quoteUsername, !reply.quoteBlocks.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("引用 \(quoteUser)")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    ContentBlocksView(blocks: reply.quoteBlocks)
                        .opacity(0.75)
                }
                .padding(8)
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            ContentBlocksView(blocks: reply.blocks)

            HStack(spacing: 16) {
                Label("\(reply.lightCount)", systemImage: "lightbulb")
                Label("\(reply.replyCount)", systemImage: "bubble.right")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
