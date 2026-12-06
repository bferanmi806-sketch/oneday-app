import Foundation

// MARK: - Muse 卡片协议底盘（一期）
//
// 原则：模型管字段，客户端管原生模板，权限卡不走普通
// 发卡通道。一种卡 = schema + 客户端模板；校验失败
// → 纯文字兜底，不占空位、不许 Markdown 冒充卡。

/// 聊天展示/选择/数据类卡型。
/// 审批卡、登录安全卡由权限系统独占，不在此枚举发卡。
public enum ChatCardKind: String, Codable, Sendable, CaseIterable {
    case options = "options"
    case list = "list"
    case imagePick = "image_pick"
    case connect = "connect"
    case html = "html"
    case htmlReference = "html_ref"
    case schedule = "schedule"
    case map = "map"
    case letter = "letter"
    case product = "product"
    case cart = "cart"
    case hotel = "hotel"
    case flight = "flight"

    /// 兼容 Muse/协议别名
    public static func parse(_ raw: String) -> ChatCardKind? {
        if let direct = ChatCardKind(rawValue: raw) { return direct }
        switch raw {
        case "image_choice", "images": return .imagePick
        case "agenda": return .schedule
        case "products": return .product
        case "shopping_cart": return .cart
        case "flights": return .flight
        case "hotels": return .hotel
        case "widget": return .html
        default: return nil
        }
    }
}

/// 统一解码产出：合法卡或文字兜底（永不半空占位）
public enum ChatCardDecodeResult: Equatable, Sendable {
    case card(ChatCardPayload)
    case textFallback(String)
}

/// 可渲染的结构化卡载荷（展示/选择/数据类）
public enum ChatCardPayload: Equatable, Sendable {
    case list(ChatListCard)
    case imagePick(ChatImagePickCard)
    case connect(ChatConnectCard)
    case html(ChatHTMLCard)
    case htmlReference(ChatHTMLReferenceCard)
    case schedule(ChatScheduleCard)
    case letter(ChatLetterCard)
    case map(ChatMapCard)
    case product(ChatProductCard)
    case cart(ChatCartCard)
    case hotel(ChatHotelCard)
    case flight(ChatFlightCard)
}

// MARK: - Schemas

public struct ChatListCard: Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let rows: [ChatListRow]

    public init(id: String = UUID().uuidString, title: String, rows: [ChatListRow]) {
        self.id = id
        self.title = title
        self.rows = rows
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        rows = try c.decodeIfPresent([ChatListRow].self, forKey: .rows) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case id, title, rows
    }

    public var isValid: Bool {
        !rows.isEmpty && rows.allSatisfy(\.isValid)
    }
}

public struct ChatListRow: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case plain
        case link
        case reply
    }

    public var id: String { "\(kind.rawValue)|\(title)|\(subtitle ?? "")|\(url ?? "")|\(sendText ?? "")" }
    public let kind: Kind
    public let title: String
    public let subtitle: String?
    public let url: String?
    public let sendText: String?

    enum CodingKeys: String, CodingKey {
        case kind, title, subtitle, url
        case sendText = "send_text"
    }

    public init(
        kind: Kind = .plain,
        title: String,
        subtitle: String? = nil,
        url: String? = nil,
        sendText: String? = nil
    ) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.url = url
        self.sendText = sendText
    }

    public var isValid: Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        switch kind {
        case .plain: return true
        case .link:
            return !(url?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        case .reply:
            let send = (sendText ?? title).trimmingCharacters(in: .whitespacesAndNewlines)
            return !send.isEmpty
        }
    }
}

public struct ChatImagePickCard: Codable, Equatable, Sendable {
    public let id: String
    /// 最多 4 张；多了截断
    public let imageURLs: [String]
    public let allowMultiple: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case imageURLs = "image_urls"
        case allowMultiple = "allow_multiple"
    }

    public init(
        id: String = UUID().uuidString,
        imageURLs: [String],
        allowMultiple: Bool = false
    ) {
        self.id = id
        self.imageURLs = Array(imageURLs.prefix(4))
        self.allowMultiple = allowMultiple
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        let urls = try c.decodeIfPresent([String].self, forKey: .imageURLs) ?? []
        imageURLs = Array(urls.prefix(4))
        allowMultiple = try c.decodeIfPresent(Bool.self, forKey: .allowMultiple) ?? false
    }

    public var isValid: Bool {
        !imageURLs.isEmpty
            && imageURLs.allSatisfy {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
    }
}

