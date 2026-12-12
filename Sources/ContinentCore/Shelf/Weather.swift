import Foundation

/// A place picked by name. Continent never reads your location; you type a city.
public struct WeatherPlace: Equatable, Codable, Sendable {
    public var name: String
    /// State or region and country, for telling places with the same name apart.
    public var detail: String
    public var latitude: Double
    public var longitude: Double

    public init(name: String, detail: String, latitude: Double, longitude: Double) {
        self.name = name
        self.detail = detail
        self.latitude = latitude
        self.longitude = longitude
    }
}

public enum TemperatureUnit: String, CaseIterable, Codable, Sendable {
    case fahrenheit
    case celsius

    public var symbol: String { self == .fahrenheit ? "°F" : "°C" }

    public static var localDefault: TemperatureUnit {
        Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    }
}

public struct WeatherReport: Equatable, Codable, Sendable {
    public var temperature: Double
    public var high: Double
    public var low: Double
    public var code: Int
    public var isDay: Bool
    public var fetchedAt: Date
    /// The next 12 hours, starting with the current hour.
    public var hours: [HourForecast] = []
    /// Today and the next days, up to five.
    public var days: [DayForecast] = []

    public var condition: WeatherCondition { WeatherCondition(code: code, isDay: isDay) }
}

public struct HourForecast: Equatable, Codable, Sendable {
    public var time: Date
    public var temperature: Double
    public var code: Int
    public var isDay: Bool

    public var condition: WeatherCondition { WeatherCondition(code: code, isDay: isDay) }
}

public struct DayForecast: Equatable, Codable, Sendable {
    public var date: Date
    public var high: Double
    public var low: Double
    public var code: Int

    public var condition: WeatherCondition { WeatherCondition(code: code, isDay: true) }
}

/// What a WMO weather code means, in words and as an SF Symbol.
public struct WeatherCondition: Equatable, Sendable {
    public let label: String
    public let symbolName: String

    public init(code: Int, isDay: Bool) {
        switch code {
        case 0: (label, symbolName) = ("Clear", isDay ? "sun.max" : "moon.stars")
        case 1: (label, symbolName) = ("Mostly clear", isDay ? "sun.min" : "moon")
        case 2: (label, symbolName) = ("Partly cloudy", isDay ? "cloud.sun" : "cloud.moon")
        case 3: (label, symbolName) = ("Overcast", "cloud")
        case 45, 48: (label, symbolName) = ("Fog", "cloud.fog")
        case 51, 53, 55: (label, symbolName) = ("Drizzle", "cloud.drizzle")
        case 56, 57, 66, 67: (label, symbolName) = ("Freezing rain", "cloud.sleet")
        case 61, 63, 65: (label, symbolName) = ("Rain", "cloud.rain")
        case 71, 73, 75, 77: (label, symbolName) = ("Snow", "cloud.snow")
        case 80, 81, 82: (label, symbolName) = ("Showers", "cloud.heavyrain")
        case 85, 86: (label, symbolName) = ("Snow showers", "cloud.snow")
        case 95: (label, symbolName) = ("Thunderstorm", "cloud.bolt")
        case 96, 99: (label, symbolName) = ("Thunderstorm, hail", "cloud.bolt.rain")
        default: (label, symbolName) = ("Unknown", "questionmark")
        }
    }
}

public enum WeatherError: LocalizedError, Equatable {
    case placeNotFound(String)
    case badResponse(String)

    public var errorDescription: String? {
        switch self {
        case .placeNotFound(let name): "No place called \"\(name)\" was found."
        case .badResponse(let detail): "The weather service sent something unexpected: \(detail)"
        }
    }
}

/// Open-Meteo: free, no account. Only the place's coordinates are sent.
public enum OpenMeteo {
    public static func searchURL(for name: String) -> URL {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "count", value: "5"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url!
    }

    public static func forecastURL(for place: WeatherPlace, unit: TemperatureUnit) -> URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            // Two decimals is about a kilometre: plenty for a forecast.
            URLQueryItem(name: "latitude", value: String(format: "%.2f", place.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code"),
            URLQueryItem(name: "temperature_unit", value: unit.rawValue),
            URLQueryItem(name: "timezone", value: "auto"),
            // Two days of hours covers "the next 12" late in the evening.
            URLQueryItem(name: "forecast_days", value: "5"),
        ]
        return components.url!
    }

