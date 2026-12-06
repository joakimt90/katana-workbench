import SwiftUI

/// The locked title images in `Resources/Assets.xcassets`. Keep their colours and spacing:
/// give `TitleImage` a frame and let the image fit it.
enum TitleAsset: String, CaseIterable {
    case aHorizontal = "TitleA_HorizontalRed"
    case bStacked = "TitleB_StackedRed"
    case cDark = "TitleC_DarkRed"
    case dWordmark = "TitleD_WordmarkRed"
    case eTagline = "TitleE_TaglineRed"
}

struct TitleImage: View {
    let asset: TitleAsset

    var body: some View {
        Image(asset.rawValue)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .accessibilityLabel("KatanaWorkbench")
    }
}
