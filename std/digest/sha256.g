import std.prelude;
import std.digest.types;
import std.binary;
import std.string;
import std.container.list;

uint rotr32(uint x, int n) =>
    (x >> n) | (x << (32 - n));

uint not32(uint x) =>
    x ^ (4294967295 as uint);

/// Compute the 32-byte SHA-256 digest of `data` in pure Glang.
uchar[] std::digest::sha256(uchar[] data) {
    uint[64] k = [
        1116352408 as uint, 1899447441 as uint, 3049323471 as uint, 3921009573 as uint,
        961987163 as uint, 1508970993 as uint, 2453635748 as uint, 2870763221 as uint,
        3624381080 as uint, 310598401 as uint, 607225278 as uint, 1426881987 as uint,
        1925078388 as uint, 2162078206 as uint, 2614888103 as uint, 3248222580 as uint,
        3835390401 as uint, 4022224774 as uint, 264347078 as uint, 604807628 as uint,
        770255983 as uint, 1249150122 as uint, 1555081692 as uint, 1996064986 as uint,
        2554220882 as uint, 2821834349 as uint, 2952996808 as uint, 3210313671 as uint,
        3336571891 as uint, 3584528711 as uint, 113926993 as uint, 338241895 as uint,
        666307205 as uint, 773529912 as uint, 1294757372 as uint, 1396182291 as uint,
        1695183700 as uint, 1986661051 as uint, 2177026350 as uint, 2456956037 as uint,
        2730485921 as uint, 2820302411 as uint, 3259730800 as uint, 3345764771 as uint,
        3516065817 as uint, 3600352804 as uint, 4094571909 as uint, 275423344 as uint,
        430227734 as uint, 506948616 as uint, 659060556 as uint, 883997877 as uint,
        958139571 as uint, 1322822218 as uint, 1537002063 as uint, 1747873779 as uint,
        1955562222 as uint, 2024104815 as uint, 2227730452 as uint, 2361852424 as uint,
        2428436474 as uint, 2756734187 as uint, 3204031479 as uint, 3329325298 as uint
    ];

    uint h0 = 1779033703 as uint;
    uint h1 = 3144134277 as uint;
    uint h2 = 1013904242 as uint;
    uint h3 = 2773480762 as uint;
    uint h4 = 1359893119 as uint;
    uint h5 = 2600822924 as uint;
    uint h6 = 528734635 as uint;
    uint h7 = 1541459225 as uint;

    // Pad message: data || 0x80 || zeros || 64-bit big-endian bit length
    std::List<uchar> padded_list = std::List<uchar>::new();
    extend(&padded_list, data);
    push_back(&padded_list, 128 as uchar);
    while ((length(&padded_list) % 64) != 56) {
        push_back(&padded_list, 0 as uchar);
    }
    ulong bit_len = (data.length as ulong) * (8 as ulong);
    int shift = 56;
    while (shift >= 0) {
        push_back(&padded_list, ((bit_len >> shift) & (255 as ulong)) as uchar);
        shift -= 8;
    }
    uchar[] padded = as_slice(&padded_list);

    uint[64] w;
    for (int chunk = 0; chunk < padded.length; chunk += 64) {
        for (int i = 0; i < 16; i += 1) {
            int off = chunk + i * 4;
            w[i] = ((padded[off] as uint) << 24) |
                   ((padded[off + 1] as uint) << 16) |
                   ((padded[off + 2] as uint) << 8) |
                   (padded[off + 3] as uint);
        }
        for (int i = 16; i < 64; i += 1) {
            uint x0 = w[i - 15];
            uint s0 = rotr32(x0, 7) ^ rotr32(x0, 18) ^ (x0 >> 3);
            uint x1 = w[i - 2];
            uint s1 = rotr32(x1, 17) ^ rotr32(x1, 19) ^ (x1 >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }

        uint a = h0;
        uint b = h1;
        uint c = h2;
        uint d = h3;
        uint e = h4;
        uint f = h5;
        uint g = h6;
        uint h = h7;

        for (int i = 0; i < 64; i += 1) {
            uint S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
            uint ch = (e & f) ^ (not32(e) & g);
            uint temp1 = h + S1 + ch + k[i] + w[i];
            uint S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
            uint maj = (a & b) ^ (a & c) ^ (b & c);
            uint temp2 = S0 + maj;

            h = g;
            g = f;
            f = e;
            e = d + temp1;
            d = c;
            c = b;
            b = a;
            a = temp1 + temp2;
        }

        h0 = h0 + a;
        h1 = h1 + b;
        h2 = h2 + c;
        h3 = h3 + d;
        h4 = h4 + e;
        h5 = h5 + f;
        h6 = h6 + g;
        h7 = h7 + h;
    }

    uint[8] digest_words = [h0, h1, h2, h3, h4, h5, h6, h7];
    std::List<uchar> out = std::List<uchar>::new();
    for (int i = 0; i < 8; i += 1) {
        uint word = digest_words[i];
        push_back(&out, ((word >> 24) & (255 as uint)) as uchar);
        push_back(&out, ((word >> 16) & (255 as uint)) as uchar);
        push_back(&out, ((word >> 8) & (255 as uint)) as uchar);
        push_back(&out, (word & (255 as uint)) as uchar);
    }
    return as_slice(&out);
}

/// Compute the 32-byte SHA-256 digest of UTF-8 string `s`.
uchar[] std::digest::sha256_str(std::string s) =>
    std::digest::sha256(std::binary::to_bytes(s));

uchar nibble_to_hex(int v) {
    if (v < 10) {
        return (48 + v) as uchar;
    }
    return (97 + v - 10) as uchar;
}

/// Compute the lowercase 64-character hex SHA-256 digest of string `s`.
std::string std::digest::sha256_hex(std::string s) {
    uchar[] sum = std::digest::sha256_str(s);
    std::List<uchar> hex_bytes = std::List<uchar>::new();
    for (int i = 0; i < sum.length; i += 1) {
        int b = sum[i] as int;
        push_back(&hex_bytes, nibble_to_hex((b >> 4) & 15));
        push_back(&hex_bytes, nibble_to_hex(b & 15));
    }
    return std::binary::from_bytes(as_slice(&hex_bytes));
}
