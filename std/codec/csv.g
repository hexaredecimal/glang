import std.prelude;
import std.result;
import std.binary;
import std.string;

/// Pure Glang RFC 4180 CSV parser and writer modeled on Go's `encoding/csv`.
struct std::codec::csv {}

/// Parse CSV `input` separated by `comma` into rows of fields.
///
/// Handles quoted fields, escaped `""` quotes, and `\r\n` / `\n` line endings.
std::Result<std::string[][]> std::codec::csv::parse_with(std::string input, char comma) {
    int sep = comma as int;
    if (sep == 34 || sep == 10 || sep == 13 || sep <= 0 || sep > 127) {
        return err<std::string[][]>("codec::csv: invalid delimiter");
    }

    std::string[][] records = [];
    if (input.length == 0) {
        return ok(records);
    }

    int i = 0;
    int n = input.length;
    while (i < n) {
        std::string[] row = [];
        while (true) {
            uchar[] field = [];
            if (i < n && (input[i] as int) == 34) {
                // Quoted field
                i += 1;
                bool closed = false;
                while (i < n) {
                    int b = input[i] as int;
                    if (b == 34) {
                        if (i + 1 < n && (input[i + 1] as int) == 34) {
                            field = __go_append(field, 34 as uchar);
                            i += 2;
                            continue;
                        }
                        i += 1;
                        closed = true;
                        break;
                    }
                    if (b == 13 && i + 1 < n && (input[i + 1] as int) == 10) {
                        field = __go_append(field, 10 as uchar);
                        i += 2;
                        continue;
                    }
                    field = __go_append(field, b as uchar);
                    i += 1;
                }
                if (!closed) {
                    return err<std::string[][]>("codec::csv: bare or unclosed quote");
                }
                row = __go_append(row, std::binary::from_bytes(field));
                if (i < n && (input[i] as int) == sep) {
                    i += 1;
                    continue;
                }
                if (i < n && (input[i] as int) == 13) {
                    i += 1;
                    if (i < n && (input[i] as int) == 10) {
                        i += 1;
                    }
                    break;
                }
                if (i < n && (input[i] as int) == 10) {
                    i += 1;
                    break;
                }
                if (i >= n) {
                    break;
                }
                return err<std::string[][]>("codec::csv: extraneous character after closing quote");
            }

            // Unquoted field
            while (i < n) {
                int b = input[i] as int;
                if (b == sep || b == 10 || b == 13) {
                    break;
                }
                if (b == 34) {
                    return err<std::string[][]>("codec::csv: bare quote in unquoted field");
                }
                field = __go_append(field, b as uchar);
                i += 1;
            }
            row = __go_append(row, std::binary::from_bytes(field));
            if (i < n && (input[i] as int) == sep) {
                i += 1;
                continue;
            }
            if (i < n && (input[i] as int) == 13) {
                i += 1;
                if (i < n && (input[i] as int) == 10) {
                    i += 1;
                }
                break;
            }
            if (i < n && (input[i] as int) == 10) {
                i += 1;
                break;
            }
            break;
        }
        records = __go_append(records, row);
    }
    return ok(records);
}

/// Parse standard comma-delimited CSV text into a slice of rows.
std::Result<std::string[][]> std::codec::csv::parse(std::string input) =>
    std::codec::csv::parse_with(input, ',');

bool needs_csv_quotes(std::string field, int sep) {
    for (int i = 0; i < field.length; i += 1) {
        int b = field[i] as int;
        if (b == sep || b == 34 || b == 10 || b == 13) {
            return true;
        }
    }
    return false;
}

/// Format a single CSV row delimited by `comma` (without trailing newline).
std::string std::codec::csv::write_row_with(std::string[] row, char comma) {
    int sep = comma as int;
    uchar[] out = [];
    for (int col = 0; col < row.length; col += 1) {
        if (col > 0) {
            out = __go_append(out, sep as uchar);
        }
        std::string field = row[col];
        if (!needs_csv_quotes(field, sep)) {
            for (int j = 0; j < field.length; j += 1) {
                out = __go_append(out, field[j]);
            }
        } else {
            out = __go_append(out, 34 as uchar);
            for (int j = 0; j < field.length; j += 1) {
                if ((field[j] as int) == 34) {
                    out = __go_append(out, 34 as uchar);
                }
                out = __go_append(out, field[j]);
            }
            out = __go_append(out, 34 as uchar);
        }
    }
    return std::binary::from_bytes(out);
}

/// Format a single comma-delimited CSV row (without trailing newline).
std::string std::codec::csv::write_row(std::string[] row) =>
    std::codec::csv::write_row_with(row, ',');

/// Format all `records` into RFC 4180 CSV text separated by `"\n"`.
std::string std::codec::csv::write_all(std::string[][] records) {
    uchar[] out = [];
    for (int r = 0; r < records.length; r += 1) {
        std::string line = std::codec::csv::write_row(records[r]);
        for (int j = 0; j < line.length; j += 1) {
            out = __go_append(out, line[j]);
        }
        out = __go_append(out, 10 as uchar);
    }
    return std::binary::from_bytes(out);
}
