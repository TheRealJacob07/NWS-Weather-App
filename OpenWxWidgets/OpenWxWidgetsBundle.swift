import SwiftUI
import WidgetKit

@main
struct OpenWxWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CurrentWidget()
        HourlyWidget()
        DailyWidget()
        DetailsWidget()
        ConditionsAccessoryWidget()
        ChartAccessoryWidget()
    }
}
