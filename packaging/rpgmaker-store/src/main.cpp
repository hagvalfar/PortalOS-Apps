// PortalOS RPG Maker Game Catalog v1.1.0 (native SDL2 + SDL2_ttf, <= GLIBC_2.28)
// - Downloads & extracts on SD card (never /tmp RAM!) with CA bundle & live progress bar
// - Direct-DL filter toggle (SELECT) + clear [PC / MTP] guidance for external hosters

#include <SDL2/SDL.h>
#include <SDL2/SDL_ttf.h>

#include <sys/stat.h>

#include <algorithm>
#include <atomic>
#include <cctype>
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
#include <vector>

#include <zlib.h>

namespace fs = std::filesystem;

namespace {

struct GameItem {
  std::string id;
  std::string title;
  std::string author;
  std::string engine;  // rmxp, rmvx, rmvxa, rm2k, rm2k3
  std::string lang;    // de, en
  std::string category;
  int size_mb = 0;
  std::string desc_en;
  std::string desc_de;
  std::string download_url;
  std::string homepage;
};

bool g_de = false;
const char* tr(const char* en, const char* de) { return g_de ? de : en; }

std::string json_extract_str(const std::string& obj, const std::string& key) {
  const std::string pat = "\"" + key + "\"";
  auto pos = obj.find(pat);
  if (pos == std::string::npos) return {};
  pos = obj.find(':', pos + pat.size());
  if (pos == std::string::npos) return {};
  pos = obj.find('"', pos + 1);
  if (pos == std::string::npos) return {};
  ++pos;
  std::string out;
  while (pos < obj.size() && obj[pos] != '"') {
    if (obj[pos] == '\\' && pos + 1 < obj.size()) {
      char c = obj[++pos];
      if (c == 'n') out.push_back(' ');
      else out.push_back(c);
    } else {
      out.push_back(obj[pos]);
    }
    ++pos;
  }
  return out;
}

int json_extract_int(const std::string& obj, const std::string& key) {
  const std::string pat = "\"" + key + "\"";
  auto pos = obj.find(pat);
  if (pos == std::string::npos) return 0;
  pos = obj.find(':', pos + pat.size());
  if (pos == std::string::npos) return 0;
  ++pos;
  while (pos < obj.size() && std::isspace(static_cast<unsigned char>(obj[pos]))) ++pos;
  return std::atoi(obj.c_str() + pos);
}

std::vector<GameItem> parse_catalog_file(const std::string& path) {
  std::vector<GameItem> out;
  std::ifstream f(path);
  if (!f.is_open()) return out;
  std::ostringstream ss;
  ss << f.rdbuf();
  const std::string txt = ss.str();

  auto arr_pos = txt.find("\"games\"");
  if (arr_pos == std::string::npos) return out;
  auto pos = txt.find('[', arr_pos);
  if (pos == std::string::npos) return out;

  while (true) {
    auto b = txt.find('{', pos);
    if (b == std::string::npos) break;
    int depth = 0;
    bool in_str = false;
    std::size_t e = b;
    for (; e < txt.size(); ++e) {
      char c = txt[e];
      if (c == '"' && (e == 0 || txt[e - 1] != '\\')) in_str = !in_str;
      if (!in_str) {
        if (c == '{') ++depth;
        else if (c == '}') {
          --depth;
          if (depth == 0) break;
        }
      }
    }
    if (depth != 0) break;
    std::string obj = txt.substr(b, e - b + 1);
    GameItem g;
    g.id = json_extract_str(obj, "id");
    g.title = json_extract_str(obj, "title");
    g.author = json_extract_str(obj, "author");
    g.engine = json_extract_str(obj, "engine");
    g.lang = json_extract_str(obj, "lang");
    g.category = json_extract_str(obj, "category");
    g.size_mb = json_extract_int(obj, "size_mb");
    g.desc_en = json_extract_str(obj, "description_en");
    g.desc_de = json_extract_str(obj, "description_de");
    g.download_url = json_extract_str(obj, "download_url");
    g.homepage = json_extract_str(obj, "homepage");
    if (!g.id.empty() && !g.title.empty()) out.push_back(std::move(g));
    pos = e + 1;
  }
  return out;
}

bool is_rm2k(const GameItem& g) { return g.engine == "rm2k" || g.engine == "rm2k3"; }

fs::path game_install_dir(const std::string& sd, const GameItem& g) {
  return fs::path(sd) / "Roms" / (is_rm2k(g) ? "RPG2000" : "RPGMaker") / g.id;
}

bool is_installed(const std::string& sd, const GameItem& g) {
  std::error_code ec;
  const fs::path d = game_install_dir(sd, g);
  if (!fs::is_directory(d, ec)) return false;
  auto it = fs::directory_iterator(d, ec);
  return !ec && it != fs::directory_iterator();
}

uint16_t read_u16_le(const uint8_t* p) {
  return static_cast<uint16_t>(p[0] | (static_cast<uint16_t>(p[1]) << 8));
}

uint32_t read_u32_le(const uint8_t* p) {
  return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
         (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
}

bool extract_zip_native(const std::string& zip_path, const fs::path& dst_dir, std::string& err) {
  std::ifstream in(zip_path, std::ios::binary | std::ios::ate);
  if (!in.is_open()) { err = "cannot open zip"; return false; }
  const std::streamoff file_size = in.tellg();
  if (file_size < 22) { err = "zip too small"; return false; }

  const std::streamoff tail_len = std::min<std::streamoff>(file_size, 65557);
  std::vector<uint8_t> tail(static_cast<size_t>(tail_len));
  in.seekg(file_size - tail_len, std::ios::beg);
  in.read(reinterpret_cast<char*>(tail.data()), tail_len);
  if (!in) { err = "zip read error"; return false; }

  std::streamoff eocd_pos = -1;
  for (std::streamoff i = tail_len - 22; i >= 0; --i) {
    if (read_u32_le(&tail[static_cast<size_t>(i)]) == 0x06054b50u) { eocd_pos = i; break; }
  }
  if (eocd_pos < 0) { err = "invalid zip (no EOCD)"; return false; }

  const uint8_t* eocd = &tail[static_cast<size_t>(eocd_pos)];
  const uint32_t cd_size = read_u32_le(eocd + 12);
  const uint32_t cd_offset = read_u32_le(eocd + 16);
  if (static_cast<std::streamoff>(cd_offset) + static_cast<std::streamoff>(cd_size) > file_size) {
    err = "corrupt zip directory";
    return false;
  }

  std::vector<uint8_t> cd(cd_size);
  in.seekg(cd_offset, std::ios::beg);
  in.read(reinterpret_cast<char*>(cd.data()), cd_size);
  if (!in) { err = "cannot read zip directory"; return false; }

  std::error_code ec;
  fs::create_directories(dst_dir, ec);
  std::vector<uint8_t> in_buf(65536), out_buf(65536);

  size_t pos = 0;
  int count = 0;
  while (pos + 46 <= cd.size()) {
    if (read_u32_le(&cd[pos]) != 0x02014b50u) { err = "bad CD signature"; return false; }
    const uint16_t method = read_u16_le(&cd[pos + 10]);
    const uint32_t comp_size = read_u32_le(&cd[pos + 20]);
    const uint32_t uncomp_size = read_u32_le(&cd[pos + 24]);
    const uint16_t name_len = read_u16_le(&cd[pos + 28]);
    const uint16_t extra_len = read_u16_le(&cd[pos + 30]);
    const uint16_t comment_len = read_u16_le(&cd[pos + 32]);
    const uint32_t local_offset = read_u32_le(&cd[pos + 42]);
    if (pos + 46 + name_len + extra_len + comment_len > cd.size()) { err = "truncated CD"; return false; }
    std::string name(reinterpret_cast<const char*>(&cd[pos + 46]), name_len);
    pos += 46 + name_len + extra_len + comment_len;

    // Sanitize path (replace backslashes, strip leading slashes, skip "..")
    for (char& c : name) if (c == '\\') c = '/';
    while (!name.empty() && name.front() == '/') name.erase(name.begin());
    if (name.empty() || name.find("..") != std::string::npos) continue;

    const fs::path out_path = dst_dir / name;
    if (name.back() == '/') {
      fs::create_directories(out_path, ec);
      continue;
    }
    if (out_path.has_parent_path()) fs::create_directories(out_path.parent_path(), ec);

    uint8_t lfh[30];
    in.seekg(local_offset, std::ios::beg);
    in.read(reinterpret_cast<char*>(lfh), sizeof(lfh));
    if (!in || read_u32_le(lfh) != 0x04034b50u) { err = "bad LFH"; return false; }
    const uint16_t l_name = read_u16_le(lfh + 26);
    const uint16_t l_extra = read_u16_le(lfh + 28);
    in.seekg(static_cast<std::streamoff>(local_offset) + 30 + l_name + l_extra, std::ios::beg);

    std::ofstream out(out_path, std::ios::binary | std::ios::trunc);
    if (!out.is_open()) { err = "write open failed (SD full?)"; return false; }

    if (method == 0) {
      uint32_t rem = comp_size;
      while (rem > 0) {
        const size_t chunk = std::min<size_t>(rem, in_buf.size());
        in.read(reinterpret_cast<char*>(in_buf.data()), static_cast<std::streamsize>(chunk));
        if (!in) { err = "unexpected EOF"; return false; }
        out.write(reinterpret_cast<const char*>(in_buf.data()), static_cast<std::streamsize>(chunk));
        if (!out) { err = "SD write failed"; return false; }
        rem -= static_cast<uint32_t>(chunk);
      }
    } else if (method == 8) {
      z_stream zs{};
      if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) { err = "zlib init failed"; return false; }
      uint32_t rem = comp_size;
      int zrc = Z_OK;
      while (rem > 0 && zrc != Z_STREAM_END) {
        const size_t chunk = std::min<size_t>(rem, in_buf.size());
        in.read(reinterpret_cast<char*>(in_buf.data()), static_cast<std::streamsize>(chunk));
        if (!in) { inflateEnd(&zs); err = "unexpected EOF"; return false; }
        rem -= static_cast<uint32_t>(chunk);
        zs.next_in = in_buf.data();
        zs.avail_in = static_cast<uInt>(chunk);
        do {
          zs.next_out = out_buf.data();
          zs.avail_out = static_cast<uInt>(out_buf.size());
          zrc = inflate(&zs, Z_NO_FLUSH);
          if (zrc != Z_OK && zrc != Z_STREAM_END && zrc != Z_BUF_ERROR) {
            inflateEnd(&zs);
            err = "inflate failed";
            return false;
          }
          const size_t have = out_buf.size() - zs.avail_out;
          if (have > 0) {
            out.write(reinterpret_cast<const char*>(out_buf.data()), static_cast<std::streamsize>(have));
            if (!out) { inflateEnd(&zs); err = "SD write failed"; return false; }
          }
        } while (zs.avail_out == 0);
      }
      inflateEnd(&zs);
      if (zrc != Z_STREAM_END && uncomp_size > 0) { err = "incomplete zip"; return false; }
    } else {
      err = "unsupported zip method";
      return false;
    }
    ++count;
  }
  if (count == 0) { err = "empty zip"; return false; }
  return true;
}

std::string shell_quote(const std::string& s) {
  std::string out = "'";
  for (char c : s) {
    if (c == '\'') out += "'\\''";
    else out.push_back(c);
  }
  out.push_back('\'');
  return out;
}

uint64_t file_size_bytes(const std::string& path) {
  struct stat st {};
  if (stat(path.c_str(), &st) != 0) return 0;
  return st.st_size > 0 ? static_cast<uint64_t>(st.st_size) : 0;
}

void write_port_stub(const std::string& sd, const GameItem& g) {
  const fs::path ports_dir = fs::path(sd) / "Data" / "ports";
  std::error_code ec;
  fs::create_directories(ports_dir, ec);
  std::string safe = g.title;
  for (char& c : safe) {
    if (c == '/' || c == '\\' || c == ':' || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|') c = ' ';
  }
  const fs::path stub = ports_dir / (safe + ".sh");
  const fs::path target_dir = game_install_dir(sd, g);
  const std::string app_id = is_rm2k(g) ? "easyrpg" : "mkxp-z";
  const std::string tag = is_rm2k(g) ? "# portalos-easyrpg" : "# portalos-mkxp-z";
  std::ofstream out(stub, std::ios::trunc);
  if (out.is_open()) {
    out << "#!/bin/sh\n"
        << tag << "\n"
        << "exec " << shell_quote(sd + "/PortalOS/apps/" + app_id + "/launch.sh")
        << " " << shell_quote(target_dir.string()) << "\n";
  }
}

void draw_rect(SDL_Renderer* r, int x, int y, int w, int h, SDL_Color c) {
  SDL_SetRenderDrawColor(r, c.r, c.g, c.b, c.a);
  SDL_Rect rc{x, y, w, h};
  SDL_RenderFillRect(r, &rc);
}

void draw_text(SDL_Renderer* r, TTF_Font* font, const std::string& txt, int x, int y,
               SDL_Color col, int max_w = 0) {
  if (!font || txt.empty()) return;
  SDL_Surface* s = max_w > 0 ? TTF_RenderUTF8_Blended_Wrapped(font, txt.c_str(), col, static_cast<Uint32>(max_w))
                             : TTF_RenderUTF8_Blended(font, txt.c_str(), col);
  if (!s) return;
  SDL_Texture* t = SDL_CreateTextureFromSurface(r, s);
  SDL_Rect dst{x, y, s->w, s->h};
  SDL_RenderCopy(r, t, nullptr, &dst);
  SDL_DestroyTexture(t);
  SDL_FreeSurface(s);
}

TTF_Font* open_font(const std::string& sd, int sz) {
  const std::vector<std::string> paths = {
      sd + "/PortalOS/assets/fonts/PortalSans.ttf",
      "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
      "/usr/trimui/res/skin/font.ttf",
  };
  for (const auto& p : paths) {
    if (TTF_Font* f = TTF_OpenFont(p.c_str(), sz)) return f;
  }
  return nullptr;
}

}  // namespace

int main() {
  const char* lang_env = std::getenv("PORTAL_LANG");
  g_de = (lang_env && std::strcmp(lang_env, "de") == 0);
  const std::string sd = std::getenv("PORTAL_SDCARD") ? std::getenv("PORTAL_SDCARD") : "/mnt/SDCARD";
  const std::string app_dir = std::getenv("PORTAL_APP_DIR") ? std::getenv("PORTAL_APP_DIR") : ".";

  if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMECONTROLLER | SDL_INIT_JOYSTICK) != 0) return 1;
  TTF_Init();

  SDL_Window* win = SDL_CreateWindow("RPG Maker Catalog", SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED,
                                     1280, 720, SDL_WINDOW_SHOWN | SDL_WINDOW_FULLSCREEN_DESKTOP);
  SDL_Renderer* ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
  SDL_RenderSetLogicalSize(ren, 1280, 720);

  SDL_GameController* pad = nullptr;
  for (int i = 0; i < SDL_NumJoysticks(); ++i) {
    if (SDL_IsGameController(i)) {
      pad = SDL_GameControllerOpen(i);
      break;
    }
  }

  TTF_Font* f_title = open_font(sd, 30);
  TTF_Font* f_item = open_font(sd, 22);
  TTF_Font* f_small = open_font(sd, 17);

  std::vector<GameItem> all_games;
  {
    auto xp = parse_catalog_file(app_dir + "/rpgmaker-xp-catalog.json");
    auto r2 = parse_catalog_file(app_dir + "/rpgmaker-2k-catalog.json");
    all_games.insert(all_games.end(), xp.begin(), xp.end());
    all_games.insert(all_games.end(), r2.begin(), r2.end());
  }

  int tab = 0;  // 0=XP/VX/Ace, 1=RM2k DE, 2=RM2k EN
  bool direct_only = false;
  int cursor = 0;
  int scroll = 0;
  std::string modal_title, modal_body;
  bool modal_open = false;

  // Live download & extract progress state
  std::atomic<bool> busy{false};
  std::atomic<int> dl_phase{0};  // 0=idle, 1=downloading, 2=extracting
  std::atomic<uint64_t> dl_total_bytes{0};
  std::string dl_zip_path;
  std::mutex status_mtx;
  std::string status_msg;
  std::string dl_title;
  std::thread worker;

  auto filtered = [&]() {
    std::vector<const GameItem*> out;
    for (const auto& g : all_games) {
      if (direct_only && g.download_url.empty()) continue;
      if (tab == 0 && !is_rm2k(g)) out.push_back(&g);
      else if (tab == 1 && is_rm2k(g) && g.lang == "de") out.push_back(&g);
      else if (tab == 2 && is_rm2k(g) && g.lang == "en") out.push_back(&g);
    }
    return out;
  };

  auto start_download = [&](const GameItem& g) {
    if (busy.load()) return;
    if (g.download_url.empty()) {
      modal_title = g.title;
      modal_body = std::string(tr(
          "This title is hosted externally (MEGA / MediaFire / EeveeExpo / RMArchiv),\n"
          "which does not allow direct downloads without a browser.\n\n"
          "1. Download the game on your PC or phone from:\n   ",
          "Dieser Titel liegt bei einem externen Hoster (MEGA / MediaFire / EeveeExpo / RMArchiv),\n"
          "der keinen Direkt-Download ohne Browser erlaubt.\n\n"
          "1. Lade das Spiel am PC oder Handy von:\n   "))
          + g.homepage + "\n\n"
          + tr("2. Connect this handheld via USB (MTP) and copy the unpacked folder to:\n   ",
               "2. Verbinde das Gerät per USB (MTP) und kopiere den entpackten Ordner nach:\n   ")
          + game_install_dir(sd, g).string()
          + tr("\n\nTip: Press SELECT in the list to show only 1-click Direct Downloads!",
               "\n\nTipp: Drücke SELECT in der Liste, um nur 1-Klick-Direkt-Downloads zu sehen!");
      modal_open = true;
      return;
    }
    if (worker.joinable()) worker.join();

    // Always stage on SD card (never /tmp RAM!) so large 300–700 MB games never OOM.
    const std::string tmp_root = sd + "/PortalOS/.tmp_rpgm";
    dl_zip_path = tmp_root + "/download.zip";
    const std::string tmp_ext = tmp_root + "/extract";
    dl_total_bytes.store(static_cast<uint64_t>(std::max(1, g.size_mb)) * 1024ULL * 1024ULL);
    dl_phase.store(1);
    busy.store(true);
    {
      std::lock_guard<std::mutex> lk(status_mtx);
      dl_title = g.title;
      status_msg = std::string(tr("Downloading: ", "Lade herunter: ")) + g.title;
    }

    GameItem copy = g;
    worker = std::thread([&, copy, tmp_root, tmp_ext]() {
      const std::string cacert = sd + "/PortalOS/certs/cacert.pem";
      std::string ca_arg;
      if (file_size_bytes(cacert) > 0) ca_arg = " --cacert " + shell_quote(cacert);

      std::string prep = "rm -rf " + shell_quote(tmp_root) + " && mkdir -p " + shell_quote(tmp_root);
      std::system(prep.c_str());

      // Probe exact Content-Length if available
      {
        std::string head_cmd = "curl -fsSIL --connect-timeout 12" + ca_arg + " " +
                               shell_quote(copy.download_url) +
                               " 2>/dev/null | grep -i '^content-length:' | tail -n 1 | awk '{print $2}' | tr -d '\\r\\n'";
        if (FILE* p = popen(head_cmd.c_str(), "r")) {
          char buf[64] = {};
          if (std::fgets(buf, sizeof(buf), p)) {
            uint64_t cl = std::strtoull(buf, nullptr, 10);
            if (cl > 100000) dl_total_bytes.store(cl);
          }
          pclose(p);
        }
      }

      std::string cmd = "curl -fL --retry 2 --connect-timeout 20 --speed-time 30 --speed-limit 1024" +
                        ca_arg + " -o " + shell_quote(dl_zip_path) + " " + shell_quote(copy.download_url);
      std::fprintf(stderr, "[rpgmaker-store] Running: %s\n", cmd.c_str());
      int rc = std::system(cmd.c_str());
      std::string err_reason;
      if (rc != 0) {
        err_reason = std::string("curl exit ") + std::to_string(rc);
      } else {
        dl_phase.store(2);
        {
          std::lock_guard<std::mutex> lk(status_mtx);
          status_msg = std::string(tr("Extracting: ", "Entpacke: ")) + copy.title + "...";
        }
        const fs::path dst = game_install_dir(sd, copy);
        std::error_code ec;
        fs::remove_all(tmp_ext, ec);
        fs::create_directories(tmp_ext, ec);
        std::string zerr;
        if (!extract_zip_native(dl_zip_path, tmp_ext, zerr)) {
          rc = 1;
          err_reason = "extract: " + zerr;
          std::fprintf(stderr, "[rpgmaker-store] Native extract failed: %s\n", zerr.c_str());
        } else {
          std::vector<fs::path> entries;
          for (const auto& e : fs::directory_iterator(tmp_ext, ec)) entries.push_back(e.path());
          fs::path src = (entries.size() == 1 && fs::is_directory(entries[0], ec)) ? entries[0] : fs::path(tmp_ext);
          fs::remove_all(dst, ec);
          fs::create_directories(dst.parent_path(), ec);
          fs::rename(src, dst, ec);
          if (ec) {
            fs::create_directories(dst, ec);
            std::string mcmd = "cp -a " + shell_quote(src.string()) + "/. " + shell_quote(dst.string()) + "/";
            rc = std::system(mcmd.c_str());
          } else {
            rc = 0;
          }
          if (rc == 0) {
            write_port_stub(sd, copy);
          } else {
            fs::remove_all(dst, ec);
            err_reason = std::string("copy exit ") + std::to_string(rc);
          }
        }
      }
      std::system(("rm -rf " + shell_quote(tmp_root)).c_str());
      dl_phase.store(0);
      {
        std::lock_guard<std::mutex> lk(status_mtx);
        status_msg = (rc == 0)
            ? (std::string(tr("Installed! Now in Game tab: ", "Installiert! Jetzt im Game-Tab: ")) + copy.title)
            : (std::string(tr("Failed (", "Fehlgeschlagen (")) + err_reason + tr(") — check Wi-Fi & SD space.", ") — WLAN & SD-Speicher prüfen."));
      }
      busy.store(false);
    });
  };

  bool running = true;
  Uint32 last_tick = SDL_GetTicks();
  while (running) {
    auto list = filtered();
    if (cursor >= static_cast<int>(list.size())) cursor = std::max(0, static_cast<int>(list.size()) - 1);

    SDL_Event ev;
    while (SDL_PollEvent(&ev)) {
      if (ev.type == SDL_QUIT) running = false;
      bool up = false, down = false, l1 = false, r1 = false, ok = false, back = false, del = false, sel_btn = false;
      if (ev.type == SDL_KEYDOWN) {
        switch (ev.key.keysym.sym) {
          case SDLK_UP: up = true; break;
          case SDLK_DOWN: down = true; break;
          case SDLK_LEFT: case SDLK_q: l1 = true; break;
          case SDLK_RIGHT: case SDLK_e: r1 = true; break;
          case SDLK_RETURN: case SDLK_SPACE: ok = true; break;
          case SDLK_ESCAPE: case SDLK_BACKSPACE: back = true; break;
          case SDLK_x: del = true; break;
          case SDLK_TAB: sel_btn = true; break;
          default: break;
        }
      } else if (ev.type == SDL_CONTROLLERBUTTONDOWN) {
        switch (ev.cbutton.button) {
          case SDL_CONTROLLER_BUTTON_DPAD_UP: up = true; break;
          case SDL_CONTROLLER_BUTTON_DPAD_DOWN: down = true; break;
          case SDL_CONTROLLER_BUTTON_LEFTSHOULDER: case SDL_CONTROLLER_BUTTON_DPAD_LEFT: l1 = true; break;
          case SDL_CONTROLLER_BUTTON_RIGHTSHOULDER: case SDL_CONTROLLER_BUTTON_DPAD_RIGHT: r1 = true; break;
          // Trimui Nintendo-style physical labels on Xbox-positional SDL mapping:
          // East (SDL_CONTROLLER_BUTTON_B) = physical A (Confirm / Download)
          // South (SDL_CONTROLLER_BUTTON_A) = physical B (Cancel / Exit)
          // North (SDL_CONTROLLER_BUTTON_Y) = physical X (Remove)
          case SDL_CONTROLLER_BUTTON_B: ok = true; break;
          case SDL_CONTROLLER_BUTTON_A: case SDL_CONTROLLER_BUTTON_START: back = true; break;
          case SDL_CONTROLLER_BUTTON_Y: del = true; break;
          case SDL_CONTROLLER_BUTTON_BACK: sel_btn = true; break;
          default: break;
        }
      }
      if (modal_open) {
        if (ok || back) modal_open = false;
        continue;
      }
      if (back && !busy.load()) running = false;
      if (busy.load()) continue;
      if (sel_btn) { direct_only = !direct_only; cursor = 0; scroll = 0; }
      if (l1) { tab = (tab + 2) % 3; cursor = 0; scroll = 0; }
      if (r1) { tab = (tab + 1) % 3; cursor = 0; scroll = 0; }
      if (up && !list.empty()) cursor = (cursor - 1 + static_cast<int>(list.size())) % static_cast<int>(list.size());
      if (down && !list.empty()) cursor = (cursor + 1) % static_cast<int>(list.size());
      if (ok && !list.empty()) start_download(*list[cursor]);
      if (del && !list.empty() && is_installed(sd, *list[cursor])) {
        std::error_code ec;
        fs::remove_all(game_install_dir(sd, *list[cursor]), ec);
        std::lock_guard<std::mutex> lk(status_mtx);
        status_msg = std::string(tr("Removed: ", "Entfernt: ")) + list[cursor]->title;
      }
    }

    list = filtered();
    constexpr int kRows = 10;
    if (cursor < scroll) scroll = cursor;
    if (cursor >= scroll + kRows) scroll = cursor - kRows + 1;

    // Render
    draw_rect(ren, 0, 0, 1280, 720, {12, 16, 26, 255});
    draw_rect(ren, 0, 0, 1280, 74, {18, 26, 44, 255});
    draw_text(ren, f_title, tr("RPG Maker Catalog", "RPG Maker Katalog"), 28, 18, {240, 246, 255, 255});

    // Tabs
    const char* tab_names[3] = {"RM XP / VX / Ace", "RM 2000/2003 (DE)", "RM 2000/2003 (EN)"};
    for (int i = 0; i < 3; ++i) {
      const int tx = 380 + i * 226;
      SDL_Color bg = (i == tab) ? SDL_Color{56, 132, 235, 255} : SDL_Color{28, 38, 60, 255};
      draw_rect(ren, tx, 16, 214, 42, bg);
      draw_text(ren, f_small, tab_names[i], tx + 14, 26, {245, 248, 255, 255});
    }
    // Filter badge
    SDL_Color fbg = direct_only ? SDL_Color{16, 145, 108, 255} : SDL_Color{34, 44, 68, 255};
    draw_rect(ren, 1068, 16, 188, 42, fbg);
    draw_text(ren, f_small, direct_only ? tr("Filter: Direct DL", "Filter: Direkt-DL") : tr("Filter: All Games", "Filter: Alle"),
              1082, 26, {245, 248, 255, 255});

    // Left list
    draw_rect(ren, 28, 92, 740, 560, {18, 24, 38, 255});
    for (int i = 0; i < kRows && scroll + i < static_cast<int>(list.size()); ++i) {
      const int idx = scroll + i;
      const GameItem& g = *list[idx];
      const int ry = 102 + i * 54;
      const bool sel = (idx == cursor);
      if (sel) draw_rect(ren, 36, ry, 724, 48, {46, 98, 178, 255});
      draw_text(ren, f_item, g.title, 50, ry + 10, {245, 248, 255, 255});
      std::string badge = is_installed(sd, g) ? tr("[Installed]", "[Installiert]")
                        : (!g.download_url.empty() ? tr("[Direct DL]", "[Direkt-DL]") : "[PC / MTP]");
      SDL_Color bc = is_installed(sd, g) ? SDL_Color{74, 222, 128, 255}
                   : (!g.download_url.empty() ? SDL_Color{125, 211, 252, 255} : SDL_Color{170, 180, 200, 255});
      draw_text(ren, f_small, badge, 616, ry + 14, bc);
    }

    // Right details panel
    draw_rect(ren, 788, 92, 464, 560, {18, 24, 38, 255});
    if (!list.empty()) {
      const GameItem& g = *list[cursor];
      draw_text(ren, f_title, g.title, 810, 114, {255, 255, 255, 255}, 420);
      std::string meta = g.author + "  •  " + g.engine + "  •  ~" + std::to_string(g.size_mb) + " MB";
      draw_text(ren, f_small, meta, 810, 196, {140, 190, 245, 255}, 420);
      draw_text(ren, f_item, g_de ? g.desc_de : g.desc_en, 810, 246, {220, 228, 240, 255}, 420);
      std::string hint = !g.download_url.empty()
          ? tr("Press A to download & install directly on SD.", "Drücke A zum direkten Herunterladen & Installieren.")
          : tr("External host (PC / MTP). Press A for link & folder.", "Externer Hoster (PC / MTP). Drücke A für Link & Ordner.");
      draw_text(ren, f_small, hint, 810, 560, {125, 211, 252, 255}, 420);
    }

    // Bottom status bar
    draw_rect(ren, 0, 666, 1280, 54, {16, 22, 36, 255});
    {
      std::lock_guard<std::mutex> lk(status_mtx);
      if (!status_msg.empty()) {
        draw_text(ren, f_small, status_msg, 32, 682, {134, 239, 172, 255});
      } else {
        draw_text(ren, f_small, tr("A: Install / Info  •  X: Remove  •  L1/R1: Tab  •  SELECT: Direct-DL Filter  •  B: Exit",
                                   "A: Installieren / Info  •  X: Entfernen  •  L1/R1: Tab  •  SELECT: Direkt-DL Filter  •  B: Beenden"),
                  32, 682, {175, 190, 215, 255});
      }
    }

    // Live Download / Extract Progress Overlay
    if (busy.load()) {
      draw_rect(ren, 0, 0, 1280, 720, {0, 0, 0, 190});
      draw_rect(ren, 220, 210, 840, 300, {20, 28, 46, 255});
      std::string cur_title;
      {
        std::lock_guard<std::mutex> lk(status_mtx);
        cur_title = dl_title;
      }
      const int phase = dl_phase.load();
      draw_text(ren, f_title,
                phase == 2 ? tr("Extracting Game...", "Entpacke Spiel...")
                           : tr("Downloading Game...", "Lade Spiel herunter..."),
                260, 240, {255, 255, 255, 255});
      draw_text(ren, f_item, cur_title, 260, 290, {150, 210, 255, 255}, 760);

      // Progress bar
      const int bx = 260, by = 355, bw = 760, bh = 28;
      draw_rect(ren, bx, by, bw, bh, {34, 46, 72, 255});
      if (phase == 1) {
        const uint64_t got = file_size_bytes(dl_zip_path);
        const uint64_t tot = std::max<uint64_t>(1, dl_total_bytes.load());
        const double frac = std::min(1.0, static_cast<double>(got) / static_cast<double>(tot));
        draw_rect(ren, bx, by, std::max(8, static_cast<int>(bw * frac)), bh, {64, 168, 255, 255});
        char pbuf[128];
        std::snprintf(pbuf, sizeof(pbuf), "%.1f MB / %.1f MB  (%d%%)",
                      got / (1024.0 * 1024.0), tot / (1024.0 * 1024.0), static_cast<int>(frac * 100.0));
        draw_text(ren, f_item, pbuf, 260, 404, {225, 236, 250, 255});
      } else {
        // Animated extraction sweep
        const int sweep_w = 220;
        const int pos = static_cast<int>((SDL_GetTicks() / 5) % (bw - sweep_w));
        draw_rect(ren, bx + pos, by, sweep_w, bh, {74, 222, 128, 255});
        draw_text(ren, f_item, tr("Unpacking ZIP to SD card — please wait...",
                                  "Entpacke ZIP auf die SD-Karte — bitte warten..."),
                  260, 404, {225, 236, 250, 255});
      }
      draw_text(ren, f_small, tr("Do not power off while installing.", "Gerät während der Installation nicht ausschalten."),
                260, 462, {160, 175, 200, 255});
    }

    if (modal_open) {
      draw_rect(ren, 0, 0, 1280, 720, {0, 0, 0, 190});
      draw_rect(ren, 170, 130, 940, 460, {22, 30, 48, 255});
      draw_text(ren, f_title, modal_title, 206, 160, {255, 255, 255, 255}, 868);
      draw_text(ren, f_item, modal_body, 206, 222, {215, 226, 244, 255}, 868);
      draw_text(ren, f_small, tr("Press A or B to close", "Drücke A oder B zum Schließen"), 206, 544, {125, 211, 252, 255});
    }

    SDL_RenderPresent(ren);
    const Uint32 now = SDL_GetTicks();
    if (now - last_tick < 16) SDL_Delay(16 - (now - last_tick));
    last_tick = SDL_GetTicks();
  }

  if (worker.joinable()) worker.join();
  if (f_title) TTF_CloseFont(f_title);
  if (f_item) TTF_CloseFont(f_item);
  if (f_small) TTF_CloseFont(f_small);
  if (pad) SDL_GameControllerClose(pad);
  SDL_DestroyRenderer(ren);
  SDL_DestroyWindow(win);
  TTF_Quit();
  SDL_Quit();
  return 0;
}
