import SwiftUI
import WidgetKit

@main
struct GlassWidgetsBundle: WidgetBundle {
    var body: some Widget {
        GlassClockWidget()
        GlassDayWidget()
    }
}
