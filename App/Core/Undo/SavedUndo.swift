import SwiftUI

/// Les données d'un écran, gardées dans leur fichier.
protocol SavedData {
    static func load() -> Self
    func save()
}

extension BigDaysData: SavedData {}
extension DrivingData: SavedData {}
extension TodosData: SavedData {}
extension GroceryData: SavedData {}
extension JobHuntData: SavedData {}
extension GradesData: SavedData {}
extension HomeworkData: SavedData {}
extension ParcoursupData: SavedData {}
extension FlashcardData: SavedData {}
extension JobDuelData: SavedData {}
extension DebtsData: SavedData {}
extension SubscriptionsData: SavedData {}
extension UntilPaydayData: SavedData {}
extension WalletCardsData: SavedData {}
extension TillCodesData: SavedData {}
extension ResolutionsData: SavedData {}
extension MeetData: SavedData {}

/// « Annuler » se touche aussi une fois l'écran quitté, ou plus tard dans l'historique :
/// on part de ce qui est enregistré, et on l'enregistre ici.
@MainActor
extension Binding where Value: SavedData {
    func undo(_ edit: (inout Value) -> Void) {
        var fresh: Value = Value.load()
        edit(&fresh)
        fresh.save()
        withAnimation(.snappy) { wrappedValue = fresh }
    }
}

@MainActor
extension Binding where Value: Codable {
    func undo(in store: JSONFileStore<Value>, _ edit: (inout Value) -> Void) {
        var fresh: Value = store.load(defaultValue: wrappedValue)
        edit(&fresh)
        store.save(fresh)
        withAnimation(.snappy) { wrappedValue = fresh }
    }
}
