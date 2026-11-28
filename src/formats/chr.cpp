#include "formats/chr.h"

#include <cstring>

namespace omf {

namespace {
constexpr size_t kChrPilot = 448, kChrEnemy = 68;

void put16(Bytes& b, uint16_t v) { b.push_back(uint8_t(v)); b.push_back(uint8_t(v >> 8)); }
void put32(Bytes& b, uint32_t v) { for (int i = 0; i < 4; ++i) b.push_back(uint8_t(v >> (8 * i))); }
}  // namespace

bool loadChr(const Bytes& data, ChrFile& c, std::string* err) {
    auto fail = [&](const char* why) {
        if (err) *err = why;
        return false;
    };
    Reader r(data);
    Bytes head = r.bytes(kChrPilot);
    if (!r.ok() || head.size() != kChrPilot) return fail("too small for a save");
    xorBlock(head, 0xAC);
    if (!parsePilotBlock(head, c.pilot)) return fail("bad pilot block");
    c.extra.assign(head.begin() + kPilotBlock, head.end());

    const size_t n = c.pilot.enemiesIncUnranked;
    if (n > 256) return fail("too many opponents");
    Bytes block = r.bytes(n * kChrEnemy);
    if (!r.ok() || block.size() != n * kChrEnemy) return fail("truncated opponents");
    xorBlock(block, uint8_t((n * kChrEnemy) & 0xFF));
    c.enemies.resize(n);
    for (size_t i = 0; i < n; ++i) {
        auto& e = c.enemies[i];
        e.raw.assign(block.begin() + long(i * kChrEnemy), block.begin() + long((i + 1) * kChrEnemy));
        parsePlayerPart(e.raw.data(), e.pilot);
        e.trnIndex = e.raw[52];
    }
    readPalette(r, c.palette, 0, 48);
    c.unknownB = r.u32();
    if (!readSprite(r, c.photo)) return fail("bad photo");
    c.photo.w++;
    c.photo.h++;
    return r.ok() || fail("truncated");
}

Bytes saveChr(const ChrFile& c) {
    Bytes out;
    Bytes head = writePilotBlock(c.pilot);
    Bytes extra = c.extra;
    extra.resize(kChrPilot - kPilotBlock, 0);
    head.insert(head.end(), extra.begin(), extra.end());
    xorBlock(head, 0xAC);
    out.insert(out.end(), head.begin(), head.end());

    Bytes block;
    for (const auto& e : c.enemies) {
        Bytes raw = e.raw;
        raw.resize(kChrEnemy, 0);
        writePlayerPart(raw.data(), e.pilot);
        raw[52] = e.trnIndex;
        block.insert(block.end(), raw.begin(), raw.end());
    }
    xorBlock(block, uint8_t((c.enemies.size() * kChrEnemy) & 0xFF));
    out.insert(out.end(), block.begin(), block.end());

    for (int i = 0; i < 48 * 3; ++i) out.push_back(uint8_t(c.palette.rgb[size_t(i)] >> 2));
    put32(out, c.unknownB);
    const Sprite& s = c.photo;
    put16(out, uint16_t(s.missing ? 0 : s.rle.size()));
    put16(out, uint16_t(s.x));
    put16(out, uint16_t(s.y));
    put16(out, uint16_t(s.w ? s.w - 1 : 0));
    put16(out, uint16_t(s.h ? s.h - 1 : 0));
    out.push_back(s.index);
    out.push_back(s.missing ? 1 : 0);
    if (!s.missing) out.insert(out.end(), s.rle.begin(), s.rle.end());
    return out;
}

}  // namespace omf
