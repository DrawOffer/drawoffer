import AppKit
import SwiftUI

struct BrandMark: View {
    var body: some View {
        if let image = BundledImage.named("mark", in: "Branding") {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
        } else { AppIconImage() }
    }
}
