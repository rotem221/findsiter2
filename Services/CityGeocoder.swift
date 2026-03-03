// CityGeocoder.swift
// Findsiter
//
// Maps Israeli city identifiers to coordinates.
// The Roshaket DB stores cities as English kebab-case slugs
// (e.g. "tel-aviv-yafo", "jerusalem"). This geocoder supports:
//   1. English slug lookup (primary — what's in the DB)
//   2. Hebrew label fallback (for display or manual input)
//   3. CLGeocoder fallback with caching for unknown cities

import Foundation
import CoreLocation

@MainActor
final class CityGeocoder {

    static let shared = CityGeocoder()

    /// Cache for geocoded cities not in the static table.
    private var cache: [String: CLLocationCoordinate2D] = [:]

    private init() {}

    // MARK: - Public API

    /// Returns coordinates for a city identifier (English slug or Hebrew name).
    func coordinate(for city: String) async -> CLLocationCoordinate2D? {
        let trimmed = city.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // 1. English slug lookup (DB format)
        if let coord = Self.slugCoordinates[trimmed] {
            return coord
        }

        // 2. Hebrew label lookup
        if let coord = Self.hebrewCoordinates[trimmed] {
            return coord
        }

        // 3. Cache
        if let cached = cache[trimmed] {
            return cached
        }

        // 4. CLGeocoder fallback
        let geocoder = CLGeocoder()
        do {
            let placemarks = try await geocoder.geocodeAddressString("\(trimmed), Israel")
            if let location = placemarks.first?.location?.coordinate {
                cache[trimmed] = location
                return location
            }
        } catch {
            // Geocoding failed
        }

        return nil
    }

    /// Batch geocode sitters, returns dict of sitter.id -> coordinate.
    func geocodeSitters(_ sitters: [AppUser]) async -> [String: CLLocationCoordinate2D] {
        var result: [String: CLLocationCoordinate2D] = [:]
        var needsRemoteGeocoding: [(AppUser, String)] = []

        for sitter in sitters {
            // 1. If sitter has lat/lon from DB, use directly
            if let lat = sitter.latitude, let lon = sitter.longitude,
               lat != 0, lon != 0 {
                result[sitter.id] = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                continue
            }

            // 2. Try static lookup (instant, no API)
            if let city = sitter.city, !city.isEmpty {
                let trimmed = city.trimmingCharacters(in: .whitespaces)

                if let coord = Self.slugCoordinates[trimmed]
                    ?? Self.hebrewCoordinates[trimmed]
                    ?? cache[trimmed] {
                    let jitter = Double.random(in: -0.003...0.003)
                    result[sitter.id] = CLLocationCoordinate2D(
                        latitude: coord.latitude + jitter,
                        longitude: coord.longitude + jitter
                    )
                } else {
                    needsRemoteGeocoding.append((sitter, trimmed))
                }
            }
        }

        print("[CityGeocoder] \(result.count) resolved from DB/static, \(needsRemoteGeocoding.count) need CLGeocoder")

        // 3. Remote geocode remaining with rate limiting
        for (sitter, city) in needsRemoteGeocoding {
            try? await Task.sleep(nanoseconds: 300_000_000)

            let geocoder = CLGeocoder()
            do {
                let placemarks = try await geocoder.geocodeAddressString("\(city), Israel")
                if let location = placemarks.first?.location?.coordinate {
                    cache[city] = location
                    let jitter = Double.random(in: -0.003...0.003)
                    result[sitter.id] = CLLocationCoordinate2D(
                        latitude: location.latitude + jitter,
                        longitude: location.longitude + jitter
                    )
                }
            } catch {
                print("[CityGeocoder] Failed to geocode '\(city)': \(error.localizedDescription)")
            }
        }

        print("[CityGeocoder] Final: \(result.count)/\(sitters.count) sitters geocoded")
        return result
    }

    // MARK: - English Slug -> Coordinates (primary — matches Roshaket DB)

