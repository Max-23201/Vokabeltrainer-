import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Vokabeltrainer")
                .font(.largeTitle.weight(.semibold))
            Text("Vokabeln lernen einfach gemacht.")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("Widgets hinzufügen")
                    .font(.headline)
                Text("Homescreen gedrückt halten → Bearbeiten → Widgets hinzufügen → „Vokabeltrainer“. Dort findest du die Uhr (klein) und den Wochentag (mittel).")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 24)

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    ContentView()
}
