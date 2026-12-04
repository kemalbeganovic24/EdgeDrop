//
//  Item.swift
//  EdgeDrop
//
//  Created by Kemal Beganovic on 4. 12. 2026..
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
