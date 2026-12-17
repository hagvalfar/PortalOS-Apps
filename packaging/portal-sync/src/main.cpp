// PortalOS Sync — Native SDL2 + SDL2_ttf device-to-device & USB sync tool
// Supports Wi-Fi LAN (UDP auto-discovery + HTTP), USB-C HOST<->DC (usb0),
// and USB flash drives on the HOST port. Works on TG5040, TG5050, and PC.

#include <SDL2/SDL.h>
#include <SDL2/SDL_ttf.h>

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

#include "portal_retro.hpp"

namespace fs = std::filesystem;

namespace {

constexpr int kWinW = 1280;
constexpr int kWinH = 720;
constexpr uint16_t kHttpPort = 8765;
constexpr uint16_t kUdpPort = 8766;

bool g_de = false;

const char* tr(const char* en, const char* de) { return g_de ? de : en; }

struct CategoryDef {
  const char* id;
  const char* en;
  const char* de;
  std::vector<const char*> roots;
  bool default_on;
  bool rpgmaker_saves_only = false;
};

const std::vector<CategoryDef>& categories() {
  static const std::vector<CategoryDef> kCats = {
      {"saves", "PSP Saves & States", "PSP-Spielstände & States",
       {"PSP/SAVEDATA", "PSP/PPSSPP_STATE", ".config/ppsspp/PSP/SAVEDATA",
        ".config/ppsspp/PSP/PPSSPP_STATE"},
       true, false},
      {"rpgmaker_saves", "RPG Maker Saves (XP/VX/2K3)", "RPG Maker Spielstände (XP/VX/2K3)",
       {"Roms/RPGMaker", "Roms/RPG2000", "Data/home/.local/share"},
       true, true},
      {"music", "Music", "Musik", {"Music"}, true, false},
      {"pictures", "Pictures", "Bilder", {"Pictures"}, true, false},
      {"themes", "Themes", "Themes", {"Themes"}, true, false},
      {"roms", "PSP Games / ISOs", "PSP-Spiele / ISOs", {"ISO", "PSP/GAME"}, false, false},
  };
  return kCats;
}

bool is_rpgmaker_save_file(const std::string& fname, const std::string& rel_s) {
  std::string low = fname;
  for (char& ch : low) ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
  std::string rel_low = rel_s;
  for (char& ch : rel_low) ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
  // Never sync game engine Data/*.rxdata / *.rvdata assets
  if (rel_low.find("/data/") != std::string::npos) return false;
  auto ends_with = [](const std::string& s, const char* suf) {
    const size_t n = std::strlen(suf);
    return s.size() >= n && s.compare(s.size() - n, n, suf) == 0;
  };
  if (ends_with(low, ".lsd") || ends_with(low, ".rvdata") || ends_with(low, ".rvdata2") ||
      ends_with(low, ".rpgsave") || ends_with(low, ".sav")) {
    return true;
  }
  if (ends_with(low, ".rxdata")) {
    if (low.rfind("save", 0) == 0 || low.rfind("game", 0) == 0 ||
        rel_low.find("data/home/.local/share/") != std::string::npos) {
      return true;
    }
  }
  return false;
}

std::string url_encode(const std::string& s) {
  static const char* kHex = "0123456789ABCDEF";
  std::string out;
  out.reserve(s.size() * 3 / 2);
  for (unsigned char c : s) {
    if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
        c == '-' || c == '_' || c == '.' || c == '/' || c == '~') {
      out.push_back(static_cast<char>(c));
    } else {
      out.push_back('%');
      out.push_back(kHex[c >> 4]);
      out.push_back(kHex[c & 15]);
    }
  }
  return out;
}

std::string url_decode(const std::string& s) {
  auto hex = [](char c) -> int {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    return -1;
  };
  std::string out;
  out.reserve(s.size());
  for (size_t i = 0; i < s.size(); ++i) {
    if (s[i] == '%' && i + 2 < s.size()) {
      int hi = hex(s[i + 1]), lo = hex(s[i + 2]);
      if (hi >= 0 && lo >= 0) {
        out.push_back(static_cast<char>((hi << 4) | lo));
        i += 2;
        continue;
      }
    }
    out.push_back(s[i] == '+' ? ' ' : s[i]);
  }
  return out;
}

bool is_safe_relpath(const std::string& rel) {
  if (rel.empty() || rel[0] == '/') return false;
  if (rel.find("..") != std::string::npos) return false;
  if (rel.find('\\') != std::string::npos) return false;
  return true;
}

std::string run_capture(const std::string& cmd) {
  std::string out;
  FILE* p = popen(cmd.c_str(), "r");
  if (!p) return out;
  char buf[256];
  while (std::fgets(buf, sizeof(buf), p)) out += buf;
  pclose(p);
  while (!out.empty() && (out.back() == '\n' || out.back() == '\r' || out.back() == ' ')) {
    out.pop_back();
  }
  return out;
}

std::string local_wifi_ip() {
  std::string ip = run_capture(
      "ip -4 -o addr show wlan0 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1");
  if (ip.empty()) {
    ip = run_capture(
        "ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1");
  }
  return ip;
}

std::string device_label() {
  std::ifstream f("/mnt/SDCARD/PortalOS/ota_device.txt");
  std::string dev;
  if (f.is_open() && std::getline(f, dev)) {
    while (!dev.empty() && (dev.back() == '\n' || dev.back() == '\r')) dev.pop_back();
    if (dev == "tg5040") return "Smart Pro (TG5040)";
    if (dev == "tg5050") return "Smart Pro S (TG5050)";
  }
  return "PortalOS";
}

struct FileEntry {
  std::string rel;
  uint64_t size = 0;
  int64_t mtime = 0;
};

