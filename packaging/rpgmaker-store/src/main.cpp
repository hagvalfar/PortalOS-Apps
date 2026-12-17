// PortalOS RPG Maker Game Catalog v1.3.3 (native SDL2 + SDL2_ttf, <= GLIBC_2.28)
// - RTP tab: the official Run Time Packages (2000, 2003, XP, VX, VX Ace) by direct download
// - Downloads & extracts on SD card (never /tmp RAM!) with CA bundle & live progress bar
// - Direct-DL filter toggle (SELECT) + clear [PC / MTP] guidance for external hosters

#include <SDL2/SDL.h>
#include <SDL2/SDL_ttf.h>

#include <sys/stat.h>
#include <sys/wait.h>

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

#include "portal_retro.hpp"
#include "zip_extract.hpp"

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

// The official RPG Maker Run Time Packages: graphics and sounds that games
// without their own copy need. 2000/2003 are NSIS installers (7-Zip opens
// them), XP/VX/VX Ace Inno Setup installers (innoextract).
struct RtpItem {
  const char* title;
  const char* dir;        // below /Bios/RPGMaker/RTP
  const char* url;
  const char* installer;  // the installer inside the .zip; empty: the download is the installer
  bool inno;
  int size_mb;
  const char* marker;     // a folder that only the RTP's root has
  const char* desc_en;
  const char* desc_de;
};

const RtpItem kRtps[] = {
    {"RPG Maker 2000 RTP", "2000", "https://assets.rpgmakerweb.com/rpg2000_rtp_installer.exe", "", false, 11,
     "CharSet", "For RPG Maker 2000 games (EasyRPG).", "Für RPG-Maker-2000-Spiele (EasyRPG)."},
    {"RPG Maker 2003 RTP", "2003", "https://assets.rpgmakerweb.com/rpg2003_rtp_installer.zip",
     "rpg2003_rtp_installer.exe", false, 13, "CharSet", "For RPG Maker 2003 games (EasyRPG).",
     "Für RPG-Maker-2003-Spiele (EasyRPG)."},
    {"RPG Maker XP RTP", "XP", "https://assets.rpgmakerweb.com/xp_rtp104e.exe", "", true, 22, "Graphics",
     "\"Standard\" RTP for RPG Maker XP games (mkxp-z), e.g. Ao Oni.",
     "\"Standard\"-RTP für RPG-Maker-XP-Spiele (mkxp-z), z. B. Ao Oni."},
    {"RPG Maker VX RTP", "VX", "https://assets.rpgmakerweb.com/vx_rtp102e.zip", "RPGVX_RTP/Setup.exe", true, 36,
     "Graphics", "For RPG Maker VX games (mkxp-z).", "Für RPG-Maker-VX-Spiele (mkxp-z)."},
    {"RPG Maker VX Ace RTP", "VXAce", "https://assets.rpgmakerweb.com/RPGVXAce_RTP.zip", "RTP100/Setup.exe", true,
     186, "Graphics", "For RPG Maker VX Ace games (mkxp-z).", "Für RPG-Maker-VX-Ace-Spiele (mkxp-z)."},
};
constexpr int kRtpCount = static_cast<int>(sizeof(kRtps) / sizeof(kRtps[0]));

fs::path rtp_dir(const std::string& sd, const RtpItem& r) { return fs::path(sd) / "Bios/RPGMaker/RTP" / r.dir; }

bool rtp_installed(const std::string& sd, const RtpItem& r) {
  std::error_code ec;
  return fs::is_directory(rtp_dir(sd, r) / r.marker, ec);
}

