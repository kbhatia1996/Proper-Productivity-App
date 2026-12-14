import Foundation

struct Nest: Identifiable, Codable {
    let id: String
    let name: String
    let theme: String  // e.g., "dark_purple", "gold_black"
    let createdBy: String  // Pigeon ID
    var pigeons: [String]  // Array of Pigeon IDs
    var coinBalance: Int = 0
    var unlockedCosmetics: [String] = []
    let inviteCode: String
    let inviteExpiresAt: Date
    let createdAt: Date
    var updatedAt: Date
    
    enum CodingKeys: String, CodingKey {
        case id, name, theme
        case createdBy = "created_by"
        case pigeons
        case coinBalance = "coin_balance"
        case unlockedCosmetics = "unlocked_cosmetics"
        case inviteCode = "invite_code"
        case inviteExpiresAt = "invite_expires_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(id: String, name: String, theme: String, createdBy: String, pigeons: [String], inviteCode: String, inviteExpiresAt: Date, createdAt: Date, updatedAt: Date, coinBalance: Int = 0, unlockedCosmetics: [String] = []) {
        self.id = id
        self.name = name
        self.theme = theme
        self.createdBy = createdBy
        self.pigeons = pigeons
        self.inviteCode = inviteCode
        self.inviteExpiresAt = inviteExpiresAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.coinBalance = coinBalance
        self.unlockedCosmetics = unlockedCosmetics
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        theme = try container.decode(String.self, forKey: .theme)
        createdBy = try container.decode(String.self, forKey: .createdBy)
        pigeons = try container.decode([String].self, forKey: .pigeons)
        inviteCode = try container.decode(String.self, forKey: .inviteCode)
        inviteExpiresAt = try container.decode(Date.self, forKey: .inviteExpiresAt)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        coinBalance = try container.decodeIfPresent(Int.self, forKey: .coinBalance) ?? 0
        unlockedCosmetics = try container.decodeIfPresent([String].self, forKey: .unlockedCosmetics) ?? []
    }
    
    /// Check if invite code is still valid
    var isInviteValid: Bool {
        return Date() < inviteExpiresAt
    }
}