std::vector<FileEntry> scan_categories(const std::string& sd_root,
                                       const std::vector<std::string>& cat_ids) {
  std::vector<FileEntry> out;
  const auto& all = categories();
  std::error_code ec;
  for (const auto& cid : cat_ids) {
    for (const auto& c : all) {
      if (cid != c.id) continue;
      for (const char* sub : c.roots) {
        fs::path base = fs::path(sd_root) / sub;
        if (!fs::is_directory(base, ec)) continue;
        for (fs::recursive_directory_iterator it(base, fs::directory_options::skip_permission_denied, ec),
             end;
             it != end; it.increment(ec)) {
          if (ec) {
            ec.clear();
            continue;
          }
          if (!it->is_regular_file(ec)) continue;
          const fs::path p = it->path();
          const std::string fname = p.filename().string();
          if (!fname.empty() && fname[0] == '.') continue;
          struct stat st {};
          if (stat(p.c_str(), &st) != 0) continue;
          fs::path rel = fs::relative(p, sd_root, ec);
          if (ec) continue;
          std::string rel_s = rel.generic_string();
          if (!is_safe_relpath(rel_s)) continue;
          if (c.rpgmaker_saves_only && !is_rpgmaker_save_file(fname, rel_s)) continue;
          out.push_back({std::move(rel_s), static_cast<uint64_t>(st.st_size),
                         static_cast<int64_t>(st.st_mtime)});
        }
      }
    }
  }
  return out;
}

bool send_all(int fd, const void* data, size_t len) {
  const auto* ptr = static_cast<const uint8_t*>(data);
  while (len > 0) {
    ssize_t n = send(fd, ptr, len, MSG_NOSIGNAL);
    if (n <= 0) return false;
    ptr += n;
    len -= static_cast<size_t>(n);
  }
  return true;
}

// ---- Embedded Sync Host Server (HTTP :8765 + UDP Beacon :8766) -------------

class SyncServer {
 public:
  SyncServer(std::string sd_root, std::string usb_helper)
      : sd_root_(std::move(sd_root)), usb_helper_(std::move(usb_helper)) {}
  ~SyncServer() { stop(); }