public struct ChatConnectCard: Codable, Equatable, Sendable {
    public let id: String
    public let service: String
    public let serviceKey: String
    public let permissionSummary: String
    public let authURL: String
    public let iconSystemName: String?

    enum CodingKeys: String, CodingKey {
        case id, service
        case serviceKey = "service_key"
        case permissionSummary = "permission_summary"
        case authURL = "auth_url"
        case iconSystemName = "icon"
    }

    public init(
        id: String = UUID().uuidString,
        service: String,
        serviceKey: String,
        permissionSummary: String,
        authURL: String,
        iconSystemName: String? = nil
    ) {
        self.id = id
        self.service = service
        self.serviceKey = serviceKey
        self.permissionSummary = permissionSummary
        self.authURL = authURL
        self.iconSystemName = iconSystemName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        service = try c.decodeIfPresent(String.self, forKey: .service) ?? ""
        serviceKey = try c.decodeIfPresent(String.self, forKey: .serviceKey) ?? ""
        permissionSummary = try c.decodeIfPresent(String.self, forKey: .permissionSummary) ?? ""
        authURL = try c.decodeIfPresent(String.self, forKey: .authURL) ?? ""
        iconSystemName = try c.decodeIfPresent(String.self, forKey: .iconSystemName)
    }

    public var isValid: Bool {
        !service.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !authURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ChatHTMLReferenceCard: Codable, Equatable, Sendable {
    public let id: String
    public let path: String

    public init(id: String = UUID().uuidString, path: String) {
        self.id = id
        self.path = path
    }

    public var isValid: Bool {
        path.utf8.count <= 1024 && FileRefDetector.isInDownloadRoot(path)
            && !SensitiveFilePolicy.isSensitive(fileName: (path as NSString).lastPathComponent)
            && (path as NSString).pathExtension.lowercased() == "html"
    }
}

public struct ChatHTMLCard: Codable, Equatable, Sendable {
    public static let maxBytes = 1_048_576

    public let id: String
    public let html: String
    public let initialState: String?

    private enum CodingKeys: String, CodingKey {
        case id, html, code
        case initialState = "state"
    }

    public init(
        id: String = UUID().uuidString,
        html: String,
        initialState: String? = nil
    ) {
        self.id = id
        self.html = html
        self.initialState = initialState
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        let rawHTML = try c.decodeIfPresent(String.self, forKey: .html) ?? ""
        let rawCode = try c.decodeIfPresent(String.self, forKey: .code) ?? ""
        html = rawHTML.isEmpty ? rawCode : rawHTML
        initialState = try c.decodeIfPresent(String.self, forKey: .initialState)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(html, forKey: .html)
        try c.encodeIfPresent(initialState, forKey: .initialState)
    }

    public var isValid: Bool {
        let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.utf8.count <= Self.maxBytes
    }
}

// MARK: - 日程 / 书信 / 地图 / 商品 / 购物车 / 酒店 / 航班

public struct ChatScheduleCard: Codable, Equatable, Sendable {
    public let id: String
    public let date: String
    public let title: String?
    public let isSample: Bool
    public let events: [ChatScheduleEvent]

    enum CodingKeys: String, CodingKey {
        case id, date, title, events
        case isSample = "is_sample"
    }

    public init(
        id: String = UUID().uuidString, date: String,
        title: String? = nil, isSample: Bool = false,
        events: [ChatScheduleEvent]
    ) {
        self.id = id
        self.date = date
        self.title = title
        self.isSample = isSample
        self.events = events
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title)
        isSample = try c.decodeIfPresent(Bool.self, forKey: .isSample) ?? false
        events = try c.decodeIfPresent([ChatScheduleEvent].self, forKey: .events) ?? []
    }

    public var isValid: Bool {
        !date.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ChatScheduleEvent: Codable, Equatable, Sendable {
    public let start: String
    public let end: String?
    public let title: String
    public let location: String?
    public let icon: String?

    public init(
        start: String, end: String? = nil, title: String,
        location: String? = nil, icon: String? = nil
    ) {
        self.start = start
        self.end = end
        self.title = title
        self.location = location
        self.icon = icon
    }

    public var isValid: Bool {
        !start.isEmpty && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ChatLetterCard: Codable, Equatable, Sendable {
    public let id: String
    public let subject: String
    public let salutation: String?
    public let body: String
    public let signoff: String?
    public let date: String?
    public let briefingID: String?

    enum CodingKeys: String, CodingKey {
        case id, subject, salutation, body, signoff, date
        case briefingID = "briefing_id"
    }

    public init(
        id: String = UUID().uuidString, subject: String,
        salutation: String? = nil, body: String,
        signoff: String? = nil, date: String? = nil,
        briefingID: String? = nil
    ) {
        self.id = id
        self.subject = subject
        self.salutation = salutation
        self.body = body
        self.signoff = signoff
        self.date = date
        self.briefingID = briefingID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        subject = try c.decodeIfPresent(String.self, forKey: .subject) ?? ""
        salutation = try c.decodeIfPresent(String.self, forKey: .salutation)
            .map(Self.unescapingLiteralNewlines)
        body = Self.unescapingLiteralNewlines(
            try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        )
        signoff = try c.decodeIfPresent(String.self, forKey: .signoff)
            .map(Self.unescapingLiteralNewlines)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        briefingID = try c.decodeIfPresent(String.self, forKey: .briefingID)
    }

    /// 模型偶把正文字段双重转义（JSON 里写 \\n、解码
    /// 后是字面 \n 两字符、上屏成「\n\n」原样，2026-
    /// 12-02 真机实证）：字段无真换行且含字面 \n 时
    /// 还原为真换行；含真换行时不动，防误伤正文里
    /// 正当出现的反斜杠序列。
    private static func unescapingLiteralNewlines(_ text: String) -> String {
        guard text.contains("\\n"), !text.contains("\n") else { return text }
        return text
            .replacingOccurrences(of: "\\r\\n", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\t", with: "\t")
    }

    public var isValid: Bool {
        !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ChatMapCard: Codable, Equatable, Sendable {
    public let id: String
    public let places: [ChatMapPlace]
    public let route: [ChatMapCoordinate]?

    public init(
        id: String = UUID().uuidString,
        places: [ChatMapPlace],
        route: [ChatMapCoordinate]? = nil
    ) {
        self.id = id
        self.places = places
        self.route = route
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        places = try c.decodeIfPresent([ChatMapPlace].self, forKey: .places) ?? []
        route = try c.decodeIfPresent([ChatMapCoordinate].self, forKey: .route)
    }

    enum CodingKeys: String, CodingKey { case id, places, route }

    public var isValid: Bool {
        !places.isEmpty && places.allSatisfy(\.isValid)
    }
}

public struct ChatMapCoordinate: Codable, Equatable, Sendable {
    public let lat: Double
    public let lng: Double
}

public struct ChatMapPlace: Codable, Equatable, Sendable {
    public let name: String
    public let address: String?
    public let lat: Double
    public let lng: Double
    public let rating: Double?

    public var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180
    }
}

public struct ChatProductItem: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let imageURL: String?
    public let price: String
    public let merchant: String?
    public let spec: String?
    public let productURL: String?

    enum CodingKeys: String, CodingKey {
        case id, name, price, merchant, spec
        case imageURL = "image_url"
        case productURL = "url"
    }

    public init(
        id: String, name: String, imageURL: String? = nil,
        price: String, merchant: String? = nil, spec: String? = nil,
        productURL: String? = nil
    ) {
        self.id = id
        self.name = name
        self.imageURL = imageURL
        self.price = price
        self.merchant = merchant
        self.spec = spec
        self.productURL = productURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        price = try c.decodeIfPresent(String.self, forKey: .price) ?? ""
        merchant = try c.decodeIfPresent(String.self, forKey: .merchant)
        spec = try c.decodeIfPresent(String.self, forKey: .spec)
        productURL = try c.decodeIfPresent(String.self, forKey: .productURL)
    }

    public var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !price.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ChatProductCard: Decodable, Equatable, Sendable {
    public let id: String
    public let items: [ChatProductItem]

    public init(id: String = UUID().uuidString, items: [ChatProductItem]) {
        self.id = id
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        if let items = try c.decodeIfPresent([ChatProductItem].self, forKey: .items),
           !items.isEmpty {
            self.items = items
        } else if let name = try c.decodeIfPresent(String.self, forKey: .name),
                  !name.isEmpty {
            // 单商品扁平形态
            self.items = [
                ChatProductItem(
                    id: id,
                    name: name,
                    imageURL: try c.decodeIfPresent(String.self, forKey: .imageURL),
                    price: try c.decodeIfPresent(String.self, forKey: .price) ?? "",
                    merchant: try c.decodeIfPresent(String.self, forKey: .merchant),
                    spec: try c.decodeIfPresent(String.self, forKey: .spec),
                    productURL: try c.decodeIfPresent(String.self, forKey: .productURL)
                )
            ]
        } else {
            self.items = []
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, items, name, price, merchant, spec
        case imageURL = "image_url"
        case productURL = "url"
    }

    public var isValid: Bool {
        !items.isEmpty && items.allSatisfy(\.isValid)
    }
}

public struct ChatCartLine: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { product.id + "|\(quantity)" }
    public let product: ChatProductItem
    public let quantity: Int

    public init(product: ChatProductItem, quantity: Int) {
        self.product = product
        self.quantity = max(1, quantity)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        product = try c.decode(ChatProductItem.self, forKey: .product)
        quantity = max(1, try c.decodeIfPresent(Int.self, forKey: .quantity) ?? 1)
    }

    enum CodingKeys: String, CodingKey { case product, quantity }
}

public struct ChatCartCard: Decodable, Equatable, Sendable {
    public let id: String
    public let lines: [ChatCartLine]
    public let totalPrice: String
    public let checkoutURL: String?

    enum CodingKeys: String, CodingKey {
        case id, lines
        case totalPrice = "total_price"
        case checkoutURL = "checkout_url"
    }

    public init(
        id: String = UUID().uuidString,
        lines: [ChatCartLine],
        totalPrice: String,
        checkoutURL: String? = nil
    ) {
        self.id = id
        self.lines = lines
        self.totalPrice = totalPrice
        self.checkoutURL = checkoutURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        lines = try c.decodeIfPresent([ChatCartLine].self, forKey: .lines) ?? []
        totalPrice = try c.decodeIfPresent(String.self, forKey: .totalPrice) ?? ""
        checkoutURL = try c.decodeIfPresent(String.self, forKey: .checkoutURL)
    }

    public var isValid: Bool {
        !lines.isEmpty && !totalPrice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ChatHotelRoom: Codable, Equatable, Sendable {
    public let name: String
    public let bed: String?
    public let cancellation: String?
    public let totalPrice: String

    enum CodingKeys: String, CodingKey {
        case name, bed, cancellation
        case totalPrice = "total_price"
    }

    public var isValid: Bool {
        !name.isEmpty && !totalPrice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ChatHotelCard: Decodable, Equatable, Sendable {
    public let id: String
    public let hotelID: String?
    public let name: String
    public let imageURL: String?
    public let rating: Double?
    public let location: String?
    public let staySummary: String?
    public let rooms: [ChatHotelRoom]

    enum CodingKeys: String, CodingKey {
        case id, name, rating, location, rooms
        case hotelID = "hotel_id"
        case imageURL = "image_url"
        case staySummary = "stay"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        hotelID = try c.decodeIfPresent(String.self, forKey: .hotelID)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        rating = try c.decodeIfPresent(Double.self, forKey: .rating)
        location = try c.decodeIfPresent(String.self, forKey: .location)
        if let stayObj = try? c.decodeIfPresent([String: String].self, forKey: .staySummary) {
            let checkIn = stayObj["check_in"] ?? stayObj["checkin"] ?? ""
            let checkOut = stayObj["check_out"] ?? stayObj["checkout"] ?? ""
            staySummary = [checkIn, checkOut].filter { !$0.isEmpty }.joined(separator: " → ")
        } else {
            staySummary = try c.decodeIfPresent(String.self, forKey: .staySummary)
        }
        rooms = try c.decodeIfPresent([ChatHotelRoom].self, forKey: .rooms) ?? []
    }

    public var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !rooms.isEmpty && rooms.allSatisfy(\.isValid)
    }
}

public struct ChatFlightLeg: Codable, Equatable, Sendable {
    public let airline: String?
    public let flightNumber: String?
    public let departTime: String
    public let arriveTime: String
    public let route: String?
    public let stops: String?
    public let price: String
    public let seatsLeft: String?

    enum CodingKeys: String, CodingKey {
        case airline, route, stops, price
        case flightNumber = "flight_number"
        case departTime = "depart_time"
        case arriveTime = "arrive_time"
        case seatsLeft = "seats_left"
    }

    public var isValid: Bool {
        !departTime.isEmpty && !arriveTime.isEmpty
            && !price.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ChatFlightCard: Decodable, Equatable, Sendable {
    public let id: String
    public let title: String?
    public let flights: [ChatFlightLeg]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title)
        flights = try c.decodeIfPresent([ChatFlightLeg].self, forKey: .flights)
            ?? c.decodeIfPresent([ChatFlightLeg].self, forKey: .items)
            ?? []
    }

    enum CodingKeys: String, CodingKey {
        case id, title, flights, items
    }

    public var isValid: Bool {
        !flights.isEmpty && flights.allSatisfy(\.isValid)
    }
}

// MARK: - Codec

/// 从消息正文 / content_blocks / 顶层 JSON 块抽出展示卡。
/// 校验失败或未知类型 → textFallback，不产生半空卡位。
public enum ChatCardCodec {
    /// 独立成行：`[[card:list]]` 下一行起 JSON，或以
    /// `[[card:list|{...}]]` 同行内联（与 deliver/vreq 同族）
    private static let lineMarkerPrefix = "[[card:"

    public static func extract(from content: String) -> [ChatCardDecodeResult] {
        var results: [ChatCardDecodeResult] = []
        // 1) content_blocks 信封
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"),
           trimmed.contains("\"content_blocks\""),
           let data = trimmed.data(using: .utf8),
           let envelope = try? JSONDecoder().decode(MessageContentEnvelope.self, from: data) {
            for block in envelope.contentBlocks {
                if let decoded = decode(block: block) {
                    results.append(decoded)
                }
            }
            if !results.isEmpty { return results }
        }

        // 2) 行级 [[card:kind|json]] / [[card:kind]] + 下块 JSON
        let lines = normalizingMarkerLines(content)
            .components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let trimmedLine = lines[i].trimmingCharacters(in: .whitespaces)
            if let inline = parseInlineMarker(trimmedLine) {
                results.append(inline)
                i += 1
                continue
            }
            if let multi = parseMultilineInlineMarker(lines: lines, start: i) {
                results.append(multi.result)
                i += multi.consumed
                continue
            }
            if let kind = parseKindOnlyMarker(trimmedLine) {
                var jsonLines: [String] = []
                var j = i + 1
                while j < lines.count {
                    let next = lines[j].trimmingCharacters(in: .whitespaces)
                    if next.hasPrefix(lineMarkerPrefix) || next.hasPrefix("```") {
                        break
                    }
                    if next.isEmpty, jsonLines.isEmpty {
                        j += 1
                        continue
                    }
                    jsonLines.append(lines[j])
                    let joined = jsonLines.joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if joined.hasPrefix("{"), (try? JSONSerialization.jsonObject(with: Data(joined.utf8))) != nil {
                        results.append(decode(kind: kind, json: joined))
                        i = j + 1
                        jsonLines = []
                        break
                    }
                    j += 1
                    if j - i > 40 { break }
                }
                if !jsonLines.isEmpty {
                    let joined = jsonLines.joined(separator: "\n")
                    results.append(decode(kind: kind, json: joined))
                    i = j
                    continue
                }
            }
            i += 1
        }
        return results
    }

    /// 仅保留可渲染的合法卡（过滤文字兜底）
    public static func validCards(from content: String) -> [ChatCardPayload] {
        extract(from: content).compactMap {
            if case .card(let payload) = $0 { return payload }
            return nil
        }
    }

    public static func decode(block: MessageContentBlock) -> ChatCardDecodeResult? {
        switch block {
        case .text:
            return nil
        case .deliveredFile, .cloudComputer, .media, .vaultRequest:
            return nil
        case .file:
            // 文件块不是 ChatCard：气泡直接按引用渲染
            // 文件卡，不经卡编解码器
            return nil
        }
    }

    public static func decode(kind: ChatCardKind, json: String) -> ChatCardDecodeResult {
        let data = Data(json.utf8)
        do {
            switch kind {
            case .list:
                let card = try JSONDecoder().decode(ChatListCard.self, from: data)
                return card.isValid ? .card(.list(card)) : .textFallback(json)
            case .imagePick:
                let card = try JSONDecoder().decode(ChatImagePickCard.self, from: data)
                return card.isValid ? .card(.imagePick(card)) : .textFallback(json)
            case .connect:
                let card = try JSONDecoder().decode(ChatConnectCard.self, from: data)
                return card.isValid ? .card(.connect(card)) : .textFallback(json)
            case .html:
                let card = try JSONDecoder().decode(ChatHTMLCard.self, from: data)
                return card.isValid ? .card(.html(card)) : .textFallback(json)
            case .htmlReference:
                let card = try JSONDecoder().decode(ChatHTMLReferenceCard.self, from: data)
                return card.isValid ? .card(.htmlReference(card)) : .textFallback(json)
            case .schedule:
                let card = try JSONDecoder().decode(ChatScheduleCard.self, from: data)
                return card.isValid ? .card(.schedule(card)) : .textFallback(json)
            case .letter:
                let card = try JSONDecoder().decode(ChatLetterCard.self, from: data)
                return card.isValid ? .card(.letter(card)) : .textFallback(json)
            case .map:
                let card = try JSONDecoder().decode(ChatMapCard.self, from: data)
                return card.isValid ? .card(.map(card)) : .textFallback(json)
            case .product:
                let card = try JSONDecoder().decode(ChatProductCard.self, from: data)
                return card.isValid ? .card(.product(card)) : .textFallback(json)
            case .cart:
                let card = try JSONDecoder().decode(ChatCartCard.self, from: data)
                return card.isValid ? .card(.cart(card)) : .textFallback(json)
            case .hotel:
                let card = try JSONDecoder().decode(ChatHotelCard.self, from: data)
                return card.isValid ? .card(.hotel(card)) : .textFallback(json)
            case .flight:
                let card = try JSONDecoder().decode(ChatFlightCard.self, from: data)
                return card.isValid ? .card(.flight(card)) : .textFallback(json)
            case .options:
                // 选项卡走 SessionMessage.options / OptionsCardView，不经此通道
                return .textFallback(json)
            }
        } catch {
            return .textFallback(json)
        }
    }

    /// 从正文摘除已识别的 `[[card:…]]` 标记行（含后续 JSON 块），
    /// 供气泡 Markdown 使用；未识别内容原样保留。
    public static func strippingCardMarkers(from content: String) -> String {
        let lines = normalizingMarkerLines(content)
            .components(separatedBy: "\n")
        var kept: [String] = []
        var i = 0
        while i < lines.count {
            let trimmedLine = lines[i].trimmingCharacters(in: .whitespaces)
            if parseInlineMarker(trimmedLine) != nil {
                i += 1
                continue
            }
            if let multi = parseMultilineInlineMarker(lines: lines, start: i) {
                // 跨行标记整段摘除；收尾行 ]] 之后的正文
                // 尾巴是普通话，保留成一行
                let trailing = multi.trailing
                    .trimmingCharacters(in: .whitespaces)
                if !trailing.isEmpty {
                    kept.append(trailing)
                }
                i += multi.consumed
                continue
            }
            if let kind = parseKindOnlyMarker(trimmedLine) {
                i += 1
                var consumed = false
                var jsonLines: [String] = []
                while i < lines.count {
                    let next = lines[i].trimmingCharacters(in: .whitespaces)
                    if next.hasPrefix(lineMarkerPrefix) { break }
                    jsonLines.append(lines[i])
                    let joined = jsonLines.joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if joined.hasPrefix("{"),
                       (try? JSONSerialization.jsonObject(with: Data(joined.utf8))) != nil {
                        _ = kind
                        consumed = true
                        i += 1
                        break
                    }
                    i += 1
                    if jsonLines.count > 40 { break }
                }
                if !consumed {
                    // 标记后无合法 JSON：标记行已丢，JSON 残片若未消耗则不回填
                    // （避免半截协议漏进气泡）
                }
                continue
            }
            if let failed = consumeFailedCardMarker(
                lines: lines, start: i
            ) {
                // 可见漏出修复（2026-12-02，审计 L3）：
                // 以 `[[card:` 起行但全部解析器都不认
                // （未知 kind／半截／坏 JSON）——整段
                // 按协议残段摘除，宁缺毋滥，不让原始
                // JSON 直显进气泡；收尾后的正文尾巴
                // 保留成一行（与跨行标记同口径）
                let trailing = failed.trailing?
                    .trimmingCharacters(in: .whitespaces) ?? ""
                if !trailing.isEmpty {
                    kept.append(trailing)
                }
                i += failed.consumed
                continue
            }
            kept.append(lines[i])
            i += 1
        }
        var result = kept.joined(separator: "\n")
        while result.contains("\n\n\n") {
            result = result.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Marker parsers

    /// 行内标记归位（2026-12-04）：三个解析器都认
    /// 「整行以 `[[card:` 开头」，模型实际会写成
    /// 「给你几个选项：[[card:list|{…}]]」——认不出
    /// 就整行当正文渲染，真机上就是「流式时看到卡
    /// 片代码」的一路成因。这里只做位置归一：把行
    /// 内出现的标记切成新的一行，解析与剥离仍共用
    /// 同一套行级逻辑，不动各解析器。
    ///
    /// 门禁：前导必须是空白才不切（已经是行首标记）。
    /// 切出来的尾段可能还带第二个标记，插回待处理
    /// 队列按新行再判一次，尾段必然更短，收敛。
    private static func normalizingMarkerLines(
        _ content: String
    ) -> String {
        guard content.contains(lineMarkerPrefix) else {
            return content
        }
        var out: [String] = []
        for line in content.components(separatedBy: "\n") {
            var start = line.startIndex
            var searchFrom = line.startIndex
            var pieces: [String] = []
            while let range = line.range(
                of: lineMarkerPrefix,
                range: searchFrom..<line.endIndex
            ) {
                if range.lowerBound > start {
                    pieces.append(String(line[start..<range.lowerBound]))
                }
                start = range.lowerBound
                searchFrom = range.upperBound
            }
            if pieces.isEmpty {
                out.append(line)
            } else {
                pieces.append(String(line[start...]))
                out.append(contentsOf: pieces)
            }
        }
        return out.joined(separator: "\n")
    }

    private static func parseInlineMarker(_ trimmed: String) -> ChatCardDecodeResult? {
        guard trimmed.hasPrefix(lineMarkerPrefix), trimmed.hasSuffix("]]") else {
            return nil
        }
        let inner = String(
            trimmed.dropFirst(lineMarkerPrefix.count).dropLast(2)
        )
        let parts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard let kindRaw = parts.first,
              let kind = ChatCardKind.parse(String(kindRaw))
        else { return nil }
        guard parts.count == 2 else { return nil }
        return decode(kind: kind, json: String(parts[1]))
    }

    /// 跨行内联标记：`[[card:kind|` 起行、JSON 跨多行、
    /// 以 `]]` 收尾（收尾行可带正文尾巴）。长 JSON 时
    /// 模型的自然写法——单行解析认不出就整条裸奔
    /// （2026-12-02 真机实证：schedule 卡跨行写）。
    /// 收尾只认「能让 JSON 成立」的 `]]`（逐个候选验
    /// JSONSerialization），防 JSON 字符串里的 ]]
    /// 误截。返回解码结果、消耗行数与 `]]` 之后尾巴。
    private static func parseMultilineInlineMarker(
        lines: [String], start: Int
    ) -> (result: ChatCardDecodeResult, consumed: Int, trailing: String)? {
        let first = lines[start].trimmingCharacters(in: .whitespaces)
        guard first.hasPrefix(lineMarkerPrefix),
              let pipe = first.firstIndex(of: "|")
        else { return nil }
        let kindText = String(first[
            first.index(
                first.startIndex, offsetBy: lineMarkerPrefix.count
            )..<pipe
        ])
        guard let kind = ChatCardKind.parse(kindText) else { return nil }
        var buffer = String(first[first.index(after: pipe)...])
        var idx = start
        while true {
            var searchFrom = buffer.startIndex
            while let close = buffer.range(
                of: "]]", range: searchFrom..<buffer.endIndex
            ) {
                let json = String(buffer[..<close.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if json.hasPrefix("{"),
                   (try? JSONSerialization.jsonObject(
                       with: Data(json.utf8)
                   )) != nil {
                    let trailing = String(buffer[close.upperBound...])
                    return (
                        decode(kind: kind, json: json),
                        idx - start + 1, trailing
                    )
                }
                searchFrom = close.upperBound
            }
            idx += 1
            guard idx < lines.count, idx - start <= 40 else { return nil }
            buffer += "\n" + lines[idx]
        }
    }

    private static func parseKindOnlyMarker(_ trimmed: String) -> ChatCardKind? {
        guard trimmed.hasPrefix(lineMarkerPrefix), trimmed.hasSuffix("]]") else {
            return nil
        }
        let inner = String(
            trimmed.dropFirst(lineMarkerPrefix.count).dropLast(2)
        )
        if inner.contains("|") { return nil }
        return ChatCardKind.parse(inner)
    }

    /// 解析失败标记的残段消费（可见漏出修复，
    /// 2026-12-02，审计 L3）：一行以 `[[card:` 起头
    /// 但单行/跨行/kind-only 三个解析器都不认（未
    /// 知 kind、JSON 坏损、流式半截）时，按协议残
    /// 段整段摘除——返回（消耗行数，`]]` 之后的正
    /// 文尾巴）；不是标记起头行回 nil（正文不动）。
    /// 口径与既有解析器对齐：跨行残段的搜寻上限同
    /// 为 40 行；kind-only 形（整行即标记、无 `|`）
    /// 后跟的 JSON 块与合法 kind 的既有消费同法
    /// （逐行攒到 JSON 成立或 40 行、残片不回填）。
    private static func consumeFailedCardMarker(
        lines: [String], start: Int
    ) -> (consumed: Int, trailing: String?)? {
        let first = lines[start]
            .trimmingCharacters(in: .whitespaces)
        guard first.hasPrefix(lineMarkerPrefix) else {
            return nil
        }
        if let close = first.range(of: "]]") {
            let trailing = String(first[close.upperBound...])
                .trimmingCharacters(in: .whitespaces)
            // 内联形（带 `|`）或标记后带正文尾巴：残
            // 段就在本行内，摘本行、尾巴保留
            if first.contains("|") || !trailing.isEmpty {
                return (1, trailing.isEmpty ? nil : trailing)
            }
            // kind-only 形：标记独占一行，后跟 JSON
            // 块——与合法 kind 的消费同法整段摘除
            var j = start + 1
            var jsonLines: [String] = []
            while j < lines.count {
                let next = lines[j]
                    .trimmingCharacters(in: .whitespaces)
                if next.hasPrefix(lineMarkerPrefix) { break }
                jsonLines.append(lines[j])
                let joined = jsonLines.joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if joined.hasPrefix("{"),
                   (try? JSONSerialization.jsonObject(
                       with: Data(joined.utf8)
                   )) != nil {
                    j += 1
                    break
                }
                j += 1
                if jsonLines.count > 40 { break }
            }
            return (j - start, nil)
        }
        // 本行无 `]]` 收尾：带 `|` 是跨行标记的半截
        // 残段——逐行摘到首个带 `]]` 的行为止（尾巴
        // 保留），40 行封顶，新标记行不吞
        if first.contains("|") {
            var j = start + 1
            while j < lines.count, j - start <= 40 {
                let line = lines[j]
                if line.trimmingCharacters(in: .whitespaces)
                    .hasPrefix(lineMarkerPrefix) {
                    break
                }
                if let close = line.range(of: "]]") {
                    let trailing = String(line[close.upperBound...])
                        .trimmingCharacters(in: .whitespaces)
                    return (
                        j - start + 1,
                        trailing.isEmpty ? nil : trailing
                    )
                }
                j += 1
            }
            return (j - start, nil)
        }
        // 无 `|` 又无收尾：只是半截的标记起头行，
        // 摘本行即可，后续行按正文各自处理
        return (1, nil)
    }
}

// MARK: - 行高估（与 App 模板同账，合成器只读数）

public enum ChatCardHeightEstimate {
    public static func height(for payload: ChatCardPayload) -> Double {
        switch payload {
        case .list(let card):
            return 24 + 28 + Double(card.rows.count) * 48 + 16
        case .imagePick(let card):
            let rows = max(1, (card.imageURLs.count + 1) / 2)
            return 16 + Double(rows) * 104 + 16
        case .connect:
            return 140
        case .html, .htmlReference:
            return 220
        case .schedule(let card):
            let n = max(card.events.count, 1)
            return 52 + Double(n) * 56 + 16
        case .letter:
            return 280
        case .map:
            return 260
        case .product(let card):
            return Double(card.items.count) * 112 + 8
        case .cart(let card):
            return 24 + Double(card.lines.count) * 72 + 72
        case .hotel(let card):
            return 160 + Double(card.rooms.count) * 56 + 16
        case .flight(let card):
            return 40 + Double(card.flights.count) * 88 + 12
        }
    }
}
