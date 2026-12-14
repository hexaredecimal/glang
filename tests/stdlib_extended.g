import std.assert;
import std.option;
import std.result;
import std.compare;
import std.error;
import std.unicode;
import std.unicode.utf8;
import std.binary;
import std.string;
import std.convert;
import std.render;
import std.print;
import std.math;
import std.random;
import std.algo.sort;
import std.container.list;
import std.container.deque;
import std.container.heap;
import std.container.bitset;
import std.container.pair;
import std.env;
import std.os;
import std.fs.path;
import std.io.buffered;
import std.digest;
import std.codec.hex;
import std.codec.base64;
import std.codec.csv;
import std.codec.json;
import std.time;

int double_int(int x) => x * 2;
bool is_positive(int x) => x > 0;
bool has_prefix_err(std::string msg) => contains(msg, "bad");
std::Option<int> parse_positive(int x) {
    if (x > 0) {
        return some(x * 10);
    }
    return none<int>();
}
std::Result<int> safe_div_10(int x) {
    if (x == 0) {
        return err<int>("division by zero");
    }
    return ok(10 / x);
}
int fallback_99() => 99;
int fallback_from_err(std::string msg) => msg.length;
bool desc_less(int a, int b) => a > b;

int main() {
    // 1. Option & Result combinators
    std::Option<int> opt_a = some(7);
    std::Option<int> opt_b = map(opt_a, double_int);
    assert(is_some_and(opt_b, is_positive) && unwrap_option(opt_b) == 14, "option map & is_some_and");
    assert(is_none(filter(some(-3), is_positive)), "option filter");
    assert(unwrap_option(and_then(some(4), parse_positive)) == 40, "option and_then");
    assert(unwrap_or_else(none<int>(), fallback_99) == 99, "option unwrap_or_else");
    std::Option<std::Option<int>> nested_opt = some(some(55));
    assert(unwrap_option(flatten(nested_opt)) == 55, "option flatten");
    std::Option<(int, std::string)> zipped = zip_option(some(1), some("one"));
    assert(is_some(zipped) && unwrap_option(zipped).0 == 1 && unwrap_option(zipped).1 == "one",
           "zip_option");

    std::Result<int> res_ok = ok(2);
    std::Result<int> res_chain = and_then(res_ok, safe_div_10);
    assert(is_ok_and(res_chain, is_positive) && unwrap(res_chain) == 5, "result and_then");
    std::Result<int> res_fail = err<int>("bad input");
    assert(is_err_and(res_fail, has_prefix_err), "result is_err_and");
    assert(unwrap_or_else(res_fail, fallback_from_err) == 9, "result unwrap_or_else");
    assert(is_ok(ok_or(some(12), "missing")) && unwrap(ok_or(some(12), "missing")) == 12, "ok_or");

    // 2. Cmp & Errors
    assert(compare(3, 8) == -1 && compare(8, 3) == 1 && compare(5, 5) == 0, "cmp::compare");
    assert(compare_or(0, 1) == 1 && compare_or(-1, 1) == -1, "cmp::compare_or");
    std::Ordering ord = ordering(10, 20);
    int ord_val = switch (ord) {
        case std::Ordering::Less -> -1
        case std::Ordering::Equal -> 0
        case std::Ordering::Greater -> 1
    };
    assert(ord_val == -1, "cmp::ordering");
    assert(unwrap_option(first_some(none<int>(), some(77))) == 77, "cmp::first_some");

    std::Error e1 = std::Error::with_code(404, "not found");
    std::Error e2 = wrap(&e1, "config");
    assert(to_string(&e2) == "config: not found" && e2.code == 404, "Error wrap");
    std::Result<int> ctx_res = std::error::context(err<int>("boom"), "loader");
    assert(is_err(ctx_res) && unwrap_err(ctx_res) == "loader: boom", "errors::context");

    // 3. Unicode & UTF-8
    assert(std::unicode::is_letter('A') && std::unicode::is_digit('7'), "unicode ASCII classification");
    assert(std::unicode::is_letter('λ') && std::unicode::to_upper('é') == 'É', "unicode Greek & Latin-1");
    assert(std::unicode::utf8::valid_string("hello λ 🌍"), "utf8::valid_string");
    assert(std::unicode::utf8::rune_count_in_string("aλ🌍") == 3, "utf8::rune_count_in_string");
    auto dec = std::unicode::utf8::decode_rune_in_string("🌍");
    assert(dec.0 == '🌍' && dec.1 == 4, "utf8::decode_rune_in_string");
    std::List<uchar> rune_buf = std::List<uchar>::new();
    std::unicode::utf8::append_rune(&rune_buf, 'λ');
    assert(length(&rune_buf) == 2 && std::binary::from_bytes(as_slice(&rune_buf)) == "λ", "utf8::append_rune");

    // 4. Bytes & Strings
    uchar[] b_raw = std::binary::to_bytes("  Alpha Beta  ");
    uchar[] b_trimmed = std::binary::trim_space(b_raw);
    assert(std::binary::from_bytes(b_trimmed) == "Alpha Beta", "bytes::trim_space");
    assert(std::binary::equal_fold(std::binary::to_bytes("Straße"), std::binary::to_bytes("STRASSE")) == false,
           "bytes::equal_fold sharp-s length");
    assert(std::binary::equal_fold(std::binary::to_bytes("Kelvin"), std::binary::to_bytes("kelvin")),
           "bytes::equal_fold ASCII");
    std::binary::Buffer bbuf = std::binary::Buffer::from_string("hi");
    write_string(&bbuf, " ");
    write_rune(&bbuf, '!');
    assert(to_string(&bbuf) == "hi !", "BytesBuffer writes");
    assert(unwrap_option(read_byte(&bbuf)) == 'h', "BytesBuffer read_byte");

    std::string[] flds = fields("  one\t two\nthree  ");
    assert(flds.length == 3 && flds[1] == "two" && flds[2] == "three", "string::fields");
    std::string[] lns = lines("a\r\nb\nc\n");
    assert(lns.length == 3 && lns[0] == "a" && lns[1] == "b" && lns[2] == "c", "string::lines");
    std::Option<(std::string, std::string)> c_pair = cut("key=val=2", "=");
    assert(is_some(c_pair) && unwrap_option(c_pair).0 == "key" && unwrap_option(c_pair).1 == "val=2",
           "string::cut");
    assert(unwrap_option(strip_prefix("glang-std", "glang-")) == "std", "string::strip_prefix");
    assert(unwrap_option(strip_suffix("file.g", ".g")) == "file", "string::strip_suffix");
    assert(reverse("abλ") == "λba", "string::reverse UTF-8");
    assert(pad_left("42", 4, '0') == "0042", "string::pad_left");
    assert(std::format("{{}}={}={}", "x", 9) == "{}=x=9", "std::format escaped braces");

    // 5. Strconv & Fmt
    assert(unwrap(std::convert::parse_bool("TRUE")) == true, "strconv::parse_bool");
    assert(unwrap(std::convert::parse_int_base("ff", 16)) == 255, "strconv::parse_int_base hex");
    assert(unwrap(std::convert::parse_int_base("0b101_0", 0)) == 10, "strconv::parse_int_base bin");
    assert(is_err(std::convert::parse_int("not_a_num")), "strconv::parse_int error");
    std::Result<double> pd = std::convert::parse_double("-12.5e1");
    assert(is_ok(pd) && std::math::approx_eq(unwrap(pd), -125.0, 0.0001), "strconv::parse_double");
    std::string q = std::convert::quote("a\n\"b\"");
    assert(unwrap(std::convert::unquote(q)) == "a\n\"b\"", "strconv::quote & unquote");
    assert(std::render::hex(255 as long) == "ff" && std::render::hex_upper(255 as long) == "FF", "fmt::hex");
    assert(std::render::bin(10 as long) == "1010" && std::render::zero_pad(-7 as long, 4) == "-007", "fmt::zero_pad");

    // 6. Math & Rand
    assert(std::math::approx_eq(std::math::fsqrt(2.0), std::math::sqrt2(), 0.000000001), "math::fsqrt");
    assert(std::math::approx_eq(std::math::sin(std::math::pi() / 2.0), 1.0, 0.000000001), "math::sin");
    assert(std::math::approx_eq(std::math::cos(std::math::pi()), -1.0, 0.000000001), "math::cos");
    assert(std::math::approx_eq(std::math::log(std::math::exp(2.5)), 2.5, 0.0000001), "math::exp & log");
    assert(is_err(std::math::checked_sqrt(-1.0)) && is_err(std::math::checked_log(0.0)), "math checked errors");
    assert(std::math::floor(-1.2) == -2.0 && std::math::ceil(-1.2) == -1.0, "math::floor & ceil");

    std::random::Random rng = std::random::Random::from_seed(42 as ulong);
    int rval = unwrap(int_range(&rng, 10, 20));
    assert(rval >= 10 && rval < 20, "Rng::int_range bounds");
    double rd = next_double(&rng);
    assert(rd >= 0.0 && rd < 1.0, "Rng::next_double bounds");

    // 7. Sort & Containers
    int[] nums = [5, 1, 4, 2, 3, 3];
    sort(nums);
    assert(is_sorted(nums) && nums[0] == 1 && nums[5] == 5, "algo::sort");
    assert(unwrap_option(binary_search(nums, 4)) == 4, "algo::binary_search");
    int[] unique_nums = dedup(nums);
    assert(unique_nums.length == 5, "algo::dedup");
    sort_stable_by(unique_nums, desc_less);
    assert(unique_nums[0] == 5 && unique_nums[4] == 1, "algo::sort_stable_by");

    std::string[] words = ["pear", "apple", "orange"];
    sort_strings(words);
    assert(words[0] == "apple" && unwrap_option(binary_search_strings(words, "pear")) == 2,
           "sort_strings & binary_search_strings");

    std::Deque<int> dq = std::Deque<int>::new();
    push_back(&dq, 2);
    push_front(&dq, 1);
    push_back(&dq, 3);
    assert(size(&dq) == 3 && unwrap_option(pop_front(&dq)) == 1 && unwrap_option(pop_back(&dq)) == 3,
           "Deque push/pop");

    std::MinHeap<int> mh = std::MinHeap<int>::new();
    push(&mh, 9);
    push(&mh, 2);
    push(&mh, 5);
    assert(unwrap_option(pop(&mh)) == 2 && unwrap_option(peek(&mh)) == 5, "MinHeap ordering");

    std::BitSet bs = std::BitSet::with_bits(130);
    set_bit(&bs, 3);
    set_bit(&bs, 129);
    assert(test_bit(&bs, 3) && test_bit(&bs, 129) && count_ones(&bs) == 2, "BitSet ops");
    clear_bit(&bs, 3);
    assert(!test_bit(&bs, 3) && count_ones(&bs) == 1, "BitSet clear_bit");

    std::Pair<std::string, int> kv = "age" to 30;
    assert(first(kv) == "age" && second(kv) == 30, "Pair & to");

    // 8. Env, OS, Path & BufIO
    assert(std::env::family() == "windows" || std::env::family() == "unix", "env::family");
    assert(is_ok(std::os::cwd()) && std::os::pid() > 0, "os::cwd & os::pid");
    assert(std::fs::path::clean("a/b/../c/./d") ==
           std::fs::path::from_slash("a/c/d"), "path::clean");
    assert(std::fs::path::stem("/dir/archive.tar.gz") == "archive.tar" &&
           std::fs::path::extension("/dir/archive.tar.gz") == ".gz", "path::stem & extension");
    assert(std::fs::path::with_extension("doc.txt", "md") == "doc.md", "path::with_extension");
    assert(unwrap(std::fs::path::rel(std::fs::path::from_slash("/a/b"), std::fs::path::from_slash("/a/c/d"))) ==
           std::fs::path::from_slash("../c/d"), "path::rel");
    assert(unwrap(std::fs::path::match("*.g", "main.g")) && !unwrap(std::fs::path::match("*.g", "a/b.g")),
           "path::match");
    assert(std::fs::path::is_local("sub/file.txt") && !std::fs::path::is_local("../escape"),
           "path::is_local");

    std::io::BufReader reader = std::io::BufReader::from_string("alpha\r\nbeta\ngamma");
    std::string[] rlines = unwrap(read_all_lines(&reader));
    assert(rlines.length == 3 && rlines[0] == "alpha" && rlines[2] == "gamma", "BufReader::read_all_lines");

    // 9. Hash & Encoding (Hex, Base64, CSV, JSON)
    assert(std::digest::sha256_hex("abc") ==
           "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
           "SHA-256 NIST vector");
    assert(std::digest::fnv1a_32_str("hello") != (0 as uint) && std::digest::crc32_ieee_str("123456789") == (3421780262 as uint),
           "CRC32 IEEE standard vector");

    uchar[] sample = std::binary::to_bytes("Glang!");
    std::string hex_s = std::codec::hex::encode_to_string(sample);
    assert(hex_s == "476c616e6721" && std::binary::from_bytes(unwrap(std::codec::hex::decode_string(hex_s))) == "Glang!",
           "hex roundtrip");

    std::string b64 = std::codec::base64::encode_std_str("Many hands make light work.");
    assert(b64 == "TWFueSBoYW5kcyBtYWtlIGxpZ2h0IHdvcmsu", "base64 RFC 4648 encode");
    assert(unwrap(std::codec::base64::decode_std_str(b64)) == "Many hands make light work.",
           "base64 decode");

    std::string csv_in = "name,note\r\n\"Ada, Lovelace\",\"says \"\"hi\"\"\"\r\n";
    std::string[][] rows = unwrap(std::codec::csv::parse(csv_in));
    assert(rows.length == 2 && rows[1][0] == "Ada, Lovelace" && rows[1][1] == "says \"hi\"",
           "csv::parse");

    std::string json_in = "{\"items\":[1,true,\"ok\",null],\"lang\":\"glang\"}";
    std::codec::json::JsonValue jv = unwrap(std::codec::json::parse(json_in));
    assert(unwrap_option(std::codec::json::as_string(unwrap_option(std::codec::json::get_field(jv, "lang")))) == "glang",
           "json::get_field");
    std::codec::json::JsonValue arr_v = unwrap_option(std::codec::json::get_field(jv, "items"));
    assert(std::codec::json::is_null(unwrap_option(std::codec::json::get_index(arr_v, 3))),
           "json::get_index null");
    assert(std::codec::json::stringify(jv) == json_in, "json::stringify");

    // 10. Time
    std::time::Duration d = unwrap(std::time::parse_duration("1h30m"));
    assert(as_secs(d) == (5400 as long) && to_string(d) == "1h30m", "time::parse_duration & to_string");
    std::time::DateTime dt = unwrap(std::time::parse_rfc3339("2026-12-13T08:53:00Z"));
    assert(dt.year == 2026 && dt.month == 12 && dt.day == 13, "time::parse_rfc3339");
    assert(format_rfc3339(&dt) == "2026-12-13T08:53:00Z", "time::format_rfc3339");
    assert(weekday(&dt) == std::time::Weekday::Sunday, "time::weekday");
    assert(std::time::month_number(std::time::Month::December) == 12 &&
           unwrap(std::time::month_from_int(12)) == std::time::Month::December,
           "time::month_number & month_from_int");
    assert(std::time::is_leap_year(2024) && !std::time::is_leap_year(1900) && std::time::is_leap_year(2000),
           "time::is_leap_year");

    std::println("extended stdlib tests verified statically: {}", "ok");
    return 0;
}
