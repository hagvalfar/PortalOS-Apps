// PortalOS RPG Maker Game Catalog (native SDL2 + SDL2_ttf, <= GLIBC_2.28)
// Supports RPG Maker XP/VX/Ace (mkxp-z) + RPG Maker 2000/2003 (EasyRPG, DE & EN)

#include <SDL2/SDL.h>
#include <SDL2/SDL_ttf.h>

#include <algorithm>
#include <atomic>
#include <cctype>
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
      else if (c == '"' || c == '\\' || c == '/') out.push_back(c);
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
  return fs::is_directory(game_install_dir(sd, g), ec);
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

  auto load_all = [&]() {
    std::vector<GameItem> all;
    auto xp = parse_catalog_file(app_dir + "/rpgmaker-xp-catalog.json");
    auto r2 = parse_catalog_file(app_dir + "/rpgmaker-2k-catalog.json");
    all.insert(all.end(), xp.begin(), xp.end());
    all.insert(all.end(), r2.begin(), r2.end());
    return all;
  };
  std::vector<GameItem> all_games = load_all();

  int tab = 0;  // 0=XP/VX/Ace, 1=RM2k DE, 2=RM2k EN
  int cursor = 0;
  int scroll = 0;
  std::string modal_title, modal_body;
  bool modal_open = false;

  std::atomic<bool> busy{false};
  std::mutex status_mtx;
  std::string status_msg;
  std::thread worker;

  auto filtered = [&]() {
    std::vector<const GameItem*> out;
    for (const auto& g : all_games) {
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
          "This game is hosted externally (e.g. MEGA / MediaFire / EeveeExpo).\n\nDownload on PC from:\n",
          "Dieses Spiel liegt bei einem externen Hoster (z. B. MEGA / MediaFire / EeveeExpo).\n\nAm PC laden von:\n"))
          + g.homepage + "\n\n"
          + tr("Then copy via MTP to:\n", "Dann per MTP kopieren nach:\n")
          + game_install_dir(sd, g).string();
      modal_open = true;
      return;
    }
    if (worker.joinable()) worker.join();
    busy.store(true);
    {
      std::lock_guard<std::mutex> lk(status_mtx);
      status_msg = std::string(tr("Downloading ", "Lade herunter: ")) + g.title + "...";
    }
    GameItem copy = g;
    worker = std::thread([&, copy]() {
      const std::string tmp_zip = "/tmp/portal_rpgm_dl.zip";
      const std::string tmp_ext = "/tmp/portal_rpgm_ext";
      std::string cmd = "rm -rf " + tmp_zip + " " + tmp_ext + " && curl -fL --retry 2 -o " + tmp_zip + " " + shell_quote(copy.download_url);
      int rc = std::system(cmd.c_str());
      if (rc == 0) {
        {
          std::lock_guard<std::mutex> lk(status_mtx);
          status_msg = std::string(tr("Extracting ", "Entpacke: ")) + copy.title + "...";
        }
        const fs::path dst = game_install_dir(sd, copy);
        std::string ucmd = "mkdir -p " + tmp_ext + " " + shell_quote(dst.string()) +
                           " && unzip -oq " + tmp_zip + " -d " + tmp_ext;
        rc = std::system(ucmd.c_str());
        if (rc == 0) {
          // Flatten single top-level directory if present
          std::error_code ec;
          std::vector<fs::path> entries;
          for (const auto& e : fs::directory_iterator(tmp_ext, ec)) entries.push_back(e.path());
          fs::path src = (entries.size() == 1 && fs::is_directory(entries[0], ec)) ? entries[0] : fs::path(tmp_ext);
          std::string mcmd = "cp -a " + shell_quote(src.string()) + "/. " + shell_quote(dst.string()) + "/";
          rc = std::system(mcmd.c_str());
          if (rc == 0) write_port_stub(sd, copy);
        }
      }
      std::system(("rm -rf " + tmp_zip + " " + tmp_ext).c_str());
      {
        std::lock_guard<std::mutex> lk(status_mtx);
        status_msg = (rc == 0)
            ? (std::string(tr("Installed! Now in Game tab: ", "Installiert! Jetzt im Game-Tab: ")) + copy.title)
            : std::string(tr("Download or extract failed (check Wi-Fi / SD space).", "Download oder Entpacken fehlgeschlagen (WLAN / Speicher prüfen)."));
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
      bool up = false, down = false, l1 = false, r1 = false, ok = false, back = false, del = false;
      if (ev.type == SDL_KEYDOWN) {
        switch (ev.key.keysym.sym) {
          case SDLK_UP: up = true; break;
          case SDLK_DOWN: down = true; break;
          case SDLK_LEFT: case SDLK_q: l1 = true; break;
          case SDLK_RIGHT: case SDLK_e: r1 = true; break;
          case SDLK_RETURN: case SDLK_SPACE: ok = true; break;
          case SDLK_ESCAPE: case SDLK_BACKSPACE: back = true; break;
          case SDLK_x: del = true; break;
          default: break;
        }
      } else if (ev.type == SDL_CONTROLLERBUTTONDOWN) {
        switch (ev.cbutton.button) {
          case SDL_CONTROLLER_BUTTON_DPAD_UP: up = true; break;
          case SDL_CONTROLLER_BUTTON_DPAD_DOWN: down = true; break;
          case SDL_CONTROLLER_BUTTON_LEFTSHOULDER: case SDL_CONTROLLER_BUTTON_DPAD_LEFT: l1 = true; break;
          case SDL_CONTROLLER_BUTTON_RIGHTSHOULDER: case SDL_CONTROLLER_BUTTON_DPAD_RIGHT: r1 = true; break;
          case SDL_CONTROLLER_BUTTON_A: ok = true; break;
          case SDL_CONTROLLER_BUTTON_B: case SDL_CONTROLLER_BUTTON_START: back = true; break;
          case SDL_CONTROLLER_BUTTON_X: del = true; break;
          default: break;
        }
      }
      if (modal_open) {
        if (ok || back) modal_open = false;
        continue;
      }
      if (back && !busy.load()) running = false;
      if (busy.load()) continue;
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
    draw_text(ren, f_title, tr("RPG Maker Game Catalog", "RPG Maker Spiele-Katalog"), 32, 18, {240, 246, 255, 255});

    // Tabs
    const char* tab_names[3] = {"RM XP / VX / Ace", "RM 2000/2003 (DE)", "RM 2000/2003 (EN)"};
    for (int i = 0; i < 3; ++i) {
      const int tx = 480 + i * 255;
      SDL_Color bg = (i == tab) ? SDL_Color{56, 132, 235, 255} : SDL_Color{28, 38, 60, 255};
      draw_rect(ren, tx, 16, 240, 42, bg);
      draw_text(ren, f_small, tab_names[i], tx + 16, 26, {245, 248, 255, 255});
    }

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
                        : (!g.download_url.empty() ? tr("[Direct DL]", "[Direkt-DL]") : "[Web]");
      SDL_Color bc = is_installed(sd, g) ? SDL_Color{74, 222, 128, 255}
                   : (!g.download_url.empty() ? SDL_Color{125, 211, 252, 255} : SDL_Color{180, 190, 210, 255});
      draw_text(ren, f_small, badge, 618, ry + 14, bc);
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
          ? tr("Press A to download & install directly.", "Drücke A zum direkten Herunterladen & Installieren.")
          : tr("Press A to view official download link.", "Drücke A für den offiziellen Download-Link.");
      draw_text(ren, f_small, hint, 810, 560, {125, 211, 252, 255}, 420);
    }

    // Status bar
    draw_rect(ren, 0, 666, 1280, 54, {16, 22, 36, 255});
    {
      std::lock_guard<std::mutex> lk(status_mtx);
      if (!status_msg.empty()) {
        draw_text(ren, f_small, status_msg, 32, 682, {134, 239, 172, 255});
      } else {
        draw_text(ren, f_small, tr("A: Install / Info   •   X: Remove   •   L1/R1: Category   •   B: Exit",
                                   "A: Installieren / Info   •   X: Entfernen   •   L1/R1: Kategorie   •   B: Beenden"),
                  32, 682, {175, 190, 215, 255});
      }
    }

    if (modal_open) {
      draw_rect(ren, 0, 0, 1280, 720, {0, 0, 0, 180});
      draw_rect(ren, 190, 150, 900, 420, {22, 30, 48, 255});
      draw_text(ren, f_title, modal_title, 224, 178, {255, 255, 255, 255}, 832);
      draw_text(ren, f_item, modal_body, 224, 246, {215, 226, 244, 255}, 832);
      draw_text(ren, f_small, tr("Press A or B to close", "Drücke A oder B zum Schließen"), 224, 520, {125, 211, 252, 255});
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
