import Foundation

// Венграм: приблизительная дата регистрации по ID пользователя.
//
// У Telegram нет открытого API для даты создания аккаунта. ID выдаются почти по порядку, поэтому по ID можно
// прикинуть примерное время регистрации. Это ОЦЕНКА: точного дня она не даёт и может ошибаться на месяцы, поэтому
// в интерфейсе всегда показывается со знаком «≈». Таблица опорных точек — грубая, как в других модах.

private let vgRegistrationAnchors: [(id: Int64, timestamp: Double)] = [
    (1_000_000, 1_383_264_000),       // ≈ ноя 2013
    (50_000_000, 1_412_640_000),      // ≈ окт 2014
    (100_000_000, 1_451_606_400),     // ≈ янв 2016
    (200_000_000, 1_483_228_800),     // ≈ янв 2017
    (300_000_000, 1_500_000_000),     // ≈ июл 2017
    (400_000_000, 1_514_764_800),     // ≈ янв 2018
    (600_000_000, 1_541_030_400),     // ≈ ноя 2018
    (800_000_000, 1_559_347_200),     // ≈ июн 2019
    (1_000_000_000, 1_577_836_800),   // ≈ янв 2020
    (1_300_000_000, 1_609_459_200),   // ≈ янв 2021
    (1_700_000_000, 1_640_995_200),   // ≈ янв 2022
    (5_000_000_000, 1_672_531_200),   // ≈ янв 2023
    (6_000_000_000, 1_704_067_200),   // ≈ янв 2024
    (7_600_000_000, 1_735_689_600)    // ≈ янв 2025
]

/// Приблизительный момент регистрации (Unix-время) по ID пользователя, или nil, если оценить нельзя.
public func vgEstimatedRegistrationTimestamp(userId: Int64) -> Double? {
    guard userId > 0 else {
        return nil
    }
    let anchors = vgRegistrationAnchors
    if userId <= anchors[0].id {
        return anchors[0].timestamp
    }
    if userId >= anchors[anchors.count - 1].id {
        return anchors[anchors.count - 1].timestamp
    }
    for i in 1 ..< anchors.count {
        if userId <= anchors[i].id {
            let lower = anchors[i - 1]
            let upper = anchors[i]
            let fraction = Double(userId - lower.id) / Double(upper.id - lower.id)
            return lower.timestamp + fraction * (upper.timestamp - lower.timestamp)
        }
    }
    return nil
}

/// Примерный возраст аккаунта по оценочной дате регистрации: «≈ N г M мес».
public func vgAccountAgeText(since timestamp: Double) -> String {
    let now = Date().timeIntervalSince1970
    var delta = now - timestamp
    if delta < 0 {
        delta = 0
    }
    let totalMonths = Int(delta / (30.4375 * 24 * 60 * 60))
    let years = totalMonths / 12
    let months = totalMonths % 12
    if years <= 0 && months <= 0 {
        return "≈ меньше месяца"
    }
    var parts: [String] = []
    if years > 0 {
        parts.append("\(years) г")
    }
    if months > 0 {
        parts.append("\(months) мес")
    }
    return "≈ " + parts.joined(separator: " ")
}
