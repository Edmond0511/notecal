import Testing
@testable import NoteCalCore

struct BmiScaleTests {
    @Test(arguments: [(5, 0), (10, 0), (18.5, 0.25), (21.75, 0.375), (25, 0.5), (30, 0.75), (37.5, 0.875), (60, 1)])
    func placesTheMarker(bmi: Double, expected: Double) {
        #expect(BmiScale.position(bmi) == expected)
    }
}