    static let slugCoordinates: [String: CLLocationCoordinate2D] = [
        // Major Cities
        "tel-aviv-yafo": CLLocationCoordinate2D(latitude: 32.0853, longitude: 34.7818),
        "jerusalem": CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137),
        "haifa": CLLocationCoordinate2D(latitude: 32.7940, longitude: 34.9896),
        "rishon-lezion": CLLocationCoordinate2D(latitude: 31.9730, longitude: 34.7925),
        "petah-tikva": CLLocationCoordinate2D(latitude: 32.0889, longitude: 34.8564),
        "ashdod": CLLocationCoordinate2D(latitude: 31.8044, longitude: 34.6553),
        "netanya": CLLocationCoordinate2D(latitude: 32.3320, longitude: 34.8597),
        "beer-sheva": CLLocationCoordinate2D(latitude: 31.2530, longitude: 34.7915),
        "bnei-brak": CLLocationCoordinate2D(latitude: 32.0807, longitude: 34.8338),
        "holon": CLLocationCoordinate2D(latitude: 32.0100, longitude: 34.8000),
        "ramat-gan": CLLocationCoordinate2D(latitude: 32.0820, longitude: 34.8015),
        "ashkelon": CLLocationCoordinate2D(latitude: 31.6688, longitude: 34.5743),
        "rehovot": CLLocationCoordinate2D(latitude: 31.8947, longitude: 34.8113),
        "bat-yam": CLLocationCoordinate2D(latitude: 32.0000, longitude: 34.7500),
        "herzliya": CLLocationCoordinate2D(latitude: 32.1663, longitude: 34.8433),
        "kfar-saba": CLLocationCoordinate2D(latitude: 32.1717, longitude: 34.9069),
        "raanana": CLLocationCoordinate2D(latitude: 32.1844, longitude: 34.8717),
        "lod": CLLocationCoordinate2D(latitude: 31.9510, longitude: 34.8881),
        "ramla": CLLocationCoordinate2D(latitude: 31.9254, longitude: 34.8668),
        "givatayim": CLLocationCoordinate2D(latitude: 32.0700, longitude: 34.8100),
        "kiryat-ono": CLLocationCoordinate2D(latitude: 32.0625, longitude: 34.8575),
        "eilat": CLLocationCoordinate2D(latitude: 29.5581, longitude: 34.9482),
        "tiberias": CLLocationCoordinate2D(latitude: 32.7934, longitude: 35.5308),
        "nazareth": CLLocationCoordinate2D(latitude: 32.7046, longitude: 35.2978),
        "akko": CLLocationCoordinate2D(latitude: 32.9277, longitude: 35.0833),
        "kiryat-shemona": CLLocationCoordinate2D(latitude: 33.2074, longitude: 35.5692),
        "safed": CLLocationCoordinate2D(latitude: 32.9658, longitude: 35.4983),
        "nahariya": CLLocationCoordinate2D(latitude: 33.0050, longitude: 35.0938),
        "kiryat-bialik": CLLocationCoordinate2D(latitude: 32.8269, longitude: 35.0831),
        "kiryat-motzkin": CLLocationCoordinate2D(latitude: 32.8373, longitude: 35.0750),
        "kiryat-yam": CLLocationCoordinate2D(latitude: 32.8467, longitude: 35.0700),
        "hadera": CLLocationCoordinate2D(latitude: 32.4344, longitude: 34.9194),
        "or-akiva": CLLocationCoordinate2D(latitude: 32.5061, longitude: 34.9222),
        "zichron-yaakov": CLLocationCoordinate2D(latitude: 32.5703, longitude: 34.9531),
        "ramat-hasharon": CLLocationCoordinate2D(latitude: 32.1464, longitude: 34.8394),
        "hod-hasharon": CLLocationCoordinate2D(latitude: 32.1497, longitude: 34.8889),
        "kfar-yona": CLLocationCoordinate2D(latitude: 32.3181, longitude: 34.9342),
        "nazareth-illit": CLLocationCoordinate2D(latitude: 32.7097, longitude: 35.3264),
        "maalot-tarshiha": CLLocationCoordinate2D(latitude: 33.0178, longitude: 35.2725),
        "kiryat-gat": CLLocationCoordinate2D(latitude: 31.6100, longitude: 34.7644),
        "dimona": CLLocationCoordinate2D(latitude: 31.0686, longitude: 35.0303),
        "yeruham": CLLocationCoordinate2D(latitude: 30.9889, longitude: 34.9308),
        "mizpe-ramon": CLLocationCoordinate2D(latitude: 30.6094, longitude: 34.8014),
        "arad": CLLocationCoordinate2D(latitude: 31.2586, longitude: 35.2128),
        "beer-yaakov": CLLocationCoordinate2D(latitude: 31.9422, longitude: 34.8364),
        "mazkeret-batya": CLLocationCoordinate2D(latitude: 31.8528, longitude: 34.8486),
        "gedera": CLLocationCoordinate2D(latitude: 31.8147, longitude: 34.7797),
        "yavne": CLLocationCoordinate2D(latitude: 31.8767, longitude: 34.7414),
        "gan-yavne": CLLocationCoordinate2D(latitude: 31.7867, longitude: 34.7053),
        "kiryat-malachi": CLLocationCoordinate2D(latitude: 31.7303, longitude: 34.7467),
        "kiryat-ekron": CLLocationCoordinate2D(latitude: 31.8717, longitude: 34.8569),
        "nes-ziona": CLLocationCoordinate2D(latitude: 31.9303, longitude: 34.7992),
        "or-yehuda": CLLocationCoordinate2D(latitude: 32.0297, longitude: 34.8578),
        "yehud": CLLocationCoordinate2D(latitude: 32.0342, longitude: 34.8883),
        "rosh-haayin": CLLocationCoordinate2D(latitude: 32.0956, longitude: 34.9564),
        "elad": CLLocationCoordinate2D(latitude: 32.0517, longitude: 34.9511),
        "modiin-maccabim-reut": CLLocationCoordinate2D(latitude: 31.8969, longitude: 35.0069),
        "modiin": CLLocationCoordinate2D(latitude: 31.8969, longitude: 35.0069),
        "modiin-illit": CLLocationCoordinate2D(latitude: 31.9353, longitude: 35.0411),
        "beit-shemesh": CLLocationCoordinate2D(latitude: 31.7528, longitude: 34.9881),
        "beitar-illit": CLLocationCoordinate2D(latitude: 31.6975, longitude: 35.1128),
        "maale-adumim": CLLocationCoordinate2D(latitude: 31.7764, longitude: 35.2981),
        "oranit": CLLocationCoordinate2D(latitude: 32.1306, longitude: 34.9986),
        "kiryat-ata": CLLocationCoordinate2D(latitude: 32.8039, longitude: 35.1028),
        "kiryat-tivon": CLLocationCoordinate2D(latitude: 32.7197, longitude: 35.1264),
        "nesher": CLLocationCoordinate2D(latitude: 32.7689, longitude: 35.0414),
        "tirat-carmel": CLLocationCoordinate2D(latitude: 32.7589, longitude: 34.9706),
        "binyamina": CLLocationCoordinate2D(latitude: 32.5236, longitude: 34.9472),
        "pardes-hanna-karkur": CLLocationCoordinate2D(latitude: 32.4706, longitude: 34.9711),
        "kadima-zoran": CLLocationCoordinate2D(latitude: 32.2869, longitude: 34.9200),
        "afula": CLLocationCoordinate2D(latitude: 32.6078, longitude: 35.2897),
        "beit-shean": CLLocationCoordinate2D(latitude: 32.4978, longitude: 35.4978),
        "yokneam-illit": CLLocationCoordinate2D(latitude: 32.6611, longitude: 35.1086),
        "migdal-haemek": CLLocationCoordinate2D(latitude: 32.6744, longitude: 35.2419),
        "ramat-yishai": CLLocationCoordinate2D(latitude: 32.7100, longitude: 35.1808),
        "netivot": CLLocationCoordinate2D(latitude: 31.4194, longitude: 34.5931),
        "ofakim": CLLocationCoordinate2D(latitude: 31.3181, longitude: 34.6200),
        "sderot": CLLocationCoordinate2D(latitude: 31.5242, longitude: 34.5953),
        "givat-shmuel": CLLocationCoordinate2D(latitude: 32.0783, longitude: 34.8517),
        "mevaseret-zion": CLLocationCoordinate2D(latitude: 31.7953, longitude: 35.1439),
        "tzur-hadassa": CLLocationCoordinate2D(latitude: 31.7325, longitude: 35.1106),
        "tayibe": CLLocationCoordinate2D(latitude: 32.2658, longitude: 35.0072),
        "tira": CLLocationCoordinate2D(latitude: 32.2306, longitude: 34.9497),
        "qalansuwa": CLLocationCoordinate2D(latitude: 32.2861, longitude: 34.9803),
        "baka-al-garbia": CLLocationCoordinate2D(latitude: 32.4089, longitude: 35.0450),
        "umm-al-fahm": CLLocationCoordinate2D(latitude: 32.5178, longitude: 35.1522),
        "shfaram": CLLocationCoordinate2D(latitude: 32.8067, longitude: 35.1697),
        "tamra": CLLocationCoordinate2D(latitude: 32.8531, longitude: 35.1978),
        "kfar-kanna": CLLocationCoordinate2D(latitude: 32.7472, longitude: 35.3403),
        "kfar-manda": CLLocationCoordinate2D(latitude: 32.8092, longitude: 35.2578),
        "kfar-yasif": CLLocationCoordinate2D(latitude: 32.9533, longitude: 35.1656),
        "kfar-bara": CLLocationCoordinate2D(latitude: 32.1844, longitude: 34.9558),
        "jaljulia": CLLocationCoordinate2D(latitude: 32.1653, longitude: 34.9533),
        "kfar-qasem": CLLocationCoordinate2D(latitude: 32.1136, longitude: 34.9783),
        "abu-ghosh": CLLocationCoordinate2D(latitude: 31.8069, longitude: 35.1097),
        "ariel": CLLocationCoordinate2D(latitude: 32.1047, longitude: 35.1814),
        "givat-zeev": CLLocationCoordinate2D(latitude: 31.8553, longitude: 35.1708),
        "karnei-shomron": CLLocationCoordinate2D(latitude: 32.1711, longitude: 35.0908),
        "elkana": CLLocationCoordinate2D(latitude: 32.0583, longitude: 35.0392),
        "kiryat-arba": CLLocationCoordinate2D(latitude: 31.5289, longitude: 35.1117),
        "efrat": CLLocationCoordinate2D(latitude: 31.6522, longitude: 35.1453),
        "beit-el": CLLocationCoordinate2D(latitude: 31.9383, longitude: 35.2267),
    ]

    // MARK: - Slug -> Hebrew Display Name

    nonisolated(unsafe) static let slugToHebrew: [String: String] = [
        "tel-aviv-yafo": "תל אביב-יפו",
        "jerusalem": "ירושלים",
        "haifa": "חיפה",
        "rishon-lezion": "ראשון לציון",
        "petah-tikva": "פתח תקווה",
        "ashdod": "אשדוד",
        "netanya": "נתניה",
        "beer-sheva": "באר שבע",
        "bnei-brak": "בני ברק",
        "holon": "חולון",
        "ramat-gan": "רמת גן",
        "ashkelon": "אשקלון",
        "rehovot": "רחובות",
        "bat-yam": "בת ים",
        "herzliya": "הרצליה",
        "kfar-saba": "כפר סבא",
        "raanana": "רעננה",
        "lod": "לוד",
        "ramla": "רמלה",
        "givatayim": "גבעתיים",
        "kiryat-ono": "קריית אונו",
        "eilat": "אילת",
        "tiberias": "טבריה",
        "nazareth": "נצרת",
        "akko": "עכו",
        "kiryat-shemona": "קריית שמונה",
        "safed": "צפת",
        "nahariya": "נהריה",
        "kiryat-bialik": "קריית ביאליק",
        "kiryat-motzkin": "קריית מוצקין",
        "kiryat-yam": "קריית ים",
        "hadera": "חדרה",
        "or-akiva": "אור עקיבא",
        "zichron-yaakov": "זכרון יעקב",
        "ramat-hasharon": "רמת השרון",
        "hod-hasharon": "הוד השרון",
        "kfar-yona": "כפר יונה",
        "nazareth-illit": "נצרת עילית",
        "maalot-tarshiha": "מעלות-תרשיחא",
        "kiryat-gat": "קריית גת",
        "dimona": "דימונה",
        "yeruham": "ירוחם",
        "mizpe-ramon": "מצפה רמון",
        "arad": "ערד",
        "beer-yaakov": "באר יעקב",
        "mazkeret-batya": "מזכרת בתיה",
        "gedera": "גדרה",
        "yavne": "יבנה",
        "gan-yavne": "גן יבנה",
        "kiryat-malachi": "קריית מלאכי",
        "kiryat-ekron": "קריית עקרון",
        "nes-ziona": "נס ציונה",
        "or-yehuda": "אור יהודה",
        "yehud": "יהוד",
        "rosh-haayin": "ראש העין",
        "elad": "אלעד",
        "modiin-maccabim-reut": "מודיעין-מכבים-רעות",
        "modiin": "מודיעין",
        "modiin-illit": "מודיעין עילית",
        "beit-shemesh": "בית שמש",
        "beitar-illit": "ביתר עילית",
        "maale-adumim": "מעלה אדומים",
        "oranit": "אורנית",
        "kiryat-ata": "קריית אתא",
        "kiryat-tivon": "קריית טבעון",
        "nesher": "נשר",
        "tirat-carmel": "טירת כרמל",
        "binyamina": "בנימינה",
        "pardes-hanna-karkur": "פרדס חנה-כרכור",
        "kadima-zoran": "קדימה-צורן",
        "afula": "עפולה",
        "beit-shean": "בית שאן",
        "yokneam-illit": "יוקנעם עילית",
        "migdal-haemek": "מגדל העמק",
        "ramat-yishai": "רמת ישי",
        "netivot": "נתיבות",
        "ofakim": "אופקים",
        "sderot": "שדרות",
        "givat-shmuel": "גבעת שמואל",
        "mevaseret-zion": "מבשרת ציון",
        "tzur-hadassa": "צור הדסה",
        "tayibe": "טייבה",
        "tira": "טירה",
        "qalansuwa": "קלנסווה",
        "baka-al-garbia": "באקה אל-גרביה",
        "umm-al-fahm": "אום אל-פחם",
        "shfaram": "שפרעם",
        "tamra": "טמרה",
        "kfar-kanna": "כפר כנא",
        "kfar-manda": "כפר מנדא",
        "kfar-yasif": "כפר יאסיף",
        "kfar-bara": "כפר ברא",
        "jaljulia": "ג׳לג׳וליה",
        "kfar-qasem": "כפר קאסם",
        "abu-ghosh": "אבו גוש",
        "ariel": "אריאל",
        "givat-zeev": "גבעת זאב",
        "karnei-shomron": "קרני שומרון",
        "elkana": "אלקנה",
        "kiryat-arba": "קריית ארבע",
        "efrat": "אפרת",
        "beit-el": "בית אל",
    ]

    /// Returns a Hebrew display name for a city slug (or the slug itself if unknown).
    nonisolated static func hebrewName(for slug: String) -> String {
        slugToHebrew[slug] ?? slug
    }

    // MARK: - Hebrew Label -> Coordinates (auto-built from slug tables)

    /// Built automatically from `slugToHebrew` + `slugCoordinates` so every
    /// mapped city is resolvable by its Hebrew name as well.
    static let hebrewCoordinates: [String: CLLocationCoordinate2D] = {
        var map: [String: CLLocationCoordinate2D] = [:]
        for (slug, hebrewName) in slugToHebrew {
            if let coord = slugCoordinates[slug] {
                map[hebrewName] = coord
            }
        }
        // Extra common short forms not covered by slugToHebrew
        map["תל אביב"] = slugCoordinates["tel-aviv-yafo"]
        return map
    }()
}
