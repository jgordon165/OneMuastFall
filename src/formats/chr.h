// Tournament saves (*.CHR): the player's pilot block, the state of every
// opponent in the tournament, the HAR's palette and the player's photo.
// Layout after OpenOMF's formats/chr.c; see docs/tournament.md.
//
//   448 bytes   the pilot block (428) + 20 unknown bytes, XOR from 0xAC
//   68 x n      per opponent (n = the pilot's enemiesIncUnranked), XOR from
//               (n x 68) & 0xFF: 43 bytes of name .. colours, 9 unknown,
//               his index in the TRN, 15 unknown
//   144         the HAR palette, colours 0..47 (6-bit)
//   4           unknown
//   sprite      the photo (its size stored one less, as in PIC files)
//
// Reading keeps every block's decoded bytes and writing puts the known
// fields back into them, so what nobody understands yet survives a round
// trip byte for byte.
#pragma once
#include <vector>

#include "formats/trn.h"

namespace omf {

struct ChrEnemy {
    Pilot pilot;        // the 43-byte part: name, wins, losses, rank, HAR, upgrades, money, colours
    uint8_t trnIndex = 0;
    Bytes raw;          // the 68 decoded bytes
};

struct ChrFile {
    Pilot pilot;
    Bytes extra;        // the 20 bytes after the pilot block (decoded)
    std::vector<ChrEnemy> enemies;
    Palette palette;    // 0..47
    uint32_t unknownB = 0;
    Sprite photo;       // w/h as drawn (stored one less)
};

bool loadChr(const Bytes& data, ChrFile& out, std::string* err = nullptr);
Bytes saveChr(const ChrFile& chr);

}  // namespace omf
