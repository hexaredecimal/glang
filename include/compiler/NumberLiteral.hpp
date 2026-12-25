#ifndef COMPILER_NUMBER_LITERAL_HPP
#define COMPILER_NUMBER_LITERAL_HPP

#include <cctype>
#include <limits>
#include <stdexcept>
#include <string>

namespace Glang {

inline bool parseIntegerLiteral(const std::string& raw,
                                unsigned long long& outVal) {
  std::string clean;
  clean.reserve(raw.size());
  for (char c : raw) {
    if (c != '_') clean += c;
  }
  if (clean.empty()) return false;

  int base = 10;
  std::string digits = clean;
  if (clean.size() >= 2 && clean[0] == '0') {
    char p = clean[1];
    if (p == 'x' || p == 'X') {
      base = 16;
      digits = clean.substr(2);
    } else if (p == 'b' || p == 'B') {
      base = 2;
      digits = clean.substr(2);
    } else if (p == 'o' || p == 'O') {
      base = 8;
      digits = clean.substr(2);
    } else {
      base = 8;
      digits = clean.substr(1);
    }
  }

  if (digits.empty()) return false;
  for (unsigned char ch : digits) {
    if (base == 2 && ch != '0' && ch != '1') return false;
    if (base == 8 && (ch < '0' || ch > '7')) return false;
    if (base == 10 && !std::isdigit(ch)) return false;
    if (base == 16 && !std::isxdigit(ch)) return false;
  }

  try {
    size_t idx = 0;
    unsigned long long val = std::stoull(digits, &idx, base);
    if (idx != digits.size()) return false;
    outVal = val;
    return true;
  } catch (const std::exception&) {
    return false;
  }
}

inline bool parseSignedIntegerLiteral(const std::string& raw, bool isNeg,
                                      long long& outVal) {
  unsigned long long mag = 0;
  if (!parseIntegerLiteral(raw, mag)) return false;
  constexpr unsigned long long kMaxSigned =
      static_cast<unsigned long long>(std::numeric_limits<long long>::max());
  constexpr unsigned long long kMinSignedMag = kMaxSigned + 1ULL;
  if (isNeg) {
    if (mag > kMinSignedMag) return false;
    if (mag == kMinSignedMag) {
      outVal = std::numeric_limits<long long>::min();
    } else {
      outVal = -static_cast<long long>(mag);
    }
    return true;
  }
  if (mag > kMaxSigned) return false;
  outVal = static_cast<long long>(mag);
  return true;
}

inline std::string formatConstInt(unsigned long long mag, bool isNeg) {
  if (isNeg && mag != 0) return "-" + std::to_string(mag);
  return std::to_string(mag);
}

}  // namespace Glang

#endif
