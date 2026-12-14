import std.prelude;
import std.digest.types;
import std.binary;
import std.string;

uint crc32_with_poly(uchar[] data, uint poly) {
    uint all_ones = 4294967295 as uint;
    uint crc = all_ones;
    for (int i = 0; i < data.length; i += 1) {
        crc = crc ^ (data[i] as uint);
        for (int b = 0; b < 8; b += 1) {
            if ((crc & (1 as uint)) != (0 as uint)) {
                crc = (crc >> 1) ^ poly;
            } else {
                crc = crc >> 1;
            }
        }
    }
    return crc ^ all_ones;
}

/// Compute IEEE 802.3 CRC-32 checksum of `data` (polynomial `0xEDB88320`).
uint std::digest::crc32_ieee(uchar[] data) =>
    crc32_with_poly(data, 3988292384 as uint);

/// Compute IEEE 802.3 CRC-32 checksum of string `s`.
uint std::digest::crc32_ieee_str(std::string s) =>
    crc32_with_poly(std::binary::to_bytes(s), 3988292384 as uint);

/// Compute Castagnoli CRC-32C checksum of `data` (polynomial `0x82F63B78`).
uint std::digest::crc32_castagnoli(uchar[] data) =>
    crc32_with_poly(data, 2197175160 as uint);

/// Compute Castagnoli CRC-32C checksum of string `s`.
uint std::digest::crc32_castagnoli_str(std::string s) =>
    crc32_with_poly(std::binary::to_bytes(s), 2197175160 as uint);