  bool start() {
    if (running_.load()) return true;
    listen_fd_ = socket(AF_INET, SOCK_STREAM, 0);
    if (listen_fd_ < 0) return false;
    int one = 1;
    setsockopt(listen_fd_, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = INADDR_ANY;
    addr.sin_port = htons(kHttpPort);
    if (bind(listen_fd_, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0 ||
        listen(listen_fd_, 8) != 0) {
      close(listen_fd_);
      listen_fd_ = -1;
      return false;
    }

    if (!usb_helper_.empty()) {
      const std::string res = run_capture("sh '" + usb_helper_ + "' gadget-start 2>/dev/null");
      usb_gadget_ok_ = (res.rfind("OK:", 0) == 0);
    }

    running_.store(true);
    files_served_.store(0);
    bytes_served_.store(0);
    http_thread_ = std::thread([this] { http_loop(); });
    udp_thread_ = std::thread([this] { udp_beacon_loop(); });
    return true;
  }

  void stop() {
    if (!running_.exchange(false)) return;
    if (listen_fd_ >= 0) {
      shutdown(listen_fd_, SHUT_RDWR);
      close(listen_fd_);
      listen_fd_ = -1;
    }
    if (http_thread_.joinable()) http_thread_.join();
    if (udp_thread_.joinable()) udp_thread_.join();
    if (usb_gadget_ok_ && !usb_helper_.empty()) {
      std::system(("sh '" + usb_helper_ + "' gadget-stop >/dev/null 2>&1").c_str());
      usb_gadget_ok_ = false;
    }
  }

  bool running() const { return running_.load(); }
  bool usb_gadget_ok() const { return usb_gadget_ok_; }
  int files_served() const { return files_served_.load(); }
  uint64_t bytes_served() const { return bytes_served_.load(); }

 private:
  void handle_client(int cfd) {
    timeval tv{15, 0};
    setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(cfd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    std::string req;
    char buf[1024];
    while (req.find("\r\n\r\n") == std::string::npos && req.size() < 4096) {
      ssize_t n = recv(cfd, buf, sizeof(buf), 0);
      if (n <= 0) break;
      req.append(buf, static_cast<size_t>(n));
    }
    const auto sp1 = req.find(' ');
    const auto sp2 = (sp1 == std::string::npos) ? std::string::npos : req.find(' ', sp1 + 1);
    if (sp1 == std::string::npos || sp2 == std::string::npos) {
      close(cfd);
      return;
    }
    const std::string target = req.substr(sp1 + 1, sp2 - sp1 - 1);

    if (target.rfind("/ping", 0) == 0) {
      const std::string body = "PORTAL_SYNC|" + device_label() + "\n";
      const std::string hdr = "HTTP/1.1 200 OK\r\nContent-Length: " + std::to_string(body.size()) +
                              "\r\nConnection: close\r\n\r\n";
      send_all(cfd, hdr.data(), hdr.size());
      send_all(cfd, body.data(), body.size());
    } else if (target.rfind("/manifest", 0) == 0) {
      std::vector<std::string> cats;
      const auto q = target.find("cats=");
      if (q != std::string::npos) {
        std::string list = target.substr(q + 5);
        const auto amp = list.find('&');
        if (amp != std::string::npos) list.resize(amp);
        std::istringstream ss(list);
        std::string tok;
        while (std::getline(ss, tok, ',')) {
          if (!tok.empty()) cats.push_back(tok);
        }
      }
      auto entries = scan_categories(sd_root_, cats);
      std::ostringstream body;
      for (const auto& e : entries) {
        body << e.size << '\t' << e.mtime << '\t' << e.rel << '\n';
      }
      const std::string b = body.str();
      const std::string hdr = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: " +
                              std::to_string(b.size()) + "\r\nConnection: close\r\n\r\n";
      send_all(cfd, hdr.data(), hdr.size());
      send_all(cfd, b.data(), b.size());
    } else if (target.rfind("/file?p=", 0) == 0) {
      const std::string rel = url_decode(target.substr(8));
      const fs::path full = fs::path(sd_root_) / rel;
      struct stat st {};
      if (!is_safe_relpath(rel) || stat(full.c_str(), &st) != 0 || !S_ISREG(st.st_mode)) {
        const char* r404 = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
        send_all(cfd, r404, std::strlen(r404));
      } else {
        FILE* f = std::fopen(full.c_str(), "rb");
        if (f) {
          const std::string hdr = "HTTP/1.1 200 OK\r\nContent-Length: " +
                                  std::to_string(static_cast<uint64_t>(st.st_size)) +
                                  "\r\nConnection: close\r\n\r\n";
          if (send_all(cfd, hdr.data(), hdr.size())) {
            std::vector<uint8_t> chunk(65536);
            while (running_.load()) {
              size_t got = std::fread(chunk.data(), 1, chunk.size(), f);
              if (got == 0) break;
              if (!send_all(cfd, chunk.data(), got)) break;
              bytes_served_.fetch_add(got);
            }
            files_served_.fetch_add(1);
          }
          std::fclose(f);
        }
      }
    } else {
      const char* r404 = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
      send_all(cfd, r404, std::strlen(r404));
    }
    close(cfd);
  }

  void http_loop() {
    while (running_.load()) {
      sockaddr_in cli{};
      socklen_t clen = sizeof(cli);
      int cfd = accept(listen_fd_, reinterpret_cast<sockaddr*>(&cli), &clen);
      if (cfd < 0) continue;
      handle_client(cfd);
    }
  }

  void udp_beacon_loop() {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return;
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &one, sizeof(one));
    sockaddr_in dst{};
    dst.sin_family = AF_INET;
    dst.sin_port = htons(kUdpPort);
    dst.sin_addr.s_addr = htonl(INADDR_BROADCAST);
    const std::string name = device_label();
    while (running_.load()) {
      const std::string ip = local_wifi_ip();
      if (!ip.empty()) {
        const std::string msg = "PORTAL_SYNC|" + name + "|" + ip + "|" + std::to_string(kHttpPort);
        sendto(fd, msg.data(), msg.size(), 0, reinterpret_cast<sockaddr*>(&dst), sizeof(dst));
      }
      for (int i = 0; i < 10 && running_.load(); ++i) SDL_Delay(100);
    }
    close(fd);
  }

  std::string sd_root_;
  std::string usb_helper_;
  int listen_fd_ = -1;
  bool usb_gadget_ok_ = false;
  std::atomic<bool> running_{false};
  std::atomic<int> files_served_{0};
  std::atomic<uint64_t> bytes_served_{0};
  std::thread http_thread_;
  std::thread udp_thread_;
};

// ---- HTTP Client & Peer Discovery -----------------------------------------

struct Peer {
  std::string name;
  std::string ip;
  uint16_t port = kHttpPort;
  bool is_usb = false;
};

int tcp_connect(const std::string& ip, uint16_t port, int timeout_sec = 3) {
  int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) return -1;
  timeval tv{timeout_sec, 0};
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
  setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
  sockaddr_in addr{};
  addr.sin_family = AF_INET;
  addr.sin_port = htons(port);
  if (inet_pton(AF_INET, ip.c_str(), &addr.sin_addr) != 1 ||
      connect(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
    close(fd);
    return -1;
  }
  return fd;
}

bool http_get_string(const std::string& ip, uint16_t port, const std::string& path,
                     std::string& out_body, int timeout_sec = 5) {
  int fd = tcp_connect(ip, port, timeout_sec);
  if (fd < 0) return false;
  const std::string req =
      "GET " + path + " HTTP/1.1\r\nHost: " + ip + "\r\nConnection: close\r\n\r\n";
  if (!send_all(fd, req.data(), req.size())) {
    close(fd);
    return false;
  }
  std::string raw;
  char buf[4096];
  ssize_t n;
  while ((n = recv(fd, buf, sizeof(buf), 0)) > 0) {
    raw.append(buf, static_cast<size_t>(n));
  }
  close(fd);
  const auto hdr_end = raw.find("\r\n\r\n");
  if (hdr_end == std::string::npos || raw.find("200 OK") == std::string::npos) return false;
  out_body = raw.substr(hdr_end + 4);
  return true;
}

bool http_download_file(const std::string& ip, uint16_t port, const std::string& rel,
                        const fs::path& dst, std::atomic<bool>& cancel,
                        std::atomic<uint64_t>& bytes_done) {
  int fd = tcp_connect(ip, port, 15);
  if (fd < 0) return false;
  const std::string req = "GET /file?p=" + url_encode(rel) +
                          " HTTP/1.1\r\nHost: " + ip + "\r\nConnection: close\r\n\r\n";
  if (!send_all(fd, req.data(), req.size())) {
    close(fd);
    return false;
  }

  std::string hdr;
  char buf[65536];
  ssize_t n = 0;
  size_t body_start = std::string::npos;
  while ((n = recv(fd, buf, sizeof(buf), 0)) > 0) {
    hdr.append(buf, static_cast<size_t>(n));
    body_start = hdr.find("\r\n\r\n");
    if (body_start != std::string::npos) break;
    if (hdr.size() > 8192) break;
  }
  if (body_start == std::string::npos || hdr.find("200 OK") == std::string::npos) {
    close(fd);
    return false;
  }

  std::error_code ec;
  fs::create_directories(dst.parent_path(), ec);
  fs::path tmp = dst;
  tmp += ".part";
  FILE* f = std::fopen(tmp.c_str(), "wb");
  if (!f) {
    close(fd);
    return false;
  }

  const size_t first_len = hdr.size() - (body_start + 4);
  if (first_len > 0) {
    std::fwrite(hdr.data() + body_start + 4, 1, first_len, f);
    bytes_done.fetch_add(first_len);
  }

  bool ok = true;
  while (!cancel.load() && (n = recv(fd, buf, sizeof(buf), 0)) > 0) {
    if (std::fwrite(buf, 1, static_cast<size_t>(n), f) != static_cast<size_t>(n)) {
      ok = false;
      break;
    }
    bytes_done.fetch_add(static_cast<uint64_t>(n));
  }
  std::fclose(f);
  close(fd);

  if (!ok || cancel.load()) {
    fs::remove(tmp, ec);
    return false;
  }
  fs::rename(tmp, dst, ec);
  if (ec) {
    fs::remove(tmp, ec);
    return false;
  }
  return true;
}

std::vector<Peer> discover_peers(const std::string& usb_helper) {
  std::vector<Peer> peers;
  // 1. Check USB-C Direct (HOST port -> usb0 10.77.0.1 -> peer 10.77.0.2)
  if (!usb_helper.empty()) {
    run_capture("sh '" + usb_helper + "' host-net 2>/dev/null");
  }
  std::string ping_out;
  if (http_get_string("10.77.0.2", kHttpPort, "/ping", ping_out, 1)) {
    std::string label = "USB-C Direct";
    if (ping_out.rfind("PORTAL_SYNC|", 0) == 0) {
      label = "USB-C: " + ping_out.substr(12);
      while (!label.empty() && (label.back() == '\n' || label.back() == '\r')) label.pop_back();
    }
    peers.push_back({label, "10.77.0.2", kHttpPort, true});
  }

  // 2. Listen for Wi-Fi UDP discovery beacons for 1.8 seconds
  int fd = socket(AF_INET, SOCK_DGRAM, 0);
  if (fd >= 0) {
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    timeval tv{0, 250000};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(kUdpPort);
    addr.sin_addr.s_addr = INADDR_ANY;
    if (bind(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0) {
      const std::string my_ip = local_wifi_ip();
      const auto end_t = std::chrono::steady_clock::now() + std::chrono::milliseconds(1800);
      char buf[512];
      while (std::chrono::steady_clock::now() < end_t) {
        ssize_t n = recv(fd, buf, sizeof(buf) - 1, 0);
        if (n <= 0) continue;
        buf[n] = '\0';
        std::string s(buf);
        if (s.rfind("PORTAL_SYNC|", 0) != 0) continue;
        std::vector<std::string> parts;
        std::istringstream ss(s);
        std::string tok;
        while (std::getline(ss, tok, '|')) parts.push_back(tok);
        if (parts.size() < 4) continue;
        if (!my_ip.empty() && parts[2] == my_ip) continue;
        auto it = std::find_if(peers.begin(), peers.end(),
                               [&](const Peer& p) { return p.ip == parts[2]; });
        if (it == peers.end()) {
          uint16_t port = kHttpPort;
          try {
            port = static_cast<uint16_t>(std::stoi(parts[3]));
          } catch (...) {
          }
          peers.push_back({parts[1], parts[2], port, false});
        }
      }
    }
    close(fd);
  }
  return peers;
}

// ---- Simple SDL2 Drawing Helpers ------------------------------------------

void draw_rect(SDL_Renderer* r, int x, int y, int w, int h, SDL_Color c) {
  portal_retro::fill(r, x, y, w, h, c);
}

// Sync's own colours (kept when PortalOS does not use PortalRetro).
portal_retro::Look classic_look() {
  portal_retro::Look l;
  l.bg = {8, 16, 36, 255};
  l.header = {14, 30, 68, 255};
  l.title = {255, 255, 255, 255};
  l.text = {255, 255, 255, 255};
  l.sub = {175, 210, 245, 235};
  l.dim = {165, 195, 225, 220};
  l.panel = {16, 32, 64, 210};
  l.panel_border = {120, 190, 255, 70};
  l.select = {38, 118, 235, 220};
  l.good = {140, 240, 175, 255};
  l.info = {140, 225, 255, 255};
  l.warn = {255, 200, 110, 255};
  l.bad = {255, 140, 140, 255};
  l.track = {255, 255, 255, 30};
  l.fill = {68, 185, 255, 240};
  l.footer = {10, 20, 44, 240};
  l.footer_text = {180, 210, 240, 230};
  return l;
}

void draw_text(SDL_Renderer* r, TTF_Font* font, const std::string& text, int x, int y,
               SDL_Color c, bool center = false, bool right = false) {
  if (!font || text.empty()) return;
  SDL_Surface* s = TTF_RenderUTF8_Blended(font, text.c_str(), c);
  if (!s) return;
  SDL_Texture* t = SDL_CreateTextureFromSurface(r, s);
  if (t) {
    SDL_Rect dst{x, y, s->w, s->h};
    if (center) dst.x -= s->w / 2;
    else if (right) dst.x -= s->w;
    SDL_RenderCopy(r, t, nullptr, &dst);
    SDL_DestroyTexture(t);
  }
  SDL_FreeSurface(s);
}

std::string fmt_bytes(uint64_t b) {
  char buf[64];
  if (b >= 1024ULL * 1024ULL * 1024ULL) {
    std::snprintf(buf, sizeof(buf), "%.2f GB", static_cast<double>(b) / (1024.0 * 1024.0 * 1024.0));
  } else if (b >= 1024ULL * 1024ULL) {
    std::snprintf(buf, sizeof(buf), "%.1f MB", static_cast<double>(b) / (1024.0 * 1024.0));
  } else if (b >= 1024ULL) {
    std::snprintf(buf, sizeof(buf), "%.0f KB", static_cast<double>(b) / 1024.0);
  } else {
    std::snprintf(buf, sizeof(buf), "%llu B", static_cast<unsigned long long>(b));
  }
  return buf;
}

enum class Screen { Home, Host, PickPeer, PickCats, Syncing, Done };

struct SyncProgress {
  std::mutex mtx;
  std::string status;
  std::string current_file;
  int total_files = 0;
  int done_files = 0;
  int skipped_files = 0;
  uint64_t total_bytes = 0;
  std::atomic<uint64_t> done_bytes{0};
  std::atomic<bool> cancel{false};
  std::atomic<bool> finished{false};
  bool ok = true;
};

}  // namespace

int main() {
  const char* sd_env = std::getenv("PORTAL_SDCARD");
  const std::string sd_root = (sd_env && *sd_env) ? sd_env : "/mnt/SDCARD";
  const char* lang_env = std::getenv("PORTAL_LANG");
  g_de = (lang_env && std::strncmp(lang_env, "de", 2) == 0);
  const char* helper_env = std::getenv("PORTAL_SYNC_USB_HELPER");
  const std::string usb_helper = (helper_env && *helper_env) ? helper_env : "";

  if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMECONTROLLER | SDL_INIT_JOYSTICK) != 0) return 1;
  if (TTF_Init() != 0) return 1;

