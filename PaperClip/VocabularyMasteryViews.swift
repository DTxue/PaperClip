import SwiftUI
import SwiftData

struct VocabularyMasteryView: View {
    let deck: VocabularyDeck

    @Environment(\.modelContext) private var modelContext

    @State private var rows: [VocabularyMasteryRowData] = []
    @State private var alert: AppAlert?

    init(deck: VocabularyDeck) {
        self.deck = deck
    }

    var body: some View {
        return List {
            Section("汇总") {
                LabeledContent("\(deck.kind.listTitle)数", value: "\(rows.count)")
                LabeledContent("待巩固", value: "\(VocabularyMasteryRowBuilder.statusCount(.reinforce, for: rows))")
                LabeledContent("未测", value: "\(VocabularyMasteryRowBuilder.statusCount(.unmeasured, for: rows))")
                LabeledContent("已掌握", value: "\(VocabularyMasteryRowBuilder.statusCount(.mastered, for: rows))")
            }

            Section("\(deck.kind.listTitle)熟练度") {
                if rows.isEmpty {
                    ContentUnavailableView("还没有\(deck.kind.itemName)", systemImage: deck.kind.systemImage)
                } else {
                    ForEach(rows) { row in
                        VocabularyMasteryCardRow(row: row, kind: deck.kind)
                    }
                }
            }
        }
        .task(id: deck.id) {
            refreshRows()
        }
        .appAlert($alert)
    }

    private func refreshRows() {
        let deckID = deck.id
        do {
            let cards = try modelContext.fetchVocabularySessionCards(deckID: deckID)
            let records = try modelContext.fetchVocabularyTestMasteryRecords(deckID: deckID)
            rows = VocabularyMasteryRowBuilder.rows(cards: cards, records: records)
        } catch {
            rows = []
            alert = AppAlert(title: "无法读取熟练度数据", error: error)
        }
    }

}
