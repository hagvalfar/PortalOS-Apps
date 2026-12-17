// Streaming ZIP extractor for game downloads (stored + deflate, ZIP64).
//
// Why it is more than a minimal reader (checked against the 32 direct
// downloads of the catalog, 2026-12-17):
// - Pokemon Infinite Fusion is a ZIP64 archive (central directory offset
//   0xFFFFFFFF in the classic end record).
// - Zips made on Windows store names in the OEM code page unless they set the
//   UTF-8 flag: .flow and Mogeko Castle use CP932 (イベント.png), Opalo,
//   Realidea, Uranium and Vanguard CP850 (Otoño.png). Raw bytes are invalid
//   UTF-8, which the FAT driver rejects, and the game would not find its files.
// - Names like "Claws_cut_ etc..png" are fine; only a path component that is
//   exactly ".." is unsafe.
// Every file is checked against the CRC-32 in the central directory.
#pragma once

#include <zlib.h>

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

#include "codepages.h"

namespace zipx {

namespace fs = std::filesystem;

inline uint16_t u16(const uint8_t* p) { return static_cast<uint16_t>(p[0] | (p[1] << 8)); }
inline uint32_t u32(const uint8_t* p) {
  return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
         (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
}
inline uint64_t u64(const uint8_t* p) {
  return static_cast<uint64_t>(u32(p)) | (static_cast<uint64_t>(u32(p + 4)) << 32);
}

inline void put_utf8(std::string& out, uint32_t cp) {
  if (cp < 0x80) {
    out.push_back(static_cast<char>(cp));
  } else if (cp < 0x800) {
    out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
    out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  } else {
    out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
    out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
    out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
  }
}

inline bool valid_utf8(const std::string& s) {
  size_t i = 0;
  while (i < s.size()) {
    const auto c = static_cast<uint8_t>(s[i]);
    size_t n = c < 0x80 ? 0 : (c >> 5) == 6 ? 1 : (c >> 4) == 14 ? 2 : (c >> 3) == 30 ? 3 : 9;
    if (n == 9 || (n == 1 && c < 0xC2) || (n && i + n >= s.size())) return false;
    for (size_t k = 1; k <= n; ++k)
      if ((static_cast<uint8_t>(s[i + k]) & 0xC0) != 0x80) return false;
    i += n + 1;
  }
  return true;
}

inline uint16_t cp932_lookup(uint16_t code) {
  size_t lo = 0, hi = codepages::kCp932Count;
  while (lo < hi) {
    const size_t mid = (lo + hi) / 2;
    if (codepages::kCp932[mid][0] < code) lo = mid + 1;
    else hi = mid;
  }
  return (lo < codepages::kCp932Count && codepages::kCp932[lo][0] == code) ? codepages::kCp932[lo][1] : 0;
}

// Strict CP932 decode. japanese counts double-byte kana and kanji; fullwidth
// Latin (what "Pok\x82mon" would become) does not count.
inline bool decode_cp932(const std::string& in, std::string& out, int& japanese) {
  out.clear();
  for (size_t i = 0; i < in.size(); ++i) {
    const auto c = static_cast<uint8_t>(in[i]);
    if (c < 0x80) {
      out.push_back(static_cast<char>(c));
    } else if (c >= 0xA1 && c <= 0xDF) {
      put_utf8(out, 0xFF61 + (c - 0xA1));  // halfwidth katakana
    } else if ((c >= 0x81 && c <= 0x9F) || (c >= 0xE0 && c <= 0xFC)) {
      if (i + 1 >= in.size()) return false;
      const uint16_t code = static_cast<uint16_t>((c << 8) | static_cast<uint8_t>(in[++i]));
      const uint16_t cp = cp932_lookup(code);
      if (!cp) return false;
      if ((cp >= 0x3040 && cp <= 0x30FF) || (cp >= 0x4E00 && cp <= 0x9FFF)) ++japanese;
      put_utf8(out, cp);
    } else {
      return false;
    }
  }
  return true;
}

inline std::string decode_cp850(const std::string& in) {
  std::string out;
  for (char ch : in) {
    const auto c = static_cast<uint8_t>(ch);
    if (c < 0x80) out.push_back(ch);
    else put_utf8(out, codepages::kCp850High[c - 0x80]);
  }
  return out;
}

// Splits into components, drops "." and empty ones, refuses "..", absolute
// paths and drive letters, and replaces characters FAT cannot store.
inline bool safe_relative_path(const std::string& name, std::string& out, bool& is_dir) {
  std::string n = name;
  for (char& c : n) if (c == '\\') c = '/';
  is_dir = !n.empty() && n.back() == '/';
  if (!n.empty() && n.front() == '/') return false;
  if (n.size() >= 2 && n[1] == ':') return false;
  out.clear();
  size_t start = 0;
  while (start <= n.size()) {
    size_t end = n.find('/', start);
    if (end == std::string::npos) end = n.size();
    std::string part = n.substr(start, end - start);
    start = end + 1;
    if (part.empty() || part == ".") continue;
    if (part == "..") return false;
    for (char& c : part) {
      const auto u = static_cast<uint8_t>(c);
      if (u < 0x20 || c == ':' || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|') c = '_';
    }
    while (!part.empty() && (part.back() == ' ' || part.back() == '.')) part.pop_back();
    if (part.empty()) part = "_";
    if (!out.empty()) out.push_back('/');
    out += part;
  }
  return !out.empty();
}

struct Entry {
  std::string raw_name;
  bool utf8_flag = false;
  uint16_t flags = 0, method = 0;
  uint32_t crc = 0;
  uint64_t comp = 0, uncomp = 0, local_offset = 0;
};

struct Progress {
  std::atomic<uint64_t> done_bytes{0};   // compressed bytes processed
  std::atomic<uint64_t> total_bytes{0};  // sum of compressed sizes
  std::atomic<uint32_t> done_files{0};
  std::atomic<uint32_t> total_files{0};
};

inline bool read_central_directory(std::ifstream& in, uint64_t file_size, std::vector<Entry>& entries,
                                   std::string& err) {
  if (file_size < 22) { err = "zip too small"; return false; }
  const uint64_t tail_len = std::min<uint64_t>(file_size, 65557 + 20);
  std::vector<uint8_t> tail(tail_len);
  in.seekg(static_cast<std::streamoff>(file_size - tail_len));
  in.read(reinterpret_cast<char*>(tail.data()), static_cast<std::streamsize>(tail_len));
  if (!in) { err = "zip read error"; return false; }
  int64_t eocd = -1;
  for (int64_t i = static_cast<int64_t>(tail_len) - 22; i >= 0; --i)
    if (u32(&tail[i]) == 0x06054b50u) { eocd = i; break; }
  if (eocd < 0) { err = "invalid zip (no end record)"; return false; }
  uint64_t count = u16(&tail[eocd + 10]);
  uint64_t cd_size = u32(&tail[eocd + 12]);
  uint64_t cd_offset = u32(&tail[eocd + 16]);

  // ZIP64: a locator sits right before the classic end record.
  if (eocd >= 20 && u32(&tail[eocd - 20]) == 0x07064b50u) {
    const uint64_t rec_off = u64(&tail[eocd - 20 + 8]);
    uint8_t rec[56];
    in.seekg(static_cast<std::streamoff>(rec_off));
    in.read(reinterpret_cast<char*>(rec), sizeof(rec));
    if (!in || u32(rec) != 0x06064b50u) { err = "bad ZIP64 end record"; return false; }
    count = u64(rec + 32);
    cd_size = u64(rec + 40);
    cd_offset = u64(rec + 48);
  }
  if (cd_offset + cd_size > file_size || cd_size > (256u << 20)) { err = "corrupt zip directory"; return false; }

  std::vector<uint8_t> cd(cd_size);
  in.seekg(static_cast<std::streamoff>(cd_offset));
  in.read(reinterpret_cast<char*>(cd.data()), static_cast<std::streamsize>(cd_size));
  if (!in) { err = "cannot read zip directory"; return false; }

  size_t pos = 0;
  entries.clear();
  entries.reserve(static_cast<size_t>(std::min<uint64_t>(count, 1u << 20)));
  while (pos + 46 <= cd.size() && u32(&cd[pos]) == 0x02014b50u) {
    Entry e;
    e.flags = u16(&cd[pos + 8]);
    e.method = u16(&cd[pos + 10]);
    e.crc = u32(&cd[pos + 16]);
    e.comp = u32(&cd[pos + 20]);
    e.uncomp = u32(&cd[pos + 24]);
    const uint16_t nl = u16(&cd[pos + 28]), xl = u16(&cd[pos + 30]), cl = u16(&cd[pos + 32]);
    e.local_offset = u32(&cd[pos + 42]);
    if (pos + 46 + nl + xl + cl > cd.size()) { err = "truncated zip directory"; return false; }
    e.raw_name.assign(reinterpret_cast<const char*>(&cd[pos + 46]), nl);
    e.utf8_flag = (e.flags & 0x800) != 0;
    // ZIP64 extra field: only the values that are 0xFFFFFFFF above, in order.
    size_t x = pos + 46 + nl, xend = x + xl;
    while (x + 4 <= xend) {
      const uint16_t id = u16(&cd[x]), sz = u16(&cd[x + 2]);
      if (x + 4 + sz > xend) break;
      if (id == 0x0001) {
        size_t f = x + 4, fend = f + sz;
        if (e.uncomp == 0xFFFFFFFFu && f + 8 <= fend) { e.uncomp = u64(&cd[f]); f += 8; }
        if (e.comp == 0xFFFFFFFFu && f + 8 <= fend) { e.comp = u64(&cd[f]); f += 8; }
        if (e.local_offset == 0xFFFFFFFFu && f + 8 <= fend) { e.local_offset = u64(&cd[f]); f += 8; }
      }
      x += 4 + sz;
    }
    entries.push_back(std::move(e));
    pos += 46 + nl + xl + cl;
  }
  if (entries.empty()) { err = "empty zip"; return false; }
  return true;
}

// One code page for the whole archive: CP932 if its names read as Japanese,
// CP850 otherwise.
inline bool archive_is_cp932(const std::vector<Entry>& entries) {
  int japanese_names = 0, failed = 0;
  std::string tmp;
  for (const auto& e : entries) {
    if (e.utf8_flag || valid_utf8(e.raw_name)) continue;
    int jp = 0;
    if (!decode_cp932(e.raw_name, tmp, jp)) ++failed;
    else if (jp > 0) ++japanese_names;
  }
  return japanese_names > failed;
}

inline std::string entry_name_utf8(const Entry& e, bool cp932) {
  if (e.utf8_flag || valid_utf8(e.raw_name)) return e.raw_name;
  if (cp932) {
    std::string out;
    int jp = 0;
    if (decode_cp932(e.raw_name, out, jp)) return out;
  }
  return decode_cp850(e.raw_name);
}

inline bool extract_zip(const std::string& zip_path, const fs::path& dst_dir, std::string& err,
                        Progress* progress = nullptr) {
  std::ifstream in(zip_path, std::ios::binary | std::ios::ate);
  if (!in.is_open()) { err = "cannot open zip"; return false; }
  const uint64_t file_size = static_cast<uint64_t>(in.tellg());
  std::vector<Entry> entries;
  if (!read_central_directory(in, file_size, entries, err)) return false;
  const bool cp932 = archive_is_cp932(entries);
  if (progress) {
    uint64_t total = 0;
    for (const auto& e : entries) total += e.comp;
    progress->total_bytes = total;
    progress->total_files = static_cast<uint32_t>(entries.size());
    progress->done_bytes = 0;
    progress->done_files = 0;
  }

  std::error_code ec;
  fs::create_directories(dst_dir, ec);
  std::vector<uint8_t> in_buf(1 << 16), out_buf(1 << 16);
  int written = 0;
  for (const auto& e : entries) {
    std::string rel;
    bool is_dir = false;
    if (!safe_relative_path(entry_name_utf8(e, cp932), rel, is_dir)) {
      if (progress) { progress->done_bytes += e.comp; ++progress->done_files; }
      continue;
    }
    const fs::path out_path = dst_dir / fs::u8path(rel);
    if (is_dir) {
      fs::create_directories(out_path, ec);
      if (progress) ++progress->done_files;
      continue;
    }
    if (e.flags & 1) { err = "encrypted zip entries are not supported"; return false; }
    if (e.method != 0 && e.method != 8) { err = "unsupported zip method " + std::to_string(e.method) + " (" + rel + ")"; return false; }
    if (out_path.has_parent_path()) fs::create_directories(out_path.parent_path(), ec);

    uint8_t lfh[30];
    in.seekg(static_cast<std::streamoff>(e.local_offset));
    in.read(reinterpret_cast<char*>(lfh), sizeof(lfh));
    if (!in || u32(lfh) != 0x04034b50u) { err = "bad local header (" + rel + ")"; return false; }
    in.seekg(static_cast<std::streamoff>(e.local_offset + 30 + u16(lfh + 26) + u16(lfh + 28)));

    std::ofstream out(out_path, std::ios::binary | std::ios::trunc);
    if (!out.is_open()) { err = "cannot create " + rel + " (SD full?)"; return false; }

    uLong crc = crc32(0L, Z_NULL, 0);
    uint64_t produced = 0, rem = e.comp;
    z_stream zs{};
    if (e.method == 8 && inflateInit2(&zs, -MAX_WBITS) != Z_OK) { err = "zlib init failed"; return false; }
    int zrc = Z_OK;
    bool ok = true;
    while (ok && rem > 0 && zrc != Z_STREAM_END) {
      const size_t chunk = static_cast<size_t>(std::min<uint64_t>(rem, in_buf.size()));
      in.read(reinterpret_cast<char*>(in_buf.data()), static_cast<std::streamsize>(chunk));
      if (!in) { err = "unexpected end of zip (" + rel + ")"; ok = false; break; }
      rem -= chunk;
      if (progress) progress->done_bytes += chunk;
      if (e.method == 0) {
        crc = crc32(crc, in_buf.data(), static_cast<uInt>(chunk));
        out.write(reinterpret_cast<const char*>(in_buf.data()), static_cast<std::streamsize>(chunk));
        produced += chunk;
        if (!out) { err = "SD write failed (" + rel + ")"; ok = false; }
        continue;
      }
      zs.next_in = in_buf.data();
      zs.avail_in = static_cast<uInt>(chunk);
      do {
        zs.next_out = out_buf.data();
        zs.avail_out = static_cast<uInt>(out_buf.size());
        zrc = inflate(&zs, Z_NO_FLUSH);
        if (zrc != Z_OK && zrc != Z_STREAM_END && zrc != Z_BUF_ERROR) {
          err = "inflate failed (" + rel + ")";
          ok = false;
          break;
        }
        const size_t have = out_buf.size() - zs.avail_out;
        if (have) {
          crc = crc32(crc, out_buf.data(), static_cast<uInt>(have));
          out.write(reinterpret_cast<const char*>(out_buf.data()), static_cast<std::streamsize>(have));
          produced += have;
          if (!out) { err = "SD write failed (" + rel + ")"; ok = false; break; }
        }
      } while (zs.avail_out == 0 && zrc != Z_STREAM_END);
    }
    if (e.method == 8) inflateEnd(&zs);
    if (progress) { progress->done_bytes += rem; ++progress->done_files; }
    if (!ok) return false;
    if (produced != e.uncomp || crc != e.crc) { err = "damaged file in zip: " + rel; return false; }
    ++written;
  }
  if (written == 0) { err = "no files in zip"; return false; }
  return true;
}

}  // namespace zipx