  SDL_Window* win = SDL_CreateWindow("PortalOS Sync", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
                                     kWinW, kWinH, SDL_WINDOW_SHOWN);
  if (!win) return 1;
  SDL_Renderer* ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
  if (!ren) ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_SOFTWARE);
  SDL_SetRenderDrawBlendMode(ren, SDL_BLENDMODE_BLEND);

  const portal_retro::Look L = portal_retro::load(sd_root, classic_look());
  std::string fpath;
  for (const auto& p : portal_retro::font_paths(L, sd_root)) {
    if (access(p.c_str(), R_OK) == 0) {
      fpath = p;
      break;
    }
  }
  TTF_Font* f_title = fpath.empty() ? nullptr : TTF_OpenFont(fpath.c_str(), 32);
  TTF_Font* f_body = fpath.empty() ? nullptr : TTF_OpenFont(fpath.c_str(), 22);
  TTF_Font* f_small = fpath.empty() ? nullptr : TTF_OpenFont(fpath.c_str(), 17);

  SDL_GameController* pad = nullptr;
  for (int i = 0; i < SDL_NumJoysticks(); ++i) {
    if (SDL_IsGameController(i)) {
      pad = SDL_GameControllerOpen(i);
      if (pad) break;
    }
  }

  SyncServer server(sd_root, usb_helper);
  Screen screen = Screen::Home;
  int cursor = 0;
  std::vector<Peer> peers;
  Peer selected_peer{};
  bool sync_from_usb_drive = false;
  std::string usb_drive_root;
  std::vector<bool> cat_sel;
  for (const auto& c : categories()) cat_sel.push_back(c.default_on);

  SyncProgress prog;
  std::thread worker;
  std::string info_banner;
  auto sync_start_tp = std::chrono::steady_clock::now();

  auto stop_worker = [&]() {
    prog.cancel.store(true);
    if (worker.joinable()) worker.join();
    if (!usb_drive_root.empty() && !usb_helper.empty()) {
      std::system(("sh '" + usb_helper + "' usb-unmount >/dev/null 2>&1").c_str());
      usb_drive_root.clear();
    }
  };

  auto start_sync = [&]() {
    stop_worker();
    prog.cancel.store(false);
    prog.finished.store(false);
    prog.done_bytes.store(0);
    prog.total_files = prog.done_files = prog.skipped_files = 0;
    prog.total_bytes = 0;
    prog.ok = true;
    sync_start_tp = std::chrono::steady_clock::now();

    std::vector<std::string> chosen;
    const auto& cats = categories();
    for (size_t i = 0; i < cats.size(); ++i) {
      if (cat_sel[i]) chosen.push_back(cats[i].id);
    }

    screen = Screen::Syncing;
    worker = std::thread([&, chosen]() {
      if (sync_from_usb_drive) {
        {
          std::lock_guard<std::mutex> lk(prog.mtx);
          prog.status = tr("Scanning USB drive...", "Durchsuche USB-Stick...");
        }
        auto remote = scan_categories(usb_drive_root, chosen);
        std::vector<FileEntry> todo;
        for (const auto& e : remote) {
          fs::path dst = fs::path(sd_root) / e.rel;
          struct stat st {};
          if (stat(dst.c_str(), &st) == 0 && static_cast<uint64_t>(st.st_size) == e.size &&
              static_cast<int64_t>(st.st_mtime) >= e.mtime) {
            prog.skipped_files++;
          } else {
            prog.total_bytes += e.size;
            todo.push_back(e);
          }
        }
        prog.total_files = static_cast<int>(todo.size());
        for (const auto& e : todo) {
          if (prog.cancel.load()) break;
          {
            std::lock_guard<std::mutex> lk(prog.mtx);
            prog.status = tr("Copying from USB drive...", "Kopiere von USB-Stick...");
            prog.current_file = e.rel;
          }
          fs::path src = fs::path(usb_drive_root) / e.rel;
          fs::path dst = fs::path(sd_root) / e.rel;
          std::error_code ec;
          fs::create_directories(dst.parent_path(), ec);
          fs::path tmp = dst;
          tmp += ".part";
          FILE* in = std::fopen(src.c_str(), "rb");
          FILE* out = in ? std::fopen(tmp.c_str(), "wb") : nullptr;
          if (in && out) {
            std::vector<uint8_t> buf(65536);
            size_t got;
            while (!prog.cancel.load() && (got = std::fread(buf.data(), 1, buf.size(), in)) > 0) {
              std::fwrite(buf.data(), 1, got, out);
              prog.done_bytes.fetch_add(got);
            }
            std::fclose(in);
            std::fclose(out);
            if (!prog.cancel.load()) {
              fs::rename(tmp, dst, ec);
              prog.done_files++;
            } else {
              fs::remove(tmp, ec);
            }
          } else {
            if (in) std::fclose(in);
            if (out) std::fclose(out);
          }
        }
      } else {
        {
          std::lock_guard<std::mutex> lk(prog.mtx);
          prog.status = tr("Fetching file list from peer...", "Lade Dateiliste vom anderen Gerät...");
        }
        std::string cat_q;
        for (size_t i = 0; i < chosen.size(); ++i) {
          if (i) cat_q += ",";
          cat_q += chosen[i];
        }
        std::string manifest;
        if (!http_get_string(selected_peer.ip, selected_peer.port, "/manifest?cats=" + cat_q, manifest, 20)) {
          std::lock_guard<std::mutex> lk(prog.mtx);
          prog.status = tr("Connection to peer failed.", "Verbindung zum Gerät fehlgeschlagen.");
          prog.ok = false;
          prog.finished.store(true);
          return;
        }
        std::vector<FileEntry> todo;
        std::istringstream ss(manifest);
        std::string line;
        while (std::getline(ss, line)) {
          const auto t1 = line.find('\t');
          const auto t2 = (t1 == std::string::npos) ? std::string::npos : line.find('\t', t1 + 1);
          if (t2 == std::string::npos) continue;
          FileEntry e;
          try {
            e.size = std::stoull(line.substr(0, t1));
            e.mtime = std::stoll(line.substr(t1 + 1, t2 - t1 - 1));
          } catch (...) {
            continue;
          }
          e.rel = line.substr(t2 + 1);
          if (!is_safe_relpath(e.rel)) continue;
          fs::path dst = fs::path(sd_root) / e.rel;
          struct stat st {};
          if (stat(dst.c_str(), &st) == 0 && static_cast<uint64_t>(st.st_size) == e.size &&
              static_cast<int64_t>(st.st_mtime) >= e.mtime) {
            prog.skipped_files++;
          } else {
            prog.total_bytes += e.size;
            todo.push_back(std::move(e));
          }
        }
        prog.total_files = static_cast<int>(todo.size());
        for (const auto& e : todo) {
          if (prog.cancel.load()) break;
          {
            std::lock_guard<std::mutex> lk(prog.mtx);
            prog.status = tr("Syncing files...", "Synchronisiere Dateien...");
            prog.current_file = e.rel;
          }
          if (http_download_file(selected_peer.ip, selected_peer.port, e.rel,
                                 fs::path(sd_root) / e.rel, prog.cancel, prog.done_bytes)) {
            prog.done_files++;
          }
        }
      }
      sync();
      {
        std::lock_guard<std::mutex> lk(prog.mtx);
        prog.status = prog.cancel.load()
                          ? tr("Sync cancelled.", "Synchronisation abgebrochen.")
                          : tr("Sync complete!", "Synchronisation abgeschlossen!");
      }
      prog.finished.store(true);
    });
  };

  bool quit = false;
  while (!quit) {
    bool up = false, down = false, ok = false, back = false, rescan = false;
    SDL_Event ev;
    while (SDL_PollEvent(&ev)) {
      if (ev.type == SDL_QUIT) quit = true;
      if (ev.type == SDL_KEYDOWN) {
        switch (ev.key.keysym.sym) {
          case SDLK_UP: case SDLK_w: up = true; break;
          case SDLK_DOWN: case SDLK_s: down = true; break;
          case SDLK_RETURN: case SDLK_SPACE: ok = true; break;
          case SDLK_ESCAPE: case SDLK_BACKSPACE: back = true; break;
          case SDLK_r: rescan = true; break;
          default: break;
        }
      }
      if (ev.type == SDL_CONTROLLERBUTTONDOWN) {
        switch (ev.cbutton.button) {
          case SDL_CONTROLLER_BUTTON_DPAD_UP: up = true; break;
          case SDL_CONTROLLER_BUTTON_DPAD_DOWN: down = true; break;
          // Trimui East(B)=A(Confirm), South(A)=B(Cancel)
          case SDL_CONTROLLER_BUTTON_B: ok = true; break;
          case SDL_CONTROLLER_BUTTON_A: back = true; break;
          case SDL_CONTROLLER_BUTTON_Y: rescan = true; break;
          case SDL_CONTROLLER_BUTTON_START:
          case SDL_CONTROLLER_BUTTON_BACK: back = true; break;
          default: break;
        }
      }
    }

    // State transitions
    if (screen == Screen::Home) {
      if (up) cursor = (cursor + 3) % 4;
      if (down) cursor = (cursor + 1) % 4;
      if (back) quit = true;
      if (ok) {
        info_banner.clear();
        if (cursor == 0) {
          if (server.start()) {
            screen = Screen::Host;
          } else {
            info_banner = tr("Could not start sync server (port 8765 busy).",
                             "Sync-Server konnte nicht gestartet werden (Port 8765 belegt).");
          }
        } else if (cursor == 1) {
          sync_from_usb_drive = false;
          peers = discover_peers(usb_helper);
          cursor = 0;
          screen = Screen::PickPeer;
        } else if (cursor == 2) {
          const std::string mnt = usb_helper.empty()
                                      ? ""
                                      : run_capture("sh '" + usb_helper + "' usb-mount 2>/dev/null");
          if (!mnt.empty()) {
            usb_drive_root = mnt;
            sync_from_usb_drive = true;
            cursor = 0;
            screen = Screen::PickCats;
          } else {
            info_banner = tr("No USB drive found on top HOST port.",
                             "Kein USB-Stick am oberen HOST-Port gefunden.");
          }
        } else {
          quit = true;
        }
      }
    } else if (screen == Screen::Host) {
      if (back) {
        server.stop();
        cursor = 0;
        screen = Screen::Home;
      }
    } else if (screen == Screen::PickPeer) {
      if (rescan) {
        peers = discover_peers(usb_helper);
        cursor = 0;
      }
      if (!peers.empty()) {
        if (up) cursor = (cursor + static_cast<int>(peers.size()) - 1) % static_cast<int>(peers.size());
        if (down) cursor = (cursor + 1) % static_cast<int>(peers.size());
        if (ok) {
          selected_peer = peers[cursor];
          cursor = 0;
          screen = Screen::PickCats;
        }
      }
      if (back) {
        cursor = 1;
        screen = Screen::Home;
      }
    } else if (screen == Screen::PickCats) {
      const int total = static_cast<int>(categories().size()) + 1;
      if (up) cursor = (cursor + total - 1) % total;
      if (down) cursor = (cursor + 1) % total;
      if (ok) {
        if (cursor < static_cast<int>(categories().size())) {
          cat_sel[cursor] = !cat_sel[cursor];
        } else {
          start_sync();
        }
      }
      if (back) {
        if (sync_from_usb_drive && !usb_helper.empty()) {
          std::system(("sh '" + usb_helper + "' usb-unmount >/dev/null 2>&1").c_str());
          usb_drive_root.clear();
        }
        cursor = 0;
        screen = Screen::Home;
      }
    } else if (screen == Screen::Syncing) {
      if (prog.finished.load()) {
        if (worker.joinable()) worker.join();
        if (!usb_drive_root.empty() && !usb_helper.empty()) {
          std::system(("sh '" + usb_helper + "' usb-unmount >/dev/null 2>&1").c_str());
          usb_drive_root.clear();
        }
        screen = Screen::Done;
      } else if (back) {
        prog.cancel.store(true);
      }
    } else if (screen == Screen::Done) {
      if (ok || back) {
        cursor = 0;
        screen = Screen::Home;
      }
    }

    // ---- Render PortalOS-style UI -----------------------------------------
    portal_retro::background(ren, L, kWinW, kWinH);
    portal_retro::header(ren, L, kWinW, 86);
    if (!L.retro) draw_rect(ren, 0, 86, kWinW, 2, {88, 180, 255, 110});
    draw_text(ren, f_title, "PortalOS Sync", 48, 24, L.title);
    const std::string ip_hdr = local_wifi_ip();
    draw_text(ren, f_small,
              device_label() + (ip_hdr.empty() ? "" : ("  •  " + ip_hdr)),
              kWinW - 48, 34, L.sub, false, true);

    portal_retro::panel(ren, L, 90, 120, kWinW - 180, 500);

    if (screen == Screen::Home) {
      const char* items[4] = {
          tr("1. Share This Handheld (Host / Server)", "1. Dieses Gerät freigeben (Host / Server)"),
          tr("2. Sync From Another Handheld (Wi-Fi / USB-C)", "2. Von anderem Gerät synchronisieren (WLAN / USB-C)"),
          tr("3. Sync From USB Drive (Top HOST Port)", "3. Von USB-Stick synchronisieren (oberer HOST-Port)"),
          tr("4. Exit to PortalOS", "4. Zurück zu PortalOS"),
      };
      draw_text(ren, f_body,
                tr("Connect two handhelds via Wi-Fi or USB-C (top HOST <-> bottom DC):",
                   "Verbinde zwei Geräte per WLAN oder USB-C (oberer HOST <-> unterer DC):"),
                130, 148, L.sub);
      for (int i = 0; i < 4; ++i) {
        const int ry = 212 + i * 74;
        if (i == cursor) portal_retro::select(ren, L, 124, ry - 10, kWinW - 248, 56, L.select);
        draw_text(ren, f_body, items[i], 148, ry + 4, i == cursor || !L.retro ? L.text : L.sub);
      }
      if (!info_banner.empty()) {
        draw_text(ren, f_small, info_banner, kWinW / 2, 545, L.warn, true);
      }
    } else if (screen == Screen::Host) {
      draw_text(ren, f_title, tr("Sharing Active — Waiting for Peer", "Freigabe aktiv — Warte auf Gerät"),
                kWinW / 2, 165, L.info, true);
      draw_text(ren, f_body,
                std::string(tr("Wi-Fi Address:  ", "WLAN-Adresse:  ")) +
                    (ip_hdr.empty() ? tr("Not connected", "Nicht verbunden") : (ip_hdr + ":8765")),
                kWinW / 2, 255, L.text, true);
      draw_text(ren, f_body,
                std::string(tr("USB-C (DC Port):  ", "USB-C (DC-Port):  ")) +
                    (server.usb_gadget_ok()
                         ? tr("Active (10.77.0.2) — plug into other device's HOST port",
                              "Aktiv (10.77.0.2) — in den HOST-Port des anderen Geräts stecken")
                         : tr("Unavailable (use Wi-Fi or disable MTP first)",
                              "Nicht aktiv (WLAN nutzen oder erst MTP beenden)")),
                kWinW / 2, 315, L.sub, true);
      draw_text(ren, f_body,
                std::string(tr("Transferred:  ", "Übertragen:  ")) +
                    std::to_string(server.files_served()) + tr(" files  •  ", " Dateien  •  ") +
                    fmt_bytes(server.bytes_served()),
                kWinW / 2, 400, L.good, true);
      draw_text(ren, f_small,
                tr("On the other handheld, open PortalOS Sync -> Receive.",
                   "Auf dem anderen Gerät: PortalOS Sync -> Von anderem Gerät synchronisieren."),
                kWinW / 2, 520, L.dim, true);
    } else if (screen == Screen::PickPeer) {
      draw_text(ren, f_body,
                tr("Select a PortalOS Handheld (X / R = Rescan):",
                   "Wähle ein PortalOS-Gerät (X / R = Neu suchen):"),
                130, 148, L.sub);
      if (peers.empty()) {
        draw_text(ren, f_body,
                  tr("No devices found yet. Start 'Share This Handheld' on the other device.",
                     "Noch kein Gerät gefunden. Starte 'Dieses Gerät freigeben' auf dem anderen Gerät."),
                  kWinW / 2, 330, L.warn, true);
      } else {
        for (size_t i = 0; i < peers.size() && i < 6; ++i) {
          const int ry = 212 + static_cast<int>(i) * 64;
          if (static_cast<int>(i) == cursor) portal_retro::select(ren, L, 124, ry - 8, kWinW - 248, 52, L.select);
          draw_text(ren, f_body, peers[i].name + "   (" + peers[i].ip + ")", 148, ry + 4, L.text);
        }
      }
    } else if (screen == Screen::PickCats) {
      draw_text(ren, f_body,
                tr("Choose what to sync (only missing or newer files are copied):",
                   "Wähle was synchronisiert wird (nur fehlende oder neuere Dateien):"),
                130, 148, L.sub);
      const auto& cats = categories();
      for (size_t i = 0; i < cats.size(); ++i) {
        const int ry = 205 + static_cast<int>(i) * 56;
        if (static_cast<int>(i) == cursor) portal_retro::select(ren, L, 124, ry - 6, kWinW - 248, 46, L.select);
        const std::string box = cat_sel[i] ? "[X]  " : "[  ]  ";
        draw_text(ren, f_body, box + tr(cats[i].en, cats[i].de), 148, ry + 4, L.text);
      }
      const int start_y = 205 + static_cast<int>(cats.size()) * 56 + 16;
      const bool sel_go = (cursor == static_cast<int>(cats.size()));
      draw_rect(ren, 124, start_y - 6, kWinW - 248, 50,
                L.retro ? (sel_go ? L.accent[2] : portal_retro::mix(L.panel, L.accent[2], 0.35f))
                        : (sel_go ? SDL_Color{45, 175, 95, 240} : SDL_Color{30, 90, 60, 180}));
      draw_text(ren, f_body, tr("Start Sync Now", "Synchronisation jetzt starten"),
                kWinW / 2, start_y + 6, L.retro && sel_go ? L.on_accent : L.text, true);
    } else if (screen == Screen::Syncing || screen == Screen::Done) {
      std::string st_txt, cur_file;
      {
        std::lock_guard<std::mutex> lk(prog.mtx);
        st_txt = prog.status;
        cur_file = prog.current_file;
      }
      draw_text(ren, f_title, st_txt, kWinW / 2, 180,
                prog.ok ? L.good : L.bad, true);
      const uint64_t done_b = prog.done_bytes.load();
      const float frac = prog.total_bytes > 0
                             ? std::clamp(static_cast<float>(done_b) / static_cast<float>(prog.total_bytes), 0.0f, 1.0f)
                             : (prog.finished.load() ? 1.0f : 0.0f);
      draw_rect(ren, 160, 280, kWinW - 320, 32, L.track);
      draw_rect(ren, 160, 280, static_cast<int>((kWinW - 320) * frac), 32, L.fill);

      const double elapsed = std::max(0.1, std::chrono::duration<double>(
                                               std::chrono::steady_clock::now() - sync_start_tp)
                                               .count());
      const double mbps = (static_cast<double>(done_b) / (1024.0 * 1024.0)) / elapsed;
      char stats[160];
      std::snprintf(stats, sizeof(stats), "%d / %d %s  •  %s / %s  •  %.1f MB/s  (%d %s)",
                    prog.done_files, prog.total_files, tr("files", "Dateien"),
                    fmt_bytes(done_b).c_str(), fmt_bytes(prog.total_bytes).c_str(),
                    mbps, prog.skipped_files, tr("up to date", "aktuell"));
      draw_text(ren, f_body, stats, kWinW / 2, 345, L.text, true);
      if (!cur_file.empty()) {
        if (cur_file.size() > 74) cur_file = "..." + cur_file.substr(cur_file.size() - 71);
        draw_text(ren, f_small, cur_file, kWinW / 2, 405, L.dim, true);
      }
    }

    // Bottom hint bar
    draw_rect(ren, 0, kWinH - 54, kWinW, 54, L.footer);
    if (L.retro) draw_rect(ren, 0, kWinH - 54, kWinW, 1, portal_retro::alpha(L.dim, 120));
    draw_text(ren, f_small,
              tr("D-Pad: Navigate   •   A: Confirm / Toggle   •   B: Back / Cancel",
                 "Steuerkreuz: Navigieren   •   A: Bestätigen / Umschalten   •   B: Zurück / Abbrechen"),
              kWinW / 2, kWinH - 36, L.footer_text, true);

    if (portal_retro::screenshot_due(ren)) quit = true;
    SDL_RenderPresent(ren);
    SDL_Delay(16);
  }

  stop_worker();
  server.stop();
  if (pad) SDL_GameControllerClose(pad);
  if (f_title) TTF_CloseFont(f_title);
  if (f_body) TTF_CloseFont(f_body);
  if (f_small) TTF_CloseFont(f_small);
  TTF_Quit();
  SDL_DestroyRenderer(ren);
  SDL_DestroyWindow(win);
  SDL_Quit();
  return 0;
}
