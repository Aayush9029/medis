import MedisFeatures
import SwiftUI

struct ChannelsView: View {
    @Bindable var model: ChannelsModel

    var body: some View {
        FastTable(
            label: "Messages",
            columns: [
                .init(id: "time", title: "Time", width: 90),
                .init(id: "channel", title: "Channel", width: 180),
                .init(id: "text", title: "Message", width: 400, isFlexible: true),
            ],
            rowCount: model.messages.count,
            revision: model.messages.last?.id ?? -1,
            cell: cell,
            onSelect: { _ in }
        )
        .overlay {
            if model.messages.isEmpty {
                ContentUnavailableView(
                    model.subscription == nil ? "Not Listening" : "Waiting for Messages",
                    systemImage: "dot.radiowaves.left.and.right",
                    description: Text(model.failure ?? "Separate channels with spaces. Use * to match many channels.")
                )
            }
        }
        .safeAreaBar(edge: .top) { subscribeBar.padding(12) }
        .safeAreaBar(edge: .bottom) { if !model.isReadOnly { publishBar.padding(12) } }
        .task(id: model.subscription) { await model.listen() }
    }

    private var subscribeBar: some View {
        HStack {
            TextField("Channels", text: $model.channelText, prompt: Text("orders:* alerts"))
                .textFieldStyle(.roundedBorder)
                .disabled(model.subscription != nil)
                .onSubmit { model.subscribeButtonTapped() }
            Button(model.subscription == nil ? "Subscribe" : "Stop") { model.subscribeButtonTapped() }
            Button("Clear") { model.clearButtonTapped() }.disabled(model.messages.isEmpty)
        }
    }

    private var publishBar: some View {
        HStack {
            TextField("Channel", text: $model.publishChannel).frame(width: 160)
            TextField("Message", text: $model.publishText).onSubmit(publish)
            if let receivers = model.receivers {
                Text("\(receivers) received").font(.caption).foregroundStyle(.secondary)
            }
            Button("Publish", action: publish).disabled(!model.canPublish)
        }
        .textFieldStyle(.roundedBorder)
    }

    private func publish() {
        Task { await model.publishButtonTapped() }
    }

    private func cell(_ row: Int, _ column: String) -> FastCell.Content {
        let message = model.messages[model.messages.count - 1 - row]
        return switch column {
        case "time": .init(text: message.date.formatted(date: .omitted, time: .standard), isSecondary: true)
        case "channel": .init(text: message.channel, isMonospaced: true)
        default: .init(text: message.text, isMonospaced: true)
        }
    }
}
