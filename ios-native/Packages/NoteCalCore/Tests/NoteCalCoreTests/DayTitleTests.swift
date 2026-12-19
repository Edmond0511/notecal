import Testing
@testable import NoteCalCore

@Test(arguments: [("20260119", "Today"), ("20260115", "Thu, Jan 15"), ("20260120", "Tue, Jan 20"), ("20241231", "Tue, Dec 31")])
func dayTitle(key: DayKey, title: String) {
    #expect(DayKeys.title(for: key, today: "20260119") == title)
}