// The folder below root (depth <= 4) that holds the marker folder.
fs::path find_root_with(const fs::path& root, const std::string& marker, int depth = 0) {
  std::error_code ec;
  if (fs::is_directory(root / marker, ec)) return root;
  if (depth >= 4) return {};
  for (const auto& e : fs::directory_iterator(root, ec)) {
    if (!e.is_directory(ec)) continue;
    fs::path p = find_root_with(e.path(), marker, depth + 1);
    if (!p.empty()) return p;
  }
  return {};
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
  portal_retro::fill(r, x, y, w, h, c);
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

// The catalog's own colours (kept when PortalOS does not use PortalRetro).
portal_retro::Look classic_look() {
  portal_retro::Look l;
  l.bg = {12, 16, 26, 255};
  l.header = {18, 26, 44, 255};
  l.title = {240, 246, 255, 255};
  l.text = {245, 248, 255, 255};
  l.sub = {220, 228, 240, 255};
  l.dim = {160, 175, 200, 255};
  l.panel = {18, 24, 38, 255};
  l.select = {46, 98, 178, 255};
  l.tab_on = {56, 132, 235, 255};
  l.tab_on_text = {245, 248, 255, 255};
  l.tab_off = {28, 38, 60, 255};
  l.tab_off_text = {245, 248, 255, 255};
  l.good = {74, 222, 128, 255};
  l.info = {125, 211, 252, 255};
  l.warn = {140, 190, 245, 255};
  l.bad = {255, 140, 140, 255};
  l.track = {34, 46, 72, 255};
  l.fill = {64, 168, 255, 255};
  l.footer = {16, 22, 36, 255};
  l.footer_text = {175, 190, 215, 255};
  l.overlay = {0, 0, 0, 190};
  l.dialog = {22, 30, 48, 255};
  return l;
}

TTF_Font* open_font(const std::string& sd, int sz, const portal_retro::Look& look) {
  for (const auto& p : portal_retro::font_paths(look, sd)) {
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

  const portal_retro::Look L = portal_retro::load(sd, classic_look());
  TTF_Font* f_title = open_font(sd, 30, L);
  TTF_Font* f_item = open_font(sd, 22, L);
  TTF_Font* f_small = open_font(sd, 17, L);

  std::vector<GameItem> all_games;
  {
    auto xp = parse_catalog_file(app_dir + "/rpgmaker-xp-catalog.json");
    auto r2 = parse_catalog_file(app_dir + "/rpgmaker-2k-catalog.json");
    all_games.insert(all_games.end(), xp.begin(), xp.end());
    all_games.insert(all_games.end(), r2.begin(), r2.end());
  }

  constexpr int kTabs = 4;
  int tab = 0;  // 0=XP/VX/Ace, 1=RM2k DE, 2=RM2k EN, 3=RTP
  if (const char* t = std::getenv("PORTAL_PREVIEW_TAB")) tab = std::clamp(std::atoi(t), 0, kTabs - 1);  // screenshots
  bool direct_only = false;
  int cursor = 0;
  int scroll = 0;
  std::string modal_title, modal_body;
  bool modal_open = false;

  // Live download & extract progress state
  std::atomic<bool> busy{false};
  std::atomic<int> dl_phase{0};  // 0=idle, 1=downloading, 2=extracting
  std::atomic<uint64_t> dl_total_bytes{0};
  zipx::Progress unzip_progress;
  std::string dl_zip_path;
  std::mutex status_mtx;
  std::string status_msg;
  std::string dl_title;
  std::thread worker;

  auto filtered = [&]() {
    std::vector<const GameItem*> out;
    for (const auto& g : all_games) {
      if (direct_only && g.download_url.empty()) continue;
      if (tab == 3) break;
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
        unzip_progress.total_files = 0;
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
        if (!zipx::extract_zip(dl_zip_path, tmp_ext, zerr, &unzip_progress)) {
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

  auto start_rtp = [&](const RtpItem& rtp) {
    if (busy.load()) return;
    if (worker.joinable()) worker.join();
    const std::string tmp_root = sd + "/PortalOS/.tmp_rpgm";
    const std::string file = std::string(rtp.url).substr(std::string(rtp.url).rfind('/') + 1);
    dl_zip_path = tmp_root + "/" + file;
    dl_total_bytes.store(static_cast<uint64_t>(rtp.size_mb) * 1024ULL * 1024ULL);
    unzip_progress.total_files = 0;
    dl_phase.store(1);
    busy.store(true);
    {
      std::lock_guard<std::mutex> lk(status_mtx);
      dl_title = rtp.title;
      status_msg = std::string(tr("Downloading: ", "Lade herunter: ")) + rtp.title;
    }
    worker = std::thread([&, rtp, tmp_root]() {
      const std::string cacert = sd + "/PortalOS/certs/cacert.pem";
      std::string ca_arg;
      if (file_size_bytes(cacert) > 0) ca_arg = " --cacert " + shell_quote(cacert);
      std::system(("rm -rf " + shell_quote(tmp_root) + " && mkdir -p " + shell_quote(tmp_root)).c_str());
      std::string err;
      int rc = std::system(("curl -fL --retry 2 --connect-timeout 20 --speed-time 30 --speed-limit 1024" + ca_arg +
                            " -o " + shell_quote(dl_zip_path) + " " + shell_quote(rtp.url))
                               .c_str());
      if (rc != 0) err = "curl exit " + std::to_string(rc);
      std::string installer = dl_zip_path;
      std::error_code ec;
      if (err.empty() && *rtp.installer) {
        dl_phase.store(2);
        const std::string zdir = tmp_root + "/zip";
        fs::create_directories(zdir, ec);
        std::string zerr;
        if (!zipx::extract_zip(dl_zip_path, zdir, zerr, &unzip_progress)) {
          err = "unzip: " + zerr;
        } else {
          fs::remove(dl_zip_path, ec);
          installer = zdir + "/" + rtp.installer;
        }
      }
      const std::string out = tmp_root + "/out";
      if (err.empty()) {
        dl_phase.store(3);
        {
          std::lock_guard<std::mutex> lk(status_mtx);
          status_msg = std::string(tr("Unpacking: ", "Entpacke: ")) + rtp.title + "...";
        }
        fs::create_directories(out, ec);
        const std::string tool = app_dir + (rtp.inno ? "/bin/innoextract" : "/bin/7zzs");
        chmod(tool.c_str(), 0755);
        const std::string cmd = rtp.inno ? "LC_ALL=C LANG=C LD_LIBRARY_PATH=" + shell_quote(app_dir + "/lib") + "${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} " + shell_quote(tool) + " -q -d " + shell_quote(out) + " " + shell_quote(installer)
                                         : shell_quote(tool) + " x -y -bd -o" + shell_quote(out) + " " + shell_quote(installer);
        std::fprintf(stderr, "[rpgmaker-store] Running: %s\n", cmd.c_str());
        rc = std::system((cmd + " >&2").c_str());
        if (rc != 0) {
          err = std::string(rtp.inno ? "innoextract" : "7z") +
                (WIFSIGNALED(rc) ? " signal " + std::to_string(WTERMSIG(rc)) : " exit " + std::to_string(WEXITSTATUS(rc)));
        }
      }
      if (err.empty()) {
        const fs::path src = find_root_with(out, rtp.marker);
        if (src.empty()) {
          err = std::string("no ") + rtp.marker + " folder";
        } else {
          fs::remove(src / "uninst.exe", ec);
          fs::remove_all(src / "$PLUGINSDIR", ec);
          const fs::path dst = rtp_dir(sd, rtp);
          fs::remove_all(dst, ec);
          fs::create_directories(dst.parent_path(), ec);
          fs::rename(src, dst, ec);
          if (ec) {
            fs::create_directories(dst, ec);
            if (std::system(("cp -a " + shell_quote(src.string()) + "/. " + shell_quote(dst.string()) + "/").c_str()) != 0) {
              fs::remove_all(dst, ec);
              err = "copy failed";
            }
          }
        }
      }
      std::system(("rm -rf " + shell_quote(tmp_root)).c_str());
      dl_phase.store(0);
      if (!err.empty()) std::fprintf(stderr, "[rpgmaker-store] RTP %s failed: %s\n", rtp.title, err.c_str());
      {
        std::lock_guard<std::mutex> lk(status_mtx);
        const bool net = err.rfind("curl", 0) == 0;
        status_msg = err.empty()
            ? std::string(tr("Installed: ", "Installiert: ")) + rtp.title + "  →  /Bios/RPGMaker/RTP/" + rtp.dir
            : std::string(tr("Failed (", "Fehlgeschlagen (")) + err +
                  (net ? tr(") — check Wi-Fi.", ") — WLAN prüfen.") : tr(") — see logs/rpgmaker-store.log", ") — siehe logs/rpgmaker-store.log"));
      }
      busy.store(false);
    });
  };

  bool running = true;
  Uint32 last_tick = SDL_GetTicks();
  while (running) {
    auto list = filtered();
    if (tab != 3 && cursor >= static_cast<int>(list.size())) cursor = std::max(0, static_cast<int>(list.size()) - 1);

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
      if (l1) { tab = (tab + kTabs - 1) % kTabs; cursor = 0; scroll = 0; }
      if (r1) { tab = (tab + 1) % kTabs; cursor = 0; scroll = 0; }
      if (tab == 3) {
        if (up) cursor = (cursor + kRtpCount - 1) % kRtpCount;
        if (down) cursor = (cursor + 1) % kRtpCount;
        if (ok) start_rtp(kRtps[cursor]);
        if (del && rtp_installed(sd, kRtps[cursor])) {
          std::error_code ec;
          fs::remove_all(rtp_dir(sd, kRtps[cursor]), ec);
          std::lock_guard<std::mutex> lk(status_mtx);
          status_msg = std::string(tr("Removed: ", "Entfernt: ")) + kRtps[cursor].title;
        }
        continue;
      }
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
    if (tab == 3) cursor = std::clamp(cursor, 0, kRtpCount - 1);
    constexpr int kRows = 10;
    if (cursor < scroll) scroll = cursor;
    if (cursor >= scroll + kRows) scroll = cursor - kRows + 1;

    // Render (PortalRetro look when PortalOS uses it, see portal_retro.hpp)
    using portal_retro::alpha;
    portal_retro::background(ren, L, 1280, 720);
    portal_retro::header(ren, L, 1280, 74);
    draw_text(ren, f_title, tr("RPG Maker Catalog", "RPG Maker Katalog"), 28, 18, L.title);

    // Tabs
    const char* tab_names[kTabs] = {"XP / VX / Ace", "2000/2003 DE", "2000/2003 EN", "RTP"};
    const int tab_w[kTabs] = {176, 168, 168, 84};
    for (int i = 0, tx = 340; i < kTabs; tx += tab_w[i] + 10, ++i) {
      const SDL_Color on = L.retro ? L.accent[i % 4] : L.tab_on;
      draw_rect(ren, tx, 16, tab_w[i], 42, i == tab ? on : L.tab_off);
      draw_text(ren, f_small, tab_names[i], tx + 14, 26, i == tab ? L.tab_on_text : L.tab_off_text);
    }
    // Filter badge
    draw_rect(ren, 1068, 16, 188, 42, direct_only ? (L.retro ? L.accent[3] : SDL_Color{16, 145, 108, 255}) : L.tab_off);
    draw_text(ren, f_small, direct_only ? tr("Filter: Direct DL", "Filter: Direkt-DL") : tr("Filter: All Games", "Filter: Alle"),
              1082, 26, direct_only ? L.tab_on_text : L.tab_off_text);

    // Left list
    portal_retro::panel(ren, L, 28, 92, 740, 560);
    for (int i = 0; tab == 3 && i < kRtpCount; ++i) {
      const RtpItem& rt = kRtps[i];
      const int ry = 102 + i * 54;
      const bool sel = i == cursor;
      if (sel) portal_retro::select(ren, L, 36, ry, 724, 48, L.select);
      draw_text(ren, f_item, rt.title, 50, ry + 10, sel ? L.text : L.sub);
      const bool inst = rtp_installed(sd, rt);
      draw_text(ren, f_small, inst ? tr("[Installed]", "[Installiert]") : tr("[Direct DL]", "[Direkt-DL]"), 616, ry + 14,
                inst ? L.good : L.info);
    }
    for (int i = 0; tab != 3 && i < kRows && scroll + i < static_cast<int>(list.size()); ++i) {
      const int idx = scroll + i;
      const GameItem& g = *list[idx];
      const int ry = 102 + i * 54;
      const bool sel = (idx == cursor);
      if (sel) portal_retro::select(ren, L, 36, ry, 724, 48, L.select);
      draw_text(ren, f_item, g.title, 50, ry + 10, sel ? L.text : L.sub);
      std::string badge = is_installed(sd, g) ? tr("[Installed]", "[Installiert]")
                        : (!g.download_url.empty() ? tr("[Direct DL]", "[Direkt-DL]") : "[PC / MTP]");
      SDL_Color bc = is_installed(sd, g) ? L.good : (!g.download_url.empty() ? L.info : L.dim);
      draw_text(ren, f_small, badge, 616, ry + 14, bc);
    }

    // Right details panel
    portal_retro::panel(ren, L, 788, 92, 464, 560);
    if (tab == 3) {
      const RtpItem& rt = kRtps[cursor];
      draw_text(ren, f_title, rt.title, 810, 114, L.text, 420);
      const std::string meta = std::string("rpgmakerweb.com  •  ~") + std::to_string(rt.size_mb) + " MB";
      draw_text(ren, f_small, meta, 810, 196, L.warn, 420);
      draw_text(ren, f_item, g_de ? rt.desc_de : rt.desc_en, 810, 246, L.sub, 420);
      draw_text(ren, f_small, std::string(tr("Installs to ", "Wird installiert nach ")) + "/Bios/RPGMaker/RTP/" + rt.dir,
                810, 420, L.dim, 420);
      draw_text(ren, f_small,
                rtp_installed(sd, rt) ? tr("Installed. A: reinstall  •  X: remove", "Installiert. A: neu installieren  •  X: entfernen")
                                      : tr("Press A to download & install the RTP.", "Drücke A zum Herunterladen & Installieren."),
                810, 560, L.info, 420);
    } else if (!list.empty()) {
      const GameItem& g = *list[cursor];
      draw_text(ren, f_title, g.title, 810, 114, L.text, 420);
      std::string meta = g.author + "  •  " + g.engine + "  •  ~" + std::to_string(g.size_mb) + " MB";
      draw_text(ren, f_small, meta, 810, 196, L.warn, 420);
      draw_text(ren, f_item, g_de ? g.desc_de : g.desc_en, 810, 246, L.sub, 420);
      std::string hint = !g.download_url.empty()
          ? tr("Press A to download & install directly on SD.", "Drücke A zum direkten Herunterladen & Installieren.")
          : tr("External host (PC / MTP). Press A for link & folder.", "Externer Hoster (PC / MTP). Drücke A für Link & Ordner.");
      draw_text(ren, f_small, hint, 810, 560, L.info, 420);
    }

    // Bottom status bar
    draw_rect(ren, 0, 666, 1280, 54, L.footer);
    if (L.retro) draw_rect(ren, 0, 666, 1280, 1, alpha(L.dim, 120));
    {
      std::lock_guard<std::mutex> lk(status_mtx);
      if (!status_msg.empty()) {
        draw_text(ren, f_small, status_msg, 32, 682, L.good);
      } else {
        draw_text(ren, f_small, tr("A: Install / Info  •  X: Remove  •  L1/R1: Tab  •  SELECT: Direct-DL Filter  •  B: Exit",
                                   "A: Installieren / Info  •  X: Entfernen  •  L1/R1: Tab  •  SELECT: Direkt-DL Filter  •  B: Beenden"),
                  32, 682, L.footer_text);
      }
    }

    // Live Download / Extract Progress Overlay
    if (busy.load()) {
      draw_rect(ren, 0, 0, 1280, 720, L.overlay);
      if (L.retro) portal_retro::panel(ren, L, 220, 210, 840, 300);
      else draw_rect(ren, 220, 210, 840, 300, L.dialog);
      std::string cur_title;
      {
        std::lock_guard<std::mutex> lk(status_mtx);
        cur_title = dl_title;
      }
      const int phase = dl_phase.load();
      draw_text(ren, f_title,
                phase >= 2 ? tr("Extracting...", "Entpacke...")
                           : tr("Downloading...", "Lade herunter..."),
                260, 240, L.text);
      draw_text(ren, f_item, cur_title, 260, 290, L.info, 760);

      // Progress bar
      const int bx = 260, by = 355, bw = 760, bh = 28;
      draw_rect(ren, bx, by, bw, bh, L.track);
      if (phase == 1) {
        const uint64_t got = file_size_bytes(dl_zip_path);
        const uint64_t tot = std::max<uint64_t>(1, dl_total_bytes.load());
        const double frac = std::min(1.0, static_cast<double>(got) / static_cast<double>(tot));
        draw_rect(ren, bx, by, std::max(8, static_cast<int>(bw * frac)), bh, L.fill);
        char pbuf[128];
        std::snprintf(pbuf, sizeof(pbuf), "%.1f MB / %.1f MB  (%d%%)",
                      got / (1024.0 * 1024.0), tot / (1024.0 * 1024.0), static_cast<int>(frac * 100.0));
        draw_text(ren, f_item, pbuf, 260, 404, L.sub);
      } else {
        // Extraction: files and percent of the compressed data.
        const uint32_t files_total = unzip_progress.total_files.load();
        if (phase == 3 || files_total == 0) {
          const int sweep_w = 220;
          const int pos = static_cast<int>((SDL_GetTicks() / 5) % (bw - sweep_w));
          draw_rect(ren, bx + pos, by, sweep_w, bh, L.good);
          draw_text(ren, f_item, phase == 3 ? tr("Unpacking the installer...", "Entpacke den Installer...")
                                            : tr("Reading ZIP directory...", "Lese ZIP-Verzeichnis..."),
                    260, 404, L.sub);
        } else {
          const uint64_t tot = std::max<uint64_t>(1, unzip_progress.total_bytes.load());
          const double frac = std::min(1.0, static_cast<double>(unzip_progress.done_bytes.load()) /
                                                static_cast<double>(tot));
          draw_rect(ren, bx, by, std::max(8, static_cast<int>(bw * frac)), bh, L.good);
          char pbuf[128];
          std::snprintf(pbuf, sizeof(pbuf), tr("%u / %u files  (%d%%)", "%u / %u Dateien  (%d%%)"),
                        unzip_progress.done_files.load(), files_total, static_cast<int>(frac * 100.0));
          draw_text(ren, f_item, pbuf, 260, 404, L.sub);
        }
      }
      draw_text(ren, f_small, tr("Do not power off while installing.", "Gerät während der Installation nicht ausschalten."),
                260, 462, L.dim);
    }

    if (modal_open) {
      draw_rect(ren, 0, 0, 1280, 720, L.overlay);
      if (L.retro) portal_retro::panel(ren, L, 170, 130, 940, 460);
      else draw_rect(ren, 170, 130, 940, 460, L.dialog);
      draw_text(ren, f_title, modal_title, 206, 160, L.text, 868);
      draw_text(ren, f_item, modal_body, 206, 222, L.sub, 868);
      draw_text(ren, f_small, tr("Press A or B to close", "Drücke A oder B zum Schließen"), 206, 544, L.info);
    }

    if (portal_retro::screenshot_due(ren)) running = false;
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
