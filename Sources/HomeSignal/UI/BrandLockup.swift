import SwiftUI
import AppKit

struct BrandLockup: View {
    var logoSize: CGFloat = 36
    var compact = false

    static let logo: NSImage? = {
        guard let url = Bundle.main.url(forResource: "HomeSignalMark", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            if let logo = Self.logo {
                Image(nsImage: logo)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: logoSize, height: logoSize)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "network")
                    .resizable()
                    .scaledToFit()
                    .frame(width: logoSize, height: logoSize)
            }

            Text("HomeSignal")
                .font(compact ? .subheadline.weight(.semibold) : .title3.weight(.semibold))
                .lineLimit(1)
                .accessibilityLabel("HomeSignal network monitor")

        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }
}
