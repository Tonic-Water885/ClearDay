//
//  ClearDayWidgetsBundle.swift
//  ClearDayWidgets
//
//  Created by John Garrett on 08/02/2026.
//

import WidgetKit
import SwiftUI

@main
struct ClearDayWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ClearDayTasksWidget()
        ClearDayCalendarWidget()
    }
}
