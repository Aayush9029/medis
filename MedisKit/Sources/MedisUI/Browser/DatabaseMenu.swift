import MedisFeatures
import SwiftUI

struct DatabaseMenu: View {
    let model: BrowserModel

    var body: some View {
        Menu {
            ForEach(databases, id: \.self) { database in
                Button {
                    Task { await model.databaseSelected(database) }
                } label: {
                    if database == model.database { Image(systemName: "checkmark") }
                    Text("Database \(database)")
                    if let count = model.databases[database] { Text("\(count.formatted()) keys") }
                }
            }
        } label: {
            Label("Database \(model.database)", systemImage: "cylinder.split.1x2")
                .labelStyle(.titleAndIcon)
        }
        .help("Choose a database")
        .onHover { if $0 { Task { await model.databaseMenuOpened() } } }
    }

    private var databases: [Int] {
        let all = Array(0 ..< min(model.databaseCount, 64))
        return Array(Set(all).union(model.databases.keys)).sorted()
    }
}
