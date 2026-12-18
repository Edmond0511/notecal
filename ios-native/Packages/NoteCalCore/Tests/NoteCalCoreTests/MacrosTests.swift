import Foundation
import Testing
@testable import NoteCalCore

@Test func decodesRNMacrosJSONAndRoundTrips() throws {
    let json = #"{"kcal":165,"protein":31,"fat":3.6,"carbs":0,"sodium":74}"#.data(using: .utf8)!
    let macros = try JSONDecoder().decode(Macros.self, from: json)
    #expect(macros == Macros(kcal: 165, protein: 31, fat: 3.6, carbs: 0, sodium: 74))

    let reencoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(macros)) as! [String: Double]
    #expect(reencoded == ["kcal": 165, "protein": 31, "fat": 3.6, "carbs": 0, "sodium": 74])
}
