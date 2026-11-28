#include "formats/trn.h"

#include <algorithm>
#include <cstring>

namespace omf {
namespace {

float readFloat(Reader& r) {
    uint32_t u = r.u32();
    float f;
    std::memcpy(&f, &u, 4);
    return f;
}

std::string cstr(Reader& r, size_t len) {
    std::string s = r.fixedStr(len);
    auto z = s.find('\0');
    return z == std::string::npos ? s : s.substr(0, z);
}

// u16 length, then that many bytes (the string ends at the first NUL)
bool padded(Reader& r, std::string& out) {
    uint16_t len = r.u16();
    out = len ? cstr(r, len) : std::string();
    return r.ok();
}

}  // namespace

void xorBlock(Bytes& b, uint8_t key) {
    for (auto& c : b) c ^= key++;
}

namespace {
uint16_t rd16(const uint8_t* p) { return uint16_t(p[0] | (p[1] << 8)); }
void wr16(uint8_t* p, uint16_t v) { p[0] = uint8_t(v); p[1] = uint8_t(v >> 8); }
void wr32(uint8_t* p, uint32_t v) { for (int i = 0; i < 4; ++i) p[i] = uint8_t(v >> (8 * i)); }
void wrf(uint8_t* p, float f) { uint32_t u; std::memcpy(&u, &f, 4); wr32(p, u); }
// a fixed-size string: left as it is (bytes after its end included) when
// the text hasn't changed
void wrstr(uint8_t* p, const std::string& s, size_t len) {
    size_t cur = 0;
    while (cur < len && p[cur]) ++cur;
    if (std::string(reinterpret_cast<const char*>(p), cur) == s.substr(0, len - 1)) return;
    std::memset(p, 0, len);
    std::memcpy(p, s.data(), std::min(s.size(), len - 1));
}
}  // namespace

void parsePlayerPart(const uint8_t* at, Pilot& p) {
    Bytes b(at, at + 43);
    Reader r(b);
    p.name = cstr(r, 18);
    p.wins = r.u16();
    p.losses = r.u16();
    p.rank = r.u8();
    p.harId = r.u8();
    const uint16_t a = r.u16(), bb = r.u16(), c = r.u16();
    const uint8_t d = r.u8();
    p.armPower = a & 0x1F;
    p.legPower = (a >> 5) & 0x1F;
    p.armSpeed = (a >> 10) & 0x1F;
    p.legSpeed = bb & 0x1F;
    p.armor = (bb >> 5) & 0x1F;
    p.stunResistance = (bb >> 10) & 0x1F;
    p.agility = c & 0x7F;
    p.power = (c >> 7) & 0x7F;
    p.endurance = d & 0x7F;
    r.skip(1);
    p.offense = r.u16();
    p.defense = r.u16();
    p.money = r.s32();
    p.color3 = r.u8();
    p.color2 = r.u8();
    p.color1 = r.u8();
}

void writePlayerPart(uint8_t* at, const Pilot& p) {
    wrstr(at, p.name, 18);
    wr16(at + 18, p.wins);
    wr16(at + 20, p.losses);
    at[22] = p.rank;
    at[23] = p.harId;
    // the upgrade bitfields keep their spare top bit
    wr16(at + 24, uint16_t((rd16(at + 24) & 0x8000) | (p.armPower & 0x1F) | ((p.legPower & 0x1F) << 5) |
                           ((p.armSpeed & 0x1F) << 10)));
    wr16(at + 26, uint16_t((rd16(at + 26) & 0x8000) | (p.legSpeed & 0x1F) | ((p.armor & 0x1F) << 5) |
                           ((p.stunResistance & 0x1F) << 10)));
    wr16(at + 28, uint16_t((rd16(at + 28) & 0xC000) | (p.agility & 0x7F) | ((p.power & 0x7F) << 7)));
    at[30] = uint8_t((at[30] & 0x80) | (p.endurance & 0x7F));
    wr16(at + 32, p.offense);
    wr16(at + 34, p.defense);
    wr32(at + 36, uint32_t(p.money));
    at[40] = p.color3;
    at[41] = p.color2;
    at[42] = p.color1;
}

bool readPilot(Reader& in, Pilot& p) {
    Bytes block = in.bytes(kPilotBlock);
    if (!in.ok() || block.size() != kPilotBlock) return false;
    xorBlock(block, uint8_t(kPilotBlock & 0xFF));
    if (!parsePilotBlock(block, p)) return false;
    for (auto& q : p.quotes)
        if (!padded(in, q)) return false;
    return in.ok();
}

bool parsePilotBlock(const Bytes& block, Pilot& p) {
    if (block.size() < kPilotBlock) return false;
    p.raw.assign(block.begin(), block.begin() + kPilotBlock);
    Reader r(p.raw);
    p.unknownA = r.u32();
    parsePlayerPart(p.raw.data() + 4, p);
    r.seek(47);
    p.trnName = cstr(r, 13);
    p.trnDesc = cstr(r, 31);
    p.trnImage = cstr(r, 13);
    p.trnRankMoney = readFloat(r);
    p.trnWinningsMult = readFloat(r);
    r.skip(40);                        // pointers, meaningless on disk
    p.pilotId = r.u8();
    p.unknownK = r.u8();
    p.forceArena = r.u16();
    p.difficulty = (r.u8() >> 3) & 0x3;
    r.skip(2);
    p.movement = r.u8();
    r.skip(6);
    for (auto& e : p.enhancements) e = r.u8();
    r.skip(1);
    const uint8_t flags = r.u8();
    p.secret = flags & 0x02;
    p.onlyFightOnce = flags & 0x08;
    r.skip(1);
    uint16_t req[5];
    for (auto& q : req) q = r.u16();
    p.reqRank = req[0] & 0xFF;
    p.reqMaxRank = req[0] >> 8;
    p.reqFighter = req[1] & 0x1F;
    p.reqDifficulty = (req[2] >> 8) & 0x0F;
    p.reqEnemy = req[2] & 0xFF;
    p.reqVitality = req[3] & 0x7F;
    p.reqAccuracy = (req[3] >> 7) & 0x7F;
    p.reqAvgDamage = req[4] & 0x7F;
    p.reqScrap = req[4] & 0x80;
    p.reqDestroy = (req[4] >> 8) & 0x01;
    uint16_t att[3];
    for (auto& q : att) q = r.u16();
    p.attNormal = (att[0] >> 4) & 0x7F;
    p.attHyper = att[1] & 0x7F;
    p.attJump = (att[1] >> 7) & 0x7F;
    p.attDef = att[2] & 0x7F;
    p.attSniper = (att[2] >> 7) & 0x7F;
    r.skip(4);
    p.apClose = r.s16();
    p.apThrow = r.s16();
    p.apSpecial = r.s16();
    p.apJump = r.s16();
    p.apHigh = r.s16();
    p.apLow = r.s16();
    p.apMiddle = r.s16();
    p.prefJump = r.s16();
    p.prefFwd = r.s16();
    p.prefBack = r.s16();
    p.unknownE = r.u32();
    p.learning = readFloat(r);
    p.forget = readFloat(r);
    p.sound1 = r.s16();
    p.sound2 = r.s16();
    p.sound3 = r.s16();
    r.skip(8);
    p.enemiesIncUnranked = r.u16();
    p.enemiesExUnranked = r.u16();
    p.unkDA = r.u16();
    p.harTrades = r.u32();
    p.winnings = r.u32();
    p.totalValue = r.u32();
    p.currentHealth = r.s16();
    p.maximumHealth = r.s16();
    p.unkFB = readFloat(r);
    r.skip(8);
    readPalette(r, p.palette, 0, 48);
    p.isPlayer = r.u16();
    p.photoId = r.u16() & 0x3FF;
    return r.ok();
}

// Offsets in the 428-byte block, as parsePilotBlock reads it.
Bytes writePilotBlock(const Pilot& p) {
    Bytes b = p.raw;
    b.resize(kPilotBlock, 0);
    uint8_t* d = b.data();
    wr32(d, p.unknownA);
    writePlayerPart(d + 4, p);
    wrstr(d + 47, p.trnName, 13);
    wrstr(d + 60, p.trnDesc, 31);
    wrstr(d + 91, p.trnImage, 13);
    wrf(d + 104, p.trnRankMoney);
    wrf(d + 108, p.trnWinningsMult);
    d[152] = p.pilotId;
    d[153] = p.unknownK;
    wr16(d + 154, p.forceArena);
    d[156] = uint8_t((d[156] & ~0x18) | ((p.difficulty & 0x3) << 3));
    d[159] = p.movement;
    std::memcpy(d + 166, p.enhancements.data(), 11);
    d[178] = uint8_t((d[178] & ~0x0A) | (p.secret ? 0x02 : 0) | (p.onlyFightOnce ? 0x08 : 0));
    wr16(d + 180, uint16_t(p.reqRank | (p.reqMaxRank << 8)));
    wr16(d + 182, uint16_t((rd16(d + 182) & ~0x1F) | (p.reqFighter & 0x1F)));
    wr16(d + 184, uint16_t((rd16(d + 184) & 0xF000) | ((p.reqDifficulty & 0x0F) << 8) | p.reqEnemy));
    wr16(d + 186, uint16_t((rd16(d + 186) & 0xC000) | (p.reqVitality & 0x7F) | ((p.reqAccuracy & 0x7F) << 7)));
    wr16(d + 188, uint16_t((rd16(d + 188) & 0xFE00) | (p.reqAvgDamage & 0x7F) | (p.reqScrap ? 0x80 : 0) |
                           (p.reqDestroy ? 0x100 : 0)));
    wr16(d + 190, uint16_t((rd16(d + 190) & ~0x07F0) | ((p.attNormal & 0x7F) << 4)));
    wr16(d + 192, uint16_t((rd16(d + 192) & 0xC000) | (p.attHyper & 0x7F) | ((p.attJump & 0x7F) << 7)));
    wr16(d + 194, uint16_t((rd16(d + 194) & 0xC000) | (p.attDef & 0x7F) | ((p.attSniper & 0x7F) << 7)));
    const int16_t ap[10] = {p.apClose, p.apThrow, p.apSpecial, p.apJump, p.apHigh,
                            p.apLow,   p.apMiddle, p.prefJump, p.prefFwd, p.prefBack};
    for (int i = 0; i < 10; ++i) wr16(d + 200 + 2 * i, uint16_t(ap[i]));
    wr32(d + 220, p.unknownE);
    wrf(d + 224, p.learning);
    wrf(d + 228, p.forget);
    wr16(d + 232, uint16_t(p.sound1));
    wr16(d + 234, uint16_t(p.sound2));
    wr16(d + 236, uint16_t(p.sound3));
    wr16(d + 246, p.enemiesIncUnranked);
    wr16(d + 248, p.enemiesExUnranked);
    wr16(d + 250, p.unkDA);
    wr32(d + 252, p.harTrades);
    wr32(d + 256, p.winnings);
    wr32(d + 260, p.totalValue);
    wr16(d + 264, uint16_t(p.currentHealth));
    wr16(d + 266, uint16_t(p.maximumHealth));
    wrf(d + 268, p.unkFB);
    for (int i = 0; i < 48 * 3; ++i) d[280 + i] = uint8_t((d[280 + i] & 0xC0) | (p.palette.rgb[size_t(i)] >> 2));
    wr16(d + 424, p.isPlayer);
    wr16(d + 426, uint16_t((rd16(d + 426) & ~0x3FF) | (p.photoId & 0x3FF)));
    return b;
}

bool loadTrn(const Bytes& data, TrnFile& t, std::string* err) {
    auto fail = [&](const char* why) {
        if (err) *err = why;
        return false;
    };
    if (data.size() < 1582) return fail("too small for a tournament");
    Reader r(data);
    t.enemyCount = r.u16();
    if (t.enemyCount == 0 || t.enemyCount >= 256) return fail("bad enemy count");
    t.unknownB = r.u16();
    const uint32_t victoryTexts = r.u32();
    t.bkName = cstr(r, 14);
    t.winningsMultiplier = readFloat(r);
    t.unknownA = r.s32();
    t.registrationFee = r.s32();
    t.assumedInitialValue = r.s32();
    t.tournamentId = r.s32();

    r.seek(300);
    std::vector<uint32_t> offsets(size_t(t.enemyCount) + 1);
    for (auto& o : offsets) o = r.u32();
    if (!r.ok()) return fail("truncated offset list");

    t.enemies.resize(t.enemyCount);
    for (size_t i = 0; i < t.enemyCount; ++i) {
        r.seek(offsets[i]);
        if (!readPilot(r, t.enemies[i])) return fail("bad enemy pilot");
    }
    r.seek(offsets[t.enemyCount]);
    for (auto& loc : t.locales)
        if (!readSprite(r, loc.logo)) return fail("bad logo");
    readPalette(r, t.palette, 128, 40);
    padded(r, t.picFile);
    for (auto& loc : t.locales) {
        padded(r, loc.title);
        padded(r, loc.description);
    }
    if (!r.ok() || r.pos() != victoryTexts) return fail("description block doesn't end at the ending texts");
    for (auto& loc : t.locales)
        for (auto& har : loc.endTexts)
            for (auto& page : har) padded(r, page);
    if (!r.ok()) return fail("truncated ending texts");
    return true;
}

}  // namespace omf
