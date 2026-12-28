import MedisModels
import SwiftUI

struct TintPicker: View {
    @Binding var selection: ServerProfile.Tint

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ServerProfile.Tint.allCases) { tint in
                Button { selection = tint } label: {
                    Circle()
                        .fill(tint.color.gradient)
                        .frame(width: 16, height: 16)
                        .overlay {
                            if tint == selection {
                                Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                            }
                        }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tint.rawValue.capitalized)
                .accessibilityAddTraits(tint == selection ? .isSelected : [])
            }
        }
    }
}
