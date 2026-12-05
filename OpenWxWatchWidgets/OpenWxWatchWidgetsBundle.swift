import SwiftUI
import WidgetKit

/// Watch face complications and Smart Stack widgets.
@main
struct OpenWxWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ConditionsAccessoryWidget()
        ChartAccessoryWidget()
    }
}
