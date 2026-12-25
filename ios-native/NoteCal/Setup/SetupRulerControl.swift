import NoteCalKit
import SwiftUI

/// Keeps the ruler the step opened with: a range widened for an unusual value would otherwise shrink during a drag.
struct SetupRulerControl: View {
    let title: String
    @Binding var value: Int
    @State var ruler: SetupRuler
    let valueText: String
    @Binding var tilt: Double

    var body: some View {
        RulerPicker(label: title, value: $value, ruler: ruler, valueText: valueText, tilt: $tilt)
            .padding(.bottom, 5)
    }
}