    public static func parsePlaces(_ data: Data) throws -> [WeatherPlace] {
        struct Response: Decodable {
            struct Result: Decodable {
                let name: String
                let latitude: Double
                let longitude: Double
                let country: String?
                let admin1: String?
            }
            let results: [Result]?
        }
        let response = try decode(Response.self, from: data)
        return (response.results ?? []).map { result in
            let detail = [result.admin1, result.country].compactMap { $0 }.joined(separator: ", ")
            return WeatherPlace(name: result.name, detail: detail, latitude: result.latitude, longitude: result.longitude)
        }
    }

    public static func parseForecast(_ data: Data, fetchedAt: Date) throws -> WeatherReport {
        struct Response: Decodable {
            struct Current: Decodable {
                let time: String?
                let temperature_2m: Double
                let weather_code: Int
                let is_day: Int
            }
            struct Hourly: Decodable {
                let time: [String]
                let temperature_2m: [Double?]
                let weather_code: [Int?]
                let is_day: [Int?]
            }
            struct Daily: Decodable {
                let time: [String]?
                let temperature_2m_max: [Double]
                let temperature_2m_min: [Double]
                let weather_code: [Int?]?
            }
            let current: Current
            let hourly: Hourly?
            let daily: Daily
            let utc_offset_seconds: Int?
        }
        let response = try decode(Response.self, from: data)
        guard let high = response.daily.temperature_2m_max.first,
              let low = response.daily.temperature_2m_min.first else {
            throw WeatherError.badResponse("no daily high or low")
        }
        let offset = response.utc_offset_seconds ?? 0

        var hours: [HourForecast] = []
        if let hourly = response.hourly {
            // Times are local to the place, like "2026-12-10T15:00". The current hour's prefix
            // ("2026-12-10T15") finds where "now" is in the list.
            let currentHour = response.current.time.map { String($0.prefix(13)) } ?? ""
            let start = hourly.time.firstIndex { String($0.prefix(13)) >= currentHour } ?? 0
            for index in hourly.time.indices.dropFirst(start).prefix(12) {
                guard let time = localDate(hourly.time[index], utcOffset: offset),
                      let temperature = hourly.temperature_2m[safe: index] ?? nil,
                      let code = hourly.weather_code[safe: index] ?? nil else { continue }
                hours.append(HourForecast(time: time, temperature: temperature, code: code,
                                          isDay: (hourly.is_day[safe: index] ?? nil) == 1))
            }
        }

        var days: [DayForecast] = []
        if let times = response.daily.time {
            for index in times.indices.prefix(5) {
                guard let date = localDate(times[index] + "T12:00", utcOffset: offset),
                      let dayHigh = response.daily.temperature_2m_max[safe: index],
                      let dayLow = response.daily.temperature_2m_min[safe: index],
                      let code = response.daily.weather_code?[safe: index] ?? nil else { continue }
                days.append(DayForecast(date: date, high: dayHigh, low: dayLow, code: code))
            }
        }

        return WeatherReport(
            temperature: response.current.temperature_2m,
            high: high,
            low: low,
            code: response.current.weather_code,
            isDay: response.current.is_day == 1,
            fetchedAt: fetchedAt,
            hours: hours,
            days: days
        )
    }

    /// "2026-12-10T15:00" at a place `utcOffset` seconds from UTC.
    static func localDate(_ text: String, utcOffset: Int) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: utcOffset)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.date(from: text)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw WeatherError.badResponse(String(describing: error))
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// How warm a temperature feels, for coloring the forecast. Bands are in °F.
public enum TemperatureBand: Int, CaseIterable, Sendable {
    case freezing, cold, mild, warm, hot

    public init(_ value: Double, unit: TemperatureUnit) {
        let fahrenheit = unit == .fahrenheit ? value : value * 9 / 5 + 32
        switch fahrenheit {
        case ..<33: self = .freezing
        case ..<50: self = .cold
        case ..<68: self = .mild
        case ..<82: self = .warm
        default: self = .hot
        }
    }
}
