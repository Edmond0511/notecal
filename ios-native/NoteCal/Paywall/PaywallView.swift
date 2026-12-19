import SwiftUI

struct PaywallView: View {
    let onClose: () -> Void

    var body: some View { Button("Close", action: onClose) }
}
